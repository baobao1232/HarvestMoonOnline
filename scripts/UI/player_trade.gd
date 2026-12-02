extends Control

@onready var _selector: NinePatchRect = $Selector

var _board: PanelContainer
var _rows: VBoxContainer
var _status: Label
var _state := {}
var _peer := 0
var _ignore_action := true
var _picker: PanelContainer
var _previous_controls: Array[Control] = []
var _offer_buttons: Array[Button] = []
var _cell := 0
var _source := -1
var _quantity: SpinBox
var _pending_refresh := false
var _focused := 0
var _direction := Vector2.ZERO
var _controls: Array[Control] = []


func _ready():
	_board = PanelContainer.new()
	add_child(_board)
	move_child(_board, 0)
	_board.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_board.position -= Vector2(420, 260)
	_board.size = Vector2(840, 520)
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color("#f2d7a4") if $BoardArt.texture == null else Color.TRANSPARENT
	frame.border_color = Color("#87502b") if $BoardArt.texture == null else Color.TRANSPARENT
	frame.set_border_width_all(7)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		frame.set_content_margin(side, 20)
	_board.add_theme_stylebox_override("panel", frame)
	# Put editable art behind content, and hide it for the interaction popup.
	move_child($BoardArt, 0)
	if $BoardArt.texture != null:
		frame.bg_color = Color.TRANSPARENT
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 11)
	_board.add_child(_rows)
	get_viewport().size_changed.connect(_layout_trade)
	Net.trade_message.connect(receive)
	Net.room_view_cleared.connect(_on_room_cleared)


func _exit_tree():
	if _state.has("id") and not _state.has("message") and not _state.get("committing", false):
		_send("cancel")


func _on_room_cleared():
	if UIManager.current_ui == self:
		UIManager.close()


func open_interaction(peer: int):
	_peer = peer
	var person: Dictionary = Client.remote_data.get(peer, {})
	_begin(str(person.get("name", "Người chơi")), false)
	for label in ["Xem thông tin", "Kết bạn", "Giao dịch", "Báo cáo"]:
		var button := _button(_rows, label, _invite if label == "Giao dịch" else Callable())
		button.disabled = label != "Giao dịch"
	_button(_rows, "Đóng", UIManager.close)
	_focus(0)


func _invite():
	Net.send_trade("invite", {"peer": _peer})


func receive(kind: String, message: Dictionary):
	if UIManager.current_ui != self:
		return
	if kind == "error":
		if is_instance_valid(_status):
			_status.text = message.message
		return
	if kind == "end" and message.get("id") != _state.get("id"):
		return
	_state = message
	if kind == "active" and is_instance_valid(_picker) and not message.committing:
		_pending_refresh = true
		return
	_pending_refresh = false
	match kind:
		"invite":
			_begin("%s mời bạn trao đổi" % message.name, false)
			_button(_rows, "Chấp nhận", _send.bind("accept"))
			_button(_rows, "Từ chối", _send.bind("cancel"))
		"waiting":
			_begin("Đang chờ %s" % message.name, false)
			_button(_rows, "Hủy lời mời", _send.bind("cancel"))
		"active":
			_show_trade()
		"end":
			_begin(str(message.message), false)
			_button(_rows, "Đóng", UIManager.close)
	_focus(0)


var _large_board := false


func _layout_trade():
	var viewport := get_viewport_rect().size
	if _large_board:
		var frame := UIManager.menu_frame(viewport)
		_board.size = Vector2(840, 520)
		_board.scale = frame.size / _board.size
		_board.position = frame.position
		$BoardArt.position = frame.position
		$BoardArt.size = frame.size
	else:
		_board.scale = Vector2.ONE
		_board.size = Vector2(440, 370)
		_board.position = (viewport - _board.size) * 0.5


func _begin(title: String, large: bool):
	_ignore_action = true
	_close_picker()
	_offer_buttons.clear()
	_controls.clear()
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	_large_board = large
	_layout_trade()
	$BoardArt.visible = large and $BoardArt.texture != null
	var frame := _board.get_theme_stylebox("panel") as StyleBoxFlat
	frame.bg_color = Color.TRANSPARENT if $BoardArt.visible else Color("#f2d7a4")
	frame.border_color = Color.TRANSPARENT if $BoardArt.visible else Color("#87502b")
	var heading := _label(_rows, title, 29)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status = _label(_rows, "", 16)


func _show_trade():
	_begin("Trao đổi", true)
	var sides := HBoxContainer.new()
	sides.add_theme_constant_override("separation", 24)
	_rows.add_child(sides)
	var logged = SaveManager.player
	_offer_panel(sides, logged.name if is_instance_valid(logged) else "Bạn", _state.mine, _state.my_ready, SceneManager.player, true)
	_offer_panel(sides, _state.name, _state.theirs, _state.their_ready, Client.other_players.get(_state.get("peer", 0)), false)

	var committing: bool = _state.committing
	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	_rows.add_child(actions)
	_button(actions, "Chốt giao dịch", _send.bind("confirm")).disabled = committing or _state.my_ready
	_button(actions, "Hủy", _send.bind("cancel")).disabled = committing
	if committing:
		_status.text = "Đang xử lý giao dịch…"
	else:
		_status.text = "Đổi vật phẩm sẽ hủy xác nhận của cả hai bên."


func _offer_panel(parent: Control, person: String, offer: Dictionary, confirmed: bool, character, own: bool):
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var paper := StyleBoxFlat.new()
	paper.bg_color = Color("#fff0cc")
	paper.border_color = Color("#ac7446")
	paper.set_border_width_all(2)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		paper.set_content_margin(side, 12)
	panel.add_theme_stylebox_override("panel", paper)
	parent.add_child(panel)
	var stack := VBoxContainer.new()
	panel.add_child(stack)
	var header := HBoxContainer.new()
	stack.add_child(header)
	var portrait := TextureRect.new()
	portrait.custom_minimum_size = Vector2(54, 54)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	header.add_child(portrait)
	portrait.texture = _portrait(character)
	_label(header, person, 23)
	var grid := GridContainer.new()
	grid.columns = 5
	stack.add_child(grid)
	var cells := {}
	for source in offer:
		cells[offer[source].cell] = offer[source]
	for i in 10:
		var row: Dictionary = cells.get(i, {})
		var tile := Button.new()
		tile.custom_minimum_size = Vector2(60, 60)
		tile.add_theme_stylebox_override("normal", paper)
		tile.add_theme_stylebox_override("disabled", paper)
		tile.disabled = not own or _state.committing
		grid.add_child(tile)
		if own:
			_controls.append(tile)
			_offer_buttons.append(tile)
			tile.pressed.connect(_open_picker.bind(i))
		if row.is_empty():
			continue
		var item: ItemData = ItemDb.items.get(row.id)
		tile.icon = item.icon if item != null else null
		tile.expand_icon = true
		tile.add_theme_constant_override("icon_max_width", 43)
		var quantity := _label(tile, "×%d" % row.amount, 14)
		quantity.position = Vector2(6, 39)
		quantity.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.tooltip_text = item.name if item != null else str(row.id)
	_label(stack, "Đã chốt" if confirmed else "Đang chọn", 17)


func _portrait(character) -> Texture2D:
	if not is_instance_valid(character):
		return null
	var sprite := character.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if sprite == null or sprite.sprite_frames == null or not sprite.sprite_frames.has_animation(&"idle_down"):
		return null
	var frame := sprite.sprite_frames.get_frame_texture(&"idle_down", 0)
	if frame == null:
		return null
	var atlas_image := frame.get_image()
	if atlas_image == null:
		return null
	var bounds := atlas_image.get_used_rect()
	bounds.size.y = ceili(bounds.size.y * 0.66)
	return ImageTexture.create_from_image(atlas_image.get_region(bounds)) if bounds.has_area() else null


func _label(parent: Control, value: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_color_override("font_color", Color("#442414"))
	label.add_theme_font_size_override("font_size", font_size)
	parent.add_child(label)
	return label


func _button(parent: Control, value: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = value
	button.custom_minimum_size = Vector2(94, 42)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#a46b39")
	style.border_color = Color("#60391f")
	style.set_border_width_all(2)
	button.add_theme_stylebox_override("normal", style)
	parent.add_child(button)
	_controls.append(button)
	if callback.is_valid():
		button.pressed.connect(callback)
	return button


func _send(action: String):
	Net.send_trade(action, {"id": _state.id, "revision": _state.get("revision", -1)})


func _focus(step: int):
	for i in _controls.size():
		_focused = posmod(_focused + step, _controls.size())
		var node := _controls[_focused]
		if not node is BaseButton or not node.disabled:
			node.grab_focus()
			return
		if step == 0:
			step = 1


func _open_picker(cell: int):
	if is_instance_valid(_picker):
		return
	_cell = cell
	_source = -1
	_previous_controls.assign(_controls)
	_controls.clear()
	_picker = PanelContainer.new()
	_picker.z_index = 5
	add_child(_picker)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#f2d7a4")
	style.border_color = Color("#87502b")
	style.set_border_width_all(4)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, 14)
	_picker.add_theme_stylebox_override("panel", style)
	var content := VBoxContainer.new()
	_picker.add_child(content)
	var title := _label(content, "Chọn vật phẩm trong túi", 23)
	var grid := GridContainer.new()
	grid.columns = 5
	content.add_child(grid)
	var bag: Array = InventoryManager.slots
	for index in bag.size():
		var data = bag[index]
		var tile := _button(grid, "" if data == null else str(data.amount), Callable())
		tile.custom_minimum_size = Vector2(75, 46)
		tile.disabled = data == null
		if data == null:
			continue
		tile.icon = data.item.icon
		tile.expand_icon = true
		tile.add_theme_constant_override("icon_max_width", 30)
		tile.tooltip_text = data.item.name
		tile.pressed.connect(func():
			_source = index
			title.text = data.item.name
			_quantity.max_value = data.amount
			_quantity.value = 1
			if data.amount > 1:
				_quantity.get_line_edit().grab_focus()
			else:
				_submit_item()
		)
	var amounts := HBoxContainer.new()
	content.add_child(amounts)
	_label(amounts, "Số lượng", 16)
	_quantity = SpinBox.new()
	_quantity.min_value = 1
	_quantity.max_value = 1
	_quantity.get_line_edit().editable = false
	amounts.add_child(_quantity)
	_controls.append(_quantity.get_line_edit())
	_button(amounts, "Đặt đồ", _submit_item)
	var actions := HBoxContainer.new()
	content.add_child(actions)
	var remove := _button(actions, "Gỡ vật phẩm", _remove_offer)
	remove.disabled = true
	for row in _state.mine.values():
		if row.cell == cell:
			remove.disabled = false
			break
	_button(actions, "Quay lại", _close_picker)
	_picker.position = (get_viewport_rect().size - _picker.get_combined_minimum_size()) * 0.5
	_ignore_action = true
	_focused = 0
	_focus(0)


func _close_picker():
	if not is_instance_valid(_picker):
		return
	remove_child(_picker)
	_picker.queue_free()
	_picker = null
	_controls.assign(_previous_controls)
	_previous_controls.clear()
	_focused = _cell
	if _pending_refresh:
		_pending_refresh = false
		_show_trade()
	_focus(0)


func _submit_item():
	if _source < 0:
		return
	var data = InventoryManager.slots[_source]
	if data == null or _quantity.value > data.amount:
		return
	Net.send_trade("offer", {"id": _state.id, "slot": _source, "cell": _cell, "item": data.item.id, "amount": int(_quantity.value)})
	_close_picker()


func _remove_offer():
	for source in _state.mine:
		if _state.mine[source].cell == _cell:
			Net.send_trade("offer", {"id": _state.id, "slot": int(source), "cell": _cell, "amount": 0})
			_close_picker()
			return


func _move_focus(direction: Vector2):
	var selected := get_viewport().gui_get_focus_owner()
	if is_instance_valid(_picker) and selected == _quantity.get_line_edit() and direction.x != 0 and direction.y == 0:
		_quantity.value += signf(direction.x)
		return
	if selected == null or not _controls.has(selected):
		_focus(0)
		return
	var axis := Vector2(signf(direction.x), 0) if absf(direction.x) >= absf(direction.y) else Vector2(0, signf(direction.y))
	var best := INF
	var next: Control
	for target in _controls:
		if target == selected or (target is BaseButton and target.disabled):
			continue
		var offset := target.get_global_rect().get_center() - selected.get_global_rect().get_center()
		var forward := offset.dot(axis)
		if forward <= 4:
			continue
		var score := forward + absf(offset.cross(axis)) * 4
		if score < best:
			best = score
			next = target
	if next != null:
		_focused = _controls.find(next)
		next.grab_focus()


func _update_selector():
	var selected := get_viewport().gui_get_focus_owner()
	_selector.visible = selected != null and _controls.has(selected) and selected.is_visible_in_tree()
	if not _selector.visible:
		return
	var bounds := selected.get_global_rect().grow(2)
	_selector.global_position = bounds.position
	_selector.size = get_global_transform().basis_xform_inv(bounds.size) / _selector.scale


func _process(_delta):
	if UIManager.current_ui != self:
		return
	if _ignore_action and not Input.is_action_pressed("interact"):
		_ignore_action = false
	var pad = get_tree().get_first_node_in_group("dpad")
	var direction: Vector2 = pad.direction if is_instance_valid(pad) else Vector2.ZERO
	if direction != Vector2.ZERO and direction != _direction and not _controls.is_empty():
		_move_focus(direction)
	_direction = direction
	if Input.is_action_just_pressed("interactx"):
		if is_instance_valid(_picker):
			_close_picker()
		elif _state.has("id") and not _state.has("message"):
			if not _state.get("committing", false):
				_send("cancel")
		else:
			UIManager.close()
	elif not _ignore_action and Input.is_action_just_pressed("interact"):
		var selected := get_viewport().gui_get_focus_owner()
		if is_instance_valid(_picker) and selected == _quantity.get_line_edit():
			_submit_item()
		elif selected is BaseButton and not selected.disabled and _controls.has(selected):
			selected.pressed.emit()
	_update_selector()
