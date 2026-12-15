@tool
extends RefCounted

const PATH := "res://data/animal_combat.json"

static func catalog() -> Dictionary:
	if FileAccess.file_exists(PATH):
		var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		if raw is Dictionary: return raw
	return {}

static func for_scene(scene: String, all: Dictionary) -> Dictionary:
	var d := {"enabled":false,"max_hp":20,"damage":5,"hit_frame":1,"x":0.0,"y":12.0,"w":20.0,"h":20.0,"cooldown":0.5,"debug":true}
	var saved: Variant = all.get(scene.to_lower(), {})
	if saved is Dictionary: d.merge(saved, true)
	return d

static func save(scene: String, config: Dictionary) -> bool:
	var all := catalog()
	all[scene.to_lower()] = config
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://data")) != OK: return false
	if FileAccess.file_exists(PATH) and DirAccess.copy_absolute(ProjectSettings.globalize_path(PATH),ProjectSettings.globalize_path(PATH + ".bak")) != OK: return false
	var f := FileAccess.open(PATH + ".tmp",FileAccess.WRITE)
	if f == null: return false
	f.store_string(JSON.stringify(all,"\t"))
	f.close()
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(PATH + ".tmp"),ProjectSettings.globalize_path(PATH)) == OK

# The rectangle is authored facing down, relative to the animal's world origin.
static func angle(face: String) -> float:
	match face:
		"up": return PI
		"right": return -PI / 2.0
		"left": return PI / 2.0
	return 0.0

static func local_rect(cfg: Dictionary) -> Rect2:
	var size := Vector2(clampf(float(cfg.w),1.0,256.0),clampf(float(cfg.h),1.0,256.0))
	return Rect2(Vector2(float(cfg.x),float(cfg.y)) - size * 0.5,size)

static func front_default(face: String, width: float, height: float) -> Dictionary:
	var w := clampf(width,1.0,256.0)
	var h := clampf(height,1.0,256.0)
	var pad := 2.0
	match face:
		"up":
			return {"x":0.0, "y":-(h * 0.5 + pad), "w":w, "h":h}
		"left":
			return {"x":-(w * 0.5 + pad), "y":0.0, "w":w, "h":h}
		"right":
			return {"x":(w * 0.5 + pad), "y":0.0, "w":w, "h":h}
		_:
			return {"x":0.0, "y":(h * 0.5 + pad), "w":w, "h":h}

static func default_direction_config(cfg: Dictionary, face: String) -> Dictionary:
	var side: bool = face in ["left", "right"]
	var w: float = float(cfg.get("h" if side else "w", 20.0))
	var h: float = float(cfg.get("w" if side else "h", 20.0))
	var base := front_default(face, w, h)
	return {"x":base.x, "y":base.y, "w":base.w, "h":base.h, "hit_frame":int(cfg.get("hit_frame", 1)), "animation":"", "manual_position":false}

static func contains(cfg: Dictionary, origin: Vector2, face: String, target: Vector2) -> bool:
	return local_rect(direction_config(cfg, face)).has_point(target-origin)

# Editor uses human-readable 1-based frame numbering. Returns -1 for invalid configuration.
static func hit_time(frames: SpriteFrames, anim: String, frame_number: int) -> float:
	if frames == null or not frames.has_animation(anim): return -1.0
	if frame_number < 1 or frame_number > frames.get_frame_count(anim): return -1.0
	var fps: float = frames.get_animation_speed(anim)
	if fps <= 0.0: return -1.0
	var t := 0.0
	for i in range(frame_number-1):
		t += frames.get_frame_duration(anim,i) / fps
	return t

# Each face stores its own authored hitbox. If a face has not been authored yet,
# place the hitbox in front of the animal automatically.
static func direction_config(cfg: Dictionary, face: String) -> Dictionary:
	var result := default_direction_config(cfg, face)
	var directions: Dictionary = cfg.get("directions", {})
	var saved: Variant = directions.get(face, {})
	if saved is Dictionary:
		result.merge(saved, true)
		# Older editors could persist Down coordinates for every face. Keep other
		# settings, but rebuild the position until the new editor saves it.
		if int(cfg.get("front_layout_version", 0)) < 2:
			var corrected := front_default(face, float(result.w), float(result.h))
			result.x = corrected.x
			result.y = corrected.y
			result.manual_position = false
	return result

static func animation_face(anim: String) -> String:
	var key := anim.to_lower()
	for direction in ["down", "up", "left", "right"]:
		if key == direction or key.ends_with("_" + direction): return direction
	return ""

static func attack_animation(frames: SpriteFrames, base: String, cfg: Dictionary, face: String) -> String:
	if frames == null: return ""
	var explicit: String = str(direction_config(cfg, face).animation)
	if not explicit.is_empty():
		var explicit_face := animation_face(explicit)
		if not explicit_face.is_empty() and explicit_face != face:
			var counterpart: String = face if explicit.to_lower() == explicit_face else explicit.left(explicit.length()-explicit_face.length()) + face
			if frames.has_animation(counterpart) and frames.get_frame_count(counterpart) > 0: return counterpart
		return explicit if frames.has_animation(explicit) and frames.get_frame_count(explicit) > 0 else ""
	var stem := base
	for suffix in ["_down", "_up", "_left", "_right"]:
		if stem.ends_with(suffix):
			stem = stem.trim_suffix(suffix)
			break
	var candidates: Array[String] = []
	if not stem.is_empty() and animation_face(base) != base.to_lower(): candidates.append(stem + "_" + face)
	if base.to_lower() in ["down", "up", "left", "right"]: candidates.append(face)
	candidates.append(base)
	for candidate in candidates:
		if not candidate.is_empty() and frames.has_animation(candidate) and frames.get_frame_count(candidate) > 0: return candidate
	return ""

static func attack_frame(frames: SpriteFrames, anim: String, cfg: Dictionary, face: String) -> int:
	if frames == null or not frames.has_animation(anim): return 1
	return clampi(int(direction_config(cfg,face).hit_frame),1,maxi(1,frames.get_frame_count(anim)))
