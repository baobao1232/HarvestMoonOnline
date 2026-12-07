extends Control

const PREVIEW_CATALOG := {
	"cucai_s": 20, "cucai": 25, "khoailang": 35, "cuoc_normal": 150,
	"binhtuoi_normal": 180, "axe_normal": 200, "liem_normal": 180,
}

var _preview := false
var _shop_season := -1
var _catalog := {}
var _prices := {}
var _entries: Array[Dictionary] = []
var _buy := true
var _filter := 0
var _index := 0
var _amount := 1
var _pending := ""
var _request := 0
var _direction := Vector2.ZERO
var _armed := false

var _list: ItemList
var _money: Label
var _details: Label
var _status: Label
var _icon: TextureRect
var _action: Button
var _close_button: Button
var _controls: Array[Control] = []
var _board: PanelContainer


func _ready():
	_build()
	Net.jeff_shop_permit.connect(_on_permit)
	Net.room_view_cleared.connect(_close)
	Net.connection_lost.connect(_close)
	get_viewport().size_changed.connect(_queue_layout)
	_board.minimum_size_changed.connect(_queue_layout)
	_queue_layout()
	_load_live_catalog.call_deferred()


func _load_live_catalog():
	if not _preview and UIManager.current_ui == self:
		_shop_season = TimeManager.season if TimeManager.synced else -1
		_request_shop("jeff_list")


func start_preview():
	_preview = true
	_catalog = PREVIEW_CATALOG.duplicate()
	var catalog_path := "res://scripts/UI/jeff_preview_catalog.json"
	var loaded_catalog := false
	if FileAccess.file_exists(catalog_path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(catalog_path))
		if parsed is Dictionary:
			_catalog = parsed
			loaded_catalog = true
	for id in ItemDb.items:
		_prices[id] = ItemDb.items[id].price
	_set_status("Test: catalog Jeff (không giao dịch)" if loaded_catalog else "Test: catalog cũ; chạy cập nhật Jeff.")
	_refresh()


func _build():
	_board = PanelContainer.new()
	add_child(_board)
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color("#f6dfb0") if $BoardArt.texture == null else Color.TRANSPARENT
	frame.border_color = Color("#895330") if $BoardArt.texture == null else Color.TRANSPARENT
	frame.set_border_width_all(6)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		frame.set_content_margin(side, 20)
	_board.add_theme_stylebox_override("panel", frame)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	_board.add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	var title := _label(header, "Cửa hàng của Jeff", 29)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_money = _label(header, "— G", 24)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	column.add_child(body)
	var sidebar := VBoxContainer.new()
	sidebar.custom_minimum_size.x = 155
	body.add_child(sidebar)
	var portrait := TextureRect.new()
	portrait.texture = preload("res://Assest/Npc/Jeff/jeff_normal.png")
	portrait.custom_minimum_size = Vector2(128, 85)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	sidebar.add_child(portrait)
	var nameplate := _label(sidebar, "Jeff", 22)
	nameplate.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_button(sidebar, "Mua", _set_mode.bind(true))
	_button(sidebar, "Bán từ túi", _set_mode.bind(false))
	for index in 5:
		var category: String = ["Tất cả", "Hạt giống", "Công cụ", "Thực phẩm", "Khác"][index]
		_button(sidebar, category, _set_filter.bind(index))
	_list = ItemList.new()
	_list.custom_minimum_size = Vector2(410, 310)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.fixed_icon_size = Vector2i(31, 31)
	_list.allow_reselect = true
	_list.add_theme_color_override("font_color", Color("#472b18"))
	_list.add_theme_color_override("font_selected_color", Color("#472b18"))
	_list.add_theme_stylebox_override("panel", _panel_style("#fff0ce", "#b7804c"))
	_list.add_theme_stylebox_override("selected", _panel_style("#ffd477", "#dca34a"))
	_list.add_theme_stylebox_override("selected_focus", _panel_style("#ffd477", "#188b79"))
	body.add_child(_list)
	_controls.append(_list)
	_list.item_selected.connect(_select)
	var details := VBoxContainer.new()
	details.custom_minimum_size.x = 235
	body.add_child(details)
	_icon = TextureRect.new()
	_icon.custom_minimum_size = Vector2(64, 64)
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	details.add_child(_icon)
	_details = _label(details, "", 17)
	_details.custom_minimum_size = Vector2(235, 126)
	_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_details.max_lines_visible = 7
	_details.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var amounts := HBoxContainer.new()
	details.add_child(amounts)
	_button(amounts, "−", _change_amount.bind(-1))
	_button(amounts, "+", _change_amount.bind(1))
	_action = _button(details, "Mua", _submit)
	_status = _label(details, "", 16)
	_status.custom_minimum_size = Vector2(235, 44)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.max_lines_visible = 2
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(footer)
	_close_button = _button(footer, "Đóng", _close)
	_close_button.custom_minimum_size = Vector2(124, 36)
	_list.grab_focus()
	_refresh()


func _queue_layout():
	_layout.call_deferred()


func _layout():
	if not is_inside_tree():
		return
	var frame := UIManager.menu_frame(get_viewport_rect().size)
	_board.size = UIManager.SHOP_PANEL_SIZE
	_board.scale = frame.size / _board.size
	_board.position = frame.position
	$BoardArt.position = frame.position
	$BoardArt.size = frame.size


func _label(parent: Control, value: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color("#472b18"))
	parent.add_child(label)
	return label


func _panel_style(background: String, border: String) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(background)
	style.border_color = Color(border)
	style.set_border_width_all(2)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, 6)
	return style


func _button(parent: Control, title: String, handler: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.add_theme_stylebox_override("normal", _panel_style("#995b35", "#6b3b24"))
	button.add_theme_stylebox_override("hover", _panel_style("#af713f", "#6b3b24"))
	button.add_theme_stylebox_override("pressed", _panel_style("#754126", "#54281a"))
	button.custom_minimum_size = Vector2(42, 34)
	var focus := StyleBoxFlat.new()
	focus.bg_color = Color.TRANSPARENT
	focus.border_color = Color("#188b79")
	focus.set_border_width_all(3)
	button.add_theme_stylebox_override("focus", focus)
	parent.add_child(button)
	button.pressed.connect(handler)
	_controls.append(button)
	return button


func _set_mode(buy: bool):
	_buy = buy
	_index = 0
	_amount = 1
	_refresh()
	_list.grab_focus()


func _set_filter(category: int):
	_filter = category
	_index = 0
	_amount = 1
	_refresh()
	_list.grab_focus()


func _append_entry(id: String, price: int, slot: int, maximum: int):
	var item: ItemData = ItemDb.items.get(id)
	if item == null or price <= 0:
		return
	if _buy and _preview and item.type == ItemData.ItemType.SEED:
		if not TimeManager.synced or not item.seasons.has(TimeManager.season):
			return
	var category := 4
	match item.type:
		ItemData.ItemType.SEED: category = 1
		ItemData.ItemType.TOOL: category = 2
		ItemData.ItemType.CONSUMABLE: category = 3
	if _filter != 0 and category != _filter:
		return
	_entries.append({"id": id, "price": price, "slot": slot, "max": maximum, "item": item})
	var suffix := "    ×%d trong túi" % maximum if not _buy else ""
	_list.add_item("%s    %d G%s" % [item.name, price, suffix], item.icon)


func _refresh():
	_list.clear()
	_entries.clear()
	if _buy:
		for id in _catalog:
			_append_entry(id, int(_catalog[id]), -1, 99)
	else:
		for slot in InventoryManager.slots.size():
			var row = InventoryManager.slots[slot]
			if row != null:
				_append_entry(row.item.id, int(_prices.get(row.item.id, 0)), slot, row.amount)
	_index = clampi(_index, 0, maxi(0, _entries.size() - 1))
	if not _entries.is_empty():
		_list.select(_index)
		_list.ensure_current_is_visible()
	_show_details()


func _select(index: int):
	_index = index
	_amount = 1
	_show_details()


func _change_amount(change: int):
	if not _entries.is_empty():
		_amount = clampi(_amount + change, 1, mini(99, _entries[_index].max))
	_show_details()


func _wallet() -> int:
	var data = Server.player_data if Server.player_data != null else SaveManager.player
	return int(data.gold) if data != null else -1


func _set_status(message: String, failed := false):
	_status.text = message
	_status.add_theme_color_override("font_color", Color("#9b2419") if failed else Color("#472b18"))


func _show_details():
	var gold := _wallet()
	_money.text = "%d G" % gold if gold >= 0 else "— G"
	_action.text = "Mua" if _buy else "Bán"
	_action.disabled = _entries.is_empty() or not _pending.is_empty()
	if _entries.is_empty():
		_details.text = "Danh sách trống."
		_icon.texture = null
		return
	var entry := _entries[_index]
	_amount = clampi(_amount, 1, mini(99, entry.max))
	_icon.texture = entry.item.icon
	_details.text = "%s\n%s\nĐơn giá  %d G\nSố lượng  %d\nTổng  %d G" % [
		entry.item.name, entry.item.description, entry.price, _amount, entry.price * _amount]


var _order := {}

func _submit():
	if _action.disabled:
		return
	var entry := _entries[_index]
	var total: int = _amount * entry.price
	var gold := _wallet()
	if _buy and gold >= 0 and total > gold:
		_set_status("Mua thất bại. Thiếu %d G." % (total - gold), true)
		return
	if _preview:
		_set_status("Test %s ×%d — %d G" % ["mua" if _buy else "bán", _amount, total])
		return
	_order = {"item": entry.id, "slot": entry.slot, "amount": _amount}
	_request_shop("jeff_buy" if _buy else "jeff_sell")


func _request_shop(action: String):
	if not _pending.is_empty():
		return
	_pending = action
	_request = Time.get_ticks_usec()
	_set_status("Đang xử lý…")
	_show_details()
	Net.ask_jeff_shop(_request)
	get_tree().create_timer(3.0).timeout.connect(_permit_timeout.bind(_request))


func _permit_timeout(request: int):
	if request == _request:
		_pending = ""
		_request = 0
		_set_status("Chưa nhận được phản hồi từ quầy.", true)
		_show_details()


func _on_permit(request: int, permit: Dictionary):
	if not is_inside_tree() or UIManager.current_ui != self or request != _request:
		return
	_request = 0
	if permit.is_empty():
		_pending = ""
		_set_status("Jeff chưa mở quầy hoặc bạn đã ra khỏi quầy.", true)
		_show_details()
		return
	var action := _pending
	permit.merge(_order)
	Server.api(action, permit, _on_result.bind(action))


func _on_result(result: Dictionary, action: String):
	if not is_inside_tree() or UIManager.current_ui != self:
		return
	_pending = ""
	if result.get("ok", false):
		_catalog = result.get("catalog", {})
		_prices = result.get("sell_prices", {})
		_set_status({"jeff_list": "", "jeff_buy": "Đã mua vật phẩm.", "jeff_sell": "Đã bán vật phẩm."}[action])
	else:
		_set_status(result.get("msg", "Không giao dịch được."), true)
	_refresh()


func _close():
	if UIManager.current_ui == self:
		UIManager.close()


func _process(_delta):
	if UIManager.current_ui != self:
		return
	if TimeManager.synced and _shop_season != TimeManager.season and _pending.is_empty():
		_shop_season = TimeManager.season
		if _preview:
			_refresh()
		else:
			_catalog.clear()
			_refresh()
			_order.clear()
			_request_shop("jeff_list")
	if not Input.is_action_pressed("interact"):
		_armed = true
	var pad = get_tree().get_first_node_in_group("dpad")
	var direction: Vector2 = pad.direction if is_instance_valid(pad) else Vector2.ZERO
	var selected := get_viewport().gui_get_focus_owner()
	if direction != Vector2.ZERO and direction != _direction:
		_move_focus(selected, direction)
	_direction = direction
	if Input.is_action_just_pressed("interactx"):
		_close()
	elif _armed and Input.is_action_just_pressed("interact"):
		if selected == _list and not _action.disabled:
			_action.grab_focus()
		elif selected is Button and not selected.disabled:
			selected.pressed.emit()


func _move_focus(selected: Control, direction: Vector2):
	if selected == _list and direction.x == 0 and not _entries.is_empty():
		_select(clampi(_index + int(signf(direction.y)), 0, _entries.size() - 1))
		_list.select(_index)
		_list.ensure_current_is_visible()
		return
	if not _controls.has(selected):
		_list.grab_focus()
		return
	var axis := Vector2(signf(direction.x), 0) if absf(direction.x) >= absf(direction.y) else Vector2(0, signf(direction.y))
	var best := INF
	var next: Control
	for control in _controls:
		if control == selected or (control is Button and control.disabled):
			continue
		var offset := control.get_global_rect().get_center() - selected.get_global_rect().get_center()
		var forward := offset.dot(axis)
		if forward <= 4:
			continue
		var score := forward + absf(offset.cross(axis)) * 3
		if score < best:
			best = score
			next = control
	if next != null:
		next.grab_focus()
