extends "res://scripts/UI/jeff_shop.gd"

const CATEGORIES := ["Tất cả", "Công cụ", "Nông trại", "Chăn nuôi", "Nấu ăn", "Nội thất", "Trang trí", "Khác"]
const RECIPES := {
	"turnip_seed": {"category": "Nông trại", "ingredients": {"cucai": 1},
		"output": "cucai_s", "amount": 2},
}

var _query := ""


func _ready():
	_build()
	get_viewport().size_changed.connect(_queue_layout)
	_board.minimum_size_changed.connect(_queue_layout)
	_queue_layout()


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
	column.add_theme_constant_override("separation", 10)
	_board.add_child(column)
	var title := _label(column, "Chế tạo", 29)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	column.add_child(body)
	var sidebar := VBoxContainer.new()
	sidebar.custom_minimum_size.x = 150
	body.add_child(sidebar)
	var filters := ButtonGroup.new()
	for index in CATEGORIES.size():
		var button := _button(sidebar, CATEGORIES[index], _set_filter.bind(index))
		button.toggle_mode = true
		button.button_group = filters
		button.set_pressed_no_signal(index == 0)

	var center := VBoxContainer.new()
	body.add_child(center)
	var search := LineEdit.new()
	search.placeholder_text = "Tìm công thức…"
	center.add_child(search)
	_controls.append(search)
	search.text_changed.connect(_search_changed)
	_list = ItemList.new()
	_list.custom_minimum_size = Vector2(335, 270)
	_list.max_columns = 3
	_list.same_column_width = true
	_list.icon_mode = ItemList.ICON_MODE_TOP
	_list.fixed_icon_size = Vector2i(36, 36)
	_list.fixed_column_width = 98
	_list.max_text_lines = 2
	_list.add_theme_color_override("font_color", Color("#472b18"))
	_list.add_theme_color_override("font_selected_color", Color("#472b18"))
	_list.add_theme_stylebox_override("panel", _panel_style("#fff0ce", "#b7804c"))
	_list.add_theme_stylebox_override("selected", _panel_style("#ffd477", "#dca34a"))
	_list.add_theme_stylebox_override("selected_focus", _panel_style("#ffd477", "#188b79"))
	center.add_child(_list)
	_controls.append(_list)
	_list.item_selected.connect(_select)

	var details := VBoxContainer.new()
	details.custom_minimum_size.x = 340
	body.add_child(details)
	_icon = TextureRect.new()
	_icon.custom_minimum_size.y = 52
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	details.add_child(_icon)
	_details = _label(details, "", 17)
	_details.custom_minimum_size = Vector2(340, 122)
	_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var amounts := HBoxContainer.new()
	details.add_child(amounts)
	_button(amounts, "−", _change_amount.bind(-1))
	_button(amounts, "+", _change_amount.bind(1))
	_action = _button(details, "Chế tạo", _submit)
	_status = _label(details, "", 15)
	_status.custom_minimum_size = Vector2(340, 42)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(footer)
	_close_button = _button(footer, "Về túi đồ", _close)
	_close_button.custom_minimum_size.x = 124
	_refresh()
	_list.grab_focus()


func _search_changed(query: String):
	_query = query.strip_edges().to_lower()
	_index = 0
	_amount = 1
	_refresh()


func _refresh():
	_entries.clear()
	_list.clear()
	for key in RECIPES:
		var recipe: Dictionary = RECIPES[key]
		var item: ItemData = ItemDb.items.get(recipe.output)
		if item == null or (_filter > 0 and recipe.category != CATEGORIES[_filter]):
			continue
		if not _query.is_empty() and not item.name.to_lower().contains(_query):
			continue
		_entries.append({"key": key, "recipe": recipe, "item": item, "max": 99})
		_list.add_item(item.name, item.icon)
	_index = clampi(_index, 0, maxi(0, _entries.size() - 1))
	if not _entries.is_empty():
		_list.select(_index)
		_list.ensure_current_is_visible()
	_show_details()


func _bag_count(id: String) -> int:
	var count := 0
	for slot in InventoryManager.slots:
		if slot != null and slot.item.id == id:
			count += slot.amount
	return count


func _show_details():
	_action.disabled = _entries.is_empty() or not _pending.is_empty()
	if _entries.is_empty():
		_icon.texture = null
		_details.text = "Chưa có công thức phù hợp."
		return
	var entry := _entries[_index]
	_icon.texture = entry.item.icon
	var lines := PackedStringArray(["%s ×%d" % [entry.item.name, entry.recipe.amount * _amount], "Nguyên liệu cần"])
	for id in entry.recipe.ingredients:
		var ingredient: ItemData = ItemDb.items.get(id)
		lines.append("%s    %d / %d" % [ingredient.name if ingredient != null else id,
			_bag_count(id), entry.recipe.ingredients[id] * _amount])
	lines.append("Số lượt chế tạo    %d" % _amount)
	_details.text = "\n".join(lines)


func _submit():
	if _action.disabled:
		return
	var entry := _entries[_index]
	for id in entry.recipe.ingredients:
		if _bag_count(id) < entry.recipe.ingredients[id] * _amount:
			_set_status("Túi đồ thiếu nguyên liệu.", true)
			return
	if Server.token.is_empty() or Server.player_data == null:
		_set_status("Cần kết nối máy chủ để chế tạo.", true)
		return
	_pending = "craft"
	_set_status("Đang chế tạo…")
	_show_details()
	Server.api("craft", {"recipe": entry.key, "amount": _amount}, _crafted)


func _crafted(result: Dictionary):
	if UIManager.current_ui != self:
		return
	_pending = ""
	if result.get("ok", false):
		_set_status("Chế tạo thành công.")
	else:
		_set_status(str(result.get("msg", "Chế tạo thất bại.")), true)
	_show_details()


func _move_focus(selected: Control, direction: Vector2):
	if selected == _list and not _entries.is_empty():
		var index := _index
		if direction.x == 0:
			index += 3 * int(signf(direction.y))
		else:
			index += int(signf(direction.x))
			if index / 3 != _index / 3:
				index = -1
		if index >= 0 and index < _entries.size():
			_select(index)
			_list.select(index)
			_list.ensure_current_is_visible()
			return
		# Let the shared directional navigator leave the grid at its edges.
		if direction.x == 0:
			_move_out_of_grid(direction)
			return
	super._move_focus(selected, direction)


func _move_out_of_grid(direction: Vector2):
	if direction.y < 0:
		for control in _controls:
			if control is LineEdit:
				control.grab_focus()
				return
	else:
		_close_button.grab_focus()


func _close():
	if UIManager.current_ui == self:
		UIManager.open(load("res://scn/UI/InventoryUI.tscn"), null, "inventory")
