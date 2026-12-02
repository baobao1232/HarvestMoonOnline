extends Control

@onready var grid = $TextureRect/SlotsGrid
@onready var selector = $TextureRect/Selector
@onready var info_panel = $TextureRect/Information
@onready var info_name = $TextureRect/Information/ItemNameLabel
@onready var info_desc = $TextureRect/Information/ItemDesLabel
@onready var info_stack = $TextureRect/Information/ItemStackBG/ItemStack

const FILTERS := ["All", "Tools", "Materials", "Crops", "Gear"]
const EQUIP_KEYS := {
	ItemData.EquipSlot.HELMET: "helmet", ItemData.EquipSlot.ARMOR: "armor",
	ItemData.EquipSlot.PANTS: "pants", ItemData.EquipSlot.BOOTS: "boots",
	ItemData.EquipSlot.GLOVES: "gloves",
}

@export var slot_art: Texture2D
@onready var board := $TextureRect
var _info_tags: HBoxContainer
var _filter := "All"
var _focused: Control
var _gear_controls := {}
var _display_slots := {}
var _picker_direction := Vector2.ZERO
var _shown_slots: Array[int] = []
var _picker_key := ""
var _picker_items: Array[String] = []
var _preview_sources: Array[Texture2D] = []

# ===== STATE =====
var mode := "select"
var selected_index := 0
var last_slot_index := 0

# ===== ACTION MENU =====
var action_index := 0
var columns := 7

# ===== DPad hold =====
var first_delay := 0.25
var repeat_delay := 0.08
var hold_time := 0.0
var is_holding := false

var slots := []
var ignore_input := false
var action_menu = null
var action_move_delay := 0.18
var action_move_timer := 0.0

# ===============================
# SAFE GET SLOT
# ===============================
func get_slot(index):

	if index < 0 or index >= InventoryManager.slots.size():
		return null

	var data = InventoryManager.slots[index]

	if data == null:
		return null

	# 🔥 FIX: loại bỏ slot rác
	if data["amount"] <= 0:
		InventoryManager.slots[index] = null
		return null

	return data
# ===============================
# READY
# ===============================
func _ready():
	_info_tags = HBoxContainer.new()
	_info_tags.position = Vector2(98, 31)
	_info_tags.add_theme_constant_override("separation", 4)
	_info_tags.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_panel.add_child(_info_tags)
	info_stack.get_parent().position.x = 385
	info_stack.get_parent().size.x = 100
	info_stack.size.x = 100
	info_stack.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	info_stack.add_theme_font_size_override("font_size", 14)
	slots = grid.get_children()
	for i in slots.size():
		slots[i].gui_input.connect(_on_slot_input.bind(i))
		for child in slots[i].find_children("*", "Control", true, false):
			child.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if slot_art != null:
			var background := slots[i].get_node("BG") as TextureRect
			background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			background.texture = slot_art

	for key in FILTERS:
		board.get_node(key).pressed.connect(_set_filter.bind(key))
	for key in ["Use", "Drop", "Hotbar"]:
		var duplicate := board.get_node_or_null(key) as Control
		if duplicate != null:
			duplicate.hide()
	board.get_node("Close").pressed.connect(close_inventory)
	board.get_node("Craft").pressed.connect(_open_crafting)
	for key in EQUIP_KEYS.values() + ["accessory", "accessory2"]:
		var button := board.get_node_or_null(key) as Button
		if button != null:
			_gear_controls[button] = key
			button.pressed.connect(_open_gear_picker.bind(key))
		else:
			var plate := board.get_node(key + "Plate") as Control
			_gear_controls[plate] = key
			plate.mouse_filter = Control.MOUSE_FILTER_STOP
			plate.gui_input.connect(_on_gear_input.bind(key))
	for key in ["Held"]:
		var plate := board.get_node(key + "Plate") as Control
		_display_slots[plate] = key
		plate.mouse_filter = Control.MOUSE_FILTER_STOP
		plate.gui_input.connect(_on_display_input.bind(plate))
	board.get_node("GearPicker").id_pressed.connect(_pick_gear)
	_set_filter("All")
	_focused = slots[0] if not slots.is_empty() else _focused
	update_selector()


func _matches(item: ItemData) -> bool:
	match _filter:
		"Tools": return item.is_tool()
		"Materials": return item.type == ItemData.ItemType.MATERIAL
		"Crops": return item.type in [ItemData.ItemType.SEED, ItemData.ItemType.CONSUMABLE]
		"Gear": return item.is_equipment()
	return true


func _set_filter(key: String):
	if mode != "select":
		(board.get_node(key) as Button).set_pressed_no_signal(key == _filter)
		return
	_filter = key
	_focused = board.get_node(key)
	for filter in FILTERS:
		(board.get_node(filter) as Button).set_pressed_no_signal(filter == key)
	refresh()


func refresh():
	_shown_slots.clear()
	for i in slots.size():
		var data = get_slot(i)
		var item: ItemData = data.item if data != null else null
		var shown := _filter == "All" or (item != null and _matches(item))
		slots[i].visible = shown
		slots[i].set_item(item, data.amount if data != null else 0)
		if shown:
			_shown_slots.append(i)
	if not _shown_slots.has(selected_index):
		selected_index = _shown_slots[0] if not _shown_slots.is_empty() else 0
	if mode == "action" and get_slot(last_slot_index) == null:
		mode = "select"
		hide_action_menu()
	_refresh_gear()
	update_selector()
	if not grid.sort_children.is_connected(_position_selector):
		grid.sort_children.connect(_position_selector, CONNECT_ONE_SHOT)
	grid.queue_sort()


func update_selector():
	if _focused == null or (slots.has(_focused) and not _shown_slots.has(slots.find(_focused))):
		_focused = slots[selected_index] if _shown_slots.has(selected_index) else board.get_node(_filter)
	selector.visible = _focused != null
	var data = get_slot(selected_index) if _shown_slots.has(selected_index) else null
	if _gear_controls.has(_focused):
		var equipped := EquipData.get_item(_gear_controls[_focused])
		data = {"item": equipped, "amount": 1} if equipped != null else null
	elif _display_slots.has(_focused):
		data = _held_slot()
	show_info(data)
	_position_selector.call_deferred()


func _position_selector():
	if not is_instance_valid(_focused):
		return
	var rect := _focused.get_global_rect().grow(2)
	var inverse: Transform2D = board.get_global_transform().affine_inverse()
	var corner_scale: float = minf(rect.size.x, rect.size.y) / selector.texture.get_width()
	selector.scale = inverse.basis_xform(Vector2.ONE * corner_scale).abs()
	selector.size = rect.size / corner_scale
	selector.global_position = rect.position


func _on_slot_input(event: InputEvent, index: int):
	if mode != "select" or UIManager.input_mode != "inventory":
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		selected_index = index
		_focused = slots[index]
		update_selector()
		accept_event()


func _use_slot(index: int):
	var data = get_slot(index)
	if data == null:
		return
	var item: ItemData = data.item
	if item.is_equipment() and EQUIP_KEYS.has(item.equip_slot):
		_equip(EQUIP_KEYS[item.equip_slot], item.id)
	elif item.is_equipment() and item.equip_slot == ItemData.EquipSlot.ACCESSORY:
		_equip("accessory" if EquipData.get_id("accessory").is_empty() else "accessory2", item.id)
	else:
		ItemUseManager.use_item(SceneManager.player, item)


func _refresh_gear():
	var attack := 0
	var defense := 0
	for key in EQUIP_KEYS.values() + ["accessory", "accessory2"]:
		var item := EquipData.get_item(key)
		board.find_child(key + "Icon", true, false).texture = item.icon if item != null else null
		if item != null:
			attack += item.atk
			defense += item.def
	var held = _held_slot()
	board.find_child("HeldIcon", true, false).texture = held.item.icon if held != null else null
	board.get_node("GearStats").text = "Tấn công: +%d\nPhòng thủ: +%d" % [attack, defense]
	_refresh_preview()


func _held_slot():
	var hud = UIManager.hud
	var data = SaveManager.player
	if is_instance_valid(hud) and data != null and hud.hotbar_index < data.hotbar.size():
		return data.hotbar[hud.hotbar_index]
	return null


func _on_display_input(event: InputEvent, plate: Control):
	if mode == "select" and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_focused = plate
		update_selector()


func _refresh_preview():
	var player = SceneManager.player
	if not is_instance_valid(player):
		return
	var sources: Array[Texture2D] = []
	for node_name in ["AnimatedSprite2D", "layer_giay", "layer_quan", "layer_ao", "layer_gangtay", "layer_non"]:
		var sprite := player.get_node_or_null(node_name) as AnimatedSprite2D
		if sprite != null and sprite.sprite_frames != null and sprite.sprite_frames.has_animation("idle_down") and sprite.sprite_frames.get_frame_count("idle_down") > 0:
			sources.append(sprite.sprite_frames.get_frame_texture("idle_down", 0))
	if sources.is_empty() or sources[0] == null or sources == _preview_sources:
		return
	_preview_sources = sources
	var preview := sources[0].get_image()
	if preview == null or preview.is_empty():
		return
	preview = preview.duplicate()
	preview.convert(Image.FORMAT_RGBA8)
	for i in range(1, sources.size()):
		var layer := sources[i].get_image() if sources[i] != null else null
		if layer != null and layer.get_size() == preview.get_size():
			layer = layer.duplicate()
			layer.convert(Image.FORMAT_RGBA8)
			preview.blend_rect(layer, Rect2i(Vector2i.ZERO, layer.get_size()), Vector2i.ZERO)
	var bounds := preview.get_used_rect()
	if bounds.has_area():
		board.get_node("CharacterPreview").texture = ImageTexture.create_from_image(preview.get_region(bounds))


func _on_gear_input(event: InputEvent, key: String):
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_open_gear_picker(key)


func _open_gear_picker(key: String):
	if mode != "select":
		return
	_picker_key = key
	var equip_slot := EQUIP_KEYS.find_key(key) as int if EQUIP_KEYS.values().has(key) else ItemData.EquipSlot.ACCESSORY
	_picker_items = [""]
	var picker := board.get_node("GearPicker") as PopupMenu
	picker.clear()
	picker.add_item("Tháo trang bị", 0)
	picker.set_item_disabled(0, EquipData.get_id(_picker_key).is_empty())
	for data in InventoryManager.slots:
		if data == null or data.amount <= 0:
			continue
		var item: ItemData = data.item
		if item != null and item.is_equipment() and item.equip_slot == equip_slot and not _picker_items.has(item.id):
			picker.add_item(item.name, _picker_items.size())
			_picker_items.append(item.id)
	if _picker_items.size() == 1 and EquipData.get_id(_picker_key).is_empty():
		picker.add_item("Không có đồ phù hợp")
		picker.set_item_disabled(1, true)
	picker.popup_centered()


func _pick_gear(index: int):
	if index >= 0 and index < _picker_items.size():
		_equip(_picker_key, _picker_items[index])


func _equip(key: String, item_id: String):
	Server.api("equip_item", {"key": key, "item": item_id}, func(result):
		if not is_inside_tree():
			return
		if result.get("ok", false):
			refresh()
		else:
			info_desc.text = result.get("msg", "Không thể đổi trang bị.")
	)


# ===============================
# ACTION MENU
# ===============================
func show_action_menu():

	UIManager.input_mode = "inventory_action"

	# ===============================
	# CREATE
	# ===============================
	if action_menu == null or not is_instance_valid(action_menu):

		var scene = preload("res://scn/UI/ActionMenu.tscn")
		action_menu = scene.instantiate()
		add_child(action_menu)

		await get_tree().process_frame

	# ===============================
	# 🔥 LẤY SLOT (KHÔNG DÙNG SELECTOR NỮA)
	# ===============================
	var slot = slots[last_slot_index]
	var slot_rect = slot.get_global_rect()

	var start_pos = slot_rect.position

	var menu_size = action_menu.size
	action_menu.z_index = 10
	var screen_size = get_viewport_rect().size

	var pos_x = slot_rect.position.x + slot_rect.size.x + 8

	if pos_x + menu_size.x > screen_size.x:
		pos_x = slot_rect.position.x - menu_size.x - 8

	var pos_y = clampf(slot_rect.get_center().y - menu_size.y / 2, 0.0, maxf(screen_size.y - menu_size.y, 0.0))

	var final_pos = Vector2(pos_x, pos_y)

	# ===============================
	# START STATE (KHÔNG CHỚP GÓC)
	# ===============================
	action_menu.global_position = start_pos
	action_menu.scale = Vector2(0.6, 0.6)
	action_menu.modulate.a = 0.0

	action_menu.show()

	await get_tree().process_frame

	if not is_instance_valid(action_menu):
		action_menu = null
		return

	# ===============================
	# ANIMATION
	# ===============================
	var tween = create_tween()
	tween.set_trans(Tween.TRANS_BACK)
	tween.set_ease(Tween.EASE_OUT)

	tween.parallel().tween_property(action_menu, "global_position", final_pos, 0.18)
	tween.parallel().tween_property(action_menu, "scale", Vector2(1, 1), 0.18)
	tween.parallel().tween_property(action_menu, "modulate:a", 1.0, 0.15)

	# ===============================
	# RESET INDEX
	# ===============================
	action_index = 0

	if action_menu.has_method("set_index"):
		action_menu.set_index(action_index)
func hide_action_menu():

	# ===============================
	# 🔥 CHECK CHẾT / NULL
	# ===============================
	if action_menu == null:
		return

	if not is_instance_valid(action_menu):
		Dbg.p("💀 action_menu đã bị free → reset")
		action_menu = null
		return

	# ===============================
	# ANIM
	# ===============================
	var tween = create_tween()
	tween.set_trans(Tween.TRANS_QUAD)
	tween.set_ease(Tween.EASE_IN)

	tween.parallel().tween_property(action_menu, "scale", Vector2(0.7, 0.7), 0.12)
	tween.parallel().tween_property(action_menu, "modulate:a", 0.0, 0.1)

	await tween.finished

	# ===============================
	# 🔥 CHECK LẠI SAU AWAIT
	# ===============================
	if not is_instance_valid(action_menu):
		Dbg.p("💀 action_menu chết sau tween")
		action_menu = null
		return

	action_menu.hide()

	UIManager.input_mode = "inventory"
# ===============================
# INPUT
# ===============================
func handle_action():

	if ignore_input:
		return

	# chỉ chạy trong inventory
	if UIManager.input_mode != "inventory" \
	and UIManager.input_mode != "inventory_action":
		return

	# ===============================
	# BTN A
	# ===============================
	if Input.is_action_just_pressed("interact"):

		Dbg.p("A TAP → INVENTORY | mode:", mode)

		# ===== SELECT → MỞ MENU =====
		if mode == "select":
			if _focused == board.get_node("Craft"):
				_open_crafting()
				return
			if _focused == board.get_node("Close"):
				close_inventory()
				return
			if _gear_controls.has(_focused):
				_open_gear_picker(_gear_controls[_focused])
				return
			if _display_slots.has(_focused):
				return
			for key in FILTERS:
				if _focused == board.get_node(key):
					_set_filter(key)
					return

			var data = get_slot(selected_index)
			if data == null or not _shown_slots.has(selected_index):
				return

			mode = "action"
			last_slot_index = selected_index

			await show_action_menu()
			return


		# ===== ACTION → EXECUTE =====
		elif mode == "action":

			var data = get_slot(last_slot_index)
			if data == null:
				return

			match action_index:

				0:
					Dbg.p("👉 USE ITEM")
					_use_slot(last_slot_index)

				1:
					Dbg.p("👉 DROP ITEM")
					Server.request_drop_item(last_slot_index, 1)

				# ===============================
				# HOTBAR
				# ===============================
				2:
					Dbg.p("👉 HOTBAR MODE")
					enter_hotbar_mode()
					return


			# ===============================
			# REFRESH
			# ===============================
			refresh()

			var new_data = get_slot(last_slot_index)
			show_info(new_data)

			# hết item → đóng menu
			if new_data == null:
				await hide_action_menu()
				mode = "select"

			return


	# ===============================
	# BTN B
	# ===============================
	if Input.is_action_just_pressed("interactx"):

		if mode == "action":

			mode = "select"
			await hide_action_menu()
			return

		elif mode == "select":

			await close_inventory()
			return
# ===============================
# DPAD
# ===============================
func handle_dpad(delta):

	var dpad = get_tree().get_first_node_in_group("dpad")
	if dpad == null:
		return

	var dir = dpad.direction

	if dir == Vector2.ZERO:
		hold_time = 0
		is_holding = false
		return

	hold_time -= delta

	if not is_holding:
		move_input(dir)
		hold_time = first_delay
		is_holding = true
		return

	if hold_time <= 0:
		move_input(dir)
		hold_time = repeat_delay


# ===============================
# MOVE
# ===============================
func move_input(dir: Vector2):

	if mode == "select":
		move_grid(dir)
	else:
		move_action(dir)


func move_grid(dir: Vector2):
	if _focused == null or dir == Vector2.ZERO:
		return
	var axis := Vector2(signf(dir.x), 0) if absf(dir.x) >= absf(dir.y) else Vector2(0, signf(dir.y))
	var origin := _focused.get_global_rect().get_center()
	var candidates: Array[Control] = []
	for key in FILTERS:
		candidates.append(board.get_node(key))
	for slot_index in _shown_slots:
		candidates.append(slots[slot_index])
	for gear in _gear_controls:
		candidates.append(gear)
	for plate in _display_slots:
		candidates.append(plate)
	candidates.append(board.get_node("Close"))
	candidates.append(board.get_node("Craft"))

	# Going up from the first bag row always enters the filter row.
	var slot_position := _shown_slots.find(slots.find(_focused))
	if axis == Vector2.UP and slot_position >= 0 and slot_position < grid.columns:
		candidates.resize(FILTERS.size())

	var nearest: Control
	var best := INF
	for candidate in candidates:
		if candidate == _focused or not candidate.is_visible_in_tree():
			continue
		var offset := candidate.get_global_rect().get_center() - origin
		var forward := offset.dot(axis)
		if forward <= 1.0:
			continue
		var side := absf(offset.cross(axis))
		var score := forward + side * 3.0
		if score < best:
			best = score
			nearest = candidate
	if nearest != null:
		_focused = nearest
		var item_index := slots.find(nearest)
		if item_index >= 0:
			selected_index = item_index
		update_selector()


var last_action_dir := 0
var action_input_locked := false

var action_pressed := false

func move_action(dir: Vector2):

	if action_menu == null or not is_instance_valid(action_menu):
		return

	# ===== DEBUG =====
	if Input.is_action_just_pressed("ui_down"):
		Dbg.p("JUST DOWN FRAME")
	if Input.is_action_just_pressed("ui_up"):
		Dbg.p("JUST UP FRAME")

	# ===============================
	var is_press := false
	var move_dir := 0

	if Input.is_action_just_pressed("ui_down"):
		is_press = true
		move_dir = 1

	elif Input.is_action_just_pressed("ui_up"):
		is_press = true
		move_dir = -1

	if not is_press:
		return

	Dbg.p("MOVE TRIGGER:", move_dir, " | BEFORE:", action_index)

	action_index += move_dir
	action_index = clamp(action_index, 0, 2)

	Dbg.p("AFTER:", action_index)

	if action_menu.has_method("set_index"):
		action_menu.set_index(action_index)
# ===============================
# INFO PANEL
# ===============================
func _update_info_tags(item: ItemData):
	preload("res://scripts/UI/item_tag_factory.gd").refresh(_info_tags, item)

func show_info(data):

	info_panel.show()
	info_panel.get_node("Preview").texture = data.item.icon if data != null else null

	if data == null:
		_update_info_tags(null)
		info_name.text = ""
		info_desc.text = ""
		info_stack.get_parent().hide()
		return

	var item : ItemData = data["item"]
	var amount : int = int(data["amount"])  # 🔥 FIX

	info_name.text = item.name
	_update_info_tags(item)
	info_desc.text = item.description
	if item.tool_type == ItemData.ToolType.WATERING_CAN and Server.player_data != null:
		var state: Dictionary = Server.player_data.farm.get("tools", {})
		info_desc.text += "\nLượng nước: %d/%d" % [int(state.get("water", 30)), int(state.get("capacity", 30))]

	if item.max_stack > 1:
		info_stack.text = "Số lượng: %d" % amount
		info_stack.get_parent().show()
	else:
		info_stack.get_parent().hide()

func _open_crafting():
	UIManager.open(load("res://scn/UI/Crafting.tscn"), null, "crafting")


func close_inventory():

	if action_menu != null and is_instance_valid(action_menu):
		action_menu.queue_free()

	action_menu = null

	UIManager.close()

	await get_tree().process_frame
	
func enter_hotbar_mode():

	mode = "hotbar"
	ignore_input = true

	await hide_action_menu()
	await get_tree().process_frame

	# 🔥 FIX CHUẨN: tìm toàn bộ tree
	var hud = get_tree().root.find_child("Hud", true, false)

	if hud and is_instance_valid(hud):
		hud.enter_hotbar_select(self)
	else:
		Dbg.p("❌ Hud NULL (không tìm thấy)")
		mode = "select"

	ignore_input = false

func return_from_hotbar(success: bool):

	ignore_input = true

	# 🔥 QUAY VỀ INVENTORY
	UIManager.input_mode = "inventory"

	if success:
		# 👉 chỉ quay về select mode (KHÔNG đóng)
		mode = "select"

	else:
		# 👉 quay lại action menu
		mode = "action"

		await get_tree().process_frame
		show_action_menu()

	# 🔥 chống input dính
	await get_tree().process_frame
	ignore_input = false
	
# ===============================
# LOOP
# ===============================

func _process(delta):

	if DialogManager.is_showing:
		return
	var picker := board.get_node("GearPicker") as PopupMenu
	if picker.visible:
		_handle_gear_picker_input(picker)
		return
	_picker_direction = Vector2.ZERO

	if UIManager.input_mode != "inventory" \
	and UIManager.input_mode != "inventory_action":
		return

	handle_action()

	# 🔥 TÁCH RIÊNG
	if mode == "action":
		var dpad = get_tree().get_first_node_in_group("dpad")
		if dpad:
			move_action(dpad.direction)
	else:
		handle_dpad(delta)


func _handle_gear_picker_input(picker: PopupMenu):
	if Input.is_action_just_pressed("interactx"):
		picker.hide()
		return
	var dpad = get_tree().get_first_node_in_group("dpad")
	var direction: Vector2 = dpad.direction if is_instance_valid(dpad) else Vector2.ZERO
	var focused := picker.get_focused_item()
	if direction.y != 0 and _picker_direction.y == 0:
		for step in range(1, picker.item_count + 1):
			var index := posmod(focused + step * signi(int(direction.y)), picker.item_count)
			if not picker.is_item_disabled(index):
				picker.set_focused_item(index)
				break
	_picker_direction = direction
	if Input.is_action_just_pressed("interact") and focused >= 0 and not picker.is_item_disabled(focused):
		_pick_gear(picker.get_item_id(focused))
		picker.hide()
