extends Node
# Net.gd  (AUTOLOAD - đặt TRÊN Client trong danh sách autoload)
#
# Chạy server:  godot --headless -- --server
# Client nhận vé ENet từ API sau khi đăng nhập.

signal remote_joined(id, data)          # data: name, map, pos, has_pos, anim
signal remote_state(id, pos, anim, ts, item, pet, pet_name)
signal remote_left(id)
signal remote_equipment(id, gear)
var _visible_equipment := {}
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
var _latest_login := {}
signal session_replaced
var _idle_farm_doors := {}
var _auth_secret := PackedByteArray()
var _ticket := ""
var _connecting := false
var _connection_attempt := 0


var animal_world
var _roster_elapsed := 0.0
var _roster_signature := ""

func _ready():
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connect_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

	var args := OS.get_cmdline_args() + OS.get_cmdline_user_args()
	if "--server" in args:
		start_server()
	animal_world = preload("res://scripts/Animals/animal_world.gd").new()
	add_child(animal_world)
	room_view_cleared.connect(animal_world.clear_visuals)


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


func send_state(pos: Vector2, anim: String, item: String = "", pet := Vector3.INF, pet_name := "Chihuahua"):
	if online and not Client.changing_map:
		var ts := Engine.get_physics_frames() * 1000.0 / Engine.physics_ticks_per_second
		srv_state.rpc_id(1, _map_revision, pos, anim, ts, item, pet, pet_name)


func send_map(map: String, force: bool = false):
	map = canonical_map(map)
	if map.is_empty() or (not force and same_map(map, my_map)):
		return
	my_map = map
	_map_revision += 1
	_clear_room_view()
	if online:
		srv_map.rpc_id(1, map, _map_revision)


func _clear_room_view():
	_roster_signature = ""
	_visible_peers.clear()
	_door_cache.clear()
	room_view_cleared.emit()


# Resolve real on-disk spelling, never use a case-folded path to load a scene.
func canonical_map(path: String) -> String:
	var key := path.strip_edges().to_lower()
	if not key.ends_with(".tscn") or ".." in key:
		return ""
	for folder: String in ["res://scn/Maps/", "res://scn/House/Interior/"]:
		if not key.begins_with(folder.to_lower()):
			continue
		var dir := DirAccess.open(folder)
		if dir == null:
			continue
		for file: String in dir.get_files():
			var candidate := folder + file
			if candidate.to_lower() == key and ResourceLoader.exists(candidate, "PackedScene"):
				return candidate
	return ""


func same_map(a: String, b: String) -> bool:
	return not a.is_empty() and a.to_lower() == b.to_lower()


func _room_key(map: String, character_id: String) -> String:
	var key := map.to_lower()
	if same_map(map, PRIVATE_FARM):
		return "%s:%s" % [key, character_id]
	return key


func _valid_map(map: String) -> bool:
	return not canonical_map(map).is_empty()


func _leave_room(id: int):
	_cancel_peer_trade(id)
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
		if room.begins_with(PRIVATE_FARM.to_lower() + ":") and door_states.has(room):
			_idle_farm_doors[room] = true
			if _idle_farm_doors.size() > 128:
				var oldest: String = _idle_farm_doors.keys()[0]
				_idle_farm_doors.erase(oldest)
				door_states.erase(oldest)


func _enter_room(id: int, map: String, revision: int):
	map = canonical_map(map)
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
	player.pet = Vector3.INF
	player.ts = 0.0
	var members: Dictionary = _rooms.get_or_add(room, {})
	for pid in members:
		cl_joined.rpc_id(id, pid, _public_state(players[pid]), revision)
		cl_joined.rpc_id(pid, id, _public_state(player), players[pid].revision)
	members[id] = true
	print("[HVM NET] room join peer=", id, " map=", map, " members=", members.size())
	cl_room_doors.rpc_id(id, revision, door_states.get(room, {}))


func _public_state(player: Dictionary) -> Dictionary:
	return {
		"name": player.name, "map": player.map, "revision": player.revision,
		"pos": player.pos, "has_pos": player.has_pos, "anim": player.anim,
		"item": player.item, "pet": player.pet, "pet_name": player.get("pet_name", "Chihuahua"), "ts": player.ts, "gear": player.get("gear", {})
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

	var generation := int(identity.get("generation", 0))
	var transport := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if generation <= 0 or generation < int(_latest_login.get(identity.sub, 0)):
		_reject_replaced_peer(transport, id)
		return
	_latest_login[identity.sub] = generation
	for pid in players.keys():
		if players[pid].character_id == identity.sub:
			_reject_replaced_peer(transport, pid)
			_on_peer_disconnected(pid)
	players[id] = {"name": identity.name, "character_id": identity.sub, "generation": generation, "room": "", "revision": -1}
	cl_registered.rpc_id(id, revision)
	_enter_room(id, map, revision)


func _reject_replaced_peer(transport: ENetMultiplayerPeer, id: int):
	cl_session_replaced.rpc_id(id)
	var connection := transport.get_peer(id)
	# Give ENet time to deliver the reliable notice before closing the transport.
	get_tree().create_timer(0.8).timeout.connect(func():
		if multiplayer.multiplayer_peer == transport and id in multiplayer.get_peers() and transport.get_peer(id) == connection:
			transport.disconnect_peer(id)
	)


@rpc("authority", "call_remote", "reliable")
func cl_session_replaced():
	online = false
	_connecting = false
	session_replaced.emit()


@rpc("authority", "call_remote", "reliable")
func cl_registered(revision: int):
	if not _connecting:
		return
	_connecting = false
	online = true
	if revision != _map_revision:
		srv_map.rpc_id(1, my_map, _map_revision)
	srv_equipment.rpc_id(1, _visible_equipment)
	connection_ready.emit()


@rpc("any_peer", "call_remote", "unreliable_ordered")
func srv_state(revision: int, pos: Vector2, anim: String, ts: float, item: String, pet: Vector3, pet_name: String):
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
	player.pet_name = pet_name.substr(0, 20).replace("\n", "").replace("\r", "").strip_edges()
	player.pet = pet if pet.is_finite() and pet.z >= 0 and pet.z <= 15 and pos.distance_to(Vector2(pet.x, pet.y)) <= 145.0 else Vector3.INF
	player.ts = ts
	player.has_pos = true
	player["farm_state_at"] = Time.get_ticks_msec()

	for pid in _rooms[player.room]:
		if pid != id:
			cl_state.rpc_id(pid, id, revision, players[pid].revision, pos, anim, ts, item, player.pet, player.pet_name)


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
func cl_state(id: int, sender_revision: int, revision: int, pos: Vector2, anim: String, ts: float, item: String, pet: Vector3, pet_name: String):
	if revision == _map_revision and _visible_peers.get(id, -1) == sender_revision:
		remote_state.emit(id, pos, anim, ts, item, pet, pet_name)


@rpc("authority", "call_remote", "reliable")
func cl_left(id: int, revision: int):
	if revision == _map_revision:
		_visible_peers.erase(id)
		remote_left.emit(id)


func leave():
	_visible_equipment = {}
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
	if online and same_map(map, my_map):
		srv_door.rpc_id(1, _map_revision, door_id, open)


func query_door(map: String, door_id: String):
	if same_map(map, my_map) and _door_cache.has(door_id):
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
	if online and revision == _map_revision and same_map(path, my_map):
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

signal trade_message(kind, data)
const TRADE_RANGE := 40.0
var _trades := {}
var _trade_for_peer := {}


func nearby_trade_peer(position: Vector2) -> int:
	if not online:
		return 0
	var best := TRADE_RANGE
	var result := 0
	for peer in Client.other_players:
		var target = Client.other_players[peer]
		if is_instance_valid(target):
			var distance: float = position.distance_to(target.global_position)
			if distance < best:
				best = distance
				result = peer
	return result


func send_trade(action: String, args := {}):
	if online:
		srv_trade.rpc_id(1, action, args)


func _trade_near(a: int, b: int) -> bool:
	if a == b or not players.has(a) or not players.has(b):
		return false
	var left: Dictionary = players[a]
	var right: Dictionary = players[b]
	return left.room == right.room and left.has_pos and right.has_pos and left.pos.distance_to(right.pos) <= TRADE_RANGE


@rpc("any_peer", "call_remote", "reliable")
func srv_trade(action: String, args: Dictionary):
	if not is_server:
		return
	var peer := multiplayer.get_remote_sender_id()
	if not players.has(peer):
		return
	var trade: Dictionary = _trades.get(_trade_for_peer.get(peer, ""), {})
	if action == "invite":
		var target := int(args.get("peer", 0))
		if not trade.is_empty() or _trade_for_peer.has(target) or not _trade_near(peer, target):
			cl_trade.rpc_id(peer, "error", {"message": "Người chơi đang bận hoặc đã đi xa."})
			return
		var id := Crypto.new().generate_random_bytes(16).hex_encode()
		trade = {"id": id, "a": peer, "b": target, "offers": {peer: {}, target: {}}, "confirmed": {peer: false, target: false}, "stage": "invite", "revision": 0}
		_trades[id] = trade
		_trade_for_peer[peer] = id
		_trade_for_peer[target] = id
		cl_trade.rpc_id(peer, "waiting", {"id": id, "name": players[target].name})
		cl_trade.rpc_id(target, "invite", {"id": id, "name": players[peer].name})
		get_tree().create_timer(25.0).timeout.connect(func():
			if _trades.has(id) and _trades[id].stage == "invite":
				_end_trade(_trades[id], "Lời mời đã hết hạn.")
		)
		return
	if trade.is_empty() or args.get("id") != trade.id or trade.stage == "commit":
		return
	if action == "cancel" or not _trade_near(trade.a, trade.b):
		_end_trade(trade, "Giao dịch đã hủy.")
		return
	if trade.stage == "invite":
		if action == "accept" and peer == trade.b:
			trade.stage = "active"
			_publish_trade(trade)
			get_tree().create_timer(180.0).timeout.connect(func():
				if _trades.has(trade.id) and trade.stage == "active":
					_end_trade(trade, "Giao dịch đã hết thời gian.")
			)
		return
	if action == "offer":
		var index := int(args.get("slot", -1))
		var amount := int(args.get("amount", -1))
		var item := str(args.get("item", ""))
		if index < 0 or index >= PlayerData.MAX_SLOT or amount < 0 or amount > 99999 or item.length() > 80:
			return
		var offer: Dictionary = trade.offers[peer]
		var cell := int(args.get("cell", -1))
		if cell < 0 or cell >= 10:
			return
		if amount > 0:
			for source in offer:
				if source != str(index) and offer[source].cell == cell:
					offer.erase(source)
					break
		if amount == 0:
			offer.erase(str(index))
		elif offer.size() < 10 or offer.has(str(index)):
			offer[str(index)] = {"id": item, "amount": amount, "cell": cell}
		else:
			cl_trade.rpc_id(peer, "error", {"message": "Mỗi bên đặt tối đa 10 ô."})
			return
		trade.revision += 1
		trade.confirmed[trade.a] = false
		trade.confirmed[trade.b] = false
		_publish_trade(trade)
	elif action == "confirm" and int(args.get("revision", -1)) == trade.revision:
		if trade.offers[trade.a].is_empty() and trade.offers[trade.b].is_empty():
			cl_trade.rpc_id(peer, "error", {"message": "Hãy đặt ít nhất một vật phẩm."})
			return
		trade.confirmed[peer] = true
		if trade.confirmed[trade.a] and trade.confirmed[trade.b]:
			trade.stage = "commit"
			_publish_trade(trade)
			_commit_trade(trade)
		else:
			_publish_trade(trade)


func _publish_trade(trade: Dictionary):
	for peer in [trade.a, trade.b]:
		var other: int = trade.b if peer == trade.a else trade.a
		cl_trade.rpc_id(peer, "active", {
			"id": trade.id, "name": players[other].name, "peer": other, "revision": trade.revision,
			"mine": trade.offers[peer], "theirs": trade.offers[other],
			"my_ready": trade.confirmed[peer], "their_ready": trade.confirmed[other],
			"committing": trade.stage == "commit"
		})


func _commit_trade(trade: Dictionary):
	var payload := JSON.stringify({
		"id": trade.id, "time": int(Time.get_unix_time_from_system()),
		"a": players[trade.a].character_id, "b": players[trade.b].character_id,
		"offer_a": trade.offers[trade.a], "offer_b": trade.offers[trade.b]
	})
	var signature := Crypto.new().hmac_digest(HashingContext.HASH_SHA256, _auth_secret, ("hvm-trade:" + payload).to_utf8_buffer()).hex_encode()
	_send_trade_commit(trade, {"payload": payload, "signature": signature}, 0)


func _send_trade_commit(trade: Dictionary, body: Dictionary, attempt: int):
	Server._post("trade_commit.php", body, func(response):
		if response.get("ok", false):
			_end_trade(trade, "Giao dịch thành công.", true)
		elif not response.get("final", false) and attempt < 2:
			get_tree().create_timer(1.0).timeout.connect(_send_trade_commit.bind(trade, body, attempt + 1))
		else:
			_end_trade(trade, response.get("msg", "Không xác nhận được kết quả. Túi đồ sẽ được tải lại."), false, true)
	)


func _cancel_peer_trade(peer: int):
	var trade: Dictionary = _trades.get(_trade_for_peer.get(peer, ""), {})
	if not trade.is_empty() and trade.stage != "commit":
		_end_trade(trade, "Người chơi đã rời khu vực.")


func _end_trade(trade: Dictionary, message: String, success := false, refresh := false):
	_trades.erase(trade.id)
	for peer in [trade.a, trade.b]:
		_trade_for_peer.erase(peer)
		if peer in multiplayer.get_peers():
			cl_trade.rpc_id(peer, "end", {"id": trade.id, "message": message, "refresh": success or refresh})


@rpc("authority", "call_remote", "reliable")
func cl_trade(kind: String, data: Dictionary):
	if kind == "invite" and UIManager.input_mode != "trade":
		if UIManager.input_mode != "player" or DialogManager.is_showing or Client.changing_map:
			send_trade("cancel", {"id": data.id})
			return
		UIManager.open(load("res://scn/UI/PlayerTrade.tscn"), null, "trade")
	if kind == "end" and data.get("refresh", false):
		Server.api("inventory_sync")
	trade_message.emit(kind, data)

func set_visible_equipment(gear: Dictionary):
	if gear == _visible_equipment:
		return
	_visible_equipment = gear
	if online:
		srv_equipment.rpc_id(1, gear)


@rpc("any_peer", "call_remote", "reliable")
func srv_equipment(gear: Dictionary):
	var id := multiplayer.get_remote_sender_id()
	if not is_server or not players.has(id) or gear.size() > 5:
		return
	var clean := {}
	for key in preload("res://scripts/Players/equipment_visual.gd").LAYER_NODES:
		var value = gear.get(key, "")
		if value is String and value.length() <= 80 and not value.is_empty():
			var item: ItemData = ItemDb.items.get(value)
			if item != null and item.has_layer() and item.equip_slot == preload("res://scripts/Players/equipment_visual.gd").SLOT_TYPES[key]:
				clean[key] = value
	var player: Dictionary = players[id]
	if player.get("gear", {}) == clean:
		return
	player.gear = clean
	for peer in _rooms.get(player.room, {}):
		if peer != id:
			cl_equipment.rpc_id(peer, id, player.revision, players[peer].revision, clean)


@rpc("authority", "call_remote", "reliable")
func cl_equipment(id: int, sender_revision: int, revision: int, gear: Dictionary):
	if revision == _map_revision and _visible_peers.get(id, -1) == sender_revision:
		remote_equipment.emit(id, gear)


signal jeff_shop_permit(request_id, permit)

func ask_jeff_shop(request_id: int):
	if online:
		srv_jeff_shop.rpc_id(1, request_id)


@rpc("any_peer", "call_remote", "reliable")
func srv_jeff_shop(request_id: int):
	if not is_server:
		return
	var peer := multiplayer.get_remote_sender_id()
	var player: Dictionary = players.get(peer, {})
	var permit := {}
	if not player.is_empty() and NpcManager.can_use_jeff_shop(peer, player):
		var body := "%s:%d" % [player.character_id, int(Time.get_unix_time_from_system())]
		var signature := Crypto.new().hmac_digest(HashingContext.HASH_SHA256, _auth_secret, ("hvm-jeff-shop:" + body).to_utf8_buffer()).hex_encode()
		permit = {"shop_body": body, "shop_signature": signature}
	cl_jeff_shop.rpc_id(peer, request_id, permit)


@rpc("authority", "call_remote", "reliable")
func cl_jeff_shop(request_id: int, permit: Dictionary):
	jeff_shop_permit.emit(request_id, permit)

# Farm action authorization: bind a short-lived signature to an authenticated peer and request.
signal farm_permit_received(request_id, permit)
var _farm_permit_serial := 0

func request_farm_permit(request: Dictionary) -> Dictionary:
	if not online:
		return {}
	_farm_permit_serial += 1
	var request_id := _farm_permit_serial
	var result := {"done": false, "permit": {}}
	var receive := func(id, permit):
		if id == request_id:
			result.done = true
			result.permit = permit
	farm_permit_received.connect(receive)
	srv_farm_permit.rpc_id(1, request_id, request)
	var deadline := Time.get_ticks_msec() + 1800
	while not result.done and online and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	farm_permit_received.disconnect(receive)
	return result.permit

@rpc("any_peer", "call_remote", "reliable")
func srv_farm_permit(request_id: int, request: Dictionary):
	if not is_server:
		return
	var peer := multiplayer.get_remote_sender_id()
	var player: Dictionary = players.get(peer, {})
	var permit := {}
	if not player.is_empty() and player.get("has_pos", false) and same_map(str(request.get("map", "")), player.map):
		var action: String = str(request.get("action", ""))
		var raw_x = request.get("px")
		var raw_y = request.get("py")
		var pos := Vector2.INF
		if (raw_x is float or raw_x is int) and (raw_y is float or raw_y is int):
			pos = Vector2(float(raw_x), float(raw_y))
		var recent := Time.get_ticks_msec() - int(player.get("farm_state_at", -10000)) <= 1500
		if recent and pos.is_finite() and pos.distance_to(player.pos) <= 24.0 and action in ["till", "plant", "harvest", "water", "refill_water", "drop", "pickup"]:
			var encoded := JSON.stringify(request)
			if encoded.length() <= 4096:
				var body := JSON.stringify({"cid": player.character_id, "generation": player.generation, "at": int(Time.get_unix_time_from_system()), "nonce": Crypto.new().generate_random_bytes(16).hex_encode(), "request": request})
				var signature := Crypto.new().hmac_digest(HashingContext.HASH_SHA256, _auth_secret, ("hvm-farm:" + body).to_utf8_buffer()).hex_encode()
				permit = {"farm_permit_body": body, "farm_permit_signature": signature}
	cl_farm_permit.rpc_id(peer, request_id, permit)

@rpc("authority", "call_remote", "reliable")
func cl_farm_permit(request_id: int, permit: Dictionary):
	farm_permit_received.emit(request_id, permit)


@rpc("authority", "call_remote", "unreliable_ordered", 2)
func cl_animals(revision: int, path: String, states: Dictionary) -> void:
	if online and revision == _map_revision and same_map(path, my_map) and is_instance_valid(animal_world):
		animal_world.receive(path, states)


# Reliable room roster repairs missing join/state after map changes.
# The high-frequency player interpolation stream is unchanged.
func _process(delta: float) -> void:
	if not is_server:
		return
	_roster_elapsed += delta
	if _roster_elapsed < 2.0:
		return
	_roster_elapsed = 0.0
	for room in _rooms:
		var members: Dictionary = _rooms[room]
		for receiver in members:
			if not players.has(receiver):
				continue
			var roster: Dictionary = {}
			for sender in members:
				if sender != receiver and players.has(sender):
					roster[sender] = _public_state(players[sender])
			var local: Dictionary = players[receiver]
			cl_player_roster.rpc_id(receiver, local.revision, local.map, roster)


@rpc("authority", "call_remote", "reliable")
func cl_player_roster(revision: int, path: String, roster: Dictionary) -> void:
	if not online or revision != _map_revision or not same_map(path, my_map):
		return
	for id in _visible_peers.keys():
		if not roster.has(id):
			_visible_peers.erase(id)
			remote_left.emit(id)
	for id in roster:
		var data: Dictionary = roster[id]
		var previous: int = int(_visible_peers.get(id, -1))
		var sender_revision: int = int(data.revision)
		if previous != sender_revision:
			if previous != -1:
				remote_left.emit(id)
			_visible_peers[id] = sender_revision
			remote_joined.emit(id, data)
	Client.reconcile_player_roster(roster)
	var ready_count := 0
	for id in roster:
		if roster[id].get("has_pos", false):
			ready_count += 1
	var signature := "%s|%s|%s" % [path, str(roster.keys()), ready_count]
	if signature != _roster_signature:
		_roster_signature = signature
		print("[HVM NET] roster map=", path, " peers=", roster.size(), " with_pos=", ready_count)
