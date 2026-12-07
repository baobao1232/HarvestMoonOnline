@tool
extends RefCounted
const PATH := "res://data/animal_behavior.json"
static func catalog() -> Dictionary:
	if FileAccess.file_exists(PATH):
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		if data is Dictionary: return data
	return {}
static func defaults() -> Dictionary:
	return {"personality":"inherit","alert":"alert","fear":"","angry":"","lost":"","stress_gain":10.0,"stress_decay":5.0,"fear_at":30.0,"anger_at":80.0,"chase_range":120.0,"angry_time":1.0,"duration":2.0,"cooldown":1.0,"react":false,"avoid_obstacles":true,"return_home":true,"chase_timeout":8.0,"calm_time":5.0}
static func for_scene(scene: String, all: Dictionary) -> Dictionary:
	var d := defaults()
	var saved: Variant = all.get(scene.to_lower(), {})
	if saved is Dictionary: d.merge(saved, true)
	return d
static func save(scene: String, config: Dictionary) -> bool:
	var all := catalog()
	all[scene.to_lower()] = config
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://data"))
	if FileAccess.file_exists(PATH) and DirAccess.copy_absolute(ProjectSettings.globalize_path(PATH), ProjectSettings.globalize_path(PATH + ".bak")) != OK: return false
	var f := FileAccess.open(PATH + ".tmp", FileAccess.WRITE)
	if f == null: return false
	f.store_string(JSON.stringify(all,"\t"))
	f.close()
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(PATH + ".tmp"), ProjectSettings.globalize_path(PATH)) == OK
