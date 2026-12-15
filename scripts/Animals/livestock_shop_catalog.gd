extends RefCounted
const PATH := "res://data/livestock_shop.json"
const Eco = preload("res://scripts/Animals/ecosystem_config.gd")

static func read() -> Dictionary:
	if not FileAccess.file_exists(PATH): return {}
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return raw if raw is Dictionary else {}

static func roots() -> Array[String]:
	var result: Array[String] = []
	var all: Dictionary = Eco.catalog()
	var stages: Dictionary = {}
	for base in all:
		if not all[base] is Dictionary: continue
		var rows: Variant = all[base].get("growth_stages", [])
		if rows is Array:
			for row in rows:
				if row is Dictionary:
					var target: String = str(row.get("scene", "")).to_lower()
					if target != str(base).to_lower(): stages[target] = true
	_scan("res://scn/Animals", all, stages, result)
	return result

static func _scan(folder: String, all: Dictionary, stages: Dictionary, result: Array[String]) -> void:
	var dir := DirAccess.open(folder)
	if dir == null: return
	for sub in dir.get_directories():
		if not sub.begins_with("."): _scan(folder.path_join(sub), all, stages, result)
	for file in dir.get_files():
		var path: String = folder.path_join(file)
		var key: String = path.to_lower()
		var cfg: Variant = all.get(key, {})
		if file.ends_with(".tscn") and cfg is Dictionary and str(cfg.get("kind", "")) == "livestock" and not stages.has(key) and Eco.valid_animal_scene(path):
			result.append(path)

static func scene_icon(path: String) -> Texture2D:
	if not Eco.valid_animal_scene(path): return null
	var packed := ResourceLoader.load(path) as PackedScene
	if packed == null: return null
	var state := packed.get_state()
	for node in range(state.get_node_count()):
		for prop in range(state.get_node_property_count(node)):
			if state.get_node_property_name(node, prop) != &"sprite_frames": continue
			var frames := state.get_node_property_value(node, prop) as SpriteFrames
			if frames == null: continue
			for anim in frames.get_animation_names():
				if frames.get_frame_count(anim) > 0:
					var tex := frames.get_frame_texture(anim, 0)
					if tex != null:
						var img := tex.get_image()
						if img != null and not img.is_empty(): return ImageTexture.create_from_image(img)
	return null
