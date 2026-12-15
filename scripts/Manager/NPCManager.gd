extends Node
# NpcManager (autoload)
#
# - Giữ NPCData của từng NPC (đọc từ JSON, cache lại).
# - Mỗi phút game / khi đổi thời tiết: hỏi lịch -> spawn, đổi mục tiêu hoặc despawn.
# - Map nào cũng chỉ cần gọi 1 lần trong _ready():
#       NpcManager.spawn_npcs(name, ysort)
#   (tốt nhất để trong MapBase.gd, rồi xoá dòng gọi ở forest.gd)

signal event_started(npc_id, event)   # UI chọn lựa chọn kết nối vào đây
signal data_ready                     # đã tải xong dữ liệu mọi NPC

# JSON nằm ở  htdocs/hvm/<DATA_DIR>/<id viết thường>.json
const DATA_DIR := "npc-data"

const NPC_IDS := ["Karen", "Ann", "Jeff"]

const SCENE_PATH := "res://scn/NPC/%s.tscn"
const DATA_PATH := "res://scripts/NPCS/%s/%s.gd"
const LOCAL_JSON_PATH := "res://scripts/NPCS/%s/%s.json"

# TimeManager.total_days = 0 là thứ mấy? 0 = Chủ nhật. Lệch thì chỉnh số này.
const WEEKDAY_OFFSET := 0

# map dự phòng khi map trong lịch không tồn tại
const FALLBACK_MAP := "Forest"

const LEG_MIN := 30.0          # phút game để đi qua 1 map
const MAX_WALK_SPEED := 140.0

# map nào nối với map nào (tên viết thường, bỏ "_Int")
const ADJ := {
	"town1": ["town2", "town3", "forest", "farm", "thoren"],
	"town2": ["town1", "town3", "supermarket"],
	"town3": ["town1", "town2", "beach"],
	"forest": ["town1", "farm", "motherhill", "thomoc"],
	"farm": ["town1", "forest"],
	"beach": ["town3"],
	"motherhill": ["forest"],
	"supermarket": ["town2"],
	"thoren": ["town1"],
	"thomoc": ["forest"],
}

var _datas := {}      # id -> NPCData
var _nodes := {}      # id -> node Npc đang có trong map hiện tại
var _keys := {}       # id -> key mốc lịch đã áp dụng
var _done := {}   # id -> key chặng đã đi xong (không spawn lại)

var _map_name := ""
var _parent: Node = null

var _loaded := false
var _pending := 0

var _map_exists_cache := {}
var _warned := {}     # chỉ log cảnh báo map lỗi 1 lần / NPC / map
var _grid: NavGrid = null
var _simulation_maps := {}
var _snapshot_wait := 0.0
var _latest_snapshot: Dictionary = {}
const TALK_BUBBLE := preload("res://scn/UI/ChatBubble.tscn")
enum TalkResult { REJECTED, ACCEPTED, BUSY, JEFF_SHOP }
const TALK_RANGE := 48.0
const TALK_LEASE_MS := 8000
var _talk_npc: Node2D
var _talk_nonce := 0
var _talk_pending := false
var _talk_timer := 0.0


func _ready():
	await get_tree().process_frame
	Net.npc_snapshot_received.connect(_receive_npc_snapshot)
	Net.room_view_cleared.connect(_clear_npc_replicas)
	Net.npc_talk_result.connect(_on_npc_talk_result)
	data_ready.connect(_apply_latest_snapshot)
	load_all()


# ===============================
# DATA
# ===============================
func get_data(id: String) -> NPCData:
	return _datas.get(id)


# URL: cùng host với API  ->  http://.../hvm/npc-data/ann.json
func _data_url(id: String) -> String:
	var base: String = Server.API_URL.rsplit("/", true, 1)[0]
	return "%s/%s/%s.json" % [base, DATA_DIR, id.to_lower()]


# tải lại toàn bộ dữ liệu NPC (gọi lại sau khi sửa JSON trên server cũng được)
func load_all():

	_loaded = false
	_pending = NPC_IDS.size()

	if _pending == 0:
		_loaded = true
		data_ready.emit()
		return

	for id in NPC_IDS:
		_fetch(id)


func _fetch(id: String):

	var req := HTTPRequest.new()
	req.timeout = 8.0
	add_child(req)

	req.request_completed.connect(func(result, code, _headers, body):
		req.queue_free()

		var ok := false

		if result == HTTPRequest.RESULT_SUCCESS and code == 200:
			var json = JSON.parse_string(body.get_string_from_utf8())
			if typeof(json) == TYPE_DICTIONARY:
				ok = _make_data(id, json)

		if not ok:
			Dbg.p("NPC data: tải server lỗi, dùng bản dự phòng:", id)
			_load_local(id)

		_one_done()
	)

	if req.request(_data_url(id)) != OK:
		req.queue_free()
		_load_local(id)
		_one_done()


func _one_done():

	_pending -= 1

	if _pending <= 0 and not _loaded:
		_loaded = true
		Dbg.p("NPC data loaded:", _datas.keys())
		data_ready.emit()


# tạo NPCData: dùng <Id>.gd nếu có và nó extends NPCData, không thì NPCData thường
func _new_data(id: String) -> NPCData:

	var path := DATA_PATH % [id, id]

	if ResourceLoader.exists(path):
		var inst = load(path).new()
		if inst is NPCData:
			return inst
		push_warning("NpcManager: %s không extends NPCData -> bỏ qua, dùng NPCData thường" % path)

	return NPCData.new()


func _make_data(id: String, json: Dictionary) -> bool:

	var d := _new_data(id)

	if not d.load_dict(json):
		push_error("NpcManager: JSON của %s không hợp lệ" % id)
		return false

	_datas[id] = d
	return true


func _load_local(id: String):

	var d := _new_data(id)
	var path := LOCAL_JSON_PATH % [id, id]

	if FileAccess.file_exists(path) and d.load_json(path):
		_datas[id] = d
	else:
		push_warning("NpcManager: không có dữ liệu cho " + id)


func get_npc_node(id: String):
	var n = _nodes.get(id)
	return n if is_instance_valid(n) else null


# ===============================
# CONTEXT (thời gian / thời tiết / map)
# ===============================
func make_context() -> Dictionary:

	return {
		"hour": TimeManager.hour,
		"minute": TimeManager.minute,
		"day": TimeManager.day,
		"season": TimeManager.season,
		"season_name": TimeManager.SEASONS[TimeManager.season],
		"year": TimeManager.year,
		"total_days": TimeManager.total_days,
		"weekday": (TimeManager.total_days + WEEKDAY_OFFSET) % 7,
		"weather": WeatherManager.current_weather.to_lower(),
		"festival": false,    # chưa có hệ thống lễ hội
		"map": _map_name
	}


# ===============================
# MAP CHECK + FALLBACK
# ===============================

# map có scene thật không? ("Forest" -> scn/Maps/forest.tscn, "MotherHill" -> MotherHill.tscn)
func map_exists(map_name: String) -> bool:

	if map_name == "":
		return false

	if _map_exists_cache.has(map_name):
		return _map_exists_cache[map_name]

	var found := false

	for dir in ["res://scn/Maps/", "res://scn/House/Interior/"]:
		for n in [map_name, map_name.to_lower()]:
			if ResourceLoader.exists("%s%s.tscn" % [dir, n]):
				found = true

	_map_exists_cache[map_name] = found
	return found


# map không tồn tại -> đổi entry sang Forest.
# Vị trí: ưu tiên Marker2D "<Id>_fallback" trong forest, không có thì dùng pos trong JSON.
func fix_entry(id: String, entry: Dictionary) -> Dictionary:

	if entry.is_empty():
		return entry

	var m := str(entry.get("map", ""))

	if map_exists(m):
		return entry

	var e := entry.duplicate(true)
	e["map"] = FALLBACK_MAP
	e["spot"] = "fallback"
	e["state"] = "idle"
	e.erase("pos")           # toạ độ của map cũ không dùng được ở Forest
	
	var wk := "%s|%s" % [id, m]
	if not _warned.has(wk):
		_warned[wk] = true
		Dbg.p("NPC %s: map '%s' không tồn tại -> spawn ở %s" % [id, m, FALLBACK_MAP])

	return e


# ===============================
# SPAWN (gọi từ map._ready)
# ===============================
func spawn_npcs(current_map: String, parent: Node):
	_map_name = current_map
	_parent = parent
	_nodes.clear()
	_keys.clear()
	_apply_latest_snapshot()


func _clear_npc_replicas():
	if Net.is_server:
		return
	_end_local_talk(true)
	_latest_snapshot.clear()
	for id in _nodes.keys():
		_despawn(id)


func _receive_npc_snapshot(path: String, states: Dictionary):
	_latest_snapshot = {"path": path, "states": states}
	_apply_latest_snapshot()


func _apply_latest_snapshot():
	if Net.is_server or not _loaded or not is_instance_valid(_parent) or _latest_snapshot.is_empty():
		return
	if _parent.get_parent().scene_file_path != _latest_snapshot.path:
		return

	var states: Dictionary = _latest_snapshot.states
	for id in _nodes.keys():
		if not states.has(id):
			_despawn(id)

	for id in states:
		if get_data(id) == null:
			continue
		var npc = get_npc_node(id)
		if npc == null:
			npc = _spawn(id)
		if npc != null:
			npc.apply_network_state(states[id])


func _prepare_simulation_nodes(node: Node):
	var script: Script = node.get_script()
	if script != null and script.resource_path != "res://scripts/Teleport.gd":
		if script.resource_path == "res://scripts/Buildings/door.gd":
			node.collision_layer = 0
		node.set_script(null)
	if node is Area2D:
		node.monitoring = false
		node.monitorable = false
	for child in node.get_children():
		_prepare_simulation_nodes(child)


func _create_simulation_map(path: String):
	var packed := load(path) as PackedScene
	if packed == null:
		return
	var map := packed.instantiate()
	var ysort := map.get_node_or_null("YSort") as Node2D
	if ysort == null or (map.get("is_indoor") == true and map.get("allow_npcs") != true):
		map.free()
		_simulation_maps[path] = {}
		return

	_prepare_simulation_nodes(map)
	var viewport := SubViewport.new()
	viewport.world_2d = World2D.new()
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(viewport)
	viewport.add_child(map)

	var sim := {
		"name": String(map.name), "parent": ysort, "nodes": {},
		"keys": {}, "done": {}, "grid": NavGrid.new(),
		"ready": false, "schedule": [], "talks": {}
	}
	_simulation_maps[path] = sim
	_parent = ysort
	var bounds := map_rect()
	_parent = null
	await sim.grid.build(ysort, bounds)
	sim.ready = true


func _physics_process(delta):
	if not Net.is_server or not _loaded or not TimeManager.synced:
		return

	_snapshot_wait -= delta
	var publish := _snapshot_wait <= 0.0
	if publish:
		_snapshot_wait = 0.1

	var occupied := {}
	for peer in Net.players.values():
		var path: String = peer.get("map", "")
		if not path.is_empty():
			occupied[path] = true

	for path in occupied:
		if not _simulation_maps.has(path):
			_create_simulation_map(path)

	var schedule := [TimeManager.total_days, TimeManager.hour, TimeManager.minute, WeatherManager.current_weather]
	var snapshots := {}
	for path in _simulation_maps:
		var sim: Dictionary = _simulation_maps[path]
		if sim.is_empty() or not sim.ready:
			continue
		_map_name = sim.name
		_parent = sim.parent
		_nodes = sim.nodes
		_keys = sim.keys
		_done = sim.done
		_grid = sim.grid
		var talks: Dictionary = sim.talks
		for id in talks.keys():
			var talk: Dictionary = talks[id]
			var peer: Dictionary = Net.players.get(talk.peer, {})
			if peer.is_empty() or peer.map != path or peer.revision != talk.revision or Time.get_ticks_msec() >= talk.expires:
				talks.erase(id)
				refresh(id)
		if sim.schedule != schedule:
			sim.schedule = schedule
			for id in NPC_IDS:
				if not talks.has(id):
					refresh(id)

		var states := {}
		for id in _nodes:
			var npc = get_npc_node(id)
			if npc == null:
				continue
			if talks.has(id):
				npc.pause_for_dialog(Net.players[talks[id].peer].pos)
			else:
				npc._physics_process(delta)
			if publish and occupied.has(path):
				states[id] = npc.network_state()
		if publish and occupied.has(path):
			snapshots[path] = states

	_parent = null
	_map_name = ""
	_grid = null
	_nodes = {}
	_keys = {}
	_done = {}
	if publish:
		Net.publish_npcs(snapshots)


# vị trí đích: ưu tiên Marker2D tên "<Id>_<spot>" trong map (vd Karen_counter),
# không có thì lấy pos trong JSON
func _resolve_pos_raw(id: String, entry: Dictionary) -> Vector2:

	if entry.has("_target"):
		var t: Dictionary = entry["_target"]
		return Vector2(float(t.x), float(t.y))

	var spot := str(entry.get("spot", ""))

	if _parent != null and is_instance_valid(_parent):
		var root := _parent.get_parent()

		# marker riêng: Karen_<spot>, Jeff_counter...
		var marker = root.find_child("%s_%s" % [id, spot], true, false)
		if marker is Node2D:
			return clamp_to_map(marker.global_position)

		# spot dự phòng -> điểm spawn có sẵn của map hiện tại
		if spot == "fallback":
			for n in ["SpawnNhaThoMoc", "SpawnFarm", "SpawnTown1"]:
				var sp = root.find_child(n, true, false)
				if sp is Node2D:
					return clamp_to_map(sp.global_position)

		# pos trong JSON chỉ dùng khi nằm TRONG map hiện tại
	if entry.has("pos"):
		var p: Dictionary = entry["pos"]
		var v := Vector2(float(p.get("x", 0)), float(p.get("y", 0)))
		var r := map_rect()
		if r.size == Vector2.ZERO or r.grow(-16).has_point(v):
			return v

	# không có marker/pos hợp lệ -> dùng marker bất kỳ trong YSort (điểm spawn, đi lại được)
	if _parent != null and is_instance_valid(_parent):
		for c in _parent.get_children():
			if c is Marker2D:
				var n := String(c.name).to_lower()
				if n.ends_with("_enter") or n.ends_with("_exit"):
					continue            # bỏ marker cửa
				return c.global_position

	var rc := map_rect()
	return rc.get_center() if rc.size != Vector2.ZERO else Vector2.ZERO

# "ThoMoc_Int" / "ThoMocInt" -> "thomoc", "Town1" -> "town1"
func norm(n: String) -> String:
	var s := n.to_lower().replace("_", "")
	if s.length() > 5 and s.ends_with("int"):
		s = s.substr(0, s.length() - 3)
	return s


# đường đi ngắn nhất giữa 2 map (BFS). Không có trong ADJ -> đi thẳng [from, to]
func find_path(from_map: String, to_map: String) -> Array:

	var a := norm(from_map)
	var b := norm(to_map)

	if a == b:
		return [a]

	if not ADJ.has(a) or not ADJ.has(b):
		return [a, b]

	var prev := {a: ""}
	var queue := [a]

	while not queue.is_empty():
		var cur: String = queue.pop_front()
		if cur == b:
			break
		for nx in ADJ[cur]:
			if not prev.has(nx):
				prev[nx] = cur
				queue.append(nx)

	if not prev.has(b):
		return [a, b]

	var path := []
	var c: String = b
	while c != "":
		path.push_front(c)
		c = prev[c]

	return path


# vị trí cửa dẫn sang map `other` trong map hiện tại
func _door_pos_raw(other: String, kind := "enter") -> Vector2:

	if _parent == null or not is_instance_valid(_parent):
		return Vector2.ZERO

	# ra khỏi nhà: ưu tiên marker <Nhà>_exit
	if kind == "exit":
		var mk = _find_exit_marker(other)
		if mk != null:
			return mk

	var root := _parent.get_parent()

	# vào nhà / chuyển map: đứng ngay vị trí Area2D Teleport
	for a in root.find_children("*", "Area2D", true, false):

		var tm = a.get("target_map")
		if tm == null or str(tm) == "":
			continue

		if norm(str(tm).get_file().get_basename()) != other:
			continue

		var shape = a.get_node_or_null("CollisionShape2D")
		var p: Vector2 = shape.global_position if shape is Node2D else a.global_position
		return clamp_to_map(p)

	var r := map_rect()
	return r.get_center() if r.size != Vector2.ZERO else Vector2.ZERO

func resolve_pos(id: String, entry: Dictionary) -> Vector2:
	return snap_nav(_resolve_pos_raw(id, entry))


func door_pos(other: String, kind := "enter") -> Vector2:
	return snap_nav(_door_pos_raw(other, kind))

# cửa ra của nhà mà NPC vừa ở trong (prev.map = nhà)
func exit_pos(_id: String, prev: Dictionary) -> Vector2:
	return door_pos(norm(str(prev.get("map", ""))), "exit")
	
# NPC đang ở đâu / đang làm gì NGAY BÂY GIỜ trong map hiện tại?
# trả {} = không có mặt ở map này. Có thì: entry, key, (start, speed nếu đang đi qua map)
func make_plan(id: String, data: NPCData, ctx: Dictionary) -> Dictionary:

	var raw: Dictionary = data.get_current_entry(ctx)
	if raw.is_empty():
		return {}

	var entry := fix_entry(id, raw)
	var cur_map := norm(_map_name)

	# mốc liền trước (mốc cuối hôm trước nếu đây là mốc đầu ngày)
	var list := data.get_entries(ctx)
	var prev_raw := raw
	var rk := data.entry_key(raw)
	for i in list.size():
		if data.entry_key(list[i]) == rk:
			prev_raw = list[(i - 1 + list.size()) % list.size()]
			break

	var prev := fix_entry(id, prev_raw)
	var locked := str(entry.get("state", "idle")) == "inside_locked"

	var from_map := norm(str(prev.get("map", "")))
	var to_map := norm(str(entry.get("map", "")))

	# ===== CÙNG MAP: đứng/đi như cũ =====
	if from_map == to_map:
		if to_map != cur_map or locked:
			return {}
		return {"entry": entry, "key": data.entry_key(entry)}

	# ===== KHÁC MAP: đi bộ qua từng map =====
	var path := find_path(from_map, to_map)

	var dt := float(int(ctx.hour) * 60 + int(ctx.minute)) - float(NPCData._mins(entry))
	if dt < 0.0:
		dt += 1440.0

	var k := mini(int(dt / LEG_MIN), path.size() - 1)

	if path[k] != cur_map:
		return {}      # NPC đang ở map khác trên đường đi

	var last := (k == path.size() - 1)

	if last and locked:
		return {}      # đã tới nơi và vào nhà

	var in_leg := dt - k * LEG_MIN

	# đi từ nhà ra: bắt đầu ở <Nhà>_exit; từ map trước sang: bắt đầu ở cửa vào map này
	var start: Vector2
	if k == 0:
		if str(prev.get("state", "idle")) == "inside_locked":
			start = exit_pos(id, prev)
		else:
			start = resolve_pos(id, prev)
	else:
		start = door_pos(path[k - 1], "exit")

	# đi vào nhà: đích là <Nhà>_enter
	var target: Vector2 = resolve_pos(id, entry) if last else door_pos(path[k + 1], "enter")

	var route := find_route(start, target)
	var total := path_length(route)

	# đi với tốc độ cố định từ đầu chặng: vị trí chỉ phụ thuộc giờ game
	var spd := data.speed
	var walked := in_leg * TimeManager.real_seconds_per_game_minute * spd

	# đã đi hết quãng đường qua map này -> NPC đã sang map kế
	if not last and walked >= total:
		return {}

	var here_pos := point_along(route, minf(walked, total))

	var e := entry.duplicate(true)
	e["_target"] = {"x": target.x, "y": target.y}
	if not last:
		e["state"] = "walk"

	return {
		"entry": e,
		"key": "%s_k%d" % [data.entry_key(entry), k],
		"start": here_pos,
		"speed": spd
	}
	
# ===============================
# REFRESH 1 NPC
# ===============================
func refresh(id: String):

	if _parent == null or not is_instance_valid(_parent):
		return

	var data := get_data(id)
	if data == null:
		return

	var plan := make_plan(id, data, make_context())

	if plan.is_empty():
		_despawn(id)
		return

	var node = _nodes.get(id)
	if node != null and not is_instance_valid(node):
		_nodes.erase(id)
		node = null

	var key: String = plan.key
	
	if node != null and _keys.get(id, "") == key:
		return    # mốc không đổi
		
	_keys[id] = key

	var entry: Dictionary = plan.entry
	Dbg.p("NPC %s -> %s / %s | %s" % [id, entry.get("map", ""), entry.get("spot", ""), entry.get("state", "")])

	if node == null:
		node = _spawn(id)
		if node == null:
			return
		if plan.has("start"):
			node.place(plan.start)
			node.apply_entry(entry, false)
		else:
			node.apply_entry(entry, true)
	else:
		node.apply_entry(entry, false)

	node.speed = float(plan.get("speed", data.speed))

func _spawn(id: String):

	var path := SCENE_PATH % id

	# không có scene riêng -> mượn scene của NPC khác đang có
	if not ResourceLoader.exists(path):
		path = ""
		for other in NPC_IDS:
			var p := SCENE_PATH % other
			if ResourceLoader.exists(p):
				path = p
				break

		if path == "":
			push_warning("NpcManager: không có scene NPC nào trong res://scn/NPC/")
			return null

	var node = load(path).instantiate()

	if not (node is CharacterBody2D) or not ("npc_id" in node) or not node.has_method("apply_entry"):
		push_error("NpcManager: %s sai script (cần Npc.gd)" % path)
		node.queue_free()
		return null

	node.npc_id = id
	node.network_replica = not Net.is_server
	_parent.add_child(node)
	node.set_physics_process(false)
	_nodes[id] = node

	Dbg.p("SPAWN NPC:", id)
	return node

func _despawn(id: String):

	var node = _nodes.get(id)

	if node != null and is_instance_valid(node):
		if node == _talk_npc:
			_end_local_talk(true)
		node.queue_free()
		Dbg.p("DESPAWN NPC:", id)

	_nodes.erase(id)
	_keys.erase(id)


# ===============================
# SIGNAL
# ===============================
# ===============================
# EVENT
# ===============================
# Npc gọi khi bắt đầu 1 heart event. Có UI lựa chọn thì connect event_started,
# UI chọn xong gọi data.complete_event(event_id, choice_idx).
# Chưa có UI thì tự chọn lựa chọn đầu tiên (chỉ cộng tình bạn).
func start_event(id: String, ev: Dictionary):

	if not event_started.get_connections().is_empty():
		event_started.emit(id, ev)
		return

	var data := get_data(id)
	if data:
		Dbg.p("EVENT (auto choice 0):", ev.get("id", ""))
		data.complete_event(str(ev.get("id", "")), 0)


# ===============================
# DEBUG: NPC đang ở đâu?
# dùng: NpcManager.where("Karen")  hoặc lệnh chat /npc [tên]
# ===============================
func where(id: String) -> String:

	var data := get_data(id)
	if data == null:
		return "%s: không có dữ liệu" % id

	var ctx := make_context()
	var e := fix_entry(id, data.get_current_entry(ctx))

	if e.is_empty():
		return "%s: không có lịch hôm nay" % id

	var now := int(ctx.hour) * 60 + int(ctx.minute)
	var st := str(e.get("state", "idle"))
	var pos := resolve_pos(id, e)
	var node = get_npc_node(id)

	# trạng thái thực tế
	var status := ""
	if node != null:
		status = "ĐANG CÓ trong map này tại (%d, %d)" % [node.global_position.x, node.global_position.y]
	elif str(e.get("map", "")) != _map_name:
		status = "ở map khác (bạn đang ở %s)" % _map_name
	elif st == "inside_locked":
		status = "ẩn trong nhà (inside_locked)"
	else:
		status = "chưa spawn (thiếu scene hoặc map chưa gọi spawn_npcs?)"

	# mốc kế tiếp
	var next_txt := "hết lịch hôm nay"
	for x in data.get_entries(ctx):
		if NPCData._mins(x) > now:
			next_txt = "%02d:%02d -> %s / %s" % [int(x.hour), int(x.get("minute", 0)),
				str(x.map), str(x.get("spot", ""))]
			break

	return "%s | %02d:%02d | %s\nmốc: %s / %s (%s) -> đích (%d, %d)\n%s\ntiếp theo: %s" % [
		id, ctx.hour, ctx.minute, ctx.weather,
		str(e.get("map", "")), str(e.get("spot", "")), st, pos.x, pos.y,
		status, next_txt
	]
# khung của map hiện tại (theo sprite "Map"), Rect2() rỗng nếu không tìm thấy
func map_rect() -> Rect2:

	if _parent == null or not is_instance_valid(_parent):
		return Rect2()

	var root := _parent.get_parent()
	var m = root.get_node_or_null("Map")

	if not (m is Sprite2D) or m.texture == null:
		return Rect2()

	var size: Vector2 = m.texture.get_size() * m.scale
	var origin: Vector2 = m.global_position

	if m.centered:
		origin -= size * 0.5

	return Rect2(origin, size)


# ép điểm nằm trong map (chừa lề để NPC không dính mép)
func clamp_to_map(p: Vector2, margin := 16.0) -> Vector2:

	var r := map_rect()
	if r.size == Vector2.ZERO:
		return p

	return Vector2(
		clampf(p.x, r.position.x + margin, r.end.x - margin),
		clampf(p.y, r.position.y + margin, r.end.y - margin)
	)
func snap_nav(p: Vector2) -> Vector2:
	return _grid.snap(p) if _grid != null and _grid.is_ready else p


func find_route(a: Vector2, b: Vector2) -> PackedVector2Array:
	if _grid != null and _grid.is_ready:
		return _grid.route(a, b)
	return PackedVector2Array([a, b])


func path_length(p: PackedVector2Array) -> float:
	var t := 0.0
	for i in range(p.size() - 1):
		t += p[i].distance_to(p[i + 1])
	return t


# điểm cách đầu đường `dist` pixel, đi dọc theo đường
func point_along(p: PackedVector2Array, dist: float) -> Vector2:
	for i in range(p.size() - 1):
		var seg := p[i].distance_to(p[i + 1])
		if seg > 0.0 and dist <= seg:
			return p[i].lerp(p[i + 1], dist / seg)
		dist -= seg
	return p[p.size() - 1]
# tìm Marker2D "<Nhà>_<suffix>" trong map hiện tại (suffix: "enter" / "exit")
# marker điểm ra khỏi nhà: "<Nhà>_exit" (đặt trong map ngoài, chỗ đi được trước cửa)
func _find_exit_marker(building: String) -> Variant:

	if _parent == null or not is_instance_valid(_parent):
		return null

	var root := _parent.get_parent()

	for m in root.find_children("*", "Marker2D", true, false):
		var n := str(m.name)
		if not n.to_lower().ends_with("_exit"):
			continue
		if norm(n.substr(0, n.length() - 5)) == building:
			return clamp_to_map(m.global_position)

	return null
# NPC đi xong chặng qua map này (tới cửa) -> rời map ngay
func npc_arrived(id: String):
	_done[id] = _keys.get(id, "")
	_despawn(id)

func request_npc_talk(npc: Node2D):
	if not Net.online or is_instance_valid(_talk_npc) or DialogManager.is_showing:
		return
	_talk_npc = npc
	_talk_nonce += 1
	_talk_pending = true
	_talk_timer = 5.0
	Net.send_npc_talk(npc.npc_id, _talk_nonce, "start")


func _on_npc_talk_result(nonce: int, result: int):
	if nonce != _talk_nonce or not is_instance_valid(_talk_npc):
		return
	if result != TalkResult.ACCEPTED and result != TalkResult.JEFF_SHOP:
		if _talk_pending and result == TalkResult.BUSY:
			_show_busy_bubble(_talk_npc)
		_end_local_talk(true)
	elif _talk_pending:
		_talk_pending = false
		_talk_timer = 2.0
		if result == TalkResult.JEFF_SHOP:
			UIManager.open(load("res://scn/UI/JeffShop.tscn"), null, "jeff_shop")
		elif str(_talk_npc.npc_id).to_lower() in ["lilla", "lillia", "barley"]:
			var shop_scene: String = "res://scn/UI/BarleyShop.tscn" if str(_talk_npc.npc_id).to_lower() == "barley" else "res://scn/UI/LillaShop.tscn"
			UIManager.open(load(shop_scene), null, "livestock_shop")
		else:
			_talk_npc.begin_dialog()


func _show_busy_bubble(npc: Node2D):
	var previous := npc.get_node_or_null("NpcBusyBubble")
	if previous != null:
		npc.remove_child(previous)
		previous.queue_free()
	var bubble = TALK_BUBBLE.instantiate()
	bubble.name = "NpcBusyBubble"
	npc.add_child(bubble)
	var display_name: String = npc.data.npc_name if npc.data != null else npc.npc_id
	bubble.setup("%s đang bận" % display_name)


func _process(delta):
	if not is_instance_valid(_talk_npc):
		return
	if not _talk_pending and not DialogManager.is_showing and UIManager.input_mode not in ["jeff_shop", "livestock_shop"]:
		_end_local_talk(false)
		return
	_talk_timer -= delta
	if _talk_timer > 0.0:
		return
	if _talk_pending:
		_end_local_talk(false)
	else:
		_talk_timer = 2.0
		Net.send_npc_talk(_talk_npc.npc_id, _talk_nonce, "keep")


func _end_local_talk(close_dialog: bool):
	if not is_instance_valid(_talk_npc):
		return
	Net.send_npc_talk(_talk_npc.npc_id, _talk_nonce, "stop")
	_talk_npc = null
	if close_dialog and not _talk_pending:
		if UIManager.input_mode in ["jeff_shop", "livestock_shop"]:
			UIManager.close()
		else:
			DialogManager.force_close()
	_talk_pending = false


func update_npc_talk(peer_id: int, player: Dictionary, id: String, nonce: int, action: String) -> int:
	var sim: Dictionary = _simulation_maps.get(player.map, {})
	if sim.is_empty() or not sim.ready:
		return TalkResult.REJECTED
	var npc = sim.nodes.get(id)
	var talk: Dictionary = sim.talks.get(id, {})
	var owns_talk: bool = not talk.is_empty() and talk.peer == peer_id and talk.nonce == nonce
	if action == "stop":
		if owns_talk:
			talk.expires = 0
		return TalkResult.ACCEPTED if owns_talk else TalkResult.REJECTED
	if not is_instance_valid(npc) or not player.has_pos or npc.global_position.distance_to(player.pos) > TALK_RANGE:
		if owns_talk:
			talk.expires = 0
		return TalkResult.REJECTED
	if action == "keep" and owns_talk and talk.expires > Time.get_ticks_msec():
		if talk.get("shop", false) and not _jeff_at_counter(sim):
			talk.expires = 0
			return TalkResult.REJECTED
		talk.expires = Time.get_ticks_msec() + TALK_LEASE_MS
		return TalkResult.ACCEPTED
	if action != "start":
		return TalkResult.REJECTED
	if not talk.is_empty():
		return TalkResult.BUSY
	for active_talk in sim.talks.values():
		if active_talk.peer == peer_id:
			return TalkResult.REJECTED
	var shop := id == "Jeff" and _jeff_at_counter(sim)
	sim.talks[id] = {
		"shop": shop,
		"peer": peer_id, "nonce": nonce, "revision": player.revision,
		"expires": Time.get_ticks_msec() + TALK_LEASE_MS
	}
	npc.pause_for_dialog(player.pos)
	return TalkResult.JEFF_SHOP if shop else TalkResult.ACCEPTED

func _jeff_at_counter(sim: Dictionary) -> bool:
	var data := get_data("Jeff")
	if data == null or not TimeManager.synced:
		return false
	var context := make_context()
	var entry := fix_entry("Jeff", data.get_current_entry(context))
	if entry.get("map") != sim.name or entry.get("spot") != "counter":
		return false
	var jeff = sim.nodes.get("Jeff")
	var marker = sim.parent.get_parent().find_child("Jeff_counter", true, false)
	return is_instance_valid(jeff) and marker is Node2D and not jeff.moving and jeff.global_position.distance_to(marker.global_position) <= 10.0


func can_use_jeff_shop(peer: int, player: Dictionary) -> bool:
	var sim: Dictionary = _simulation_maps.get(player.map, {})
	if sim.is_empty() or not sim.ready:
		return false
	var talk: Dictionary = sim.talks.get("Jeff", {})
	if not talk.get("shop", false) or talk.peer != peer or talk.revision != player.revision or talk.expires <= Time.get_ticks_msec():
		return false
	return _jeff_at_counter(sim) and player.has_pos and sim.nodes.Jeff.global_position.distance_to(player.pos) <= TALK_RANGE


func can_use_livestock_shop(peer: int, player: Dictionary, shop: String) -> bool:
	if shop not in ["Lilla", "Barley"] or not player.get("has_pos",false): return false
	if Time.get_ticks_msec() - int(player.get("farm_state_at", -10000)) > 1500: return false
	var sim: Dictionary = _simulation_maps.get(player.map,{})
	if sim.is_empty() or not sim.get("ready",false): return false
	var ids: Array = ["lilla","lillia"] if shop == "Lilla" else ["barley"]
	for id in sim.nodes:
		if str(id).to_lower() not in ids: continue
		var actor = sim.nodes[id]
		var talk: Dictionary = sim.talks.get(id,{})
		if not is_instance_valid(actor) or talk.is_empty(): continue
		if int(talk.peer) != peer or int(talk.revision) != int(player.revision) or int(talk.expires) <= Time.get_ticks_msec(): continue
		if actor.global_position.distance_to(player.pos) <= TALK_RANGE: return true
	return false
