extends CanvasLayer

@onready var btn_inv = $RightMenu/BtnSystem

var inventory_ref = null
var selecting_hotbar := false
var hotbar_index := 0

var hold_time := 0.0
var move_delay := 0.15
var using_hotbar := false
var move_timer := 0.0
var temp_cursor = null
var assigning := false

@onready var hotbar_slots = [
	$BoxHotbar/HotbarSlot,
	$BoxHotbar/HotbarSlot2,
	$BoxHotbar/HotbarSlot3,
	$BoxHotbar/HotbarSlot4,
	$BoxHotbar/HotbarSlot5,
	$BoxHotbar/HotbarSlot6,
	$BoxHotbar/HotbarSlot7,
	$BoxHotbar/HotbarSlot8
]

@onready var hotbar_cursor = $Cursor
@onready var name_label = get_node_or_null("NameLabel")
@onready var pos_label = get_node_or_null("PosLabel")


# ===============================
# READY (FINAL FIX)
# ===============================
func _ready():

	await get_tree().process_frame

	if UIManager:
		UIManager.hud = self
		Dbg.p("🔥 HUD REGISTER:", self)

	layer = 1

	$RightMenu.mouse_filter = Control.MOUSE_FILTER_PASS
	$BoxHotbar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn_inv.mouse_filter = Control.MOUSE_FILTER_STOP

	# ===============================
	# FIX CURSOR GỐC
	# ===============================
	if hotbar_cursor.get_parent() != self:
		hotbar_cursor.get_parent().remove_child(hotbar_cursor)
		add_child(hotbar_cursor)

	hotbar_cursor.top_level = true
	hotbar_cursor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hotbar_cursor.z_index = 999

	load_hotbar_ui()

	hotbar_cursor.visible = true
	update_hotbar_cursor()

	# 🔥 FIX SIGNAL DUPLICATE
	if not btn_inv.pressed.is_connected(_on_btn_system_pressed):
		btn_inv.pressed.connect(_on_btn_system_pressed)

	_add_shop_button("PremiumShop", "◆ Pha lê", 302, "premium_shop", preload("res://scn/UI/PremiumShop.tscn"))
	_add_shop_button("EventShop", "Sự kiện", 351, "event_shop", preload("res://scn/UI/EventShop.tscn"))
	Dbg.p("✅ HUD READY:", self)


# ===============================
# PROCESS
# ===============================
func _process(delta):
	_update_farm_preview()
	if Client.changing_map:
		return

	# ===============================
	# LOCK CURSOR
	# ===============================
	if selecting_hotbar:
		hotbar_cursor.visible = false

	# CLEAN TEMP CURSOR
	if not selecting_hotbar and temp_cursor != null:
		_clear_temp_cursor()

	# BLOCK DIALOG
	if DialogManager.is_showing:
		return

	# BLOCK INPUT MODE
	if UIManager.input_mode != "player" \
	and UIManager.input_mode != "hotbar_move" \
	and UIManager.input_mode != "hotbar":
		return

	# ===============================
	# GET DPAD
	# ===============================
	var dpad = get_tree().get_first_node_in_group("dpad")

	# ===============================
	# TAP A → USE ITEM
	# ===============================
	if Input.is_action_just_pressed("hotbar_select"):

		# ❌ đang move hoặc select thì bỏ
		if not using_hotbar and not selecting_hotbar:
			Dbg.p("🟡 USE ITEM")
			_use_current_item()

	# ===============================
	# HOLD A (HOTBAR SELECT)
	# ===============================
	if not selecting_hotbar:

		var is_holding := Input.is_action_pressed("hotbar_select")

		if is_holding:

			hold_time += delta

			if hold_time > 0.15 and not using_hotbar:

				Dbg.p("🔥 ENTER HOTBAR MOVE")

				using_hotbar = true
				UIManager.input_mode = "hotbar_move"
				move_timer = 0

				# 🔥 STOP MOVEMENT NGAY
				if dpad:
					dpad.direction = Vector2.ZERO

				# 🔥 FORCE PLAYER IDLE
				var player = get_tree().get_first_node_in_group("local_player")
				if player:
					if player.has_method("update_animation"):
						player.update_animation(Vector2.ZERO)

					if player.has_node("AnimatedSprite2D"):
						var anim = player.get_node("AnimatedSprite2D")
						if anim:
							var dir = player.last_dir if "last_dir" in player else "down"
							anim.play("idle_" + dir)

		else:

			if using_hotbar:
				Dbg.p("🔚 EXIT HOTBAR MOVE")

				using_hotbar = false
				UIManager.input_mode = "player"

				if dpad:
					dpad.direction = Vector2.ZERO

			hold_time = 0
			move_timer = 0

	# ===============================
	# MOVE HOTBAR
	# ===============================
	if dpad and (UIManager.input_mode == "hotbar_move" or selecting_hotbar):

		var dir: Vector2 = dpad.direction

		if dir == Vector2.ZERO:
			move_timer = 0
		else:
			move_timer -= delta

			if move_timer <= 0:

				if dir.x > 0:
					hotbar_index += 1
				elif dir.x < 0:
					hotbar_index -= 1

				hotbar_index = wrapi(hotbar_index, 0, hotbar_slots.size())
				Dbg.p("🎯 SWITCH SLOT:", hotbar_index)

				if selecting_hotbar:
					update_temp_cursor()
				else:
					update_hotbar_cursor()
					_update_player_item(true)

				move_timer = move_delay

	# ===============================
	# SELECT MODE
	# ===============================
	if selecting_hotbar:

		if Input.is_action_just_pressed("interact"):
			confirm_hotbar_assign()
			return

		if Input.is_action_just_pressed("interactx"):

			selecting_hotbar = false
			UIManager.input_mode = "inventory"

			if inventory_ref:
				inventory_ref.visible = true
				inventory_ref.return_from_hotbar(false)

			_clear_temp_cursor()

			hotbar_cursor.visible = true
			update_hotbar_cursor()

			return

		return

# ===============================
# ENTER HOTBAR MODE
# ===============================
func enter_hotbar_select(inv):

	Dbg.p("🟢 ENTER HOTBAR SELECT")

	inventory_ref = inv
	selecting_hotbar = true

	using_hotbar = false
	hold_time = 0
	move_timer = 0

	UIManager.input_mode = "hotbar"

	if inventory_ref:
		inventory_ref.visible = false

	_clear_temp_cursor()

	hotbar_cursor.visible = false

	# 🔥 CREATE TEMP CURSOR
	temp_cursor = hotbar_cursor.duplicate()
	temp_cursor.name = "TempCursor"

	add_child(temp_cursor)

	temp_cursor.top_level = true
	temp_cursor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	temp_cursor.visible = true
	temp_cursor.z_index = 1000

	temp_cursor.scale = Vector2.ONE
	temp_cursor.size = hotbar_cursor.size

	update_temp_cursor()


# ===============================
# CONFIRM
# ===============================
func confirm_hotbar_assign():

	if inventory_ref == null or assigning:
		return

	var inv = inventory_ref
	var index = inv.last_slot_index

	if inv.get_slot(index) == null:
		return

	assigning = true

	Server.api("hotbar_assign", {"inv_slot": index, "hot_slot": hotbar_index}, func(r):
		assigning = false

		if not r.get("ok", false):
			return

		selecting_hotbar = false
		UIManager.input_mode = "inventory"

		if is_instance_valid(inv):
			inv.visible = true
			inv.return_from_hotbar(true)

		_clear_temp_cursor()
		hotbar_cursor.visible = true
		update_hotbar_cursor()
	)
# ===============================
# TEMP CURSOR
# ===============================
func update_temp_cursor():

	if temp_cursor == null:
		return

	var slot = hotbar_slots[hotbar_index]

	var slot_center = slot.global_position + slot.size / 2
	var cursor_half = temp_cursor.size / 2

	temp_cursor.global_position = slot_center - cursor_half + Vector2(0, 2)


func _clear_temp_cursor():

	if temp_cursor != null and is_instance_valid(temp_cursor):
		temp_cursor.queue_free()

	temp_cursor = null

	# 🔥 HARD CLEAN clone rác
	for c in get_children():
		if c != hotbar_cursor and c.name == "TempCursor":
			c.queue_free()


# ===============================
# CURSOR
# ===============================
func update_hotbar_cursor():

	var slot = hotbar_slots[hotbar_index]

	var slot_center = slot.global_position + slot.size / 2
	var cursor_half = hotbar_cursor.size / 2

	hotbar_cursor.global_position = slot_center - cursor_half + Vector2(0, 2)


# ===============================
# PLAYER ITEM
# ===============================
func _update_player_item(play_anim := false):

	# chỉ hiện item khi người chơi chủ động đổi slot
	# (refresh từ server gọi không có play_anim → bỏ qua)
	if not play_anim:
		return

	var slot = hotbar_slots[hotbar_index]

	if not slot.has_method("get_item"):
		return

	var item = slot.get_item()

	var player = get_tree().get_first_node_in_group("local_player")

	if player == null:
		Dbg.p("❌ NO LOCAL PLAYER")
		return

	if player.has_method("show_hotbar_item"):
		player.show_hotbar_item(item)

	if player.has_method("play_show_item_anim"):
		Dbg.p("🔥 PLAY SHOW ITEM")
		player.play_show_item_anim()
# ===============================
# LOAD HOTBAR
# ===============================
func load_hotbar_ui():

	if SaveManager.player == null:
		return

	var data = SaveManager.player.hotbar

	for i in range(hotbar_slots.size()):

		var slot = hotbar_slots[i]

		if slot.get_item() != null:
			continue

		if i >= data.size():
			continue

		var slot_data = data[i]
		if slot_data == null:
			continue

		var item = slot_data.get("item", null)
		var amount = slot_data.get("amount", 1)

		if item == null:
			continue

		slot.set_item(item, amount)


# ===============================
# BUTTON
# ===============================
func _add_shop_button(node_name: String, caption: String, top: float, mode: String, scene: PackedScene):
	var button := Button.new()
	button.name = node_name
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	add_child(button)
	button.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	button.offset_left = -143
	button.offset_right = -43
	button.offset_top = top
	button.offset_bottom = top + 41
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#744184") if mode == "premium_shop" else Color("#94532f")
	style.border_color = Color("#e1b1ec")
	style.set_border_width_all(3)
	button.add_theme_stylebox_override("normal", style)
	button.pressed.connect(func():
		if UIManager.input_mode == mode:
			UIManager.close()
		elif not Client.changing_map and not DialogManager.is_showing and UIManager.input_mode in ["player", "premium_shop", "event_shop"]:
			UIManager.open(scene, self, mode)
	)


func _on_btn_system_pressed():

	Dbg.p("🔥 BTN SYSTEM CLICKED")

	if DialogManager.is_showing:
		DialogManager.force_close()

	if UIManager.current_ui != null and is_instance_valid(UIManager.current_ui):
		UIManager.close()

	var scene = preload("res://scn/UI/MenuSystem.tscn")
	UIManager.open(scene, self, "menu")

func _use_current_item():

	var slot = hotbar_slots[hotbar_index]

	if not slot.has_method("get_item"):
		return

	var item = slot.get_item()

	if item == null:
		Dbg.p("❌ NO ITEM TO USE")
		return

	var player = get_tree().get_first_node_in_group("local_player")

	if player == null:
		Dbg.p("❌ NO LOCAL PLAYER")
		return

	if player.has_method("get_interact_target") and player.get_interact_target() != null:
		return

	# gọi ra ngoài khối if
	ItemUseManager.use_item(player, item, hotbar_index)

	Dbg.p("🔥 USED ITEM:", item.name)

func refresh_hotbar():

	var data = []
	if SaveManager.player != null:
		data = SaveManager.player.hotbar

	for i in range(hotbar_slots.size()):
		var sd = data[i] if i < data.size() else null
		if sd == null:
			hotbar_slots[i].reset_slot()
		else:
			hotbar_slots[i].set_item(sd["item"], sd["amount"])

	_update_player_item()


var _farm_markers: Array[Node2D] = []
var _farm_notice: Label
var _farm_notice_seq := 0

func show_farm_notice(message: String):
	if not is_instance_valid(_farm_notice):
		_farm_notice = Label.new()
		_farm_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_farm_notice.add_theme_color_override("font_outline_color", Color.BLACK)
		_farm_notice.add_theme_constant_override("outline_size", 4)
		_farm_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		add_child(_farm_notice)
	_farm_notice.text = message
	_farm_notice.position = Vector2(0, get_viewport().get_visible_rect().size.y * 0.72)
	_farm_notice.size.x = get_viewport().get_visible_rect().size.x
	_farm_notice.show()
	_farm_notice_seq += 1
	var seq := _farm_notice_seq
	get_tree().create_timer(2.0).timeout.connect(func():
		if seq == _farm_notice_seq and is_instance_valid(_farm_notice):
			_farm_notice.hide()
	)

func _update_farm_preview():
	var scene = get_tree().current_scene
	var player = SceneManager.player
	var positions: Array[Vector2] = []
	var valid: Array[bool] = []
	if not Client.changing_map and FarmManager.active and is_instance_valid(player) and scene != null and UIManager.input_mode == "player" and not DialogManager.is_showing and not player.is_showing_item and hotbar_index < hotbar_slots.size():
		var item = hotbar_slots[hotbar_index].get_item()
		if item != null and item.is_seed():
			var base: Vector2 = (player.global_position / 16.0).floor() * 16.0
			for x in [-1, 0, 1]:
				for y in [-1, 0, 1]:
					var pos := base + Vector2(x, y) * 16
					var tile = FarmManager.get_tile(pos)
					positions.append(pos)
					valid.append(tile != null and not tile.has_seed and item.seasons.has(TimeManager.season) and ItemUseManager.can_farm_at(player, pos))
		elif item != null and item.is_tool() and item.tool_type in [ItemData.ToolType.HOE, ItemData.ToolType.WATERING_CAN, ItemData.ToolType.SICKLE]:
			var pos: Vector2 = ItemUseManager.get_front_position(player)
			var tile = FarmManager.get_tile(pos)
			positions.append(pos)
			match item.tool_type:
				ItemData.ToolType.HOE: valid.append(ItemUseManager.can_farm_at(player, pos) and tile == null)
				ItemData.ToolType.WATERING_CAN:
					var water_ok: bool = tile != null and not tile.is_watered
					if water_ok and tile.has_seed and tile.crop_data != null:
						water_ok = tile.growth_stage < tile.crop_data.crop_textures.size() - 2
					var state: Dictionary = Server.player_data.farm.get("tools", {}) if Server.player_data != null else {}
					valid.append(ItemUseManager.is_pond_target(player, pos) or (water_ok and int(state.get("water", 30)) > 0))
				ItemData.ToolType.SICKLE: valid.append(tile != null and tile.has_seed and tile.crop_data != null and tile.growth_stage >= tile.crop_data.crop_textures.size() - 2)
	while _farm_markers.size() > positions.size():
		var marker = _farm_markers.pop_back()
		if is_instance_valid(marker): marker.queue_free()
	for i in positions.size():
		if i >= _farm_markers.size(): _farm_markers.append(null)
		if not is_instance_valid(_farm_markers[i]):
			var marker = preload("res://scn/UI/FarmTarget.tscn").instantiate()
			scene.add_child(marker)
			marker.z_index = 5
			_farm_markers[i] = marker
		var marker = _farm_markers[i]
		marker.global_position = positions[i]
		marker.color = Color(0.4, 1, 0.3, 0.23) if valid[i] else Color(1, 0.25, 0.25, 0.23)
		marker.get_node("Border").default_color = Color(0.65, 1, 0.35, 0.9) if valid[i] else Color(1, 0.3, 0.3, 0.9)

func _exit_tree():
	for marker in _farm_markers:
		if is_instance_valid(marker): marker.queue_free()
