extends Node
#Client.gd  (thay toàn bộ file cũ)

const PLAYER_SCENE = preload("res://scn/Player/Player.tscn")
const REMOTE_SCRIPT = preload("res://scripts/Players/remote_player.gd")
const BUBBLE_SCENE = preload("res://scn/UI/ChatBubble.tscn")

var changing_map := false
var _local_drops := {}
var player = null
var player_data : PlayerData = null

var other_players = {}   # peer_id -> node (chỉ những người cùng map)
var remote_data = {}     # peer_id -> {name,map,pos,has_pos,anim}  (người cùng khu)


# =========================
# READY
# =========================
func _ready():

	Net.remote_joined.connect(_on_remote_joined)
	Net.remote_state.connect(_on_remote_state)
	Net.remote_equipment.connect(_on_remote_equipment)
	Net.remote_left.connect(_on_remote_left)
	Net.room_view_cleared.connect(_on_room_view_cleared)

	Server.map_changed.connect(_on_map_changed)
	Server.drop_spawned.connect(_on_drop_spawned)
	Net.remote_chat.connect(_on_chat_bubble)

func set_player_data(data):
	player_data = data


# =========================
# REMOTE PLAYERS
# =========================
func _current_map_path() -> String:
	var s = get_tree().current_scene
	return s.scene_file_path if s else ""


func _on_remote_joined(id, data):
	remote_data[id] = data
	_sync_remote(id)


func _on_remote_state(id, pos, anim, ts, item, pet, pet_name):
	if not remote_data.has(id):
		return

	var d = remote_data[id]
	d.pos = pos
	d.has_pos = true
	d.anim = anim
	d.ts = ts
	d.item = item
	d.pet = pet
	d.pet_name = pet_name

	var p = other_players.get(id)

	if p != null and is_instance_valid(p):
		p.push_state(pos, anim, ts, item)
		p.apply_pet_snapshot(pet, pet_name)
	else:
		d.has_pos = true
		_sync_remote(id)

func _on_remote_left(id):
	remote_data.erase(id)
	_despawn_remote(id)
	Dbg.p("❌ PLAYER LEFT:", id)


func _on_room_view_cleared():
	for id in other_players.keys():
		_despawn_remote(id)
	remote_data.clear()


# spawn / despawn tuỳ theo có cùng map với mình hay không
func _sync_remote(id):

	if not remote_data.has(id):
		return

	var d = remote_data[id]
	var cur = _current_map_path()
	var same_map = Net.same_map(str(d.map), cur) and not changing_map

	var p = other_players.get(id)
	if p != null and not is_instance_valid(p):
		other_players.erase(id)
		p = null

	if same_map and d.get("has_pos", false) and p == null:
		_spawn_remote(id, d)
	elif not same_map and p != null:
		_despawn_remote(id)

func _spawn_remote(id, d):

	if player == null or not is_instance_valid(player):
		return
	if player.get_parent() == null:
		return

	var p = PLAYER_SCENE.instantiate()
	p.set_script(REMOTE_SCRIPT)          # thay move.gd bằng remote_player.gd

	player.get_parent().add_child(p)     # cùng YSort với player local
	p.setup(d.name, d.pos, d.anim)
	p.push_state(d.pos, d.anim, d.ts, d.item)
	p.apply_remote_equipment(d.get("gear", {}))
	p.apply_pet_snapshot(d.get("pet", Vector3.INF), d.get("pet_name", "Chihuahua"))

	other_players[id] = p
	Dbg.p("👤 SPAWN REMOTE:", id, d.name)
	print("[HVM NET] remote spawned peer=", id, " map=", _current_map_path())


func _despawn_remote(id):
	if other_players.has(id):
		var p = other_players[id]
		if is_instance_valid(p):
			p.queue_free()
		other_players.erase(id)


# =========================
# MAP
# =========================
const LOADING_SCREEN := preload("res://scn/UI/LoadingScreen.tscn")
var _loading_screen: CanvasLayer


func show_loading(message: String):
	if not is_instance_valid(_loading_screen):
		_loading_screen = LOADING_SCREEN.instantiate()
		add_child(_loading_screen)
		var footer := _loading_screen.get_node("Screen/Footer")
		if footer.get_node("TrackArt").texture != null:
			footer.get_node("Progress").add_theme_stylebox_override("background", StyleBoxEmpty.new())
	_set_loading_progress(message)


func _set_loading_progress(message: String, fraction := -1.0):
	var footer := _loading_screen.get_node("Screen/Footer")
	footer.get_node("Status").text = message
	var bar := footer.get_node("Progress") as ProgressBar
	var fill := footer.get_node("FillArt") as TextureProgressBar
	var custom := fraction >= 0.0 and fill.texture_progress != null
	fill.visible = custom
	bar.visible = not custom
	bar.indeterminate = fraction < 0.0
	if fraction >= 0.0:
		bar.value = fraction * 100.0
		fill.value = bar.value


func hide_loading():
	if is_instance_valid(_loading_screen):
		_loading_screen.hide()
		_loading_screen.queue_free()
		_loading_screen = null


const MAX_PREFETCHED_MAPS := 3
var _loading_maps := {}
var _prefetched_maps := {}


func prefetch_map(path: String):
	if _loading_maps.has(path) or _prefetched_maps.has(path) or path.is_empty():
		return
	if _loading_maps.size() >= MAX_PREFETCHED_MAPS or not ResourceLoader.exists(path, "PackedScene"):
		return
	if ResourceLoader.load_threaded_request(path, "PackedScene") == OK:
		_loading_maps[path] = true


func _process(_delta):
	for path in _loading_maps.keys():
		var status := ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			continue
		_loading_maps.erase(path)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			_prefetched_maps[path] = ResourceLoader.load_threaded_get(path)
			if _prefetched_maps.size() > MAX_PREFETCHED_MAPS:
				_prefetched_maps.erase(_prefetched_maps.keys()[0])


func _on_map_changed(path: String, spawn: String):
	path = Net.canonical_map(path)
	if path.is_empty():
		push_warning("Invalid destination map")
		return
	if changing_map:
		return
	changing_map = true
	show_loading("Đang tải bản đồ…")
	_commit_map.call_deferred(path, spawn)


func _commit_map(path: String, spawn: String):
	if not is_instance_valid(player_data):
		changing_map = false
		hide_loading()
		return
	var tree := get_tree()
	var old_map := tree.current_scene
	prefetch_map(path)
	await tree.process_frame
	await tree.process_frame
	if tree.current_scene != old_map or not is_instance_valid(player_data):
		changing_map = false
		hide_loading()
		return

	while _loading_maps.has(path):
		var progress := []
		ResourceLoader.load_threaded_get_status(path, progress)
		if not progress.is_empty():
			_set_loading_progress("Đang tải bản đồ…", minf(float(progress[0]), 0.95))
		await tree.process_frame
		if tree.current_scene != old_map or not is_instance_valid(player_data):
			changing_map = false
			hide_loading()
			return

	var packed: PackedScene = _prefetched_maps.get(path)
	if packed == null:
		# Covers a destination requested while all preload slots were busy.
		packed = load(path) as PackedScene if ResourceLoader.exists(path, "PackedScene") else null
	if packed == null:
		push_warning("Không tải được map: %s" % path)
		changing_map = false
		hide_loading()
		return

	var new_map := packed.instantiate()
	if is_instance_valid(Net.animal_world):
		Net.animal_world.prepare_map(new_map, path)
	var ysort := new_map.find_child("YSort", true, false)
	var spawn_node: Node2D
	if not spawn.is_empty():
		spawn_node = new_map.find_child(spawn, true, false) as Node2D
	if spawn_node == null:
		spawn_node = new_map.find_child("Spawn", true, false) as Node2D

	if not is_instance_valid(player):
		player = PLAYER_SCENE.instantiate()
	elif player.get_parent():
		player.get_parent().remove_child(player)
	SceneManager.player = player
	player.dat_scene = preload("res://scn/Farms/DatTrongCay.tscn")
	var player_parent := ysort if ysort != null else new_map
	player_parent.add_child(player)
	var name_label: Label = player.get_node("NameLabel")
	name_label.text = player_data.name

	if player_data.is_newbie or not spawn.is_empty():
		player.global_position = spawn_node.global_position if spawn_node else Vector2.ZERO
		player_data.is_newbie = false
	else:
		player.global_position = player_data.pos

	_local_drops.clear()
	if is_instance_valid(old_map):
		old_map.get_parent().remove_child(old_map)
		old_map.queue_free()

	# Set the network map before destination doors run _ready.
	var first_map := Net.my_map.is_empty()
	Net.send_map(path, true)
	tree.root.add_child(new_map)
	tree.current_scene = new_map

	player.reset_physics_interpolation()
	if player.has_method("snap_camera"):
		player.snap_camera()
	if player.has_method("apply_equipment"):
		player.apply_equipment()

	_set_loading_progress("Đã tải xong", 1.0)
	changing_map = false
	hide_loading()
	for id in remote_data.keys():
		_sync_remote(id)
	Server.request_save_position(player.global_position.round(), path, true)
	if first_map:
		Server.connect_multiplayer()
	Server.api("drops_sync")


# =========================
# DROP
# =========================
func sync_drops(map_path: String, rows: Array):
	if changing_map or not Net.same_map(map_path, _current_map_path()):
		return
	var wanted := {}
	for row in rows:
		var id := int(row["id"])
		wanted[id] = true
		var it: ItemData = ItemDb.items.get(str(row["item"]))
		if it != null:
			_spawn_drop_local(it, int(row["amount"]), Vector2(float(row["x"]), float(row["y"])), id)
	for id in _local_drops.keys():
		var drop = _local_drops[id]
		if not wanted.has(id) or not is_instance_valid(drop):
			_local_drops.erase(id)
			if is_instance_valid(drop) and not drop.is_picking:
				drop.queue_free()


func _on_drop_spawned(data):
	if changing_map or not Net.same_map(str(data.get("map", "")), _current_map_path()):
		return
	_spawn_drop_local(data.item, data.amount, data.pos, data.get("id", 0), data.get("auto", false))


func _spawn_drop_local(item: ItemData, amount: int, pos: Vector2, id := 0, auto := false):

	if item == null or amount <= 0 or not is_instance_valid(player):
		return
	if id > 0 and is_instance_valid(_local_drops.get(id)):
		return

	var drop = preload("res://scn/Items/DroppedItem.tscn").instantiate()

	# không nội suy từ vị trí mặc định (10,12) → hết bay từ ngoài vào
	drop.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF

	# vẽ trên ô đất
	drop.z_index = 1

	player.get_parent().add_child(drop)

	drop.global_position = pos
	drop.reset_physics_interpolation()

	if id > 0:
		_local_drops[id] = drop
	drop.setup(item, amount, id, auto)

func _on_chat_bubble(sender_id, _pname, text):

	var node = null

	if sender_id == 0 or (Net.online and sender_id == multiplayer.get_unique_id()):
		node = player                       # mình
	else:
		node = other_players.get(sender_id) # người cùng map

	if node == null or not is_instance_valid(node):
		return

	# mỗi người chỉ 1 bong bóng, tin mới thay tin cũ
	for c in node.get_children():
		if c.is_in_group("chat_bubble"):
			c.queue_free()

	var b = BUBBLE_SCENE.instantiate()
	node.add_child(b)
	b.setup(text)


func _on_remote_equipment(id: int, gear: Dictionary):
	if not remote_data.has(id):
		return
	remote_data[id].gear = gear
	var remote = other_players.get(id)
	if is_instance_valid(remote):
		remote.apply_remote_equipment(gear)


# Recover only missing replicas. Existing interpolation buffers stay untouched.
func reconcile_player_roster(roster: Dictionary) -> void:
	if changing_map or not is_instance_valid(player):
		return
	for id in remote_data.keys():
		if not roster.has(id):
			_on_remote_left(id)
	for id in roster:
		var data: Dictionary = roster[id]
		if not Net.same_map(str(data.get("map", "")), _current_map_path()):
			continue
		var existing = other_players.get(id)
		if not is_instance_valid(existing):
			# Prefer a newer live snapshot over an older reliable snapshot.
			var cached: Dictionary = remote_data.get(id, {})
			if cached.is_empty() or int(cached.get("revision", -1)) != int(data.get("revision", -2)) or float(cached.get("ts", -1.0)) <= float(data.get("ts", 0.0)):
				remote_data[id] = data.duplicate(true)
			_sync_remote(id)
