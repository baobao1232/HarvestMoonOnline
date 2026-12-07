@tool
extends VBoxContainer

const PATH := "res://data/animal_framework.json"
const MapPreview := preload("res://addons/hvm_entity_editor_shared/spawn_map.gd")
var scene_path := ""
var document: Dictionary = {}
var rows: Array = []
var original_hash := ""
var valid_catalog := false
var loaded := false
var dirty := false
var loading_fields := false
var current_index := -1
var current_map := ""
var map_paths: Array[String] = []
var fields: Dictionary = {}
var preview: Control
var map_picker: OptionButton
var point_list: ItemList
var species_label: Label
var detail: Label
var status: Label
var coordinates: Label
var cursor_label: Label
var enabled_box: CheckBox
var temperament: OptionButton
var add_button: Button
var save_button: Button
var delete_button: Button
var reload_dialog: ConfirmationDialog
var delete_dialog: ConfirmationDialog
var pending_delete := -1

func _ready() -> void:
	name = "Spawn"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var top := HFlowContainer.new()
	add_child(top)
	map_picker = OptionButton.new()
	map_picker.custom_minimum_size.x = 175
	top.add_child(map_picker)
	map_picker.item_selected.connect(_choose_map)
	_button(top, "Vừa map", func(): preview.call("fit_map"))
	var overlay := CheckBox.new()
	overlay.text = "Collision"
	overlay.button_pressed = true
	top.add_child(overlay)
	overlay.toggled.connect(_overlay_changed)
	add_button = _button(top,"+ Đặt spawn",_toggle_add)
	add_button.toggle_mode = true
	_button(top,"Tải lại catalog",_request_reload)
	save_button = _button(top,"Lưu spawn",_save)
	species_label = Label.new()
	add_child(species_label)
	var split := HSplitContainer.new()
	split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(split)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.custom_minimum_size = Vector2(260,240)
	split.add_child(left)
	preview = MapPreview.new()
	preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(preview)
	preview.connect("point_clicked",_add_at)
	preview.connect("point_moved",_move_at)
	preview.connect("point_selected",_select_point)
	preview.connect("cursor_changed",_show_cursor)
	cursor_label = Label.new()
	left.add_child(cursor_label)
	cursor_label.text = "Cuộn: zoom | Giữ chuột giữa/phải: pan | Kéo điểm: di chuyển"
	var right_scroll := ScrollContainer.new()
	right_scroll.custom_minimum_size.x = 260
	right_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	split.add_child(right_scroll)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_scroll.add_child(right)
	var title := Label.new()
	title.text = "ĐIỂM SPAWN TRÊN MAP"
	right.add_child(title)
	point_list = ItemList.new()
	point_list.custom_minimum_size.y = 145
	point_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_child(point_list)
	point_list.item_selected.connect(_list_selected)
	delete_button = _button(right,"Xóa điểm đã chọn",_request_delete)
	detail = Label.new()
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(detail)
	coordinates = Label.new()
	right.add_child(coordinates)
	enabled_box = CheckBox.new()
	enabled_box.text = "Bật spawn server"
	right.add_child(enabled_box)
	enabled_box.toggled.connect(_enabled_changed)
	temperament = OptionButton.new()
	temperament.add_item("Hiền lành")
	temperament.add_item("Nhút nhát")
	right.add_child(temperament)
	temperament.item_selected.connect(_temperament_changed)
	for spec in [["walk","Tốc độ đi",0,100,20],["run","Tốc độ chạy",0,200,90],["radius","Bán kính đi lại",1,256,48],["detect","Tầm phát hiện",0,256,48]]:
		var row := HBoxContainer.new()
		right.add_child(row)
		var label := Label.new()
		label.text = str(spec[1])
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		var spin := SpinBox.new()
		spin.min_value = float(spec[2])
		spin.max_value = float(spec[3])
		spin.value = float(spec[4])
		spin.step = 1.0
		row.add_child(spin)
		var key: String = str(spec[0])
		fields[key] = spin
		spin.value_changed.connect(_field_changed.bind(key))
	status = Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(status)
	reload_dialog = ConfirmationDialog.new()
	reload_dialog.dialog_text = "Bỏ toàn bộ thay đổi spawn chưa lưu và tải lại catalog?"
	add_child(reload_dialog)
	reload_dialog.confirmed.connect(_load_catalog)
	delete_dialog = ConfirmationDialog.new()
	delete_dialog.dialog_text = "Xóa điểm spawn đã chọn khỏi bản nháp?"
	add_child(delete_dialog)
	delete_dialog.confirmed.connect(_delete_selected)
	_set_fields()

func _button(parent: Node, caption: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	parent.add_child(button)
	button.pressed.connect(callback)
	return button

func set_species(path: String) -> void:
	scene_path = path if path.begins_with("res://scn/Animals/") and path.ends_with(".tscn") else ""
	if is_instance_valid(species_label):
		species_label.text = "Loài sẽ đặt: " + (scene_path.get_file().get_basename() if not scene_path.is_empty() else "Chọn scene động vật đã lưu bên trái")
		if loaded:
			_update_buttons()

func open_for(path: String) -> void:
	set_species(path)
	if not loaded:
		_load_catalog()

func _scan_maps(folder: String) -> void:
	var directory := DirAccess.open(folder)
	if directory == null:
		return
	for sub in directory.get_directories():
		if not sub.begins_with("."):
			_scan_maps(folder.path_join(sub))
	for file in directory.get_files():
		if file.get_extension().to_lower() == "tscn":
			map_paths.append(folder.path_join(file))

func _load_catalog() -> void:
	loaded = true
	valid_catalog = false
	dirty = false
	current_index = -1
	document = {"animals":[]}
	rows = []
	original_hash = ""
	if FileAccess.file_exists(PATH):
		original_hash = FileAccess.get_sha256(PATH)
		var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		if not raw is Dictionary or not raw.get("animals") is Array:
			status.text = "Catalog lỗi. Không ghi đè."
			_refresh_points()
			return
		document = raw
		for entry in raw.animals:
			if not entry is Dictionary:
				status.text = "Catalog có dòng không hợp lệ. Không ghi đè."
				_refresh_points()
				return
			rows.append(entry.duplicate(true))
	valid_catalog = true
	map_paths.clear()
	_scan_maps("res://scn/Maps")
	map_paths.sort()
	map_picker.clear()
	for path in map_paths:
		map_picker.add_item(path.trim_prefix("res://scn/Maps/").get_basename())
	var wanted := current_map
	if wanted.is_empty():
		for d in rows:
			if d.get("scene") == scene_path and map_paths.has(str(d.get("map",""))):
				wanted = str(d.map)
				break
	if wanted.is_empty():
		wanted = "res://scn/Maps/forest.tscn"
	if not map_paths.is_empty():
		var index := map_paths.find(wanted)
		index = maxi(index,0)
		map_picker.select(index)
		_choose_map(index)
	else:
		status.text = "Không tìm thấy map trong scn/Maps."
		_refresh_points()

func _choose_map(index: int) -> void:
	if index < 0 or index >= map_paths.size():
		return
	current_map = map_paths[index]
	current_index = -1
	add_button.set_pressed_no_signal(false)
	preview.set("add_mode",false)
	var ok: bool = preview.call("load_map",current_map)
	_refresh_points()
	if ok:
		status.text = "Map thật (scene tĩnh). Đỏ: collision. Cam: động vật đặt sẵn. Chọn + Đặt spawn rồi bấm map."
	else:
		status.text = "Không đọc được Sprite2D Map. Không thể đặt spawn trên map này."

func _overlay_changed(value: bool) -> void:
	preview.set("show_collision",value)
	preview.queue_redraw()

func _request_reload() -> void:
	if dirty:
		reload_dialog.popup_centered()
	else:
		_load_catalog()

func _toggle_add() -> void:
	if not valid_catalog or scene_path.is_empty() or not bool(preview.get("map_ok")):
		add_button.set_pressed_no_signal(false)
		preview.set("add_mode",false)
		return
	preview.set("add_mode",add_button.button_pressed)
	status.text = "Bấm chuột trái lên map để thêm từng cá thể." if add_button.button_pressed else "Chọn hoặc kéo điểm spawn đã có."

func _add_at(world: Vector2) -> void:
	if not valid_catalog or scene_path.is_empty() or not ResourceLoader.exists(scene_path,"PackedScene"):
		return
	if not bool(preview.call("point_allowed",world)):
		status.text = "Điểm nằm ngoài map hoặc trên collision tĩnh. Chọn vị trí khác."
		return
	var count := 0
	for d in rows:
		if d.get("map") == current_map:
			count += 1
	if count >= 128:
		status.text = "Giới hạn 128 điểm spawn mỗi map."
		return
	var d := {"spawn_id":"spawn_"+Crypto.new().generate_random_bytes(12).hex_encode(),"scene":scene_path,"map":current_map,"enabled":true,"x":world.x,"y":world.y,"walk":20,"run":90,"radius":48,"detect":48,"temperament":"shy"}
	# Copy behavior settings from the last point of the same species, not its ID/position.
	for i in range(rows.size()-1,-1,-1):
		var old: Dictionary = rows[i]
		if old.get("scene") == scene_path:
			for key in ["walk","run","radius","detect","temperament"]:
				d[key] = old.get(key,d[key])
			break
	rows.append(d)
	current_index = rows.size()-1
	_mark_dirty()
	_refresh_points()
	for existing in preview.get("placed"):
		if existing.get("scene") == scene_path:
			status.text = "Lưu ý: map có scene loài này đặt sẵn (mốc cam). Spawn mới có thể tạo thêm cá thể."
			break

func _move_at(index: int, world: Vector2) -> void:
	if index < 0 or index >= rows.size() or not valid_catalog:
		return
	if not bool(preview.call("point_allowed",world)):
		status.text = "Không di chuyển: vị trí ngoài map hoặc trùng collision."
		return
	rows[index]["x"] = world.x
	rows[index]["y"] = world.y
	current_index = index
	_mark_dirty()
	_refresh_points()

func _show_cursor(world: Vector2) -> void:
	cursor_label.text = "X %d | Y %d   •   Cuộn: zoom • Chuột giữa/phải: pan • Kéo điểm: di chuyển" % [int(world.x),int(world.y)]

func _list_selected(index: int) -> void:
	if index >= 0 and index < point_list.item_count:
		_select_point(int(point_list.get_item_metadata(index)))

func _select_point(index: int) -> void:
	if index < 0 or index >= rows.size():
		return
	current_index = index
	# Do not rebuild ItemList while it emits item_selected.
	for i in range(point_list.item_count):
		if int(point_list.get_item_metadata(i)) == index:
			point_list.select(i)
			break
	preview.call("set_points",rows,current_index)
	_set_fields()
	_update_buttons()

func _refresh_points() -> void:
	point_list.clear()
	for i in range(rows.size()):
		var d: Dictionary = rows[i]
		if d.get("map","") != current_map or current_map.is_empty():
			continue
		var label := "%s #%d (%d, %d)%s" % [str(d.get("scene","")).get_file().get_basename(),i+1,int(d.get("x",0)),int(d.get("y",0)),"" if d.get("enabled",false) else " [Tắt]"]
		point_list.add_item(label)
		var item := point_list.item_count-1
		point_list.set_item_metadata(item,i)
		if i == current_index:
			point_list.select(item)
	preview.call("set_points",rows,current_index)
	_set_fields()
	_update_buttons()

func _set_fields() -> void:
	loading_fields = true
	var has_point := valid_catalog and current_index >= 0 and current_index < rows.size()
	delete_button.disabled = not has_point
	enabled_box.disabled = not has_point
	temperament.disabled = not has_point
	var d: Dictionary = rows[current_index] if has_point else {}
	detail.text = str(d.get("scene","")).get_file().get_basename() if has_point else "Chọn một điểm trên map hoặc danh sách."
	coordinates.text = "X %d | Y %d" % [int(d.get("x",0)),int(d.get("y",0))] if has_point else ""
	enabled_box.set_pressed_no_signal(bool(d.get("enabled",false)))
	temperament.select(0 if d.get("temperament","shy") == "calm" else 1)
	var defaults := {"walk":20,"run":90,"radius":48,"detect":48}
	for key in fields:
		var spin: SpinBox = fields[key]
		spin.editable = has_point
		spin.set_value_no_signal(float(d.get(key,defaults[key])))
	loading_fields = false

func _update_buttons() -> void:
	add_button.disabled = not valid_catalog or scene_path.is_empty() or not bool(preview.get("map_ok"))
	save_button.disabled = not valid_catalog or not dirty
	if add_button.disabled:
		add_button.set_pressed_no_signal(false)
		preview.set("add_mode",false)

func _enabled_changed(value: bool) -> void:
	if not loading_fields and current_index >= 0 and current_index < rows.size():
		var d: Dictionary = rows[current_index]
		if value and not bool(preview.call("point_allowed",Vector2(float(d.get("x",0)),float(d.get("y",0))))):
			enabled_box.set_pressed_no_signal(false)
			status.text = "Điểm spawn chưa hợp lệ. Kéo sang vùng đất trống trước."
			return
		d["enabled"] = value
		_mark_dirty()
		_refresh_points()

func _temperament_changed(index: int) -> void:
	if not loading_fields and current_index >= 0 and current_index < rows.size():
		rows[current_index]["temperament"] = "calm" if index == 0 else "shy"
		_mark_dirty()

func _field_changed(value: float, key: String) -> void:
	if not loading_fields and current_index >= 0 and current_index < rows.size():
		rows[current_index][key] = value
		_mark_dirty()
		preview.queue_redraw()

func _mark_dirty() -> void:
	dirty = true
	status.text = "Bản nháp spawn chưa lưu. Lưu spawn trước khi tắt Godot; restart server sau khi lưu."
	_update_buttons()

func _request_delete() -> void:
	if current_index >= 0 and current_index < rows.size():
		pending_delete = current_index
		delete_dialog.popup_centered()

func _delete_selected() -> void:
	if pending_delete >= 0 and pending_delete < rows.size():
		rows.remove_at(pending_delete)
		current_index = -1
		_mark_dirty()
		_refresh_points()
	pending_delete = -1

func _save() -> void:
	if not valid_catalog or not dirty:
		return
	var now_hash := FileAccess.get_sha256(PATH) if FileAccess.file_exists(PATH) else ""
	if now_hash != original_hash:
		status.text = "Catalog đã thay đổi bên ngoài. Không ghi đè; sao lưu bản nháp nếu cần rồi tải lại."
		return
	var ids := {}
	var counts := {}
	var output: Array = rows.duplicate(true)
	for d in output:
		var id: String = str(d.get("spawn_id",""))
		if id.is_empty():
			id = "spawn_"+Crypto.new().generate_random_bytes(12).hex_encode()
			d["spawn_id"] = id
		if ids.has(id):
			status.text = "Trùng ID spawn: " + id
			return
		ids[id] = true
		if not d.get("enabled",false):
			continue
		var map_path: String = str(d.get("map",""))
		var animal_path: String = str(d.get("scene",""))
		if not map_paths.has(map_path) or not animal_path.begins_with("res://scn/Animals/") or not ResourceLoader.exists(animal_path,"PackedScene"):
			status.text = "Scene hoặc map không hợp lệ: " + id
			return
		counts[map_path] = int(counts.get(map_path,0))+1
		if counts[map_path] > 128:
			status.text = "Quá 128 điểm bật trên map: " + map_path
			return
	var next := document.duplicate(true)
	next["animals"] = output
	var absolute := ProjectSettings.globalize_path(PATH)
	if DirAccess.make_dir_recursive_absolute(absolute.get_base_dir()) != OK:
		status.text = "Không tạo được thư mục catalog."
		return
	var suffix := str(Time.get_unix_time_from_system()).replace(".","_")+"_"+str(Time.get_ticks_usec())
	var temp := absolute + "." + suffix + ".tmp"
	var file := FileAccess.open(temp,FileAccess.WRITE)
	if file == null:
		status.text = "Không ghi được catalog tạm."
		return
	file.store_string(JSON.stringify(next,"\t"))
	file.close()
	var check: Variant = JSON.parse_string(FileAccess.get_file_as_string(temp))
	if not check is Dictionary or not check.get("animals") is Array or check.animals.size() != output.size():
		DirAccess.remove_absolute(temp)
		status.text = "JSON tạm không hợp lệ. Không ghi đè."
		return
	var backup := absolute+"."+suffix+".bak"
	if FileAccess.file_exists(absolute) and DirAccess.rename_absolute(absolute,backup) != OK:
		DirAccess.remove_absolute(temp)
		status.text = "Không sao lưu được catalog."
		return
	if DirAccess.rename_absolute(temp,absolute) != OK:
		if FileAccess.file_exists(backup):
			if DirAccess.rename_absolute(backup,absolute) != OK:
				status.text = "Lỗi ghi và khôi phục; backup: " + backup
				return
		DirAccess.remove_absolute(temp)
		status.text = "Không thay được catalog. Đã giữ bản cũ."
		return
	document = next
	rows = output
	original_hash = FileAccess.get_sha256(PATH)
	dirty = false
	_refresh_points()
	status.text = "Đã lưu %d điểm trong catalog. Restart Godot server và client. Backup: %s" % [rows.size(),backup if FileAccess.file_exists(backup) else "chưa có catalog cũ"]
