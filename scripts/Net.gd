extends Node
# Net.gd  (AUTOLOAD - đặt TRÊN Client trong danh sách autoload)
#
# Chạy server:  godot --headless -- --server
# Client nhận vé ENet từ API sau khi đăng nhập.

signal remote_joined(id, data)          # data: name, map, pos, has_pos, anim
signal remote_state(id, pos, anim, ts, item)
signal remote_left(id)
signal npc_snapshot_received(path, states)
signal connection_lost
signal connection_ready
signal room_view_cleared
signal remote_chat(sender_id, sender_name, text)
const PORT := 7777
const MAX_CLIENTS := 32
const PRIVATE_FARM := "res://scn/Maps/farm.tscn"

var server_ip := "127.0.0.1"   # đổi thành IP VPS khi deploy
var is_server := false
var online := false            # client: đã kết nối xong tới server

var players := {}              # CHỈ server dùng: peer_id -> {name,map,pos,has_pos,anim}
var _last_chat := {}    # CHỈ server: peer_id -> msec (chống spam)

var my_name := ""
var my_map := ""
var _map_revision := 0
var _rooms := {}
var _visible_peers := {}
var _door_cache := {}
var _used_tickets := {}
var _idle_farm_doors := {}
var _auth_secret := PackedByteArray()
var _ticket := ""
var _connecting := false
var _connection_attempt := 0


func _ready():
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connect_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

	var args := OS.get_cmdline_args() + OS.get_cmdline_user_args()
	if "--server" in args:
		start_server()


# ===============================
# SERVER
# ===============================
func start_server():
	_auth_secret = OS.get_environment("HVM_ENET_SECRET").to_utf8_buffer()
	if _auth_secret.size() < 32:
		push_error("NET: HVM_ENET_SECRET phải có ít nhất 32 byte")
		return

	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(PORT, MAX_CLIENTS)
	if err != OK:
		push_error("NET: không mở được port %d (err %d)" % [PORT, err])
		return
	multiplayer.multiplayer_peer = peer
	is_server = true
	multiplayer.peer_connected.connect(_on_peer_connected)
	Dbg.p("🖥️ SERVER LISTENING ON UDP ", PORT)


func _on_peer_disconnected(id: int):
	if not is_server:
		return
	_leave_room(id)
	players.erase(id)
	_last_chat.erase(id)



# ===============================
# CLIENT
# ===============================
func join(ip: String, pname: String, ticket: String) -> bool:
	if is_server or online or _connecting or ticket.is_empty():
		return false
	server_ip = ip
	my_name = pname

	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(server_ip, PORT)
	if err != OK:
		push_warning("NET: create_client lỗi %d" % err)
		return false
	_ticket = ticket
	_connecting = true
	_connection_attempt += 1
	var attempt := _connection_attempt
	multiplayer.multiplayer_peer = peer
	get_tree().create_timer(10.0).timeout.connect(func():
		if _connecting and _connection_attempt == attempt:
			_on_connect_failed()
	)
	return true


func _on_connected():
	if not _connecting:
		return
	srv_register.rpc_id(1, _ticket, my_map, _map_revision)
	_ticket = ""


func _on_connect_failed():
	push_warning("NET: không thể xác thực kết nối multiplayer")
	_on_server_disconnected()


func _on_server_disconnected():
	var notify := online or _connecting
	_reset_connection()
	if notify:
		connection_lost.emit()


func _reset_connection():
	online = false
	_connecting = false
	_ticket = ""
	multiplayer.multiplayer_peer = null
	_clear_room_view()


func _on_peer_connected(id: int):
	var peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	var connection := peer.get_peer(id)
	get_tree().create_timer(8.0).timeout.connect(func():
		if multiplayer.multiplayer_peer == peer and id in multiplayer.get_peers() \
			and peer.get_peer(id) == connection and not players.has(id):
			peer.disconnect_peer(id)
	)


func send_state(pos: Vector2, anim: String, item: String = ""):
	if online and not Client.changing_map:
		var ts := Engine.get_physics_frames() * 1000.0 / Engine.physics_ticks_per_second
		srv_state.rpc_id(1, _map_revision, pos, anim, ts, item)


func send_map(map: String):
	if map == my_map:
		return
	my_map = map
	_map_revision += 1
	_clear_room_view()
	if online:
		srv_map.rpc_id(1, map, _map_revision)


func _clear_room_view():
	_visible_peers.clear()
	_door_cache.clear()
	room_view_cleared.emit()


func _room_key(map: String, character_id: String) -> String:
	if map == PRIVATE_FARM:
		return "%s:%s" % [map, character_id]
	return map


func _valid_map(map: String) -> bool:
	return map.ends_with(".tscn") and not ".." in map and (
		map.begins_with("res://scn/Maps/") or map.begins_with("res://scn/House/Interior/")
	) and ResourceLoader.exists(map, "PackedScene")


func _leave_room(id: int):
	if not players.has(id):
		return
	var room: String = players[id].room
	if not _rooms.has(room):
		return
	var members: Dictionary = _rooms[room]
	members.erase(id)
	for pid in members:
		cl_left.rpc_id(pid, id, players[pid].revision)
	if members.is_empty():
		_rooms.erase(room)
		if room.begins_with(PRIVATE_FARM + ":") and door_states.has(room):
			_idle_farm_doors[room] = true
			if _idle_farm_doors.size() > 128:
				var oldest: String = _idle_farm_doors.keys()[0]
				_idle_farm_doors.erase(oldest)
				door_states.erase(oldest)


func _enter_room(id: int, map: String, revision: int):
	var player: Dictionary = players[id]
	var room := _room_key(map, player.character_id)
	_idle_farm_doors.erase(room)
	player.map = map
	player.room = room
	player.revision = revision
	player.has_pos = false
	player.pos = Vector2.ZERO
	player.anim = "idle_down"
	player.item = ""
	player.ts = 0.0
	var members: Dictionary = _rooms.get_or_add(room, {})
	for pid in members:
		cl_joined.rpc_id(id, pid, _public_state(players[pid]), revision)
		cl_joined.rpc_id(pid, id, _public_state(player), players[pid].revision)
	members[id] = true
	cl_room_doors.rpc_id(id, revision, door_states.get(room, {}))


func _public_state(player: Dictionary) -> Dictionary:
	return {
		"name": player.name, "map": player.map, "revision": player.revision,
		"pos": player.pos, "has_pos": player.has_pos, "anim": player.anim,
		"item": player.item, "ts": player.ts
	}


func _verify_ticket(ticket: String) -> Dictionary:
	if ticket.length() > 1024:
		return {}
	var parts := ticket.split(".")
	if parts.size() != 2 or parts[1].length() != 64 or not parts[1].is_valid_hex_number():
		return {}
	var crypto := Crypto.new()
	var expected := crypto.hmac_digest(HashingContext.HASH_SHA256, _auth_secret, parts[0].to_utf8_buffer())
	if not crypto.constant_time_compare(expected, parts[1].hex_decode()):
		return {}

	var payload = JSON.parse_string(Marshalls.base64_to_utf8(parts[0]))
	if not payload is Dictionary:
		return {}
	var now := int(Time.get_unix_time_from_system())
	var expires := int(payload.get("exp", 0))
	if expires <= now or expires > now + 65:
		return {}
	for nonce in _used_tickets.keys():
		if _used_tickets[nonce] <= now:
			_used_tickets.erase(nonce)
	var nonce: String = payload.get("nonce", "")
	var character_id: String = payload.get("sub", "")
	if nonce.length() != 32 or _used_tickets.has(nonce) or not character_id.is_valid_int() or int(character_id) <= 0:
		return {}
	_used_tickets[nonce] = expires
	return payload


@rpc("any_peer", "call_remote", "reliable")
func srv_register(ticket: String, map: String, revision: int):
	if not is_server:
		return
	var id := multiplayer.get_remote_sender_id()
	if players.has(id):
		return
	var identity := _verify_ticket(ticket)
	if identity.is_empty() or not _valid_map(map):
		(multiplayer.multiplayer_peer as ENetMultiplayerPeer).disconnect_peer(id)
		return

	for pid in players.keys():
		if players[pid].character_id == identity.sub:
			_on_peer_disconnected(pid)
			(multiplayer.multiplayer_peer as ENetMultiplayerPeer).disconnect_peer(pid)
	players[id] = {"name": identity.name, "character_id": identity.sub, "room": "", "revision": -1}
	cl_registered.rpc_id(id, revision)
	_enter_room(id, map, revision)


@rpc("authority", "call_remote", "reliable")
func cl_registered(revision: int):
	if not _connecting:
		return
	_connecting = false
	online = true
	if revision != _map_revision:
		srv_map.rpc_id(1, my_map, _map_revision)
	connection_ready.emit()


@rpc("any_peer", "call_remote", "unreliable_ordered")
func srv_state(revision: int, pos: Vector2, anim: String, ts: float, item: String):
	if not is_server:
		return
	var id := multiplayer.get_remote_sender_id()
	var player: Dictionary = players.get(id, {})
	if player.is_empty() or player.revision != revision or not _rooms.has(player.room):
		return
	if not pos.is_finite() or not is_finite(ts) or anim.length() > 64 or item.length() > 64:
		return

	player.pos = pos
	player.anim = anim
	player.item = item
	player.ts = ts
	player.has_pos = true

	for pid in _rooms[player.room]:
		if pid != id:
			cl_state.rpc_id(pid, id, revision, players[pid].revision, pos, anim, ts, item)


@rpc("any_peer", "call_remote", "reliable")
func srv_map(map: String, revision: int):
	if not is_server:
		return
	var id := multiplayer.get_remote_sender_id()
	if not players.has(id) or revision <= players[id].revision or not _valid_map(map):
		return
	_leave_room(id)
	_enter_room(id, map, revision)


@rpc("authority", "call_remote", "reliable")
func cl_joined(id: int, data: Dictionary, revision: int):
	if revision == _map_revision:
		_visible_peers[id] = data.revision
		remote_joined.emit(id, data)


@rpc("authority", "call_remote", "unreliable_ordered")
func cl_state(id: int, sender_revision: int, revision: int, pos: Vector2, anim: String, ts: float, item: String):
	if revision == _map_revision and _visible_peers.get(id, -1) == sender_revision:
		remote_state.emit(id, pos, anim, ts, item)


@rpc("authority", "call_remote", "reliable")
func cl_left(id: int, revision: int):
	if revision == _map_revision:
		_visible_peers.erase(id)
		remote_left.emit(id)


func leave():
	if is_server:
		return
	_reset_connection()
	my_map = ""
	_map_revision = 0


func send_chat(text: String):
	if online:
		srv_chat.rpc_id(1, text)
	else:
		remote_chat.emit(0, my_name if my_name != "" else "Bạn", text)   # offline: id 0 = bản thân


@rpc("any_peer", "call_remote", "reliable")
func srv_chat(text: String):
	if not is_server:
		return
	var id := multiplayer.get_remote_sender_id()
	if not players.has(id):
		return

	var now := Time.get_ticks_msec()
	if now - int(_last_chat.get(id, -10000)) < 500:
		return
	_last_chat[id] = now

	text = text.strip_edges().substr(0, 120)
	if text == "":
		return

	var pname: String = players[id].name
	for pid in players:
		cl_chat.rpc_id(pid, id, pname, text)


@rpc("authority", "call_remote", "reliable")
func cl_chat(sender_id: int, pname: String, text: String):
	remote_chat.emit(sender_id, pname, text)

signal door_changed(map, door_id, open)

var door_states := {} # room -> door_id -> open


func send_door(map: String, door_id: String, open: bool):
	if online and map == my_map:
		srv_door.rpc_id(1, _map_revision, door_id, open)


func query_door(map: String, door_id: String):
	if map == my_map and _door_cache.has(door_id):
		door_changed.emit(map, door_id, _door_cache[door_id])


@rpc("any_peer", "call_remote", "reliable")
func srv_door(revision: int, door_id: String, open: bool):
	if not is_server:
		return
	var id := multiplayer.get_remote_sender_id()
	var player: Dictionary = players.get(id, {})
	if player.is_empty() or player.revision != revision or not _rooms.has(player.room):
		return
	if door_id.is_empty() or door_id.length() > 128:
		return

	var states: Dictionary = door_states.get_or_add(player.room, {})
	if states.size() >= 256 and not states.has(door_id):
		return
	states[door_id] = open

	for pid in _rooms[player.room]:
		cl_door.rpc_id(pid, players[pid].revision, door_id, open)


@rpc("authority", "call_remote", "reliable")
func cl_room_doors(revision: int, states: Dictionary):
	if revision != _map_revision:
		return
	_door_cache = states
	for door_id in states:
		door_changed.emit(my_map, door_id, states[door_id])


@rpc("authority", "call_remote", "reliable")
func cl_door(revision: int, door_id: String, open: bool):
	if revision == _map_revision:
		_door_cache[door_id] = open
		door_changed.emit(my_map, door_id, open)

func publish_npcs(snapshots: Dictionary):
	if not is_server:
		return
	for peer_id in players:
		var player: Dictionary = players[peer_id]
		if snapshots.has(player.map):
			cl_npcs.rpc_id(peer_id, player.revision, player.map, snapshots[player.map])


@rpc("authority", "call_remote", "unreliable_ordered", 2)
func cl_npcs(revision: int, path: String, states: Dictionary):
	if online and revision == _map_revision and path == my_map:
		npc_snapshot_received.emit(path, states)

signal npc_talk_result(nonce, result)


func send_npc_talk(npc_id: String, nonce: int, action: String):
	if online:
		srv_npc_talk.rpc_id(1, _map_revision, npc_id, nonce, action)


@rpc("any_peer", "call_remote", "reliable")
func srv_npc_talk(revision: int, npc_id: String, nonce: int, action: String):
	if not is_server:
		return
	var peer_id := multiplayer.get_remote_sender_id()
	var player: Dictionary = players.get(peer_id, {})
	if player.is_empty() or player.revision != revision:
		return
	var result := NpcManager.update_npc_talk(peer_id, player, npc_id, nonce, action)
	if action == "start" or (action == "keep" and result != NpcManager.TalkResult.ACCEPTED):
		cl_npc_talk.rpc_id(peer_id, revision, nonce, result)


@rpc("authority", "call_remote", "reliable")
func cl_npc_talk(revision: int, nonce: int, result: int):
	if online and revision == _map_revision:
		npc_talk_result.emit(nonce, result)
