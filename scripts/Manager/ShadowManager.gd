extends Node

var sun_dir := Vector2.RIGHT
var sun_height := 1.0
var indoor := false   # MapBase set khi vào map


func _process(_delta):

	if indoor:
		return

	var t: float = float(TimeManager.hour) + float(TimeManager.minute) / 60.0

	var k: float = clampf((t - 6.0) / 12.0, 0.0, 1.0)
	var angle: float = lerpf(PI, 0.0, k)

	sun_dir = Vector2(cos(angle), sin(angle)).normalized()
	sun_height = sin(k * PI)


var lamp_revision := 0
var _lamp_frame := -1
var _lamp_scene_id := 0
var _active_lamps: Array[Dictionary] = []


func refresh_lamps():
	var frame := Engine.get_process_frames()
	var scene := get_tree().current_scene
	var scene_id := scene.get_instance_id() if is_instance_valid(scene) else 0
	if frame == _lamp_frame and scene_id == _lamp_scene_id:
		return
	_lamp_frame = frame
	var lamps: Array[Dictionary] = []
	if scene_id != 0:
		for lamp in get_tree().get_nodes_in_group("street_lamp"):
			if not scene.is_ancestor_of(lamp):
				continue
			var info: Dictionary = lamp.get_light_info()
			if not info.is_empty() and info.radius > 0.0:
				lamps.append(info)
	if scene_id != _lamp_scene_id or lamps != _active_lamps:
		_lamp_scene_id = scene_id
		_active_lamps = lamps
		lamp_revision += 1


func nearest_lamp(position: Vector2) -> Dictionary:
	var best := {}
	var best_k := 0.0
	for info in _active_lamps:
		var k: float = 1.0 - position.distance_to(info.pos) / info.radius
		if k > best_k:
			best_k = k
			best = info
	if best.is_empty():
		return {}
	return {"pos": best.pos, "ground_pos": best.ground_pos, "k": best_k}
