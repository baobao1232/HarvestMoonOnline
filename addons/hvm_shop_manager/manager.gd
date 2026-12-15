@tool
extends VBoxContainer

var shop: OptionButton
var api: LineEdit
var php: LineEdit
var search: LineEdit
var stock_search: LineEdit
var available: ItemList
var stocked: ItemList
var price: SpinBox
var status: Label
var details: Label
var save_button: Button
var confirm_save: ConfirmationDialog
var resources: Dictionary = {}
var items: Dictionary = {}
var crops: Dictionary = {}
var offers: Dictionary = {}
var original: Dictionary = {}
var revision: String = ""
var loaded_shop: String = ""
var loaded_api: String = ""
var loaded_php: String = ""
var loaded: bool = false
var active_id: String = ""
var preview: ItemList
var preview_season: OptionButton
var preview_summary: Label
var detail_icon: TextureRect
var limits: Dictionary = {}
var original_limits: Dictionary = {}
var limit_box: SpinBox
var event_file: LineEdit
const LivestockCatalog = preload("res://scripts/Animals/livestock_shop_catalog.gd")
var animal_rows: Dictionary = {}
var animal_enabled: CheckButton
var animal_title: LineEdit
var animal_description: LineEdit
var original_animal_rows: Dictionary = {}

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_theme_constant_override("separation", 9)
	var header := HBoxContainer.new()
	add_child(header)
	var heading := Label.new()
	heading.text = "HVM SHOP MANAGER + LIVESTOCK"
	heading.add_theme_font_size_override("font_size", 20)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(heading)
	_button(header, "Tải catalog", _load_catalog)
	_button(header, "Bỏ sửa", _discard)
	save_button = _button(header, "Lưu & Export PHP", _ask_save)
	save_button.disabled = true
	var config := HBoxContainer.new()
	add_child(config)
	shop = OptionButton.new()
	shop.add_item("Jeff - Tạp hóa (G)")
	shop.add_item("Premium - Pha lê")
	shop.add_item("Saibara - chưa hỗ trợ")
	shop.add_item("Lilla - Gia cầm (G)")
	shop.add_item("Barley - Gia súc (G)")
	shop.add_item("Event - Pha lê")
	config.add_child(shop)
	shop.item_selected.connect(_switch_shop)
	api = LineEdit.new()
	api.text = str(EditorInterface.get_editor_settings().get_project_metadata("hvm_item_manager", "catalog_path", "D:/Xamp/htdocs/hvm/api/items.json")).get_base_dir()
	api.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	api.placeholder_text = "Thư mục API"
	config.add_child(api)
	php = LineEdit.new()
	php.text = str(EditorInterface.get_editor_settings().get_project_metadata("hvm_shop_manager", "php", "D:/Xamp/php/php.exe"))
	php.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	php.placeholder_text = "Đường dẫn php.exe"
	config.add_child(php)
	event_file = LineEdit.new()
	event_file.text = "harvest_festival"
	event_file.placeholder_text = "ID file sự kiện"
	event_file.visible = false
	config.add_child(event_file)
	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.custom_minimum_size.y = 260
	var vertical := VSplitContainer.new()
	vertical.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(vertical)
	vertical.add_child(split)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 260
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(left)
	var l := Label.new()
	l.text = "KHO VẬT PHẨM ĐÃ EXPORT"
	left.add_child(l)
	search = LineEdit.new()
	search.placeholder_text = "Tìm tên hoặc ID vật phẩm..."
	left.add_child(search)
	search.text_changed.connect(_refresh_filter)
	available = ItemList.new()
	available.fixed_icon_size = Vector2i(32, 32)
	available.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	available.size_flags_vertical = Control.SIZE_EXPAND_FILL
	available.custom_minimum_size.y = 150
	left.add_child(available)
	available.item_activated.connect(_add_selected)
	_button(left, "Thêm vào shop  +", _add_current)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.custom_minimum_size.x = 320
	split.add_child(right)
	var r := Label.new()
	r.text = "MẶT HÀNG ĐANG BÁN (tất cả mùa)"
	right.add_child(r)
	stock_search = LineEdit.new()
	stock_search.placeholder_text = "Tìm trong shop..."
	right.add_child(stock_search)
	stock_search.text_changed.connect(_refresh_filter)
	stocked = ItemList.new()
	stocked.fixed_icon_size = Vector2i(32, 32)
	stocked.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	stocked.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stocked.custom_minimum_size.y = 150
	right.add_child(stocked)
	stocked.item_selected.connect(_select_stock)
	var controls := HBoxContainer.new()
	right.add_child(controls)
	var p := Label.new()
	p.text = "Giá mua:"
	controls.add_child(p)
	price = SpinBox.new()
	price.min_value = 1
	price.max_value = 10000000
	price.step = 1
	price.editable = false
	price.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	controls.add_child(price)
	price.value_changed.connect(_change_price)
	_button(controls, "Bỏ khỏi shop", _remove_current)
	details = Label.new()
	details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var bottom := HSplitContainer.new()
	bottom.custom_minimum_size.y = 210
	bottom.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vertical.add_child(bottom)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.custom_minimum_size.x = 220
	bottom.add_child(info)
	var info_title := Label.new()
	info_title.text = "CHI TIẾT MẶT HÀNG"
	info.add_child(info_title)
	detail_icon = TextureRect.new()
	detail_icon.custom_minimum_size = Vector2(64, 64)
	detail_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	detail_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	detail_icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	info.add_child(detail_icon)
	info.add_child(details)
	animal_title = LineEdit.new()
	animal_title.placeholder_text = "Tên bán trong shop"
	animal_title.visible = false
	info.add_child(animal_title)
	animal_title.text_changed.connect(_animal_name_changed)
	animal_description = LineEdit.new()
	animal_description.placeholder_text = "Mô tả"
	animal_description.visible = false
	info.add_child(animal_description)
	animal_description.text_changed.connect(_animal_description_changed)
	animal_enabled = CheckButton.new()
	animal_enabled.text = "Đang bán"
	animal_enabled.visible = false
	info.add_child(animal_enabled)
	animal_enabled.toggled.connect(_animal_enabled_changed)
	limit_box = SpinBox.new()
	limit_box.min_value = 0
	limit_box.max_value = 1000000
	limit_box.prefix = "Giới hạn / nhân vật: "
	limit_box.tooltip_text = "0 = không giới hạn; chỉ dùng cho Event"
	limit_box.visible = false
	limit_box.value_changed.connect(_change_limit)
	info.add_child(limit_box)
	var move := HBoxContainer.new()
	info.add_child(move)
	_button(move, "Lên ↑", _move_offer.bind(-1))
	_button(move, "Xuống ↓", _move_offer.bind(1))
	var pane := VBoxContainer.new()
	pane.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(pane)
	var title := Label.new()
	title.text = "PREVIEW CỬA HÀNG THEO MÙA"
	pane.add_child(title)
	preview_season = OptionButton.new()
	for season in ["Xuân", "Hạ", "Thu", "Đông"]:
		preview_season.add_item(season)
	pane.add_child(preview_season)
	preview_season.item_selected.connect(_season_changed)
	preview = ItemList.new()
	preview.fixed_icon_size = Vector2i(24, 24)
	preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview.custom_minimum_size.y = 120
	pane.add_child(preview)
	preview_summary = Label.new()
	pane.add_child(preview_summary)
	status = Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(status)
	confirm_save = ConfirmationDialog.new()
	confirm_save.title = "Xác nhận export catalog"
	confirm_save.dialog_text = "Đã tắt Apache, client và game server?\nLưu danh sách hàng hóa vào PHP và sao lưu catalog cũ."
	confirm_save.confirmed.connect(_save_catalog)
	add_child(confirm_save)
	status.text = "Chọn shop và bấm Tải catalog. Jeff, Premium và Event có backend được hỗ trợ."

func _button(parent: Control, caption: String, callback: Callable) -> Button:
	var b := Button.new()
	b.text = caption
	b.pressed.connect(callback)
	parent.add_child(b)
	return b

func _key() -> String:
	if shop.selected == 0:
		return "jeff"
	if shop.selected == 1:
		return "premium"
	if shop.selected == 3: return "Lilla"
	if shop.selected == 4: return "Barley"
	if shop.selected == 5:
		return "event:" + event_file.text.strip_edges()
	return ""

func _dirty() -> bool:
	return loaded and (offers != original or offers.keys() != original.keys() or limits != original_limits or (_animal_shop(loaded_shop) and animal_rows != original_animal_rows))

func _switch_shop(_index: int) -> void:
	if _dirty():
		shop.select(0 if loaded_shop == "jeff" else (1 if loaded_shop == "premium" else (3 if loaded_shop == "Lilla" else (4 if loaded_shop == "Barley" else 5))))
		status.text = "Còn thay đổi chưa lưu. Export trước khi đổi shop."
		return
	_clear()
	event_file.visible = shop.selected == 5
	if _key().is_empty():
		status.text = "Shop này chưa có catalog tương thích; chưa hỗ trợ chỉnh sửa."
	else:
		status.text = "Bấm Tải catalog để đọc danh sách thật."

func _clear() -> void:
	animal_rows.clear()
	original_animal_rows.clear()
	animal_enabled.hide()
	animal_title.hide()
	animal_description.hide()
	loaded = false
	active_id = ""
	offers.clear()
	original.clear()
	items.clear()
	crops.clear()
	available.clear()
	stocked.clear()
	price.editable = false
	save_button.disabled = true
	details.text = ""
	limits.clear()
	original_limits.clear()
	preview.clear()
	preview_summary.text = ""
	detail_icon.texture = null
	limit_box.visible = false

func _scan(folder: String) -> void:
	var dir := DirAccess.open(folder)
	if dir == null:
		return
	for sub in dir.get_directories():
		if not sub.begins_with("."):
			_scan(folder.path_join(sub))
	for filename in dir.get_files():
		if filename.get_extension().to_lower() == "tres":
			var res := ResourceLoader.load(folder.path_join(filename), "", ResourceLoader.CACHE_MODE_IGNORE)
			if res is ItemData:
				resources[str(res.id)] = res

func _call_cli(mode: String, root: String, key: String, executable: String, request_path: String = "") -> Dictionary:
	if not FileAccess.file_exists(executable):
		return {"ok": false, "error": "Không tìm thấy php.exe"}
	var args := PackedStringArray([ProjectSettings.globalize_path("res://addons/hvm_shop_manager/catalog_cli.php"), mode, root, key])
	if mode == "save":
		args.append(request_path)
		args.append(ProjectSettings.globalize_path("res://"))
	var output: Array = []
	var rc := OS.execute(executable, args, output, false)
	if output.is_empty():
		return {"ok": false, "error": "PHP không trả kết quả (mã %s)" % rc}
	var result: Variant = JSON.parse_string(str(output[0]))
	if not result is Dictionary:
		return {"ok": false, "error": "PHP trả dữ liệu không hợp lệ: " + str(output[0])}
	return result

func _load_catalog() -> void:
	if _dirty():
		status.text = "Còn thay đổi chưa lưu. Hãy export hoặc chuyển lại giá trước khi tải lại."
		return
	if _key().is_empty():
		return
	if _animal_shop(_key()):
		_load_animals()
		return
	var result := _call_cli("read", api.text.strip_edges(), _key(), php.text.strip_edges())
	if not result.get("ok", false):
		status.text = str(result.get("error", "Lỗi đọc catalog"))
		return
	_clear()
	resources.clear()
	_scan("res://scripts/Items")
	items = result.get("items", {})
	crops = result.get("crops", {})
	offers = result.get("prices", {})
	for id in offers:
		offers[id] = int(offers[id])
	limits = result.get("limits", {})
	for id in limits:
		limits[id] = int(limits[id])
	original_limits = limits.duplicate(true)
	original = offers.duplicate(true)
	revision = str(result.get("hash", ""))
	loaded_shop = _key()
	loaded_api = api.text.strip_edges()
	loaded_php = php.text.strip_edges()
	loaded = true
	EditorInterface.get_editor_settings().set_project_metadata("hvm_shop_manager", "php", loaded_php)
	_refresh()
	status.text = "Đã tải %d mặt hàng | Kho: %d | Hiển thị: %d / %d." % [offers.size(), items.size(), available.item_count, stocked.item_count]

func _name_for(id: String) -> String:
	if _animal_shop(loaded_shop): return str(animal_rows.get(id, items.get(id, {})).get("name", id))
	if resources.has(id):
		return str(resources[id].name)
	return id

func _icon_for(id: String) -> Texture2D:
	if _animal_shop(loaded_shop): return LivestockCatalog.scene_icon(str(animal_rows.get(id, items.get(id, {})).get("scene", "")))
	if resources.has(id):
		return resources[id].icon
	return null

func _matches(id: String, query: String) -> bool:
	var needle := query.strip_edges().to_lower()
	if needle.is_empty():
		return true
	return (_name_for(id) + " " + id).to_lower().contains(needle)

func _refresh_filter(_value: String) -> void:
	_refresh()
	if loaded:
		status.text = "Kho: %d | Shop: %d | Hiển thị: %d / %d." % [items.size(), offers.size(), available.item_count, stocked.item_count]

func _refresh() -> void:
	available.clear()
	stocked.clear()
	if not loaded:
		return
	var ids: Array = items.keys()
	ids.sort()
	for value in ids:
		var id := str(value)
		if not offers.has(id) and _matches(id, search.text):
			var index := available.add_item(_name_for(id) + " [" + id + "]", _icon_for(id))
			available.set_item_metadata(index, id)
	for value in offers:
		var id := str(value)
		if _matches(id, stock_search.text):
			var unit := " G" if loaded_shop == "jeff" or _animal_shop(loaded_shop) else " pha lê"
			var index := stocked.add_item(_name_for(id) + "  |  " + str(int(offers[id])) + unit, _icon_for(id))
			stocked.set_item_metadata(index, id)
			if id == active_id:
				stocked.select(index)
	save_button.disabled = not _dirty()
	price.editable = offers.has(active_id)
	_update_preview()

func _add_current() -> void:
	var selected := available.get_selected_items()
	if not selected.is_empty():
		_add_selected(selected[0])

func _add_selected(index: int) -> void:
	if not loaded or index < 0 or index >= available.item_count:
		return
	var id := str(available.get_item_metadata(index))
	if not items.has(id) or offers.has(id):
		return
	var default_price := maxi(1, int(items[id].get("price", 0)))
	offers[id] = default_price
	if _animal_shop(loaded_shop): animal_rows[id] = items[id].duplicate(true)
	if loaded_shop.begins_with("event:"):
		limits[id] = 0
	active_id = id
	_refresh()
	_show_details()
	status.text = "Đã thêm bản nháp. Kiểm tra giá trước khi export."

func _select_stock(index: int) -> void:
	active_id = str(stocked.get_item_metadata(index))
	_show_details()

func _show_details() -> void:
	if not offers.has(active_id):
		return
	price.editable = true
	price.set_value_no_signal(float(offers[active_id]))
	if _animal_shop(loaded_shop):
		var row: Dictionary = animal_rows.get(active_id, {})
		animal_title.show()
		animal_title.text = str(row.get("name", active_id))
		animal_description.show()
		animal_description.text = str(row.get("description", ""))
		animal_enabled.show()
		animal_enabled.set_pressed_no_signal(bool(row.get("enabled", true)))
		details.text = str(row.get("scene", ""))
		detail_icon.texture = _icon_for(active_id)
		return
	var note := ""
	if loaded_shop == "jeff" and crops.has(active_id):
		var seasons := ["Xuân", "Hạ", "Thu", "Đông"]
		var names := PackedStringArray()
		for s in crops[active_id].get("seasons", []):
			var n := int(s)
			if n >= 0 and n < seasons.size():
				names.append(seasons[n])
		note = " | Mùa bán: " + ", ".join(names)
	details.text = _name_for(active_id) + " [" + active_id + "]" + note
	detail_icon.texture = _icon_for(active_id)
	if items.has(active_id):
		details.text += "\nGiá gốc: " + str(items[active_id].get("price", 0))
	if resources.has(active_id):
		details.text += "\n" + str(resources[active_id].description)
	limit_box.visible = loaded_shop.begins_with("event:")
	limit_box.set_value_no_signal(float(limits.get(active_id, 0)))

func _change_price(value: float) -> void:
	if loaded and offers.has(active_id):
		offers[active_id] = int(value)
		_refresh()

func _remove_current() -> void:
	if loaded and offers.has(active_id):
		offers.erase(active_id)
		animal_rows.erase(active_id)
		animal_enabled.hide()
		animal_title.hide()
		animal_description.hide()
		limits.erase(active_id)
		detail_icon.texture = null
		limit_box.visible = false
		active_id = ""
		details.text = ""
		_refresh()
		status.text = "Đã bỏ mặt hàng khỏi bản nháp; Resource vẫn giữ nguyên."

func _ask_save() -> void:
	if _dirty():
		confirm_save.dialog_text = "Đã tắt client và game server? Lưu catalog vật nuôi vào project." if _animal_shop(loaded_shop) else "Đã tắt Apache, client và game server? Lưu danh sách hàng hóa vào PHP và sao lưu catalog cũ."
		confirm_save.popup_centered()

func _save_catalog() -> void:
	if not _dirty():
		return
	if _animal_shop(loaded_shop):
		_save_animals()
		return
	var request_path := ProjectSettings.globalize_path("user://hvm_shop_request.json")
	var file := FileAccess.open(request_path, FileAccess.WRITE)
	if file == null:
		status.text = "Không tạo được file yêu cầu."
		return
	file.store_string(JSON.stringify({"hash": revision, "prices": offers, "limits": limits, "order": offers.keys()}))
	file.close()
	var result := _call_cli("save", loaded_api, loaded_shop, loaded_php, request_path)
	DirAccess.remove_absolute(request_path)
	if not result.get("ok", false):
		status.text = str(result.get("error", "Export thất bại"))
		return
	revision = str(result.get("hash", ""))
	original = offers.duplicate(true)
	original_limits = limits.duplicate(true)
	_refresh()
	status.text = "Đã export %d mặt hàng. Backup: %s" % [offers.size(), str(result.get("backup", ""))]

func _discard() -> void:
	if loaded:
		offers = original.duplicate(true)
		animal_rows = original_animal_rows.duplicate(true)
		animal_enabled.hide()
		animal_title.hide()
		animal_description.hide()
		limits = original_limits.duplicate(true)
		detail_icon.texture = null
		limit_box.visible = false
		active_id = ""
		details.text = ""
		_refresh()
		status.text = "Đã bỏ thay đổi chưa export."

func _season_changed(_index: int) -> void:
	_update_preview()

func _update_preview() -> void:
	preview.clear()
	if not loaded:
		return
	for value in offers:
		var id := str(value)
		if _animal_shop(loaded_shop) and not bool(animal_rows.get(id, {}).get("enabled", true)): continue
		if loaded_shop == "jeff" and (crops.has(id) or items.get(id, {}).get("type", "") == "seed"):
			if not crops.has(id):
				continue
			var seasons: Array = crops[id].get("seasons", [0, 1, 2, 3])
			if not seasons.has(preview_season.selected) and not seasons.has(float(preview_season.selected)):
				continue
		var unit := " G" if loaded_shop == "jeff" or _animal_shop(loaded_shop) else " pha lê"
		preview.add_item(_name_for(id) + " | " + str(offers[id]) + unit, _icon_for(id))
	preview_summary.text = "%d / %d mặt hàng (bản nháp)" % [preview.item_count, offers.size()]

func _change_limit(value: float) -> void:
	if loaded and loaded_shop.begins_with("event:") and offers.has(active_id):
		limits[active_id] = int(value)
		save_button.disabled = not _dirty()

func _move_offer(direction: int) -> void:
	if not loaded or not offers.has(active_id):
		return
	var keys: Array = offers.keys()
	var index := keys.find(active_id)
	var target := index + direction
	if target < 0 or target >= keys.size():
		return
	var other: Variant = keys[target]
	keys[target] = keys[index]
	keys[index] = other
	var ordered: Dictionary = {}
	for id in keys:
		ordered[id] = offers[id]
	offers = ordered
	_refresh()

func _animal_shop(key: String) -> bool:
	return key in ["Lilla", "Barley"]

func _load_animals() -> void:
	var key := _key()
	var catalog := LivestockCatalog.read()
	var group: Variant = catalog.get(key, {})
	if not group is Dictionary:
		status.text = "Catalog vật nuôi không hợp lệ."
		return
	_clear()
	loaded_shop = key
	animal_rows = group.duplicate(true)
	for id in animal_rows:
		if not animal_rows[id] is Dictionary: continue
		offers[id] = int(animal_rows[id].get("price", 1))
	for path in LivestockCatalog.roots():
		var id: String = path.trim_prefix("res://scn/Animals/").get_basename()
		for existing in animal_rows:
			if animal_rows[existing] is Dictionary and str(animal_rows[existing].get("scene", "")) == path:
				id = str(existing)
				break
		items[id] = {"scene":path,"name":path.get_file().get_basename(),"description":"", "price":600,"enabled":true}
	original = offers.duplicate(true)
	original_animal_rows = animal_rows.duplicate(true)
	revision = FileAccess.get_sha256(LivestockCatalog.PATH)
	loaded = true
	_refresh()
	status.text = "Chọn vật nuôi gốc bên trái. Thêm, chỉnh giá, tên và bật bán bên phải."

func _animal_name_changed(value: String) -> void:
	if _animal_shop(loaded_shop) and animal_rows.has(active_id):
		animal_rows[active_id]["name"] = value
		_refresh()

func _animal_description_changed(value: String) -> void:
	if _animal_shop(loaded_shop) and animal_rows.has(active_id):
		animal_rows[active_id]["description"] = value
		save_button.disabled = not _dirty()

func _animal_enabled_changed(value: bool) -> void:
	if _animal_shop(loaded_shop) and animal_rows.has(active_id):
		animal_rows[active_id]["enabled"] = value
		_refresh()

func _save_animals() -> void:
	var path: String = LivestockCatalog.PATH
	if FileAccess.get_sha256(path) != revision:
		status.text = "Catalog đã thay đổi bên ngoài. Bỏ sửa và tải lại."
		return
	var roots: Array[String] = LivestockCatalog.roots()
	var rows: Dictionary = {}
	for id in offers:
		var row: Dictionary = animal_rows.get(id, {}).duplicate(true)
		if not roots.has(str(row.get("scene", ""))) or str(row.get("name", "")).strip_edges().is_empty():
			status.text = "Vật nuôi gốc hoặc tên không hợp lệ: " + str(id) + ". Hãy sửa hoặc bỏ khỏi shop."
			return
		row["price"] = int(offers[id])
		rows[id] = row
	var catalog: Dictionary = LivestockCatalog.read()
	catalog[loaded_shop] = rows
	var absolute: String = ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(path) and DirAccess.copy_absolute(absolute, absolute + ".bak") != OK:
		status.text = "Không sao lưu được catalog."
		return
	var f := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if f == null:
		status.text = "Không ghi được catalog."
		return
	f.store_string(JSON.stringify(catalog, "\t"))
	f.close()
	if DirAccess.rename_absolute(absolute + ".tmp", absolute) != OK:
		status.text = "Không thay thế được catalog; bản cũ được giữ."
		return
	revision = FileAccess.get_sha256(path)
	animal_rows = rows
	original_animal_rows = rows.duplicate(true)
	original = offers.duplicate(true)
	_refresh()
	status.text = "Đã lưu catalog vật nuôi. Khởi động lại server và client."
