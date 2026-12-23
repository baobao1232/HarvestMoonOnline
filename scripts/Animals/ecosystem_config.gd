extends RefCounted
const PATH := "res://data/animal_ecosystem.json"

static func catalog() -> Dictionary:
	if FileAccess.file_exists(PATH):
		var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		if raw is Dictionary: return raw
	return {}

static func for_scene(scene: String, all: Dictionary) -> Dictionary:
	var cfg := {"mature_days":14, "produce_days":14, "old_days":450, "lifespan_min":576, "lifespan_max":720, "hit_happiness_loss":10, "routine":false, "sleep_start":1200, "sleep_end":360, "sleep_anim":"", "feed_start":480, "feed_minutes":60, "feed_anim":"", "enabled":false, "kind":"wild", "seasons":[0,1,2,3], "weather":["SUNNY","RAIN","SNOW"], "all_day":true, "start":360, "end":1200, "behavior":{"walk":20.0,"radius":64.0,"rest_min":1.5,"rest_max":3.5}}
	var saved: Variant = all.get(scene.to_lower(), {})
	if saved is Dictionary: cfg.merge(saved,true)
	return cfg

static func is_present(cfg: Dictionary, season: int, weather: String, minute: int) -> bool:
	if not bool(cfg.enabled) or str(cfg.kind) == "livestock": return true
	if not season in cfg.seasons or not weather in cfg.weather: return false
	if bool(cfg.all_day): return true
	var start: int = clampi(int(cfg.start),0,1439)
	var finish: int = clampi(int(cfg.end),0,1439)
	if start == finish: return true
	if start < finish: return minute >= start and minute < finish
	return minute >= start or minute < finish

static func save(scene: String, cfg: Dictionary) -> bool:
	var all := catalog()
	all[scene.to_lower()] = cfg
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://data")) != OK: return false
	if FileAccess.file_exists(PATH) and DirAccess.copy_absolute(ProjectSettings.globalize_path(PATH),ProjectSettings.globalize_path(PATH + ".bak")) != OK: return false
	var f := FileAccess.open(PATH + ".tmp",FileAccess.WRITE)
	if f == null: return false
	f.store_string(JSON.stringify(all,"\t"))
	f.close()
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(PATH + ".tmp"),ProjectSettings.globalize_path(PATH)) == OK

# Daily activity is independent of wildlife presence. Never despawns livestock.
static func in_window(minute: int, start: int, finish: int) -> bool:
	if start == finish: return false
	if start < finish: return minute >= start and minute < finish
	return minute >= start or minute < finish

static func activity(cfg: Dictionary, minute: int) -> String:
	return ""

# Legacy single action remains readable until the editor saves the new array.
static func natural_actions(cfg: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var saved: Variant = cfg.get("natural_actions", null)
	if saved is Array:
		for entry in saved:
			if entry is Dictionary: result.append(entry.duplicate(true))
	else:
		var legacy: Variant = cfg.get("natural", {})
		if legacy is Dictionary and not legacy.is_empty(): result.append(legacy.duplicate(true))
	return result

static func valid_animal_scene(path: String) -> bool:
	return path.begins_with("res://scn/Animals/") and not path.contains("..") and path.ends_with(".tscn") and ResourceLoader.exists(path, "PackedScene")

static func growth_scene(base: String, age: int, all: Dictionary) -> String:
	var cfg := for_scene(base, all)
	var result := base
	var best := -1
	var stages: Variant = cfg.get("growth_stages", [])
	if stages is Array:
		for stage in stages:
			if not stage is Dictionary: continue
			var day: int = int(stage.get("day", -1))
			var path: String = str(stage.get("scene", ""))
			if day >= 0 and day <= age and day > best and valid_animal_scene(path):
				best = day
				result = path
	return result

# Finite playback: intro once, selected range N times, outro once.
static func sequence(frames: SpriteFrames, anim: String, mode: int, first: int, last: int, repeats: int) -> PackedInt32Array:
	var result := PackedInt32Array()
	if frames == null or not frames.has_animation(anim): return result
	var count := frames.get_frame_count(anim)
	if count <= 0: return result
	first = clampi(first, 0, count - 1)
	last = clampi(last, first, count - 1)
	if mode == 0:
		first = 0
		last = count - 1
		repeats = 1
	elif mode == 1:
		first = 0
		last = count - 1
	for i in range(first): result.append(i)
	for repeat in range(clampi(repeats, 1, 50)):
		for i in range(first, last + 1): result.append(i)
	for i in range(last + 1, count): result.append(i)
	return result

static func sequence_duration(frames: SpriteFrames, anim: String, order: PackedInt32Array) -> float:
	var total := 0.0
	if order.is_empty(): return total
	var fps := maxf(0.01, frames.get_animation_speed(anim))
	for frame in order: total += maxf(0.001, frames.get_frame_duration(anim, frame) / fps)
	return total

static func sequence_frame(frames: SpriteFrames, anim: String, order: PackedInt32Array, age: float) -> int:
	if order.is_empty(): return -1
	var fps := maxf(0.01, frames.get_animation_speed(anim))
	for frame in order:
		age -= maxf(0.001, frames.get_frame_duration(anim, frame) / fps)
		if age < 0.0: return frame
	return order[order.size() - 1]

static func pose_sequence(sprite: AnimatedSprite2D, anim: String, spec: Vector4i, age: float) -> void:
	var order := sequence(sprite.sprite_frames, anim, spec.x, spec.y, spec.z, spec.w)
	var frame := sequence_frame(sprite.sprite_frames, anim, order, age)
	if frame < 0: return
	sprite.pause()
	if str(sprite.animation) != anim: sprite.animation = anim
	sprite.set_frame_and_progress(frame, 0.0)


# A selected animation is the family seed; never infer a different family.
static func direction_pick(frames: SpriteFrames, seed: String, face: String) -> Dictionary:
	var result := {"anim":"", "flip":false}
	if frames == null or not frames.has_animation(seed): return result
	var base := seed
	for suffix in ["down", "up", "left", "right"]:
		if seed.ends_with("_" + suffix):
			base = seed.substr(0, seed.length() - suffix.length() - 1)
			break
	var candidate := base + "_" + face
	if frames.has_animation(candidate) and frames.get_frame_count(candidate) > 0:
		result.anim = candidate
		return result
	if face in ["left", "right"]:
		var opposite := base + ("_right" if face == "left" else "_left")
		if frames.has_animation(opposite) and frames.get_frame_count(opposite) > 0:
			result.anim = opposite
			result.flip = true
			return result
	# Missing vertical direction deliberately falls back to selected seed.
	if frames.get_frame_count(seed) > 0: result.anim = seed
	return result

static func direction_range(cfg: Dictionary, face: String, count: int) -> Vector2i:
	var limits: Dictionary = cfg
	if bool(cfg.get("directional", false)) and not bool(cfg.get("shared_range", true)):
		var ranges: Dictionary = cfg.get("ranges", {})
		limits = ranges.get(face, cfg)
	var first := clampi(int(limits.get("first", 1)), 0, maxi(0, count - 1))
	var last := clampi(int(limits.get("last", 2)), first, maxi(first, count - 1))
	return Vector2i(first, last)
