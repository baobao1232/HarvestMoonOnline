extends Sprite2D
## Render the rigged 3D character into a 64x64 pixel viewport.
## AnimatedSprite2D remains the authoritative gameplay/network animation controller.

const MODEL_ANIMATIONS := {
	"idle": "Idle",
	"run": "Run",
	"hoe": "Hoe",
	"water": "Water",
	"sickle": "Sickle",
	"swing": "Chop",
}
# The GLB faces the opposite X direction from the old 2D sprite convention.
const DIRECTION_YAW := {
	"down": 0.0,
	"left": -90.0,
	"up": 180.0,
	"right": 90.0,
}

@export var animation_controller_path: NodePath = ^"../AnimatedSprite2D"
@export var viewport_path: NodePath = ^"../PixelCharacterViewport"
@export var model_path: NodePath = ^"../PixelCharacterViewport/PixelWorld/CharacterPivot/Character"
@export var pivot_path: NodePath = ^"../PixelCharacterViewport/PixelWorld/CharacterPivot"
@export var camera_path: NodePath = ^"../PixelCharacterViewport/PixelWorld/Camera3D"

var _controller: AnimatedSprite2D
var _viewport: SubViewport
var _model: Node3D
var _pivot: Node3D
var _camera: Camera3D
var _animation_player: AnimationPlayer
var _active_animation := ""
var _last_direction := "down"

func _ready() -> void:
	centered = true
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	scale = Vector2(0.5, 0.5)
	# Match the old AnimatedSprite2D anchor (-1, -13). The positive offset keeps the feet aligned with the old 2D character anchor.
	position = Vector2(-1.0, -13.0)
	offset = Vector2.ZERO

	_controller = get_node_or_null(animation_controller_path) as AnimatedSprite2D
	_viewport = get_node_or_null(viewport_path) as SubViewport
	_model = get_node_or_null(model_path) as Node3D
	_pivot = get_node_or_null(pivot_path) as Node3D
	_camera = get_node_or_null(camera_path) as Camera3D

	if not _model or not _pivot or not _camera or not _viewport:
		push_error("PixelCharacterRenderer: thiếu viewport, model, pivot hoặc camera; giữ sprite 2D cũ.")
		hide()
		return

	texture = _viewport.get_texture()
	_apply_pixel_material_filter(_model)
	if _controller:
		_controller.hide()

	_animation_player = _find_animation_player(_model)
	if _animation_player == null:
		push_warning("PixelCharacterRenderer: GLB không có AnimationPlayer.")
	else:
		# Imported GLB clips may default to non-looping. Force locomotion/idle
		# clips to loop so Run does not freeze on its final frame.
		for loop_name in ["Idle", "Run"]:
			if _animation_player.has_animation(loop_name):
				var clip := _animation_player.get_animation(loop_name)
				clip.loop_mode = Animation.LOOP_LINEAR
	call_deferred("_fit_camera")

func _process(_delta: float) -> void:
	# Snap only the visual child to whole screen pixels. CharacterBody2D keeps
	# its fractional/network movement, while the rendered pixel-art texture
	# no longer crawls between pixels during movement.
	var camera_2d := get_viewport().get_camera_2d()
	if camera_2d:
		var pixel_step := Vector2.ONE / camera_2d.zoom
		global_position = (global_position / pixel_step).round() * pixel_step
	if not _controller or not _pivot:
		return
	_sync_direction()
	_sync_animation()

func _sync_direction() -> void:
	var animation_name := String(_controller.animation)
	for candidate in ["down", "left", "up", "right"]:
		if animation_name.ends_with("_" + candidate):
			_last_direction = candidate
			break
	_pivot.rotation_degrees.y = float(DIRECTION_YAW[_last_direction])

func _sync_animation() -> void:
	if not _animation_player:
		return
	var source := String(_controller.animation)
	var target := "Idle"
	if source.begins_with("run_"):
		target = MODEL_ANIMATIONS["run"]
	elif source.begins_with("use_hoe"):
		target = MODEL_ANIMATIONS["hoe"]
	elif source.begins_with("use_water"):
		target = MODEL_ANIMATIONS["water"]
	elif source.begins_with("use_sickle"):
		target = MODEL_ANIMATIONS["sickle"]
	elif source.begins_with("use_swing"):
		target = MODEL_ANIMATIONS["swing"]
	elif source.begins_with("use_"):
		# Unknown legacy tool animations still face the correct direction.
		target = MODEL_ANIMATIONS["swing"]
	elif source.begins_with("idle_") or source == "showitem" or source == "raihat":
		target = MODEL_ANIMATIONS["idle"]
	if target == _active_animation:
		return
	if _animation_player.has_animation(target):
		_animation_player.play(target)
		_active_animation = target


func _apply_pixel_material_filter(root: Node) -> void:
	# Imported GLB materials default to linear filtering, which softens
	# texels when the 3D scene is rendered into the pixel viewport.
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		if mesh_instance.mesh == null:
			continue
		for surface_index in range(mesh_instance.mesh.get_surface_count()):
			var source_material := mesh_instance.get_active_material(surface_index)
			if source_material == null:
				continue
			var pixel_material := source_material.duplicate(true) as Material
			if pixel_material is BaseMaterial3D:
				(pixel_material as BaseMaterial3D).texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
				mesh_instance.set_surface_override_material(surface_index, pixel_material)

func _find_animation_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for child in node.get_children():
		var found := _find_animation_player(child)
		if found:
			return found
	return null

func _fit_camera() -> void:
	if not is_instance_valid(_model) or not is_instance_valid(_camera):
		return
	var bounds := AABB()
	var has_bounds := false
	for node in _model.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		if mesh_instance.mesh == null:
			continue
		var box := mesh_instance.get_aabb()
		for x in [box.position.x, box.end.x]:
			for y in [box.position.y, box.end.y]:
				for z in [box.position.z, box.end.z]:
					var point := mesh_instance.global_transform * Vector3(x, y, z)
					if not has_bounds:
						bounds = AABB(point, Vector3.ZERO)
						has_bounds = true
					else:
						bounds = bounds.expand(point)
	if not has_bounds:
		push_error("PixelCharacterRenderer: GLB không có MeshInstance3D.")
		return
	var center := bounds.get_center()
	var extent := bounds.size
	var largest := maxf(extent.y, maxf(extent.x, extent.z))
	largest = maxf(largest, 0.5)
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = largest * 2.35
	_camera.position = center + Vector3(0.0, largest * 0.28, largest * 2.8)
	_camera.look_at(center, Vector3.UP)
