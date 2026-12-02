extends Node

var current_ui = null
var input_mode := "player"

var hud = null

const SHOP_CONTROL_STRIP := 174.0
const SHOP_MODES := ["jeff_shop", "jeff_shop_preview", "saibara_shop_preview",
	"lilla_shop_preview", "barley_shop_preview", "premium_shop", "event_shop"]
const SHOP_BUTTON_SCALE := 0.70
const SHOP_PANEL_SCALE := 0.836
const MENU_BOARD_PATHS := {
	"inventory": "TextureRect", "quests": "Board",
	"farm_overview": "Board", "profile": "Board", "relationships": "Board",
}
const SHOP_PANEL_SIZE := Vector2(1120, 586)
var _shop_control_layout := {}


# ===============================
# OPEN UI
# ===============================
func open(scene: PackedScene, parent = null, mode := "menu"):

	if scene == null:
		return

	# clear UI cũ
	if current_ui != null and is_instance_valid(current_ui):
		current_ui.queue_free()
		current_ui = null

	var ui = scene.instantiate()
	if ui == null:
		return

	var root = get_tree().root

	# đảm bảo có UI layer
	var ui_root = root.get_node_or_null("UIRoot")
	if ui_root == null:
		ui_root = CanvasLayer.new()
		ui_root.name = "UIRoot"
		ui_root.layer = 2
		root.add_child(ui_root)

	# luôn add vào UI layer (tránh camera / world scale)
	ui_root.add_child(ui)

	# chống scale rác
	if ui is Control:
		ui.scale = Vector2.ONE
		ui.rotation = 0

	current_ui = ui
	input_mode = mode
	_update_controls_layer(true)
	if ui is Control and MENU_BOARD_PATHS.has(mode):
		var board := ui.get_node(MENU_BOARD_PATHS[mode]) as Control
		var fit := _fit_menu.bind(ui, board)
		fit.call_deferred()
		ui.resized.connect(fit)
	elif ui is Control and mode == "menu":
		var fit := _fit_quick_menu.bind(ui)
		fit.call_deferred()
		ui.resized.connect(fit)


func _fit_quick_menu(ui: Control):
	if not is_instance_valid(ui) or current_ui != ui:
		return
	var viewport_size := ui.get_viewport_rect().size
	var board := ui.get_node("BG") as Control
	var available := (viewport_size - Vector2(24, 24)).max(Vector2.ONE)
	var ratio := minf(1.10, minf(available.x / maxf(1, board.size.x), available.y / maxf(1, board.size.y)))
	ui.pivot_offset = viewport_size * 0.5 - ui.position
	ui.scale = Vector2.ONE * ratio


func menu_frame(viewport_size: Vector2) -> Rect2:
	var strip := SHOP_CONTROL_STRIP if get_tree().root.has_node("Dpad") else 0.0
	var area := (viewport_size - Vector2(0, strip)).max(Vector2.ONE)
	var available := (area - Vector2(40, 32)).max(Vector2.ONE)
	var ratio := minf(SHOP_PANEL_SCALE, minf(available.x / SHOP_PANEL_SIZE.x, available.y / SHOP_PANEL_SIZE.y))
	var displayed := SHOP_PANEL_SIZE * ratio
	return Rect2(((area - displayed) * 0.5).floor(), displayed)


func _fit_menu(ui: Control, board: Control):
	if not is_instance_valid(ui) or current_ui != ui or board.size.x <= 0 or board.size.y <= 0:
		return
	var frame := menu_frame(ui.get_viewport_rect().size)
	board.pivot_offset = Vector2.ZERO
	board.scale = frame.size / board.size
	board.global_position = frame.position
	if ui.has_method("_position_selector"):
		ui._position_selector()
	elif ui.has_method("update_cursor"):
		ui.update_cursor()


func _update_controls_layer(menu_open: bool):
	var controls := get_tree().root.get_node_or_null("Dpad") as CanvasLayer
	if controls != null:
		controls.layer = 3 if menu_open else 0
	if menu_open and (is_shop_open() or MENU_BOARD_PATHS.has(input_mode) or input_mode in ["crafting", "trade", "pets"]):
		_layout_shop_controls()
	else:
		_restore_shop_controls()


func is_shop_open() -> bool:
	return input_mode in SHOP_MODES


func _layout_shop_controls():
	var controls := get_tree().root.get_node_or_null("Dpad")
	if controls == null:
		return
	var viewport := get_viewport()
	if not viewport.size_changed.is_connected(_layout_shop_controls):
		viewport.size_changed.connect(_layout_shop_controls)
	var screen_size := viewport.get_visible_rect().size
	var pad := controls.get_node("Dpad") as Control
	var actions := controls.get_node("Button") as Control
	for group in [pad, actions]:
		if not _shop_control_layout.has(group):
			_shop_control_layout[group] = [group.scale, group.offset_left, group.offset_top,
				group.offset_right, group.offset_bottom]
	var fit := minf(1.0, screen_size.x / 420.0)
	pad.scale = Vector2.ONE * 3.0 * fit
	pad.position = Vector2(20, screen_size.y - SHOP_CONTROL_STRIP + 8)
	actions.scale = Vector2(_shop_control_layout[actions][0]) * SHOP_BUTTON_SCALE
	actions.position = Vector2(screen_size.x - actions.size.x * actions.scale.x - 20,
		screen_size.y - actions.size.y * actions.scale.y)


func _restore_shop_controls():
	var viewport := get_viewport()
	if viewport.size_changed.is_connected(_layout_shop_controls):
		viewport.size_changed.disconnect(_layout_shop_controls)
	for group in _shop_control_layout.keys():
		_restore_control_group(group)


func _restore_control_group(group):
	var saved: Array = _shop_control_layout.get(group, [])
	_shop_control_layout.erase(group)
	if saved.is_empty() or not is_instance_valid(group):
		return
	group.scale = saved[0]
	group.offset_left = saved[1]
	group.offset_top = saved[2]
	group.offset_right = saved[3]
	group.offset_bottom = saved[4]



# CLOSE UI
# ===============================
func close():

	if current_ui != null and is_instance_valid(current_ui):
		current_ui.queue_free()

	current_ui = null
	input_mode = "player"
	_update_controls_layer(false)

	Dbg.p("🔴 CLOSE UI")


# ===============================
# SETUP GAME UI (LOGIN → GAME)
# ===============================
func setup_game_ui():

	Dbg.p("🔥 setup_game_ui CALLED FROM:", get_stack())

	close()

	_ensure_hud()
	_ensure_dpad()
	_ensure_daynight()
	_ensure_chat()
	
	input_mode = "player"

	Dbg.p("🎮 GAME UI READY")

func _ensure_dpad():

	var root = get_tree().root

	var exist = root.get_node_or_null("Dpad")
	if exist != null:
		Dbg.p("✔ DPAD EXISTS")
		return

	var scene = load("res://scn/Dpad.tscn")

	if scene == null:
		Dbg.p("❌ LOAD DPAD FAIL")
		return

	var dpad = scene.instantiate()

	if dpad == null:
		Dbg.p("❌ INSTANTIATE DPAD FAIL")
		return

	dpad.name = "Dpad"

	# ❌ XOÁ 2 DÒNG NÀY
	# dpad.top_level = true
	# dpad.z_index = 9999

	root.call_deferred("add_child", dpad)

	Dbg.p("🎮 DPAD READY:", dpad)
	
# ===============================
# ENSURE HUD (FIX NULL CRASH)
# ===============================
func _ensure_hud():

	var root = get_tree().root

	# đã có rồi thì thôi
	var exist = root.get_node_or_null("Hud")
	if exist != null:
		hud = exist
		Dbg.p("✔ HUD EXISTS")
		return

	var scene = load("res://scn/UI/Hud.tscn")

	if scene == null:
		Dbg.p("❌ LOAD HUD FAIL")
		return

	var inst = scene.instantiate()

	if inst == null:
		Dbg.p("❌ INSTANTIATE HUD FAIL")
		return

	inst.name = "Hud"

	root.call_deferred("add_child", inst)

	hud = inst

	Dbg.p("✅ HUD CREATED")


# ===============================
# ENSURE DAY NIGHT
# ===============================
func _ensure_daynight():

	var root = get_tree().root

	if root.get_node_or_null("DayNight") != null:
		return

	var scene = load("res://scn/UI/DayNight.tscn")

	if scene == null:
		Dbg.p("❌ LOAD DAYNIGHT FAIL")
		return

	var dn = scene.instantiate()

	if dn == null:
		Dbg.p("❌ INSTANTIATE DAYNIGHT FAIL")
		return

	dn.name = "DayNight"

	root.call_deferred("add_child", dn)

	Dbg.p("🌙 DayNight READY:", dn)

# ===============================
# ENSURE CHAT
# ===============================
func _ensure_chat():

	var root = get_tree().root

	if root.get_node_or_null("Chat") != null:
		return

	var scene = load("res://scn/UI/Chat.tscn")

	if scene == null:
		Dbg.p("❌ LOAD CHAT FAIL")
		return

	var chat = scene.instantiate()
	chat.name = "Chat"

	root.call_deferred("add_child", chat)

	Dbg.p("💬 CHAT READY")
	
# ===============================
# UPDATE PLAYER NAME (SAFE)
# ===============================
func update_player_name(name):

	if hud == null or not is_instance_valid(hud):
		return

	if hud.has_node("NameLabel"):
		hud.get_node("NameLabel").text = name

# ===============================
# REMOVE GAME UI (LOGIN CLEAN)
# ===============================
func remove_game_ui():

	Dbg.p("🧹 REMOVE GAME UI")

	# xoá UI đang mở
	close()

	# xoá HUD
	var root = get_tree().root

	var hud = root.get_node_or_null("Hud")
	if hud and is_instance_valid(hud):
		hud.queue_free()

	# xoá DayNight
	var dn = root.get_node_or_null("DayNight")
	if dn and is_instance_valid(dn):
		dn.queue_free()

	# xoá Chat
	var chat = root.get_node_or_null("Chat")
	if chat and is_instance_valid(chat):
		chat.queue_free()

# ===============================
# RESET ALL (dùng khi logout)
# ===============================
func reset_all():
	remove_game_ui()
	input_mode = "player"
