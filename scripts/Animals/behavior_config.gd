@tool
extends RefCounted
const PATH := "res://data/animal_behavior.json"
static func catalog() -> Dictionary:
	if FileAccess.file_exists(PATH):
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		if data is Dictionary: return data
	return {}
static func defaults() -> Dictionary:
	return {"personality":"inherit","alert":"alert","fear":"","angry":"","lost":"","stress_gain":10.0,"stress_decay":5.0,"fear_at":30.0,"anger_at":80.0,"chase_range":120.0,"angry_time":1.0,"duration":2.0,"cooldown":1.0,"react":false,"avoid_obstacles":true,"return_home":true,"chase_timeout":8.0,"calm_time":5.0,"stress_memory":5.0,"pursuit_factor":1.5,"attack_distance":12.0,"threat_animation":"","bite_animation":"","bite_cooldown":0.5}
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

# Read scene resources without instantiating or running animal AI.
static func animation_frames(scene: String) -> SpriteFrames:
	if not ResourceLoader.exists(scene, "PackedScene"): return null
	var packed := ResourceLoader.load(scene, "PackedScene") as PackedScene
	if packed == null: return null
	var state := packed.get_state()
	for i in range(state.get_node_count()):
		if str(state.get_node_name(i)) != "AnimatedSprite2D": continue
		for j in range(state.get_node_property_count(i)):
			if str(state.get_node_property_name(i,j)) == "sprite_frames":
				return state.get_node_property_value(i,j) as SpriteFrames
	return null

static func animation_duration(frames: SpriteFrames, anim: String) -> float:
	if frames == null or anim.is_empty() or not frames.has_animation(anim): return 0.0
	var fps: float = frames.get_animation_speed(anim)
	if fps <= 0.0: return 0.0
	var duration := 0.0
	for i in range(frames.get_frame_count(anim)):
		duration += frames.get_frame_duration(anim,i) / fps
	return duration

static func pose_animation(sprite: AnimatedSprite2D, anim: String, age: float) -> void:
	var frames := sprite.sprite_frames
	if animation_duration(frames,anim) <= 0.0: return
	if str(sprite.animation) != anim: sprite.animation = anim
	sprite.pause()
	var remaining: float = maxf(0.0,age) * frames.get_animation_speed(anim)
	var count: int = frames.get_frame_count(anim)
	for i in range(count):
		var length: float = maxf(0.0001, frames.get_frame_duration(anim,i))
		if remaining < length or i == count - 1:
			sprite.set_frame_and_progress(i,clampf(remaining / length,0.0,1.0))
			return
