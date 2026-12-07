@tool
extends RefCounted
const PATH := "res://data/emotions.json"
static func catalog() -> Dictionary:
	if FileAccess.file_exists(PATH):
		var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		if raw is Dictionary and raw.get("emotions") is Dictionary:
			return raw.emotions
	return {}
static func defaults(path: String, count: int = 1) -> Dictionary:
	return {"name": path.get_file().get_basename(), "path": path, "columns": count, "rows": 1, "count": count, "start": 0, "fps": 6.0, "duration": 2.0, "loop": true, "x": 0.0, "y": -15.0, "scale": 1.0, "priority": 10, "cooldown": 1.0}
static func frames(d: Dictionary) -> Array[Texture2D]:
	var result: Array[Texture2D] = []
	var path: String = str(d.get("path", ""))
	if not ResourceLoader.exists(path, "Texture2D"):
		return result
	var texture := load(path) as Texture2D
	if texture == null:
		return result
	var cols := maxi(1, int(d.get("columns", 1)))
	var rows := maxi(1, int(d.get("rows", 1)))
	var start := maxi(0, int(d.get("start", 0)))
	var count := maxi(1, int(d.get("count", 1)))
	if texture.get_width() % cols != 0 or texture.get_height() % rows != 0 or start + count > cols * rows:
		return result
	var cell := Vector2(texture.get_width() / float(cols), texture.get_height() / float(rows))
	for i in range(start, start + count):
		var atlas := AtlasTexture.new()
		atlas.atlas = texture
		atlas.region = Rect2(Vector2(i % cols, floori(i / float(cols))) * cell, cell)
		atlas.filter_clip = true
		result.append(atlas)
	return result
static func frame_index(d: Dictionary, age: float, count: int) -> int:
	var index := maxi(0, floori(age * maxf(0.1, float(d.get("fps", 6)))))
	return index % count if d.get("loop", true) else mini(index, count - 1)
