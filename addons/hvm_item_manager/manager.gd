@tool
extends VBoxContainer

const Catalog = preload("res://addons/hvm_item_manager/catalog_export.gd")
var sync_label: Label
var export_dialog: ConfirmationDialog
var catalog_path_dialog: FileDialog
var pending_export: Dictionary = {}
var pending_path: String = ""

const ROOT := "res://scripts/Items"
const BACKUPS := "user://hvm_item_manager_backups"
const TYPES := ["Thức ăn / tiêu hao", "Trang bị", "Nguyên liệu", "Nhiệm vụ", "Công cụ", "Hạt giống"]
const GROUP_NAMES := ["Thức ăn / tiêu hao", "Trang bị", "Nguyên liệu", "Nhiệm vụ", "Công cụ", "Hạt giống", "Nông sản"]
const ItemScript = preload("res://scripts/ItemData.gd")
var property_filter = null
var tabs: TabBar
var section_keys: Array[String] = []
var crop_panel: VBoxContainer
var crop_summary: Label
var crop_stages: HBoxContainer
var crop_scroll: ScrollContainer
var crop_options: VBoxContainer
var harvest_picker: OptionButton
var harvest_paths: Array[String] = []
var harvest_search: LineEdit
var regrow_row: HBoxContainer
var paths: Array[String] = []
var visible_paths: Array[String] = []
var group_rows: Dictionary = {}
var collapsed_groups: Dictionary = {}
var search: LineEdit
var filter: OptionButton
var item_list: ItemList
var inspector: EditorInspector
var preview: TextureRect
var game_preview: VBoxContainer
var game_icon: TextureRect
var game_name: Label
var game_desc: Label
var game_tags: HBoxContainer
var game_amount: Label
const TagFactory = preload("res://scripts/UI/item_tag_factory.gd")
var heading: Label
var detail: Label
var status: Label
var save_btn: Button
var discard_btn: Button
var duplicate_btn: Button
var draft: ItemData
var source_path: String = ""
var original_id: String = ""
var source_hash: String = ""
var dirty: bool = false
var confirm_discard: ConfirmationDialog
var validation_dialog: AcceptDialog

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var toolbar := HBoxContainer.new()
	add_child(toolbar)
	var title := Label.new()
	title.text = "HVM ITEMS • 04"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toolbar.add_child(title)
	_button(toolbar, "+ Tạo", _new_item)
	duplicate_btn = _button(toolbar, "Nhân bản", _duplicate_item)
	_button(toolbar, "Làm mới", _refresh)
	save_btn = _button(toolbar, "Lưu item", _save)
	discard_btn = _button(toolbar, "Bỏ sửa", _ask_discard)
	var export_menu := MenuButton.new()
	export_menu.text = "Export PHP ▾"
	toolbar.add_child(export_menu)
	var popup := export_menu.get_popup()
	popup.add_item("Lưu & Export", 0)
	popup.add_item("Export tất cả", 1)
	popup.add_item("Kiểm tra catalog", 2)
	popup.add_item("Chọn items.json", 3)
	popup.id_pressed.connect(_export_action)
	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(split)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 220
	left.add_theme_constant_override("separation", 8)
	split.add_child(left)
	search = LineEdit.new()
	search.placeholder_text = "Tìm theo tên hoặc ID..."
	left.add_child(search)
	search.text_changed.connect(func(_s: String): _rebuild_list())
	filter = OptionButton.new()
	filter.add_item("Tất cả vật phẩm")
	for category in GROUP_NAMES:
		filter.add_item(category)
	left.add_child(filter)
	filter.item_selected.connect(func(_i: int): _rebuild_list())
	item_list = ItemList.new()
	item_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	item_list.fixed_icon_size = Vector2i(28, 28)
	item_list.add_theme_constant_override("v_separation", 6)
	item_list.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	left.add_child(item_list)
	item_list.item_selected.connect(_select_item)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 8)
	split.add_child(right)
	var summary := HBoxContainer.new()
	right.add_child(summary)
	preview = TextureRect.new()
	preview.custom_minimum_size = Vector2(76, 76)
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	summary.add_child(preview)
	var labels := VBoxContainer.new()
	labels.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary.add_child(labels)
	heading = Label.new()
	heading.text = "Chọn một vật phẩm"
	heading.add_theme_font_size_override("font_size", 20)
	labels.add_child(heading)
	detail = Label.new()
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	labels.add_child(detail)
	sync_label = Label.new()
	sync_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	labels.add_child(sync_label)
	tabs = TabBar.new()
	right.add_child(tabs)
	tabs.tab_changed.connect(_section_changed)
	crop_scroll = ScrollContainer.new()
	crop_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	crop_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(crop_scroll)
	crop_panel = VBoxContainer.new()
	crop_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	crop_panel.add_theme_constant_override("separation", 10)
	crop_scroll.add_child(crop_panel)
	_section_label(crop_panel, "1. Giai đoạn phát triển")
	crop_summary = Label.new()
	crop_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	crop_panel.add_child(crop_summary)
	var stage_scroll := ScrollContainer.new()
	stage_scroll.custom_minimum_size.y = 170
	stage_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	crop_panel.add_child(stage_scroll)
	crop_stages = HBoxContainer.new()
	crop_stages.add_theme_constant_override("separation", 8)
	stage_scroll.add_child(crop_stages)
	var repair := Button.new()
	repair.text = "Tự cân chỉnh số ngày theo số sprite"
	repair.pressed.connect(_repair_days)
	crop_panel.add_child(repair)
	_section_label(crop_panel, "2. Sprite cây trồng (kéo thả ảnh vào mảng)")
	crop_options = VBoxContainer.new()
	crop_options.add_theme_constant_override("separation", 8)
	crop_panel.add_child(crop_options)
	crop_scroll.hide()
	inspector = EditorInspector.new()
	inspector.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(inspector)
	inspector.property_edited.connect(_property_edited)
	_build_game_preview(right)
	var texture_inspector := EditorInspector.new()
	texture_inspector.name = "CropTextures"
	texture_inspector.custom_minimum_size.y = 170
	crop_panel.add_child(texture_inspector)
	crop_panel.move_child(texture_inspector, crop_options.get_index())
	texture_inspector.property_edited.connect(_property_edited)
	status = Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(status)
	confirm_discard = ConfirmationDialog.new()
	confirm_discard.title = "Bỏ thay đổi chưa lưu?"
	confirm_discard.dialog_text = "Các thay đổi trong bản nháp hiện tại sẽ bị bỏ."
	add_child(confirm_discard)
	confirm_discard.confirmed.connect(_discard)
	validation_dialog = AcceptDialog.new()
	validation_dialog.title = "Chưa thể lưu vật phẩm"
	add_child(validation_dialog)
	export_dialog = ConfirmationDialog.new()
	export_dialog.title = "Xác nhận xuất catalog PHP"
	add_child(export_dialog)
	export_dialog.confirmed.connect(_publish_catalog)
	catalog_path_dialog = FileDialog.new()
	catalog_path_dialog.title = "Chọn catalog items.json của API"
	catalog_path_dialog.access = FileDialog.ACCESS_FILESYSTEM
	catalog_path_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	catalog_path_dialog.filters = PackedStringArray(["items.json ; HVM catalog"])
	add_child(catalog_path_dialog)
	catalog_path_dialog.file_selected.connect(_catalog_selected)
	_refresh()

func _button(parent: HBoxContainer, label_text: String, action: Callable) -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.pressed.connect(action)
	parent.add_child(btn)
	return btn

func _scan(folder: String) -> void:
	var dir := DirAccess.open(folder)
	if dir == null:
		return
	for sub in dir.get_directories():
		if not sub.begins_with("."):
			_scan(folder.path_join(sub))
	for file in dir.get_files():
		if file.get_extension().to_lower() != "tres":
			continue
		var path := folder.path_join(file)
		if ResourceLoader.load(path) is ItemData:
			paths.append(path)

func _refresh() -> void:
	if dirty:
		_message("Lưu hoặc bỏ bản nháp trước khi làm mới.")
		return
	paths.clear()
	_scan(ROOT)
	paths.sort()
	_rebuild_list()
	if not source_path.is_empty() and paths.has(source_path):
		_open(source_path)
	elif not paths.is_empty():
		_open(paths[0])
	else:
		_clear_editor()
	_message("Đã tìm thấy %d ItemData." % paths.size())

func _rebuild_list() -> void:
	item_list.clear()
	visible_paths.clear()
	group_rows.clear()
	var query := search.text.strip_edges().to_lower()
	var produce_ids: Dictionary = {}
	for path in paths:
		var seed := ResourceLoader.load(path) as ItemData
		if seed != null and int(seed.type) == 5 and seed.harvest_item != null:
			produce_ids[seed.harvest_item.id] = true
	for category in [4, 5, 6, 0, 2, 1, 3]:
		if filter.selected > 0 and category != filter.selected - 1:
			continue
		var group: Array[String] = []
		for path in paths:
			var item := ResourceLoader.load(path) as ItemData
			if item == null:
				continue
			var group_id := int(item.type)
			if group_id in [0, 2] and (produce_ids.has(item.id) or path.begins_with(ROOT + "/Crops/")):
				group_id = 6
			if group_id != category:
				continue
			if not query.is_empty() and not (item.name.to_lower().contains(query) or item.id.to_lower().contains(query)):
				continue
			group.append(path)
		if group.is_empty():
			continue
		var collapsed: bool = query.is_empty() and bool(collapsed_groups.get(category, false))
		var arrow: String = "▸" if collapsed else "▾"
		var header_index: int = item_list.item_count
		item_list.add_item("%s %s (%d)" % [arrow, GROUP_NAMES[category].to_upper(), group.size()])
		group_rows[header_index] = category
		item_list.set_item_custom_fg_color(header_index, Color(0.65, 0.8, 1.0))
		item_list.set_item_custom_bg_color(header_index, Color(0.20, 0.24, 0.30))
		if not query.is_empty():
			item_list.set_item_tooltip(header_index, "Tự mở khi tìm kiếm; xóa từ khóa để trở về trạng thái cũ")
		else:
			item_list.set_item_tooltip(header_index, "Bấm để mở rộng" if collapsed else "Bấm để thu gọn")
		visible_paths.append("")
		if collapsed:
			continue
		for path in group:
			var item := ResourceLoader.load(path) as ItemData
			item_list.add_item("%s  [%s]" % [item.name, item.id], item.icon)
			visible_paths.append(path)
	_restore_selection()

func _restore_selection() -> void:
	item_list.deselect_all()
	var index := -1 if source_path.is_empty() else visible_paths.find(source_path)
	if index >= 0:
		item_list.select(index)

func _select_item(index: int) -> void:
	# Group headers only change visibility; never discard or replace the draft.
	if group_rows.has(index):
		if not search.text.strip_edges().is_empty():
			_restore_selection()
			return
		var category: int = int(group_rows[index])
		collapsed_groups[category] = not bool(collapsed_groups.get(category, false))
		_rebuild_list()
		return
	if dirty:
		_restore_selection()
		_message("Lưu hoặc bỏ bản nháp trước khi chuyển item.")
		return
	if index >= 0 and index < visible_paths.size() and not visible_paths[index].is_empty():
		_open(visible_paths[index])

func _open(path: String) -> void:
	var item := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as ItemData
	if item == null:
		_message("Không đọc được: " + path)
		return
	source_path = path
	original_id = item.id
	source_hash = FileAccess.get_sha256(path)
	_set_draft(_copy_item(item), false)
	_restore_selection()

# Separate editable containers; preserve links to existing external assets/items.
func _copy_item(item: ItemData) -> ItemData:
	var result := item.duplicate(false) as ItemData
	for property in item.get_property_list():
		if (int(property.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE) == 0:
			continue
		var key: String = str(property.name)
		var value: Variant = item.get(key)
		if value is Array or value is Dictionary:
			result.set(key, value.duplicate(true))
	return result

func _set_draft(item: ItemData, changed: bool) -> void:
	draft = item
	dirty = changed
	_build_tabs()
	_update_header()

func _clear_editor() -> void:
	source_path = ""
	original_id = ""
	source_hash = ""
	_set_draft(null, false)

func _new_item() -> void:
	if dirty:
		_message("Lưu hoặc bỏ bản nháp hiện tại trước.")
		return
	source_path = ""
	original_id = ""
	source_hash = ""
	var item := ItemScript.new() as ItemData
	item.name = "Item mới"
	_set_draft(item, true)
	_restore_selection()
	_message("Nhập ID duy nhất, tên và các thông số rồi bấm Lưu item.")

func _duplicate_item() -> void:
	if draft == null or dirty:
		_message("Hãy chọn và lưu item gốc trước khi nhân bản.")
		return
	var copy := _copy_item(draft)
	copy.id = ""
	copy.name += " (bản sao)"
	source_path = ""
	original_id = ""
	source_hash = ""
	_set_draft(copy, true)
	_restore_selection()
	_message("Bản sao chưa lưu. Nhập ID mới để tạo một Resource riêng.")

func _property_edited(property: String) -> void:
	dirty = true
	_update_header()
	if property == "type":
		_build_tabs.call_deferred()
	else:
		if property.begins_with("crop_textures"):
			_normalize_days()
		_update_crop.call_deferred()

func _build_tabs() -> void:
	tabs.set_block_signals(true)
	tabs.clear_tabs()
	section_keys.clear()
	if draft != null:
		_add_section("Thông tin", "basic")
		_add_section("Giá / tag", "trade")
		match int(draft.type):
			0: _add_section("Thức ăn", "food")
			1: _add_section("Trang bị", "equip")
			4: _add_section("Công cụ", "tool")
			5: _add_section("Cây trồng", "crop")
		if tabs.tab_count > 0:
			tabs.current_tab = 0
	tabs.set_block_signals(false)
	_section_changed(0)

func _add_section(label_text: String, key: String) -> void:
	tabs.add_tab(label_text)
	section_keys.append(key)

func _section_changed(index: int) -> void:
	inspector.edit(null)
	var texture_inspector := crop_panel.get_node("CropTextures") as EditorInspector
	texture_inspector.edit(null)
	property_filter.target = draft
	property_filter.section = section_keys[index] if index >= 0 and index < section_keys.size() else "basic"
	var is_crop: bool = draft != null and property_filter.section == "crop"
	inspector.visible = not is_crop
	crop_scroll.visible = is_crop
	if is_crop:
		texture_inspector.edit(draft)
	else:
		inspector.edit(draft)
	_update_crop()
	_update_game_preview()

func _section_label(parent: VBoxContainer, value: String) -> void:
	parent.add_child(HSeparator.new())
	var label := Label.new()
	label.text = value
	label.add_theme_color_override("font_color", Color(0.65, 0.82, 1.0))
	parent.add_child(label)

func _normalize_days() -> void:
	if draft == null:
		return
	var expected: int = maxi(0, draft.crop_textures.size() - 2)
	var values: Array[int] = []
	for i in range(expected):
		values.append(maxi(1, draft.grow_days[i]) if i < draft.grow_days.size() else 1)
	draft.grow_days = values

func _repair_days() -> void:
	_normalize_days()
	_mark_crop_changed()
	_update_crop()

func _mark_crop_changed() -> void:
	dirty = true
	_update_header()
	_update_crop_summary()

func _update_crop_summary() -> void:
	if draft == null:
		return
	var total: int = 0
	for days in draft.grow_days:
		total += days
	var warning: String = _crop_error()
	crop_summary.text = "Trưởng thành: %d ngày | %d sprite" % [total, draft.crop_textures.size()]
	if draft.grow_days.size() != maxi(0, draft.crop_textures.size() - 2):
		crop_summary.text = "Số ngày chưa khớp sprite. Bấm Tự cân chỉnh hoặc sửa ngày dưới ảnh."
	if not warning.is_empty():
		crop_summary.add_theme_color_override("font_color", Color(1.0, 0.76, 0.42))
		crop_summary.text += "\n⚠ " + warning
	else:
		crop_summary.add_theme_color_override("font_color", Color(0.64, 0.88, 0.65))
		crop_summary.text += "\nCấu hình cây trồng hợp lệ."

func _day_changed(value: float, index: int) -> void:
	_normalize_days()
	if index < draft.grow_days.size():
		draft.grow_days[index] = int(value)
	_mark_crop_changed()

func _spin(parent: Control, value: int, action: Callable) -> SpinBox:
	var spin := SpinBox.new()
	spin.min_value = 1
	spin.max_value = maxi(999, value)
	spin.allow_greater = true
	spin.value = maxi(1, value)
	spin.suffix = " ngày"
	spin.value_changed.connect(action)
	parent.add_child(spin)
	return spin

func _season_changed(enabled: bool, season: int) -> void:
	if enabled and not draft.seasons.has(season):
		draft.seasons.append(season)
	elif not enabled:
		draft.seasons.erase(season)
	draft.seasons.sort()
	_mark_crop_changed()

func _set_water(enabled: bool) -> void:
	draft.need_water = enabled
	_mark_crop_changed()

func _set_regrow(enabled: bool) -> void:
	draft.regrow = enabled
	if enabled and draft.regrow_days < 1:
		draft.regrow_days = 1
	regrow_row.visible = enabled
	_mark_crop_changed()

func _set_regrow_days(value: float) -> void:
	draft.regrow_days = int(value)
	_mark_crop_changed()

func _set_wither_days(value: float) -> void:
	draft.wither_days = int(value)
	_mark_crop_changed()

func _fill_harvest(query: String = "") -> void:
	harvest_picker.clear()
	harvest_paths.clear()
	harvest_picker.add_item("Chưa chọn nông sản")
	harvest_paths.append("")
	var selected: int = 0
	var current: String = draft.harvest_item.resource_path if draft.harvest_item != null else ""
	for path in paths:
		var item := ResourceLoader.load(path) as ItemData
		if item == null or item.id == draft.id or int(item.type) == 5:
			continue
		if path != current and not (item.name + " " + item.id).to_lower().contains(query.to_lower()):
			continue
		if item.icon != null:
			harvest_picker.add_icon_item(item.icon, "%s [%s]" % [item.name, item.id])
		else:
			harvest_picker.add_item("%s [%s]" % [item.name, item.id])
		harvest_paths.append(path)
		if path == current:
			selected = harvest_paths.size() - 1
	harvest_picker.select(selected)

func _harvest_selected(index: int) -> void:
	if index < 0 or index >= harvest_paths.size():
		return
	var path: String = harvest_paths[index]
	draft.harvest_item = null if path.is_empty() else ResourceLoader.load(path) as ItemData
	_mark_crop_changed()

func _update_crop() -> void:
	for child in crop_stages.get_children():
		crop_stages.remove_child(child)
		child.queue_free()
	for child in crop_options.get_children():
		crop_options.remove_child(child)
		child.queue_free()
	if draft == null or property_filter.section != "crop":
		return
	var count: int = draft.crop_textures.size()
	for i in range(count):
		var card := PanelContainer.new()
		card.custom_minimum_size.x = 115
		crop_stages.add_child(card)
		var cell := VBoxContainer.new()
		card.add_child(cell)
		var image := TextureRect.new()
		image.custom_minimum_size = Vector2(96, 80)
		image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		image.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		image.texture = draft.crop_textures[i]
		cell.add_child(image)
		var label := Label.new()
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.text = "Cây héo" if i == count - 1 else ("Thu hoạch" if i == count - 2 else ("Hạt giống" if i == 0 else "Giai đoạn %d" % i))
		cell.add_child(label)
		if i < count - 2:
			_spin(cell, draft.grow_days[i] if i < draft.grow_days.size() else 1, _day_changed.bind(i))
	_section_label(crop_options, "3. Mùa vụ và chăm sóc")
	var seasons_row := HBoxContainer.new()
	crop_options.add_child(seasons_row)
	var names: Array[String] = ["Xuân", "Hạ", "Thu", "Đông"]
	for i in range(4):
		var check := CheckBox.new()
		check.text = names[i]
		check.button_pressed = draft.seasons.has(i)
		check.toggled.connect(_season_changed.bind(i))
		seasons_row.add_child(check)
	var water := CheckBox.new()
	water.text = "Cần tưới nước"
	water.button_pressed = draft.need_water
	water.toggled.connect(_set_water)
	crop_options.add_child(water)
	_section_label(crop_options, "4. Thu hoạch và tái sinh")
	harvest_search = LineEdit.new()
	harvest_search.placeholder_text = "Tìm nông sản theo tên / ID..."
	crop_options.add_child(harvest_search)
	harvest_picker = OptionButton.new()
	harvest_picker.fit_to_longest_item = false
	crop_options.add_child(harvest_picker)
	_fill_harvest()
	harvest_search.text_changed.connect(_fill_harvest)
	harvest_picker.item_selected.connect(_harvest_selected)
	var regrow := CheckBox.new()
	regrow.text = "Cho phép tái thu hoạch"
	regrow.button_pressed = draft.regrow
	crop_options.add_child(regrow)
	regrow_row = HBoxContainer.new()
	crop_options.add_child(regrow_row)
	var regrow_label := Label.new()
	regrow_label.text = "Mọc lại sau"
	regrow_row.add_child(regrow_label)
	_spin(regrow_row, draft.regrow_days, _set_regrow_days)
	regrow_row.visible = draft.regrow
	regrow.toggled.connect(_set_regrow)
	var wither_row := HBoxContainer.new()
	crop_options.add_child(wither_row)
	var wither_label := Label.new()
	wither_label.text = "Héo sau khi trưởng thành"
	wither_row.add_child(wither_label)
	_spin(wither_row, draft.wither_days, _set_wither_days)
	_update_crop_summary()

func _crop_error() -> String:
	if draft == null or int(draft.type) != 5:
		return ""
	if draft.crop_textures.size() < 3:
		return "Cần ít nhất 3 sprite: hạt, trưởng thành, héo."
	for texture in draft.crop_textures:
		if texture == null:
			return "Có stage thiếu sprite."
	if draft.grow_days.size() != draft.crop_textures.size() - 2:
		return "Số grow_days phải bằng số sprite trừ 2 (trưởng thành và héo)."
	for days in draft.grow_days:
		if days < 1:
			return "Ngày tăng trưởng phải >= 1."
	if draft.harvest_item == null or draft.harvest_item.id.is_empty() or draft.harvest_item.id == draft.id or draft.harvest_item.resource_path.is_empty():
		return "Chưa chọn nông sản. Tạo và lưu vật phẩm thu hoạch trước, rồi chọn trong mục 4."
	if draft.seasons.is_empty():
		return "Chọn ít nhất một mùa (0–3)."
	for season in draft.seasons:
		if season < 0 or season > 3:
			return "Mùa chỉ nhận 0–3."
	if draft.wither_days < 1 or (draft.regrow and draft.regrow_days < 1):
		return "Ngày héo và mọc lại phải >= 1."
	return ""


func _update_header() -> void:
	save_btn.disabled = draft == null or not dirty
	discard_btn.disabled = not dirty
	duplicate_btn.disabled = draft == null or dirty
	_update_sync_label()
	if draft == null:
		heading.text = "Chưa chọn item"
		detail.text = ""
		preview.texture = null
		_update_game_preview()
		return
	heading.text = draft.name + ("  *" if dirty else "")
	detail.text = "%s  |  %s\n%s" % [draft.id, TYPES[int(draft.type)] if int(draft.type) >= 0 and int(draft.type) < TYPES.size() else "Loại không hợp lệ", source_path if not source_path.is_empty() else "Bản nháp mới"]
	preview.texture = draft.icon
	_update_game_preview()

func _ask_discard() -> void:
	if dirty:
		confirm_discard.popup_centered()

func _discard() -> void:
	if source_path.is_empty():
		_clear_editor()
	else:
		_open(source_path)
	_message("Đã bỏ bản nháp.")

func _validate() -> String:
	if draft.id.strip_edges().is_empty() or draft.name.strip_edges().is_empty():
		return "ID và tên không được để trống."
	if not source_path.is_empty() and draft.id != original_id:
		return "Không đổi ID item đã tồn tại: dữ liệu người chơi và PHP tham chiếu ID này."
	if source_path.is_empty() and not draft.id.is_valid_identifier():
		return "ID mới chỉ dùng chữ, số, dấu gạch dưới và không bắt đầu bằng số."
	if draft.max_stack < 1 or draft.price < 0:
		return "Max stack phải >= 1 và giá không âm."
	if int(draft.type) < 0 or int(draft.type) >= TYPES.size():
		return "Loại item không hợp lệ."
	var crop_error := _crop_error()
	if not crop_error.is_empty():
		return crop_error
	paths.clear()
	_scan(ROOT)
	for path in paths:
		if path == source_path:
			continue
		var other := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as ItemData
		if other != null and other.id == draft.id:
			return "Trùng ID với " + path
	return ""

func _save() -> void:
	if draft == null:
		return
	validation_dialog.title = "Chưa thể lưu vật phẩm"
	var error := _validate()
	if not error.is_empty():
		_message(error)
		validation_dialog.dialog_text = error
		validation_dialog.popup_centered()
		return
	var path := source_path
	var backup := ""
	if path.is_empty():
		path = ROOT.path_join(draft.id + ".tres")
		if FileAccess.file_exists(path):
			_message("File đã tồn tại: " + path)
			return
	else:
		if FileAccess.get_sha256(path) != source_hash:
			_message("File đã đổi bên ngoài Item Manager. Bỏ bản nháp và làm mới trước khi sửa tiếp.")
			return
		var folder := ProjectSettings.globalize_path(BACKUPS)
		if DirAccess.make_dir_recursive_absolute(folder) != OK:
			_message("Không tạo được thư mục backup. Chưa lưu.")
			return
		backup = folder.path_join("%s_%d_%d.tres" % [path.get_file().get_basename(), int(Time.get_unix_time_from_system()), Time.get_ticks_usec()])
		if DirAccess.copy_absolute(ProjectSettings.globalize_path(path), backup) != OK:
			_message("Không sao lưu được Resource. Chưa lưu.")
			return
	var result := ResourceSaver.save(draft, path)
	if result != OK:
		if not backup.is_empty():
			var restored := DirAccess.copy_absolute(backup, ProjectSettings.globalize_path(path))
			_message("Lỗi lưu %d; kết quả khôi phục %d. Backup: %s" % [result, restored, backup])
		else:
			_message("Lỗi lưu Resource: %d" % result)
		return
	# Refresh the cached resource in place, so other editor references see the saved values.
	ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE)
	EditorInterface.get_resource_filesystem().scan()
	dirty = false
	source_path = path
	_refresh()
	_message("Đã lưu " + path + ". Chưa export PHP; dùng menu Export PHP.")

func _message(value: String) -> void:
	status.text = value


# Editor-only approximation of the inventory information card. Never starts game logic.
func _build_game_preview(parent: VBoxContainer) -> void:
	game_preview = VBoxContainer.new()
	parent.add_child(game_preview)
	_section_label(game_preview, "Preview trong game • Túi đồ")
	var panel := PanelContainer.new()
	panel.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.94, 0.8, 0.53, 1)
	style.border_color = Color(0.47, 0.26, 0.13, 1)
	style.set_border_width_all(2)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", style)
	game_preview.add_child(panel)
	var layout := HBoxContainer.new()
	layout.add_theme_constant_override("separation", 14)
	panel.add_child(layout)
	game_icon = TextureRect.new()
	game_icon.custom_minimum_size = Vector2(77, 80)
	game_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	game_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	layout.add_child(game_icon)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 5)
	layout.add_child(body)
	game_name = _preview_label(body, 22)
	var tag_row := HBoxContainer.new()
	body.add_child(tag_row)
	game_tags = HBoxContainer.new()
	game_tags.add_theme_constant_override("separation", 4)
	tag_row.add_child(game_tags)
	game_amount = _preview_label(tag_row, 14)
	game_amount.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	game_amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	game_desc = _preview_label(body, 16)
	game_desc.custom_minimum_size.y = 57
	game_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var note := Label.new()
	note.text = "Xem trước bản nháp • Số lượng và nước là dữ liệu minh họa."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	game_preview.add_child(note)
	game_preview.hide()

func _preview_label(parent: Control, font_size: int) -> Label:
	var label := Label.new()
	label.add_theme_color_override("font_color", Color(0.26, 0.13, 0.06, 1))
	label.add_theme_font_size_override("font_size", font_size)
	parent.add_child(label)
	return label

func _update_game_preview() -> void:
	if not is_instance_valid(game_preview):
		return
	game_preview.visible = draft != null and property_filter.section in ["basic", "trade"]
	if draft == null:
		return
	game_icon.texture = draft.icon
	game_name.text = draft.name
	game_desc.text = draft.description
	if draft.tool_type == ItemData.ToolType.WATERING_CAN:
		game_desc.text += "\nLượng nước: 30/30"
	game_amount.visible = draft.max_stack > 1
	game_amount.text = "Số lượng: 1"
	TagFactory.refresh(game_tags, draft)


func _update_sync_label() -> void:
	if not is_instance_valid(sync_label):
		return
	if draft == null:
		sync_label.text = ""
		return
	if dirty:
		sync_label.text = "PHP: Bản nháp chưa lưu"
		return
	var catalog := Catalog.read_catalog(Catalog.target())
	if catalog.has("error"):
		sync_label.text = "PHP: Chưa đọc được catalog"
		return
	var data: Dictionary = catalog.data
	if not data.items.has(draft.id):
		sync_label.text = "PHP: Chưa export"
		return
	var matches := true
	for key in Catalog.entry(draft):
		if not Catalog.same(Catalog.entry(draft)[key], data.items[draft.id].get(key)):
			matches = false
	var crop_data := Catalog.crop(draft)
	if crop_data.is_empty():
		matches = matches and not data.crops.has(draft.id)
	else:
		for key in crop_data:
			if not Catalog.same(crop_data[key], data.crops.get(draft.id, {}).get(key)):
				matches = false
	sync_label.text = "PHP: Khớp catalog" if matches else "PHP: Có thay đổi cần export"

func _catalog_selected(path: String) -> void:
	if path.get_file().to_lower() != "items.json":
		_message("Hãy chọn đúng file items.json.")
		return
	var result := Catalog.read_catalog(path)
	if result.has("error"):
		_message(str(result.error))
		return
	EditorInterface.get_editor_settings().set_project_metadata("hvm_item_manager", "catalog_path", path)
	_update_sync_label()
	_message("Catalog PHP: " + path)

func _export_action(id: int) -> void:
	if id == 3:
		catalog_path_dialog.current_path = Catalog.target()
		catalog_path_dialog.popup_centered_ratio(0.7)
		return
	if id == 0 and dirty:
		_save()
		if dirty:
			return
	if dirty:
		_message("Lưu hoặc bỏ bản nháp trước khi kiểm tra/export.")
		return
	pending_path = Catalog.target()
	pending_export = Catalog.prepare(pending_path)
	var errors: Array[String] = pending_export.errors
	if not errors.is_empty():
		validation_dialog.title = "Catalog chưa hợp lệ"
		validation_dialog.dialog_text = "Không ghi file PHP. %d lỗi:\n%s" % [errors.size(), "\n".join(PackedStringArray(errors.slice(0, 15)))]
		validation_dialog.popup_centered()
		_message("Catalog có %d lỗi. Không ghi PHP." % errors.size())
		for error in errors:
			print(error)
		return
	var summary := "%d item • %d cây trồng\nThêm mới: %d | Cập nhật: %d\n%s" % [pending_export.data.items.size(), pending_export.data.crops.size(), pending_export.added, pending_export.changed, pending_path]
	if id == 2:
		validation_dialog.title = "Kiểm tra catalog: PASS"
		validation_dialog.dialog_text = summary
		validation_dialog.popup_centered()
		_message("Kiểm tra PASS. Chưa ghi PHP.")
		return
	export_dialog.dialog_text = summary + "\nTắt game server/client trước khi export; khởi động lại sau khi hoàn tất. Catalog cũ sẽ được sao lưu."
	export_dialog.popup_centered()

func _publish_catalog() -> void:
	# Rebuild from disk after confirmation; don't publish a stale snapshot.
	var fresh := Catalog.prepare(pending_path)
	if dirty or not fresh.errors.is_empty() or fresh.get("hash") != pending_export.get("hash") or not Catalog.same(fresh.data, pending_export.data):
		_message("Dữ liệu đã đổi hoặc có lỗi; hãy kiểm tra/export lại.")
		return
	var result := Catalog.publish(pending_path, fresh)
	_update_sync_label()
	_message(result)
	validation_dialog.title = "Export PHP" if result.begins_with("OK:") else "Export thất bại"
	validation_dialog.dialog_text = result
	validation_dialog.popup_centered()
