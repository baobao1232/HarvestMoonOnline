@tool
extends RefCounted

const ROOT := "res://scripts/Items"
const DEFAULT_PATH := "D:/Xamp/htdocs/hvm/api/items.json"
const TYPES := ["consumable", "equipment", "material", "quest", "tool", "seed"]
const TOOLS := ["none", "hoe", "axe", "pickaxe", "watering_can", "sickle", "hammer"]
const SLOTS := ["", "helmet", "armor", "pants", "gloves", "boots", "weapon", "accessory"]

static func target() -> String:
	return str(EditorInterface.get_editor_settings().get_project_metadata("hvm_item_manager", "catalog_path", DEFAULT_PATH))

static func read_catalog(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"error": "Không tìm thấy catalog: " + path}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"error": "Không đọc được catalog: " + path}
	var parser := JSON.new()
	if parser.parse(file.get_as_text()) != OK:
		return {"error": "Catalog JSON lỗi cú pháp."}
	var data: Variant = parser.data
	if not data is Dictionary:
		return {"error": "Catalog không phải Dictionary."}
	if not data.get("items") is Dictionary or not data.get("crops") is Dictionary:
		return {"error": "Catalog thiếu items/crops hợp lệ."}
	for section in ["items", "crops"]:
		for id in data[section]:
			if not data[section][id] is Dictionary:
				return {"error": "Catalog có entry không hợp lệ: " + str(id)}
	return {"data": data}

static func entry(it: ItemData) -> Dictionary:
	var t: int = int(it.type)
	if t < 0 or t >= TYPES.size():
		return {}
	var out := {"max": int(it.max_stack), "price": int(it.price), "type": TYPES[t]}
	if t == 4:
		var tool: int = int(it.tool_type)
		if tool < 0 or tool >= TOOLS.size():
			return {}
		out["tool"] = TOOLS[tool]
	elif t == 1:
		var slot: int = int(it.equip_slot)
		if slot < 0 or slot >= SLOTS.size():
			return {}
		out["equip_slot"] = SLOTS[slot]
	elif t == 0 and 0 in it.tags:
		out["type"] = "food"
		out["energy_restore"] = int(it.energy_restore)
		out["hp_restore"] = maxi(0, int(it.hp_restore))
	return out

static func crop(it: ItemData) -> Dictionary:
	if int(it.type) != 5 or it.harvest_item == null:
		return {}
	return {"grow": it.grow_days, "stages": it.crop_textures.size(), "need_water": it.need_water, "harvest": it.harvest_item.id, "regrow": it.regrow, "regrow_days": it.regrow_days, "wither_days": it.wither_days, "seasons": it.seasons}

static func same(a: Variant, b: Variant) -> bool:
	if a is Dictionary and b is Dictionary:
		if a.size() != b.size():
			return false
		for key in a:
			if not b.has(key) or not same(a[key], b[key]):
				return false
		return true
	if a is Array and b is Array:
		if a.size() != b.size():
			return false
		for i in range(a.size()):
			if not same(a[i], b[i]):
				return false
		return true
	if a == null or b == null:
		return a == null and b == null
	if typeof(a) != typeof(b) and not ((a is int or a is float) and (b is int or b is float)):
		return false
	return a == b

static func _scan(folder: String, found: Dictionary, locations: Dictionary, errors: Array[String]) -> void:
	var dir := DirAccess.open(folder)
	if dir == null:
		errors.append("Không đọc được thư mục: " + folder)
		return
	for sub in dir.get_directories():
		if not sub.begins_with("."):
			_scan(folder.path_join(sub), found, locations, errors)
	for filename in dir.get_files():
		if filename.get_extension().to_lower() != "tres":
			continue
		var path := folder.path_join(filename)
		var resource := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
		if resource == null:
			errors.append("Không đọc được Resource: " + path)
		elif resource is ItemData:
			var it := resource as ItemData
			if it.id.strip_edges().is_empty() or it.name.strip_edges().is_empty():
				errors.append("Thiếu ID/tên: " + path)
			elif found.has(it.id):
				errors.append("Trùng ID: %s (%s)" % [it.id, path])
			else:
				found[it.id] = it
				locations[it.id] = path

static func build() -> Dictionary:
	var errors: Array[String] = []
	var found: Dictionary = {}
	var locations: Dictionary = {}
	var items: Dictionary = {}
	var crops: Dictionary = {}
	_scan(ROOT, found, locations, errors)
	if found.is_empty():
		errors.append("Không tìm thấy ItemData; không được export catalog rỗng.")
	for id in found:
		var it := found[id] as ItemData
		var prefix: String = str(id) + ": "
		if it.icon == null:
			errors.append(prefix + "Thiếu icon.")
		if it.max_stack < 1 or it.price < 0 or it.energy_restore < 0 or it.hp_restore < 0:
			errors.append(prefix + "Max stack, giá hoặc năng lượng không hợp lệ.")
		var data := entry(it)
		if data.is_empty():
			errors.append(prefix + "Loại item/công cụ/trang bị không hợp lệ.")
		items[id] = data
		if int(it.type) != 5:
			continue
		if it.crop_textures.size() < 3 or it.grow_days.size() != it.crop_textures.size() - 2:
			errors.append(prefix + "Số sprite/grow_days không hợp lệ.")
		for texture in it.crop_textures:
			if texture == null:
				errors.append(prefix + "Có sprite trống.")
		for days in it.grow_days:
			if days < 1:
				errors.append(prefix + "Ngày tăng trưởng phải >= 1.")
		if it.seasons.is_empty():
			errors.append(prefix + "Chưa chọn mùa.")
		for season in it.seasons:
			if season < 0 or season > 3:
				errors.append(prefix + "Mùa không hợp lệ.")
		if it.wither_days < 1 or (it.regrow and it.regrow_days < 1):
			errors.append(prefix + "Ngày héo/mọc lại không hợp lệ.")
		if it.harvest_item == null:
			errors.append(prefix + "Chưa chọn nông sản.")
		else:
			var harvest_id: String = it.harvest_item.id
			if not found.has(harvest_id) or harvest_id == id:
				errors.append(prefix + "Nông sản không tồn tại hoặc tự tham chiếu.")
			elif it.harvest_item.resource_path != locations[harvest_id] or int(found[harvest_id].type) == 5:
				errors.append(prefix + "Liên kết nông sản không hợp lệ.")
		crops[id] = crop(it)
	return {"errors": errors, "data": {"items": items, "crops": crops}}

static func prepare(path: String) -> Dictionary:
	var result := build()
	var errors: Array[String] = result.errors
	var original_hash := FileAccess.get_sha256(path)
	var old := read_catalog(path)
	if old.has("error"):
		errors.append(str(old.error))
		return result
	var next: Dictionary = result.data
	var previous: Dictionary = old.data
	var added := 0
	var changed := 0
	for section in ["items", "crops"]:
		for id in previous[section]:
			if not next[section].has(id):
				errors.append("Không tự xóa ID đã export: %s / %s" % [section, id])
			elif previous[section][id] is Dictionary:
				# Preserve extra backend fields that this exporter does not own.
				for key in previous[section][id]:
					if not key in ["max", "price", "type", "tool", "equip_slot", "energy_restore", "hp_restore", "grow", "stages", "need_water", "harvest", "regrow", "regrow_days", "wither_days", "seasons"]:
						next[section][id][key] = previous[section][id][key]
	for id in next.items:
		if not previous.items.has(id):
			added += 1
		elif not same(next.items[id], previous.items[id]) or not same(next.crops.get(id), previous.crops.get(id)):
			changed += 1
	for key in previous:
		if not next.has(key):
			next[key] = previous[key]
	result["added"] = added
	result["changed"] = changed
	if original_hash.is_empty() or FileAccess.get_sha256(path) != original_hash:
		errors.append("Catalog đổi trong lúc đọc; hãy thử lại.")
	result["hash"] = original_hash
	return result

static func publish(path: String, result: Dictionary) -> String:
	if not result.errors.is_empty():
		return "Catalog có lỗi; không export."
	var expected: String = result.hash
	if expected.is_empty() or FileAccess.get_sha256(path) != expected:
		return "Catalog đã đổi bên ngoài; hãy kiểm tra lại."
	var backup_dir := ProjectSettings.globalize_path("user://hvm_item_manager_backups/catalog")
	if DirAccess.make_dir_recursive_absolute(backup_dir) != OK:
		return "Không tạo được thư mục backup."
	var backup := backup_dir.path_join("items_%d_%d.json" % [int(Time.get_unix_time_from_system()), Time.get_ticks_usec()])
	if DirAccess.copy_absolute(path, backup) != OK or FileAccess.get_sha256(backup) != expected:
		return "Không sao lưu được catalog; chưa export."
	var temp := path + ".hvm_tmp_%d" % Time.get_ticks_usec()
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return "Không ghi được file tạm. Backup: " + backup
	file.store_string(JSON.stringify(result.data, "\t", true) + "\n")
	file.flush()
	file.close()
	var check := read_catalog(temp)
	if check.has("error") or not same(check.get("data"), result.data) or FileAccess.get_sha256(path) != expected:
		DirAccess.remove_absolute(temp)
		return "Kiểm tra file tạm thất bại hoặc catalog đã đổi; chưa export."
	var error := DirAccess.rename_absolute(temp, path)
	if error != OK:
		DirAccess.remove_absolute(temp)
		return "Không thay thế được catalog (lỗi %d). Backup: %s" % [error, backup]
	return "OK: %d item, %d cây; thêm %d, cập nhật %d, giữ nguyên %d.\nBackup: %s" % [result.data.items.size(), result.data.crops.size(), result.added, result.changed, result.data.items.size() - result.added - result.changed, backup]
