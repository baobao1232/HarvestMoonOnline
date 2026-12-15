extends "res://scripts/UI/jeff_shop.gd"


const COLUMNS := 4
const SECTIONS := ["Mua vật nuôi", "Thức ăn", "Chuồng trại", "Vật phẩm khác"]
const FILTER_LABELS := ["Tất cả", "Tiền G", "Pha lê"]
const CURRENCIES := ["", "gold", "crystal"]
const CURRENCY_NAMES := {"gold": "G", "crystal": "pha lê"}

@export var portrait_background: Texture2D
@export var preview_background: Texture2D

var _section := 0
var _currency_filter := 0
var _empty: Label
var _animal_title: Label
var _quantity_label: Label
var _amount_buttons: Array[Button] = []

var _animal_name_input: LineEdit
var _buy_key: String = ""
var _buy_waiting: bool = false
var _description_scroll: ScrollContainer


func _ready():
	_build()
	Net.livestock_buy_result.connect(_livestock_result)
	Net.room_view_cleared.connect(_close)
	Net.connection_lost.connect(_close)
	if not Net.livestock_order.is_empty():
		_set_status("Có giao dịch chưa rõ kết quả. Chọn lại cùng mặt hàng và tên để thử lại.",true)
	get_viewport().size_changed.connect(_queue_layout)
	_queue_layout()


func _portrait_texture() -> Texture2D:
	return _sprite_cutout(preload("res://Assest/Npc/Lillia.png"), Rect2i(8, 8, 72, 80))


func _sprite_cutout(sheet: Texture2D, region: Rect2i) -> Texture2D:
	var sprite := sheet.get_image().get_region(region)
	sprite.convert(Image.FORMAT_RGBA8)
	var background := sprite.get_pixel(0, 0)
	for y in sprite.get_height():
		for x in sprite.get_width():
			if sprite.get_pixel(x, y).is_equal_approx(background):
				sprite.set_pixel(x, y, Color.TRANSPARENT)
	var used := sprite.get_used_rect()
	return ImageTexture.create_from_image(sprite.get_region(used) if used.has_area() else sprite)


func _shopkeeper() -> String:
	return "Lilla"


func _shop_title() -> String:
	return "Cửa Hàng Gia Cầm"


func _catalog_entries() -> Array:
	var result: Array = []
	var catalog: Dictionary = Net.livestock_catalog()
	var group: Variant = catalog.get(_shopkeeper(),{})
	if not group is Dictionary: return result
	for id in group:
		var raw: Variant = group[id]
		if not raw is Dictionary: continue
		var row: Dictionary = raw.duplicate(true)
		row["id"] = str(id)
		if bool(row.get("enabled", true)) and int(row.get("price",0)) > 0: result.append(row)
	return result


func _build():
	_board = PanelContainer.new()
	add_child(_board)
	var frame := _panel_style("#f4dbab", "#8b5030")
	frame.set_border_width_all(6)
	if $BoardArt.texture != null:
		frame.bg_color = Color.TRANSPARENT
		frame.border_color = Color.TRANSPARENT
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		frame.set_content_margin(side, 18)
	_board.add_theme_stylebox_override("panel", frame)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	_board.add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	var heading := PanelContainer.new()
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_theme_stylebox_override("panel", _panel_style("#9f582e", "#693c24"))
	header.add_child(heading)
	var title := _label(heading, _shop_title(), 29)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", Color("#fff0cd"))
	var purse := PanelContainer.new()
	purse.custom_minimum_size.x = 188
	purse.add_theme_stylebox_override("panel", _panel_style("#713f29", "#4b281b"))
	header.add_child(purse)
	_money = _label(purse, "", 20)
	_money.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_money.add_theme_color_override("font_color", Color("#fff0cd"))
	_close_button = _button(header, "×", _close)
	_close_button.custom_minimum_size = Vector2(46, 40)
	_close_button.add_theme_font_size_override("font_size", 26)
	_close_button.add_theme_stylebox_override("normal", _panel_style("#aa3d2d", "#66291e"))

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	column.add_child(body)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var sidebar := _column_panel(body, 214)
	var portrait := _picture(sidebar, portrait_background, 185)
	portrait.texture = _portrait_texture()
	var nameplate := _label(sidebar, _shopkeeper(), 24)
	nameplate.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var intro := _label(sidebar, "Cháu muốn nuôi con nào?", 17)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_add_tabs(sidebar, SECTIONS, _set_section)

	var catalog := _column_panel(body, 494)
	catalog.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var filters := HBoxContainer.new()
	catalog.add_child(filters)
	_add_tabs(filters, FILTER_LABELS, _set_currency_filter)
	_empty = _label(catalog, "", 17)
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.max_columns = COLUMNS
	_list.same_column_width = true
	_list.fixed_column_width = 107
	_list.fixed_icon_size = Vector2i(96, 90)
	_list.icon_mode = ItemList.ICON_MODE_TOP
	_list.max_text_lines = 3
	_list.add_theme_constant_override("h_separation", 6)
	_list.add_theme_constant_override("v_separation", 9)
	_list.add_theme_color_override("font_color", Color("#472b18"))
	_list.add_theme_color_override("font_selected_color", Color("#472b18"))
	_list.add_theme_stylebox_override("panel", _panel_style("#ffedc8", "#bc884f"))
	var selected := _panel_style("#ffd257", "#8c5016")
	selected.set_border_width_all(4)
	_list.add_theme_stylebox_override("selected", selected)
	var selected_focus := selected.duplicate() as StyleBoxFlat
	selected_focus.border_color = Color("#176e5d")
	_list.add_theme_stylebox_override("selected_focus", selected_focus)
	catalog.add_child(_list)
	_controls.append(_list)
	_list.item_selected.connect(_select)

	var details := _column_panel(body, 330)
	var plaque := PanelContainer.new()
	plaque.add_theme_stylebox_override("panel", _panel_style("#9f582e", "#693c24"))
	details.add_child(plaque)
	_animal_title = _label(plaque, "", 23)
	_animal_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_animal_title.add_theme_color_override("font_color", Color("#fff0cd"))
	_icon = _picture(details, preview_background, 160)
	_description_scroll = ScrollContainer.new()
	_description_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_description_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_description_scroll.custom_minimum_size.y = 64
	_description_scroll.focus_mode = Control.FOCUS_ALL
	details.add_child(_description_scroll)
	_controls.append(_description_scroll)
	_details = _label(_description_scroll, "", 17)
	_details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_animal_name_input = LineEdit.new()
	_animal_name_input.placeholder_text = "Tên vật nuôi (bắt buộc)"
	_animal_name_input.max_length = 30
	details.add_child(_animal_name_input)
	_controls.append(_animal_name_input)
	var amounts := HBoxContainer.new()
	details.add_child(amounts)
	_label(amounts, "Số lượng", 17).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_amount_buttons.append(_button(amounts, "−", _change_amount.bind(-1)))
	_quantity_label = _label(amounts, "1", 18)
	_quantity_label.custom_minimum_size.x = 30
	_quantity_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_amount_buttons.append(_button(amounts, "+", _change_amount.bind(1)))
	amounts.hide() # Each animal has its own name and purchase key.
	_action = _button(details, "Mua", _submit)
	_action.add_theme_stylebox_override("normal", _panel_style("#587e2b", "#354d1a"))
	_action.add_theme_stylebox_override("hover", _panel_style("#6e9637", "#354d1a"))
	_status = _label(details, "", 15)
	_status.custom_minimum_size.y = 42
	_status.max_lines_visible = 2
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_refresh_catalog()
	_list.grab_focus()


func _column_panel(parent: Control, width: float) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = width
	panel.add_theme_stylebox_override("panel", _panel_style("#ffe6b6", "#ae7443"))
	parent.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	panel.add_child(column)
	return column


func _picture(parent: Control, background: Texture2D, height: float) -> TextureRect:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.y = height
	panel.add_theme_stylebox_override("panel", _panel_style("#efc78e", "#bd884e"))
	parent.add_child(panel)
	if background != null:
		var art := TextureRect.new()
		art.texture = background
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(art)
	var actor := TextureRect.new()
	actor.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	actor.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	actor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(actor)
	return actor


func _add_tabs(parent: Container, labels: Array, select_tab: Callable):
	var group := ButtonGroup.new()
	for index in labels.size():
		var button := _button(parent, labels[index], select_tab.bind(index))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.toggle_mode = true
		button.button_group = group
		button.set_pressed_no_signal(index == 0)
		button.add_theme_stylebox_override("pressed", _panel_style("#e2a73e", "#94551f"))


func _set_section(index: int):
	_section = index
	_refresh_catalog()


func _set_currency_filter(index: int):
	_currency_filter = index
	_refresh_catalog()


func _refresh_catalog():
	_entries.clear()
	_list.clear()
	_index = 0
	_amount = 1
	if _section == 0:
		for animal in _catalog_entries():
			var currency: String = animal.get("currency", "gold")
			if _currency_filter != 0 and currency != CURRENCIES[_currency_filter]:
				continue
			var icon := _catalog_icon(animal)
			_entries.append({"name": animal.name, "price": animal.price, "description": animal.description,
				"currency": currency, "icon": icon, "max": 1, "id": animal.id})
			_list.add_item("%s\n%d %s" % [animal.name, animal.price, CURRENCY_NAMES[currency]], _card_icon(icon))
	_empty.visible = _entries.is_empty()
	_empty.text = "Chưa có mặt hàng bán bằng pha lê." if _section == 0 and _currency_filter == 2 else "Chưa có mặt hàng trong mục này."
	if not _entries.is_empty():
		_list.select(0)
	if get_viewport().gui_get_focus_owner() == null:
		_list.grab_focus()
	_set_status("Đặt tên rồi mua vật nuôi.")
	_show_details()


func _catalog_icon(animal: Dictionary) -> Texture2D:
	var scene_icon: Texture2D = preload("res://scripts/Animals/livestock_shop_catalog.gd").scene_icon(str(animal.get("scene", "")))
	if scene_icon != null: return scene_icon
	var path: String = str(animal.get("icon", ""))
	if ResourceLoader.exists(path, "Texture2D"):
		var texture := load(path) as Texture2D
		var region: Variant = animal.get("region", [])
		if texture != null and region is Array and region.size() == 4:
			var r := Rect2i(int(region[0]),int(region[1]),int(region[2]),int(region[3]))
			if r.size.x > 0 and r.size.y > 0 and Rect2i(Vector2i.ZERO,Vector2i(texture.get_size())).encloses(r): return _sprite_cutout(texture,r)
		if texture != null: return texture
	var image := Image.create_empty(32,32,false,Image.FORMAT_RGBA8)
	image.fill(Color("#c9ad77"))
	return ImageTexture.create_from_image(image)


func _card_icon(texture: Texture2D) -> Texture2D:
	var sprite := texture.get_image().duplicate() as Image
	var canvas_size := _list.fixed_icon_size
	var factor := minf(float(canvas_size.x - 8) / sprite.get_width(), float(canvas_size.y - 8) / sprite.get_height())
	var drawn_size := Vector2i(Vector2(sprite.get_size()) * factor)
	sprite.resize(drawn_size.x, drawn_size.y, Image.INTERPOLATE_NEAREST)
	var canvas := Image.create_empty(canvas_size.x, canvas_size.y, false, Image.FORMAT_RGBA8)
	canvas.blit_rect(sprite, Rect2i(Vector2i.ZERO, drawn_size), (canvas_size - drawn_size) / 2)
	return ImageTexture.create_from_image(canvas)


func _show_details():
	_money.text = "%d G" % maxi(0,_wallet())
	_quantity_label.text = str(_amount)
	_action.disabled = _entries.is_empty() or _buy_waiting
	for button in _amount_buttons:
		button.disabled = true
	if _entries.is_empty():
		_animal_title.text = "Chi tiết vật nuôi"
		_icon.texture = null
		_details.text = ""
		_action.text = "Mua"
		return
	var animal := _entries[_index]
	var total: int = animal.price * _amount
	_animal_title.text = animal.name
	_icon.texture = animal.icon
	_details.text = animal.description
	_action.text = "Mua  ·  %d %s" % [total, CURRENCY_NAMES[animal.currency]]


func _submit():
	if _entries.is_empty() or _buy_waiting: return
	var animal: Dictionary = _entries[_index]
	var chosen: String = _animal_name_input.text.strip_edges()
	if chosen.is_empty() or chosen.to_utf8_buffer().size() > 100:
		_set_status("Nhập tên vật nuôi hợp lệ.",true)
		return
	if not Net.online:
		_set_status("Chưa kết nối server.",true)
		return
	var order: Dictionary = {"shop":_shopkeeper(),"item":animal.id,"name":chosen,"price":int(animal.price)}
	if not Net.livestock_order.is_empty():
		for field in order:
			if Net.livestock_order.get(field) != order[field]:
				_set_status("Hãy thử lại giao dịch cũ với đúng vật nuôi và tên trước.",true)
				return
		order["key"] = Net.livestock_order.key
	else:
		order["key"] = Crypto.new().generate_random_bytes(16).hex_encode()
		Net.livestock_order = order.duplicate(true)
	_buy_key = str(order.key)
	_buy_waiting = true
	_set_status("Đang mua...")
	_show_details()
	Net.request_livestock_buy(order)
	get_tree().create_timer(15.0).timeout.connect(_livestock_timeout.bind(_buy_key))

func _livestock_timeout(key: String) -> void:
	if _buy_waiting and _buy_key == key:
		_buy_waiting = false
		_set_status("Chưa rõ kết quả. Bấm mua lại cùng tên để kiểm tra.",true)
		_show_details()

func _livestock_result(key: String, result: Dictionary) -> void:
	if key != _buy_key: return
	_buy_waiting = false
	_set_status("Đã mua vật nuôi. Hãy về trang trại." if result.get("ok",false) else str(result.get("msg","Chưa rõ kết quả.")),not bool(result.get("ok",false)))
	_show_details()

func _process(_delta):
	if UIManager.current_ui != self: return
	if not Input.is_action_pressed("interact"): _armed = true
	var selected := get_viewport().gui_get_focus_owner()
	if selected == _animal_name_input: return
	var pad = get_tree().get_first_node_in_group("dpad")
	var direction: Vector2 = pad.direction if is_instance_valid(pad) else Vector2.ZERO
	if direction != Vector2.ZERO and direction != _direction: _move_focus(selected,direction)
	_direction = direction
	if Input.is_action_just_pressed("interactx"): _close()
	elif _armed and Input.is_action_just_pressed("interact"):
		if selected == _list and not _action.disabled: _animal_name_input.grab_focus()
		elif selected is Button and not selected.disabled: selected.pressed.emit()


func _select(index: int):
	_description_scroll.scroll_vertical = 0
	super._select(index)


func _move_focus(selected: Control, direction: Vector2):
	if selected == _description_scroll and direction.x == 0:
		var before := _description_scroll.scroll_vertical
		_description_scroll.scroll_vertical += int(signf(direction.y)) * 40
		if _description_scroll.scroll_vertical != before:
			return
	if selected == _list:
		var next := _index + (int(signf(direction.x)) if direction.x != 0 else COLUMNS * int(signf(direction.y)))
		var same_row := direction.x == 0 or floori(float(next) / COLUMNS) == floori(float(_index) / COLUMNS)
		if same_row and next >= 0 and next < _entries.size():
			_select(next)
			_list.select(next)
			_list.ensure_current_is_visible()
			return
		if direction.x > 0:
			_description_scroll.grab_focus()
		elif direction.y > 0 and not _action.disabled:
			_action.grab_focus()
		else:
			super._move_focus(selected, direction)
		return
	super._move_focus(selected, direction)
