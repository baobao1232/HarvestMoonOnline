extends "res://scripts/UI/jeff_shop.gd"

const CATEGORIES := {
	"all": "Tất cả", "fashion": "Thời trang", "tools": "Công cụ",
	"farm": "Nông trại", "food": "Thực phẩm", "materials": "Nguyên liệu",
	"decor": "Trang trí", "pets": "Thú cưng", "other": "Khác",
}

var _category := "all"
var _item_title: Label


func _ready():
	_build()
	get_viewport().size_changed.connect(_queue_layout)
	_queue_layout()
	_load_catalog.call_deferred()


func _load_catalog():
	if UIManager.current_ui != self:
		return
	if Server.token.is_empty() or Server.player_data == null:
		_set_status("Cần đăng nhập để mở cửa hàng.", true)
		return
	_pending = "premium_list"
	_set_status("Đang tải mặt hàng…")
	Server.api(_pending, {}, _on_result.bind(_pending))


func _build():
	_board = PanelContainer.new()
	add_child(_board)
	var frame := _panel_style("#f4dbab", "#81502d")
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
	_label(header, "Cửa Hàng Pha Lê", 29).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var wallet := PanelContainer.new()
	wallet.add_theme_stylebox_override("panel", _panel_style("#62386f", "#492551"))
	header.add_child(wallet)
	_money = _label(wallet, "", 21)
	_money.add_theme_color_override("font_color", Color("#fff0ff"))
	_close_button = _button(header, "×", _close)
	_close_button.custom_minimum_size = Vector2(46, 40)
	_close_button.add_theme_stylebox_override("normal", _panel_style("#aa3d2d", "#66291e"))

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	column.add_child(body)
	var categories := VBoxContainer.new()
	categories.custom_minimum_size.x = 150
	body.add_child(categories)
	var group := ButtonGroup.new()
	for key in CATEGORIES:
		var tab := _button(categories, CATEGORIES[key], _select_category.bind(key))
		tab.toggle_mode = true
		tab.button_group = group
		tab.set_pressed_no_signal(key == _category)
		tab.add_theme_stylebox_override("pressed", _panel_style("#9d63aa", "#51265d"))

	var stock := PanelContainer.new()
	stock.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stock.add_theme_stylebox_override("panel", _panel_style("#ffeac4", "#bb814e"))
	body.add_child(stock)
	_list = ItemList.new()
	_list.max_columns = 4
	_list.same_column_width = true
	_list.fixed_column_width = 129
	_list.fixed_icon_size = Vector2i(78, 78)
	_list.icon_mode = ItemList.ICON_MODE_TOP
	_list.max_text_lines = 3
	_list.add_theme_color_override("font_color", Color("#492941"))
	_list.add_theme_color_override("font_selected_color", Color("#492941"))
	_list.add_theme_stylebox_override("panel", _panel_style("#fff0ce", "#b7804c"))
	_list.add_theme_stylebox_override("selected", _panel_style("#edcaed", "#a363ad"))
	var focus := _panel_style("#edcaed", "#6f3b7a")
	focus.set_border_width_all(4)
	_list.add_theme_stylebox_override("selected_focus", focus)
	stock.add_child(_list)
	_controls.append(_list)
	_list.item_selected.connect(_select)

	var details := VBoxContainer.new()
	details.custom_minimum_size.x = 305
	body.add_child(details)
	_item_title = _label(details, "", 22)
	_item_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_icon = TextureRect.new()
	_icon.custom_minimum_size.y = 130
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	details.add_child(_icon)
	_details = _label(details, "", 17)
	_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_details.max_lines_visible = 7
	_details.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_details.custom_minimum_size.y = 120
	_action = _button(details, "Mua", _submit)
	_action.add_theme_stylebox_override("normal", _panel_style("#744184", "#51265d"))
	_status = _label(details, "", 16)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.max_lines_visible = 2
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_list.grab_focus()
	_show_details()


func _select_category(key: String):
	_category = key
	_index = 0
	_refresh()


func _default_category(item: ItemData) -> String:
	match item.type:
		ItemData.ItemType.EQUIPMENT: return "fashion"
		ItemData.ItemType.TOOL: return "tools"
		ItemData.ItemType.SEED: return "farm"
		ItemData.ItemType.CONSUMABLE: return "food"
		ItemData.ItemType.MATERIAL: return "materials"
		_: return "other"


func _refresh():
	_list.clear()
	_entries.clear()
	for id in _catalog:
		var item: ItemData = ItemDb.items.get(id)
		if item == null:
			continue
		var offer = _catalog[id]
		var price := int(offer.get("price", 0)) if offer is Dictionary else int(offer)
		var category := str(offer.get("category", "")) if offer is Dictionary else ""
		if category == "all" or not CATEGORIES.has(category):
			category = _default_category(item)
		if price <= 0 or (_category != "all" and category != _category):
			continue
		_entries.append({"id": id, "item": item, "price": price})
		_list.add_item("%s\n%d pha lê" % [item.name, price], item.icon)
	_index = clampi(_index, 0, maxi(0, _entries.size() - 1))
	if not _entries.is_empty():
		_list.select(_index)
		_list.ensure_current_is_visible()
	_show_details()


func _show_details():
	var data = Server.player_data
	_money.text = "%d pha lê" % data.crystals if data != null else "— pha lê"
	_action.disabled = _entries.is_empty() or not _pending.is_empty()
	if _entries.is_empty():
		_item_title.text = "Chưa có mặt hàng" if not _catalog.is_empty() else ""
		_action.text = "Mua"
		_icon.texture = null
		_details.text = ""
		return
	var entry := _entries[_index]
	_item_title.text = entry.item.name
	_icon.texture = entry.item.icon
	_details.text = entry.item.description
	_action.text = "Mua · %d pha lê" % entry.price


func _submit():
	if _action.disabled or Server.player_data == null or Server.token.is_empty():
		return
	var entry := _entries[_index]
	if Server.player_data.crystals < entry.price:
		_set_status("Thiếu %d pha lê." % (entry.price - Server.player_data.crystals), true)
		return
	_pending = "premium_buy"
	_set_status("Đang mua…")
	_show_details()
	Server.api(_pending, {"item": entry.id}, _on_result.bind(_pending))


func _on_result(result: Dictionary, action: String):
	if UIManager.current_ui != self:
		return
	_pending = ""
	if result.get("ok", false):
		_catalog = result.get("catalog", {})
		_set_status("Đã mua và nhận vật phẩm." if action == "premium_buy" else "")
	else:
		_set_status(result.get("msg", "Không thể truy cập cửa hàng."), true)
	_refresh()


func _move_focus(selected: Control, direction: Vector2):
	if selected == _list and not _entries.is_empty():
		var next := _index + (int(signf(direction.x)) if direction.x != 0 else 4 * int(signf(direction.y)))
		if next >= 0 and next < _entries.size() and (direction.x == 0 or next / 4 == _index / 4):
			_select(next)
			_list.select(next)
			_list.ensure_current_is_visible()
			return
		if direction.y < 0:
			_close_button.grab_focus()
			return
		if direction.x >= 0 and not _action.disabled:
			_action.grab_focus()
			return
	super._move_focus(selected, direction)
