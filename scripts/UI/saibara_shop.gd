extends "res://scripts/UI/jeff_shop.gd"

const TOOLS := {
	"cuoc_normal": [2500, 180, 150],
	"axe_normal": [2600, 190, 200],
	"binhtuoi_normal": [2100, 150, 180],
	"hammer-normal": [2400, 175, 220],
	"liem_normal": [2000, 140, 180],
}
const MODES := ["Rèn", "Sửa", "Mua"]

var _mode := 0
var _requirements: Label
var _tabs: Array[Button] = []
var _filters := ButtonGroup.new()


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
	column.add_theme_constant_override("separation", 12)
	_board.add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	_label(header, "Lò Rèn Saibara", 29).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_money = _label(header, "", 22)

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	column.add_child(body)
	var sidebar := VBoxContainer.new()
	sidebar.custom_minimum_size.x = 152
	body.add_child(sidebar)
	var portrait := TextureRect.new()
	portrait.texture = ItemDb.items["hammer-normal"].icon if ItemDb.items.has("hammer-normal") else null
	portrait.custom_minimum_size.y = 59
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	sidebar.add_child(portrait)
	_label(sidebar, "Saibara", 22).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var categories := ["Công cụ", "Vũ khí", "Giáp", "Phụ kiện", "Đá cường hóa"]
	for index in categories.size():
		var button := _button(sidebar, categories[index], _set_filter.bind(index))
		button.toggle_mode = true
		button.button_group = _filters
		button.set_pressed_no_signal(index == 0)
		button.add_theme_stylebox_override("pressed", _panel_style("#bd802a", "#784817"))

	_list = ItemList.new()
	_list.custom_minimum_size = Vector2(315, 290)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.fixed_icon_size = Vector2i(30, 30)
	_list.add_theme_color_override("font_color", Color("#472b18"))
	_list.add_theme_color_override("font_selected_color", Color("#472b18"))
	_list.add_theme_stylebox_override("panel", _panel_style("#fff0ce", "#b7804c"))
	_list.add_theme_stylebox_override("selected", _panel_style("#ffd477", "#dca34a"))
	_list.add_theme_stylebox_override("selected_focus", _panel_style("#ffd477", "#188b79"))
	body.add_child(_list)
	_controls.append(_list)
	_list.item_selected.connect(_select)

	var details := VBoxContainer.new()
	details.custom_minimum_size.x = 345
	body.add_child(details)
	var tabs := HBoxContainer.new()
	details.add_child(tabs)
	var tab_group := ButtonGroup.new()
	for index in MODES.size():
		var button := _button(tabs, MODES[index], _set_service.bind(index))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.toggle_mode = true
		button.button_group = tab_group
		button.add_theme_stylebox_override("pressed", _panel_style("#bd802a", "#784817"))
		_tabs.append(button)
	_tabs[0].set_pressed_no_signal(true)

	_icon = TextureRect.new()
	_icon.custom_minimum_size.y = 55
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	details.add_child(_icon)
	_details = _label(details, "", 18)
	_details.custom_minimum_size = Vector2(345, 60)
	_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_requirements = _label(details, "", 16)
	_requirements.custom_minimum_size = Vector2(345, 58)
	_requirements.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	var actions := HBoxContainer.new()
	details.add_child(actions)
	_button(actions, "Xem trước", _preview_service)
	_action = _button(actions, "Rèn phẩm", _submit)
	_action.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status = _label(details, "", 15)
	_status.custom_minimum_size = Vector2(345, 36)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	var materials := HBoxContainer.new()
	column.add_child(materials)
	_label(materials, "Túi nguyên liệu mẫu", 17)
	for material in ["Đá rèn  ×12", "Than  ×20", "Sắt  ×36", "Bạc  ×14", "Vàng  ×8", "Tinh thể  ×6"]:
		var tile := PanelContainer.new()
		tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tile.add_theme_stylebox_override("panel", _panel_style("#fff0ce", "#b7804c"))
		materials.add_child(tile)
		_label(tile, material, 15).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(footer)
	_close_button = _button(footer, "Đóng", _close)
	_close_button.custom_minimum_size = Vector2(124, 36)
	_set_status("Chế độ test giao diện")
	_refresh()
	_list.grab_focus()


func _set_service(mode: int):
	_mode = mode
	_set_status("Chế độ test giao diện")
	_refresh()


func _set_filter(category: int):
	_filter = category
	_index = 0
	_set_status("Chế độ test giao diện")
	_refresh()
	_list.grab_focus()


func _refresh():
	_entries.clear()
	_list.clear()
	if _filter == 0:
		for id in TOOLS:
			var item: ItemData = ItemDb.items.get(id)
			if item == null:
				continue
			var price: int = TOOLS[id][_mode]
			_entries.append({"item": item, "price": price})
			var suffix := "Tốt" if _mode == 0 else "%d G" % price
			_list.add_item("%s    ·    %s" % [item.name, suffix], item.icon)
	_index = clampi(_index, 0, maxi(0, _entries.size() - 1))
	if not _entries.is_empty():
		_list.select(_index)
		_list.ensure_current_is_visible()
	_show_details()


func _show_details():
	var gold := _wallet()
	_money.text = "%d G" % gold if gold >= 0 else "— G"
	_action.text = ["Rèn phẩm", "Sửa công cụ", "Mua công cụ"][_mode]
	_action.disabled = _entries.is_empty()
	if _entries.is_empty():
		_details.text = "Chưa có vật phẩm trong nhóm này."
		_requirements.text = ""
		_icon.texture = null
		return
	var entry := _entries[_index]
	_icon.texture = entry.item.icon
	_details.text = "%s\n%s" % [entry.item.name, ["Phẩm Tốt → Hiếm · Độ bền 100 → 130", "Khôi phục độ bền · 65 → 100", entry.item.description][_mode]]
	_requirements.text = ["Nguyên liệu: Sắt ×3 · Than ×2 · Đá cường hóa ×1\nChi phí: %d G · Tỉ lệ mẫu: 85%%" % entry.price,
		"Phí sửa: %d G" % entry.price, "Giá mua: %d G" % entry.price][_mode]


func _preview_service():
	if not _entries.is_empty():
		_set_status("Xem trước %s · %s" % [MODES[_mode].to_lower(), _entries[_index].item.name])


func _submit():
	if _entries.is_empty():
		return
	var entry := _entries[_index]
	var gold := _wallet()
	if gold >= 0 and gold < entry.price:
		_set_status("Thiếu %d G." % (entry.price - gold), true)
		return
	_set_status("Test %s %s · %d G" % [MODES[_mode].to_lower(), entry.item.name, entry.price])
