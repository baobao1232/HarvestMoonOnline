extends "res://scripts/UI/jeff_shop.gd"

const PAGE_SIZE := 8
const SECTIONS := ["Sự kiện", "Cửa hàng sự kiện", "Nhiệm vụ sự kiện", "Phần thưởng mùa", "Xếp hạng sự kiện"]

@export var event_title := "Sự Kiện"
var _event: Dictionary = {}
var _event_heading: Label
var _event_summary: Label
var _featured: Label
var _banner: TextureRect
var _requested_banner := ""
@export var event_banner: Texture2D
@export var guide_art: Texture2D

var _item_title: Label
var _section := 1
var _tabs: Array[Button] = []
var _page := 0
var _catalog_title: Label
var _section_text: Label
var _page_label: Label
var _previous_page: Button
var _next_page: Button


func _ready():
	_build()
	get_viewport().size_changed.connect(_queue_layout)
	_queue_layout()
	_load_catalog.call_deferred()
	var refresh := Timer.new()
	refresh.wait_time = 15.0
	refresh.autostart = true
	refresh.timeout.connect(func():
		if _pending.is_empty():
			_load_catalog()
	)
	add_child(refresh)


func _load_catalog():
	if UIManager.current_ui != self:
		return
	if Server.token.is_empty() or Server.player_data == null:
		_set_status("Cần đăng nhập để mở cửa hàng.", true)
		return
	_pending = "event_list"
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
	_event_heading = _label(header, event_title, 29)
	_event_heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_event_heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_event_heading.clip_text = true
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
	var navigation := _panel_column(body, 194)
	var tabs := ButtonGroup.new()
	for index in SECTIONS.size():
		var tab := _button(navigation, SECTIONS[index], _show_section.bind(index))
		_tabs.append(tab)
		tab.toggle_mode = true
		tab.button_group = tabs
		tab.set_pressed_no_signal(index == _section)
		tab.add_theme_stylebox_override("pressed", _panel_style("#d69a32", "#87531d"))
	_add_art(navigation, guide_art, 150)

	var stock := _panel_column(body, 0)
	stock.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_catalog_title = _section_title(stock, SECTIONS[_section])
	_section_text = _label(stock, "", 17)
	_section_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_section_text.max_lines_visible = 12
	_section_text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_section_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_section_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_section_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_section_text.hide()
	_list = ItemList.new()
	_list.max_columns = 4
	_list.same_column_width = true
	_list.fixed_column_width = 118
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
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

	var pager := HBoxContainer.new()
	pager.alignment = BoxContainer.ALIGNMENT_CENTER
	stock.add_child(pager)
	_previous_page = _button(pager, "‹", _change_page.bind(-1))
	_page_label = _label(pager, "", 17)
	_page_label.custom_minimum_size.x = 68
	_page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_next_page = _button(pager, "›", _change_page.bind(1))

	var details := _panel_column(body, 318)
	_section_title(details, "Thông tin sự kiện")
	_banner = _add_art(details, event_banner, 65)
	_event_summary = _label(details, "", 15)
	_event_summary.clip_text = true
	_section_title(details, "Nhiệm vụ nổi bật")
	_featured = _label(details, "", 15)
	_featured.clip_text = true
	_item_title = _section_title(details, "Vật phẩm đang chọn")
	_icon = _add_art(details, null, 58)
	_details = _label(details, "", 17)
	_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_details.max_lines_visible = 3
	_details.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_details.custom_minimum_size.y = 54
	_action = _button(details, "Mua", _submit)
	_action.add_theme_stylebox_override("normal", _panel_style("#744184", "#51265d"))
	_status = _label(details, "", 16)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.max_lines_visible = 2
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_list.grab_focus()
	_refresh()


func _panel_column(parent: Control, width: float) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = width
	panel.add_theme_stylebox_override("panel", _panel_style("#ffeac4", "#bb814e"))
	parent.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	panel.add_child(column)
	return column


func _section_title(parent: Control, title: String) -> Label:
	var plate := PanelContainer.new()
	plate.add_theme_stylebox_override("panel", _panel_style("#94532f", "#6c3c24"))
	parent.add_child(plate)
	var label := _label(plate, title, 19)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", Color("#fff0d2"))
	return label


func _add_art(parent: Control, texture: Texture2D, height: float) -> TextureRect:
	var plate := PanelContainer.new()
	plate.custom_minimum_size.y = height
	plate.add_theme_stylebox_override("panel", _panel_style("#edcc97", "#ba8751"))
	parent.add_child(plate)
	var art := TextureRect.new()
	art.texture = texture
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_child(art)
	return art


func _show_section(index: int):
	_section = index
	_catalog_title.text = SECTIONS[index]
	_page = 0
	_index = 0
	_refresh()


func _change_page(change: int):
	_page += change
	_index = 0
	_refresh()
	_list.grab_focus()


func _refresh():
	_list.clear()
	_entries.clear()
	_event_heading.text = str(_event.get("title", event_title))
	_event_summary.text = ("Đóng: %s" % _event.ends_at) if not _event.is_empty() else "Chưa có sự kiện đang mở."
	var featured: Array = _event.get("quests", [])
	_featured.text = "%s · %d/%d" % [featured[0].title, featured[0].progress, featured[0].target] if not featured.is_empty() else "Chưa có nhiệm vụ."
	_refresh_banner(str(_event.get("banner", "")))
	match _section:
		1:
			for id in _catalog:
				var item: ItemData = ItemDb.items.get(id)
				if item == null:
					continue
				_entries.append({"id": id, "item": item, "price": int(_catalog[id].price),
					"remaining": int(_catalog[id].remaining)})
		2, 3:
			_entries.assign(_event.get("quests" if _section == 2 else "milestones", []))
		4:
			_entries.assign(_event.get("rank", []))
	_list.visible = _section != 0 and not _entries.is_empty()
	_section_text.visible = not _list.visible
	_section_text.text = str(_event.get("description", "")) if _section == 0 and not _event.is_empty() else "Chưa có nội dung trong mục này."
	if _list.visible and not _controls.has(_list):
		_controls.append(_list)
	elif not _list.visible:
		_controls.erase(_list)
	_list.max_columns = 4 if _section == 1 else 1
	_list.fixed_column_width = 118 if _section == 1 else 0
	_list.icon_mode = ItemList.ICON_MODE_TOP if _section == 1 else ItemList.ICON_MODE_LEFT
	var count := maxi(1, ceili(float(_entries.size()) / PAGE_SIZE))
	_page = clampi(_page, 0, count - 1)
	_entries = _entries.slice(_page * PAGE_SIZE, (_page + 1) * PAGE_SIZE)
	for entry in _entries:
		match _section:
			1:
				var price_text := "Hết lượt" if entry.remaining == 0 else "%d pha lê" % entry.price
				_list.add_item("%s\n%s" % [entry.item.name, price_text], entry.item.icon)
			2, 3:
				_list.add_item("%s · %d/%d%s" % [entry.title, entry.progress, entry.target, " · Đã nhận" if entry.claimed else ""])
			4:
				_list.add_item("%s · %d nhiệm vụ đã nhận thưởng" % [entry.name, int(entry.score)])
	_page_label.text = "%d / %d" % [_page + 1, count]
	_page_label.visible = _list.visible
	_previous_page.disabled = _page == 0
	_next_page.disabled = _page + 1 >= count
	_index = clampi(_index, 0, maxi(0, _entries.size() - 1))
	if not _entries.is_empty():
		_list.select(_index)
		_list.ensure_current_is_visible()
	if get_viewport().gui_get_focus_owner() == null:
		if _list.visible:
			_list.grab_focus()
		else:
			_tabs[_section].grab_focus()
	_show_details()


func _show_details():
	var data = Server.player_data
	_money.text = "%d pha lê" % data.crystals if data != null else "— pha lê"
	_action.disabled = true
	_action.text = "Mua" if _section == 1 else "Nhận thưởng"
	_item_title.text = "Chi tiết"
	_icon.texture = null
	_details.text = ""
	if _entries.is_empty():
		return
	var entry := _entries[_index]
	if _section == 1:
		_item_title.text = entry.item.name
		_icon.texture = entry.item.icon
		_details.text = entry.item.description
		if entry.remaining >= 0:
			_details.text += "\nLượt mua còn lại: %d" % entry.remaining
		_action.text = "Mua · %d pha lê" % entry.price
		_action.disabled = entry.remaining == 0 or not _pending.is_empty()
	elif _section in [2, 3]:
		_details.text = "%s\nTiến độ %d/%d · thưởng %d pha lê" % [entry.title, entry.progress, entry.target, entry.crystals]
		_action.disabled = entry.claimed or entry.progress < entry.target or entry.crystals <= 0 or not _pending.is_empty()


func _submit():
	if _action.disabled or Server.player_data == null or Server.token.is_empty():
		return
	var entry := _entries[_index]
	var payload := {"event_run": _event.run}
	if _section == 1:
		if Server.player_data.crystals < entry.price:
			_set_status("Thiếu %d pha lê." % (entry.price - Server.player_data.crystals), true)
			return
		_pending = "event_buy"
		payload["item"] = entry.id
	else:
		_pending = "event_claim"
		payload["reward"] = entry.id
		payload["kind"] = "quest" if _section == 2 else "milestone"
	_set_status("Đang xử lý…")
	_show_details()
	Server.api(_pending, payload, _on_result.bind(_pending))


func _on_result(result: Dictionary, action: String):
	if UIManager.current_ui != self:
		return
	_pending = ""
	if result.get("ok", false):
		var event = result.get("event")
		var next_event: Dictionary = event if event is Dictionary else {}
		if next_event.get("run") != _event.get("run"):
			_page = 0
			_index = 0
		_event = next_event
		_catalog = result.get("catalog", {})
		_set_status({"event_buy": "Đã mua và nhận vật phẩm.", "event_claim": "Đã nhận phần thưởng."}.get(action, ""))
	else:
		_set_status(result.get("msg", "Không thể truy cập cửa hàng."), true)
	_refresh()


func _move_focus(selected: Control, direction: Vector2):
	if selected == _list and not _entries.is_empty():
		var columns := 4 if _section == 1 else 1
		var next := _index + (int(signf(direction.x)) if direction.x != 0 else columns * int(signf(direction.y)))
		if next >= 0 and next < _entries.size() and (direction.x == 0 or floori(float(next) / columns) == floori(float(_index) / columns)):
			_select(next)
			_list.select(next)
			_list.ensure_current_is_visible()
			return
		if direction.y < 0:
			_close_button.grab_focus()
			return
		if direction.x < 0:
			super._move_focus(selected, direction)
			return
		if direction.y > 0 and not _next_page.disabled:
			_next_page.grab_focus()
			return
		if not _action.disabled:
			_action.grab_focus()
			return
	super._move_focus(selected, direction)


func _refresh_banner(filename: String):
	if filename == _requested_banner:
		return
	_requested_banner = filename
	_banner.texture = event_banner
	var pattern := RegEx.create_from_string("^[a-zA-Z0-9_-]+[.]png$")
	if filename.length() > 100 or pattern.search(filename) == null:
		return
	var request := HTTPRequest.new()
	request.body_size_limit = 2 * 1024 * 1024
	request.timeout = 8.0
	add_child(request)
	request.request_completed.connect(func(result, code, _headers, body):
		request.queue_free()
		if result != HTTPRequest.RESULT_SUCCESS or code != 200 or filename != _requested_banner:
			return
		var image := Image.new()
		if image.load_png_from_buffer(body) == OK:
			_banner.texture = ImageTexture.create_from_image(image)
	)
	if request.request(Server.API_URL + "/events/" + filename) != OK:
		request.queue_free()
