extends CanvasLayer
# Chat + command. Scene: res://scn/UI/Chat.tscn
# - Mặc định ẩn. Enter (hoặc nút Chat) để mở. Kéo thanh trên cùng để di chuyển.
# - Gõ xong, không chat tiếp sau hide_delay giây thì tự ẩn.

@export var max_lines := 50
@export var hide_delay := 30.0          # giây không hoạt động → ẩn khung
@export var fade_time := 1.0            # mờ dần trong giây cuối
@export var show_toggle_button := false # nút "Chat" (bật lên nếu chơi điện thoại không có phím Enter)

@onready var window: PanelContainer = %Window
@onready var drag_bar: Label = %DragBar
@onready var log_box: RichTextLabel = %Log
@onready var input_row: HBoxContainer = %InputRow
@onready var input: LineEdit = %Input
@onready var send_btn: Button = %SendBtn
@onready var toggle_btn: Button = %ToggleBtn

var lines: Array = []
var hide_timer := 0.0
var unread := 0

var dragging := false
var drag_offset := Vector2.ZERO

# map -> đường dẫn + danh sách marker spawn (phần tử đầu = mặc định)
const TP_MAPS := {
	"farm": {"path": "res://scn/Maps/farm.tscn", "spawn": "Spawn"},
	"town1": {"path": "res://scn/Maps/town1.tscn", "spawn": "Farm_exit"},
	"town2": {"path": "res://scn/Maps/town2.tscn", "spawn": "Town1_enter"},
	"town3": {"path": "res://scn/Maps/town3.tscn", "spawn": "Town1_enter"},
	"forest": {"path": "res://scn/Maps/forest.tscn", "spawn": "Farm_enter"},
	"beach": {"path": "res://scn/Maps/beach.tscn", "spawn": "Beach_enter"},
	"motherhill": {"path": "res://scn/Maps/MotherHill.tscn", "spawn": "Forest_enter"},
	"thomoc": {"path": "res://scn/House/Interior/ThoMoc_Int.tscn", "spawn": "ThoMoc_enter"},
	"thoren": {"path": "res://scn/House/Interior/NhaThoRen.tscn", "spawn": "ThoRen_enter"},
	"supermarket": {"path": "res://scn/House/Interior/Supermarket.tscn", "spawn": "Supermarket_enter"},
}
const STUCK_COOLDOWN := 30.0

var _last_stuck := -1000.0

func _ready():
	toggle_btn.visible = show_toggle_button
	window.visible = false

	toggle_btn.pressed.connect(_toggle)
	send_btn.pressed.connect(func(): _on_submit(input.text))
	input.text_submitted.connect(_on_submit)
	drag_bar.gui_input.connect(_on_drag_input)
	Net.remote_chat.connect(_on_chat)

	_sys("Gõ /help để xem danh sách lệnh")
	unread = 0
	_update_toggle_text()


# ===============================
# SHOW / HIDE
# ===============================
func _process(delta):

	if not window.visible:
		return

	# đang gõ hoặc đang kéo → không đếm giờ ẩn
	if input_row.visible or dragging:
		hide_timer = hide_delay
		window.modulate.a = 1.0
		return

	hide_timer -= delta

	if hide_timer <= 0.0:
		_hide_window()
		return

	window.modulate.a = clamp(hide_timer / fade_time, 0.0, 1.0)


func _show_window():
	window.visible = true
	window.modulate.a = 1.0
	hide_timer = hide_delay
	unread = 0
	_update_toggle_text()
	_clamp_window()


func _hide_window():
	dragging = false
	input.release_focus()
	input_row.visible = false
	window.visible = false
	if UIManager.input_mode == "chat":
		UIManager.input_mode = "player"


func _update_toggle_text():
	toggle_btn.text = "Chat" if unread <= 0 else "Chat (%d)" % unread


# ===============================
# OPEN / CLOSE INPUT
# ===============================
func _toggle():
	if input_row.visible:
		_close_input()
	else:
		_open_input()


func _open_input():
	if input_row.visible:
		return
	if UIManager.input_mode != "player" or DialogManager.is_showing:
		return
	_show_window()
	input_row.visible = true
	input.grab_focus()
	UIManager.input_mode = "chat"


# đóng ô gõ nhưng khung vẫn còn → tự ẩn sau hide_delay
func _close_input():
	input.release_focus()
	input_row.visible = false
	input.clear()
	hide_timer = hide_delay
	if UIManager.input_mode == "chat":
		UIManager.input_mode = "player"


func _input(event):
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return

	var is_enter: bool = event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER

	if event.keycode == KEY_ESCAPE:
		if input_row.visible:
			_close_input()
			get_viewport().set_input_as_handled()
		elif window.visible:
			_hide_window()
			get_viewport().set_input_as_handled()

	elif is_enter and not input_row.visible:
		if UIManager.input_mode == "player" and not DialogManager.is_showing:
			_open_input()
			get_viewport().set_input_as_handled()


# ===============================
# DRAG
# ===============================
func _on_drag_input(event):

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		dragging = event.pressed
		if dragging:
			drag_offset = window.position - get_viewport().get_mouse_position()

	elif event is InputEventMouseMotion and dragging:
		window.position = get_viewport().get_mouse_position() + drag_offset
		_clamp_window()


func _clamp_window():
	var vs := get_viewport().get_visible_rect().size
	var max_pos := (vs - window.size).max(Vector2.ZERO)
	window.position = window.position.clamp(Vector2.ZERO, max_pos)


# ===============================
# SEND / RECEIVE
# ===============================
func _on_submit(t: String):
	t = t.strip_edges()
	_close_input()

	if t == "":
		return

	if t.begins_with("/"):
		_command(t)
	else:
		Net.send_chat(t)


# bong bóng trên đầu player do Client.gd xử lý
func _on_chat(_sender_id: int, pname: String, text: String):
	_add("[color=#8fd3ff][b]%s[/b][/color]: %s" % [_esc(pname), _esc(text)])


func _sys(text: String, color := "#ffd966"):
	_add("[color=%s]%s[/color]" % [color, _esc(text)])


func _err(text: String):
	_sys(text, "#ff7a7a")


func _add(bb: String):
	lines.append(bb)
	if lines.size() > max_lines:
		lines.pop_front()
	log_box.text = "\n".join(lines)

	if window.visible:
		if not input_row.visible:
			hide_timer = hide_delay      # có tin mới → gia hạn
	else:
		unread += 1                      # đang ẩn → chỉ báo số tin chưa đọc
		_update_toggle_text()


# chặn người chơi chèn BBCode vào chat
func _esc(s: String) -> String:
	return s.replace("[", "[lb]")


# ===============================
# COMMANDS
# ===============================
func _command(line: String):

	var parts := line.substr(1).split(" ", false)
	if parts.is_empty():
		return

	var cmd := parts[0].to_lower()

	match cmd:
		"help":
			_sys("/clear  - xoá khung chat")
			_sys("/stuck  - thoát khi bị kẹt")
			_sys("/shop <tên NPC>  - mở shop để test (ví dụ /shop Jeff hoặc /shop Saibara)")
			if Server.is_admin:
				_sys("/give <item_id> [số lượng]  - nhận vật phẩm")
				_sys("/give money <số lượng>  - nhận tiền G")
				_sys("/give crystals <số lượng>  - nhận pha lê")
				_sys("/items  - xem danh sách item_id")
				_sys("/tp npc <tên NPC> - tới NPC")
				_sys("/tp map <tên map> - tới map")
				_sys("/tp spawn <marker> - tới marker trong map hiện tại")
				_sys("/tp - danh sách map và NPC")
				_sys("/animal debug - bật/tắt thông tin AI")
				_sys("/time <giờ> [phút]  - đặt giờ (hoặc: sang, trua, chieu, toi, khuya)")
		"crystals":
			if not Server.is_admin:
				_err("Bạn không có quyền dùng lệnh này.")
			elif parts.size() != 2 or not parts[1].is_valid_int() or int(parts[1]) < 1 or int(parts[1]) > 100000:
				_err("Dùng: /crystals <số lượng từ 1 đến 100000>")
			else:
				Server.api("grant_crystals", {"amount": int(parts[1])}, func(result):
					if result.get("ok", false):
						_sys("Số dư: %d pha lê." % int(result.crystals))
					else:
						_err(str(result.get("msg", "Không thể cấp pha lê.")))
				)
		"shop":
			_cmd_shop(parts)
		"stuck":
			_cmd_stuck()
		"tele":
			_cmd_tele(parts)
		"tp":
			_cmd_tp(parts)
		"animal":
			if not Server.is_admin:
				_err("Bạn không có quyền dùng lệnh này")
			elif parts.size() != 2 or parts[1].to_lower() != "debug":
				_sys("Dùng: /animal debug")
			elif is_instance_valid(Net.animal_world):
				_sys("Animal debug: " + ("ON" if Net.animal_world.toggle_debug() else "OFF"))
		"items":
			if not Server.is_admin:
				_err("Bạn không có quyền dùng lệnh này")
				return
			_sys("Items: " + ", ".join(ItemDb.items.keys()))
		"npc":
			if not Server.is_admin:
				_err("Bạn không có quyền dùng lệnh này")
				return
			if parts.size() >= 2:
				_sys(NpcManager.where(parts[1].capitalize()))
			else:
				for id in NpcManager.NPC_IDS:
					_sys(NpcManager.where(id))
		"clear":
			lines.clear()
			log_box.text = ""
		"give":
			_cmd_give(parts)
		"time":
			_cmd_time(parts)
		_:
			_err("Lệnh không tồn tại: /" + cmd + "  (gõ /help)")


func _cmd_shop(parts: PackedStringArray):
	if parts.size() < 2:
		_err("Dùng: /shop <tên NPC> (ví dụ /shop Jeff hoặc /shop Saibara)")
		return

	var shop_name := " ".join(parts.slice(1))
	match shop_name.to_lower():
		"jeff":
			UIManager.open(preload("res://scn/UI/JeffShop.tscn"), null, "jeff_shop_preview")
			UIManager.current_ui.start_preview()
		"lilla":
			UIManager.open(preload("res://scn/UI/LillaShop.tscn"), null, "lilla_shop_preview")
		"barley":
			UIManager.open(preload("res://scn/UI/BarleyShop.tscn"), null, "barley_shop_preview")
		"saibara":
			UIManager.open(preload("res://scn/UI/SaibaraShop.tscn"), null, "saibara_shop_preview")
		_:
			_err("Chưa có cửa hàng của " + shop_name)


func _cmd_give(parts: PackedStringArray):
	
	if not Server.is_admin:
		_err("Bạn không có quyền dùng lệnh này")
		return
		
	if parts.size() < 2:
		_err("Dùng: /give <item_id> [số lượng]")
		return

	var item_id := parts[1]
	var currency := item_id.to_lower()
	if currency in ["money", "gold", "crystal", "crystals", "phale", "pha_le"]:
		_cmd_give_currency(parts, currency)
		return
	var amount := 1
	if parts.size() >= 3:
		amount = int(parts[2])

	if amount <= 0:
		_err("Số lượng phải > 0")
		return

	if not ItemDb.items.has(item_id):
		_err("Không có item: " + item_id + "  (gõ /items)")
		return

	var item: ItemData = ItemDb.items[item_id]

	Server.api("give", {"item": item_id, "amount": amount}, func(r):
		if r.get("ok", false):
			_sys("Đã nhận %d x %s" % [amount, item.name], "#9dff9d")
		else:
			_err(str(r.get("msg", "Không give được")))
	)
func _cmd_give_currency(parts: PackedStringArray, currency: String) -> void:
	if not Server.is_admin:
		_err("Bạn không có quyền dùng lệnh này")
		return
	if parts.size() != 3 or not parts[2].is_valid_int():
		_err("Dùng: /give money <số lượng> hoặc /give crystals <số lượng>")
		return
	var amount: int = int(parts[2])
	var is_gold: bool = currency in ["money", "gold"]
	var limit: int = 100000000 if is_gold else 100000
	if amount < 1 or amount > limit:
		_err("Số lượng phải từ 1 đến %d" % limit)
		return
	var field: String = "gold" if is_gold else "crystals"
	var unit: String = "G" if is_gold else "pha lê"
	Server.api("grant_currency", {"currency": field, "amount": amount}, func(r):
		if r.get("ok", false):
			_sys("Đã nhận %d %s. Số dư: %d %s" % [int(r.get("granted", 0)), unit, int(r.get(field, 0)), unit], "#9dff9d")
		else:
			_err(str(r.get("msg", "Không thể cấp tiền.")))
	)

# ===============================
# TELEPORT
# ===============================
func _current_markers() -> Array:
	var scene := get_tree().current_scene
	var list: Array = []
	if scene == null:
		return list
	var ysort := scene.get_node_or_null("YSort")
	if ysort == null:
		return list
	for c in ysort.get_children():
		if c is Marker2D:
			list.append(c)
	return list


func _find_marker(spawn: String) -> Marker2D:
	for m in _current_markers():
		if String(m.name).to_lower() == spawn.to_lower():
			return m
	return null


func _place_player(m: Marker2D):
	var p = SceneManager.player
	if p == null or not is_instance_valid(p):
		_err("Chưa có nhân vật")
		return
	p.global_position = m.global_position
	p.velocity = Vector2.ZERO
	p.reset_physics_interpolation()
	if p.has_method("snap_camera"):
		p.snap_camera()


func _cmd_stuck():
	var now := Time.get_ticks_msec() / 1000.0
	if not Server.is_admin and now - _last_stuck < STUCK_COOLDOWN:
		_err("Đợi %d giây nữa mới dùng lại được" % int(STUCK_COOLDOWN - (now - _last_stuck)))
		return

	var p = SceneManager.player
	if p == null or not is_instance_valid(p):
		_err("Chưa có nhân vật")
		return

	var best: Marker2D = null
	var best_d := INF
	for m in _current_markers():
		var d: float = m.global_position.distance_squared_to(p.global_position)
		if d < best_d:
			best_d = d
			best = m

	if best == null:
		_err("Map này không có điểm spawn")
		return

	_last_stuck = now
	_place_player(best)
	_sys("Đã đưa bạn về " + String(best.name), "#9dff9d")


func _cmd_tp(parts: PackedStringArray):
	if not Server.is_admin:
		_err("Bạn không có quyền dùng lệnh này")
		return
	if Client.changing_map:
		_err("Đang chuyển map")
		return
	if parts.size() < 2:
		_sys("/tp npc <tên NPC> | /tp map <tên map> | /tp spawn <marker>")
		_sys("Map: " + ", ".join(TP_MAPS.keys()))
		_sys("NPC: " + ", ".join(NpcManager.NPC_IDS))
		return
	var mode := parts[1].to_lower()
	if mode == "npc":
		_cmd_tele(parts.slice(1))
		return
	if mode == "map":
		if parts.size() < 3:
			_sys("Map: " + ", ".join(TP_MAPS.keys()))
			return
		var key := parts[2].to_lower()
		if not TP_MAPS.has(key):
			_err("Không có map: " + key)
			return
		var info: Dictionary = TP_MAPS[key]
		var path := Net.canonical_map(str(info.path))
		if path.is_empty():
			_err("Không tìm thấy scene map: " + key)
			return
		var spawn: String = info.spawn
		var scene := get_tree().current_scene
		if scene != null and Net.same_map(scene.scene_file_path, path):
			var marker := _find_marker(spawn)
			if marker == null:
				_err("Không tìm thấy marker: " + spawn)
				return
			_place_player(marker)
		else:
			SceneManager.request_change_map(path, spawn)
		_sys("Tele tới " + key, "#9dff9d")
		return
	if mode == "spawn":
		if parts.size() < 3:
			var names: Array = []
			for m in _current_markers():
				names.append(String(m.name))
			_sys("Spawn: " + ", ".join(names))
			return
		var marker := _find_marker(parts[2])
		if marker == null:
			_err("Không tìm thấy marker: " + parts[2])
			return
		_place_player(marker)
		return
	_err("Dùng /tp npc hoặc /tp map (gõ /tp để xem danh sách)")


func _cmd_tele(parts: PackedStringArray):

	if not Server.is_admin:
		_err("Bạn không có quyền dùng lệnh này")
		return

	if parts.size() < 2:
		_err("Dùng: /tp npc <npc>   (NPC: " + ", ".join(NpcManager.NPC_IDS) + ")")
		return

	# tìm id không phân biệt hoa thường
	var id := ""
	for n in NpcManager.NPC_IDS:
		if n.to_lower() == parts[1].to_lower():
			id = n
			break

	if id == "":
		_err("Không có NPC: " + parts[1])
		return

	var data = NpcManager.get_data(id)
	if data == null:
		_err("NPC chưa có dữ liệu: " + id)
		return

	var player = SceneManager.player
	if player == null or not is_instance_valid(player):
		_err("Chưa có nhân vật")
		return

	var ctx: Dictionary = NpcManager.make_context()
	var entry: Dictionary = NpcManager.fix_entry(id, data.get_current_entry(ctx))

	if entry.is_empty():
		_err(id + " không có lịch lúc này")
		return

	var target_map := str(entry.get("map", ""))

	var path := _map_path(target_map)
	if path.is_empty():
		_err("Không tìm thấy map của NPC: " + target_map)
		return
	if Client.changing_map:
		_err("Đang chuyển map")
		return
	var current := get_tree().current_scene
	if current == null or not Net.same_map(current.scene_file_path, path):
		_sys("%s đang ở %s, đang chuyển map..." % [id, target_map])
		Server.request_change_map(path, "")
	# Wait for actual scene and authoritative NPC node, not a fixed one-second delay.
	var deadline := Time.get_ticks_msec() + 15000
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		if not is_instance_valid(SceneManager.player):
			return
		current = get_tree().current_scene
		if Client.changing_map or current == null or not Net.same_map(current.scene_file_path, path):
			continue
		var npc = NpcManager.get_npc_node(id)
		if is_instance_valid(npc) and current.is_ancestor_of(npc):
			_tele_to(SceneManager.player, npc.global_position)
			_sys("Đã tới chỗ %s" % id, "#9dff9d")
			return
	_err("Chưa thấy %s ở map đích. Kiểm tra lịch NPC rồi dùng lại /tp npc." % id)

func _tele_to(player, pos: Vector2):
	player.global_position = pos + Vector2(20, 0)
	player.velocity = Vector2.ZERO
	player.reset_physics_interpolation()
	if player.has_method("snap_camera"):
		player.snap_camera()
	Server.request_save_position(player.global_position.round(), Net.my_map, true)


func _map_path(map_name: String) -> String:
	var key := map_name.to_lower()
	if TP_MAPS.has(key):
		return Net.canonical_map(str(TP_MAPS[key].path))
	for folder: String in ["res://scn/Maps/", "res://scn/House/Interior/"]:
		var path := Net.canonical_map(folder + map_name + ".tscn")
		if not path.is_empty():
			return path
	return ""

func _cmd_time(parts: PackedStringArray):

	if not Server.is_admin:
		_err("Bạn không có quyền dùng lệnh này")
		return

	if parts.size() < 2:
		_err("Dùng: /time <giờ> [phút]  hoặc  /time sang|trua|chieu|toi|khuya")
		return

	var presets := {"sang": 7, "trua": 12, "chieu": 17, "toi": 19, "khuya": 23}
	var arg := parts[1].to_lower()
	var h := 0
	var m := 0

	if presets.has(arg):
		h = presets[arg]
	elif arg.is_valid_int():
		h = int(arg)
		if parts.size() >= 3 and parts[2].is_valid_int():
			m = int(parts[2])
	elif ":" in arg:                       # /time 19:30
		var p := arg.split(":")
		h = int(p[0])
		m = int(p[1]) if p.size() > 1 else 0
	else:
		_err("Giờ không hợp lệ: " + arg)
		return

	if h < 0 or h > 23 or m < 0 or m > 59:
		_err("Giờ 0-23, phút 0-59")
		return

	TimeManager.set_time(h, m)
	_sys("Đã đặt giờ %02d:%02d" % [h, m], "#9dff9d")
