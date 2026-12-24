extends Sprite2D
## Displays baked 2D pixel sheets when present; keeps the existing GLB viewport as a safe fallback.
## AnimatedSprite2D remains the authoritative gameplay/network animation controller.

const SHEET_DIR := "res://generated/character_pixel"
const FRAME_COUNTS := {
	"idle": 4,
	"run": 6,
	"hoe": 4,
	"water": 4,
	"sickle": 4,
	"swing": 4,
}
const DIRECTIONS := ["down", "left", "up", "right"]
const ACTIONS := ["idle", "run", "hoe", "water", "sickle", "swing"]
const SHEET_ACTION := {"swing": "chop"}
const MODEL_ANIMATIONS := {
	"hoe": "use_hoe",
	"water": "use_water",
	"sickle": "use_sickle",
	"swing": "use_swing",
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
var _baked_sprite: AnimatedSprite2D
var _using_baked_sheets := false
var _active_animation := ""
var _last_direction := "down"

const PIXEL_LIGHT_SHADER := """
shader_type canvas_item;
uniform vec2 sun_direction = vec2(-1.0, -0.5);
uniform float shade_strength : hint_range(0.0, 0.5) = 0.22;
uniform float pixel_resolution = 64.0;

void fragment() {
	vec4 source = texture(TEXTURE, UV) * COLOR;
	if (source.a <= 0.001) {
		COLOR = source;
		return;
	}

	// Quantized lighting keeps the shading crisp instead of painting a smooth
	// gradient over the pixel-art sprite.
	vec2 p = (UV - vec2(0.5, 0.58)) * vec2(1.0, 1.35);
	vec3 normal = normalize(vec3(p.x, -p.y, 0.9));
	vec3 light_dir = normalize(vec3(-sun_direction.x, sun_direction.y, 0.75));
	float diffuse = max(dot(normal, light_dir), 0.0);
	float band = floor(clamp(diffuse, 0.0, 1.0) * 3.0 + 0.5) / 3.0;
	float lighting = 1.0 - shade_strength + band * shade_strength;
	vec3 color = source.rgb * lighting;

	// The baked model's near-black hair has no painted highlights. Re-map
	// only dark opaque pixels in the top/head region to a warm 3-tone brown
	// ramp, with pixel-sized highlight clusters (no blur or smooth gradient).
	float luminance = dot(source.rgb, vec3(0.299, 0.587, 0.114));
	if (UV.y < 0.31 && luminance < 0.20) {
		vec2 pixel = floor(UV * pixel_resolution);
		float streak_a = mod(pixel.x + floor(pixel.y * 0.45), 11.0);
		float streak_b = mod(pixel.x * 2.0 + floor(pixel.y * 0.7), 17.0);
		float highlight = step(8.0, streak_a) * step(5.0, streak_b);
		float midtone = step(0.045, luminance);
		vec3 hair_shadow = vec3(0.075, 0.043, 0.030);
		vec3 hair_base = vec3(0.16, 0.085, 0.047);
		vec3 hair_light = vec3(0.34, 0.20, 0.105);
		color = mix(hair_shadow, hair_base, midtone);
		color = mix(color, hair_light, highlight * (0.45 + band * 0.35));
	}
	COLOR = vec4(color, source.a);
}
"""
var _pixel_light_material: ShaderMaterial

func _ready() -> void:
	centered = true
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	scale = Vector2(0.5, 0.5)
	position = Vector2(-1.0, -13.0)
	offset = Vector2.ZERO

	_controller = get_node_or_null(animation_controller_path) as AnimatedSprite2D
	_viewport = get_node_or_null(viewport_path) as SubViewport
	_model = get_node_or_null(model_path) as Node3D
	_pivot = get_node_or_null(pivot_path) as Node3D
	_camera = get_node_or_null(camera_path) as Camera3D

	if not _model or not _pivot or not _camera or not _viewport:
		push_error("PixelCharacterRenderer: thiếu viewport, model, pivot hoặc camera.")
		hide()
		return

	_animation_player = _find_animation_player(_model)
	_using_baked_sheets = _build_baked_sprite_frames()
	if _using_baked_sheets:
		texture = null
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_baked_sprite.visible = true
		_pixel_light_material = ShaderMaterial.new()
		var pixel_shader := Shader.new()
		pixel_shader.code = PIXEL_LIGHT_SHADER
		_pixel_light_material.shader = pixel_shader
		_baked_sprite.material = _pixel_light_material
		if _controller:
			_controller.hide()
		print("PixelCharacterRenderer: đang dùng sprite sheet 2D đã bake.")
	else:
		texture = _viewport.get_texture()
		_apply_pixel_material_filter(_model)
		if _controller:
			_controller.hide()
		if _animation_player:
			for loop_name in ["Idle", "Run"]:
				if _animation_player.has_animation(loop_name):
					_animation_player.get_animation(loop_name).loop_mode = Animation.LOOP_LINEAR
		push_warning("Chưa có đủ sprite sheet đã bake; tạm dùng GLB viewport. Chạy CharacterSpriteBaker để tạo chúng.")
		call_deferred("_fit_camera")

func _process(_delta: float) -> void:
	# Pixel snapping is already enabled globally in project.godot.
	# Do not rewrite global_position every rendered frame: doing so feeds the
	# camera transform back into physics movement and causes visible shimmer.
	if _using_baked_sheets and _pixel_light_material:
		var sun: Vector2 = ShadowManager.sun_dir if is_instance_valid(ShadowManager) else Vector2(-1.0, -0.5)
		_pixel_light_material.set_shader_parameter("sun_direction", sun)
	if not _controller:
		return
	_sync_direction()
	if _using_baked_sheets:
		_sync_baked_animation()
	else:
		_sync_model_animation()

func _build_baked_sprite_frames() -> bool:
	var frames := SpriteFrames.new()
	for action in ACTIONS:
		for direction in DIRECTIONS:
			var animation_name: String = str(action) + "_" + str(direction)
			var sheet_action: String = SHEET_ACTION.get(action, action)
			var path := SHEET_DIR.path_join(sheet_action + "_" + direction + ".png")
			if not ResourceLoader.exists(path):
				return false
			var atlas := load(path) as Texture2D
			if atlas == null:
				return false
			frames.add_animation(animation_name)
			frames.set_animation_speed(animation_name, 8.0 if action == "idle" else (10.0 if action == "run" else 12.0))
			frames.set_animation_loop(animation_name, action == "idle" or action == "run")
			var count: int = FRAME_COUNTS[action]
			for frame_index in range(count):
				var region := AtlasTexture.new()
				region.atlas = atlas
				region.region = Rect2(frame_index * 64, 0, 64, 64)
				frames.add_frame(animation_name, region)
	if _baked_sprite == null:
		_baked_sprite = AnimatedSprite2D.new()
		_baked_sprite.name = "Baked2DCharacter"
		_baked_sprite.position = Vector2.ZERO
		_baked_sprite.centered = true
		_baked_sprite.scale = Vector2(2.0, 2.0)
		_baked_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(_baked_sprite)
	_baked_sprite.sprite_frames = frames
	return true

func _sync_direction() -> void:
	var source := String(_controller.animation)
	for candidate in DIRECTIONS:
		if source.ends_with("_" + candidate):
			_last_direction = candidate
			break
	if not _using_baked_sheets and _pivot:
		var yaw := {"down": 0.0, "left": -90.0, "up": 180.0, "right": 90.0}
		_pivot.rotation_degrees.y = float(yaw[_last_direction])

func _resolve_action() -> String:
	var source := String(_controller.animation)
	if source.begins_with("run_"):
		return "run"
	if source.begins_with("use_hoe"):
		return "hoe"
	if source.begins_with("use_water"):
		return "water"
	if source.begins_with("use_sickle"):
		return "sickle"
	if source.begins_with("use_swing"):
		return "swing"
	if source.begins_with("use_"):
		return "swing"
	return "idle"

func _sync_baked_animation() -> void:
	var action := _resolve_action()
	var target := action + "_" + _last_direction
	if target != _active_animation:
		_baked_sprite.play(target)
		_active_animation = target
	var source_count := maxi(1, _controller.sprite_frames.get_frame_count(_controller.animation))
	var target_count: int = FRAME_COUNTS[action]
	var source_progress := (float(_controller.frame) + _controller.frame_progress) / float(source_count)
	var target_progress := clampf(source_progress, 0.0, 0.9999) * float(target_count)
	var mapped_frame := mini(target_count - 1, int(floor(target_progress)))
	_baked_sprite.set_frame_and_progress(mapped_frame, target_progress - float(mapped_frame))

func _sync_model_animation() -> void:
	if not _animation_player:
		return
	var action := _resolve_action()
	var target := "Idle"
	if action == "run":
		target = "Run"
	elif action == "hoe":
		target = "Hoe"
	elif action == "water":
		target = "Water"
	elif action == "sickle":
		target = "Sickle"
	elif action == "swing":
		target = "Chop"
	if target == _active_animation:
		return
	if _animation_player.has_animation(target):
		_animation_player.play(target)
		_active_animation = target

func _apply_pixel_material_filter(root: Node) -> void:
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
					var point: Vector3 = mesh_instance.global_transform * Vector3(x, y, z)
					if not has_bounds:
						bounds = AABB(point, Vector3.ZERO)
						has_bounds = true
					else:
						bounds = bounds.expand(point)
	if not has_bounds:
		push_error("PixelCharacterRenderer: GLB không có MeshInstance3D.")
		return
	var center := bounds.get_center()
	var largest := maxf(bounds.size.y, maxf(bounds.size.x, bounds.size.z))
	largest = maxf(largest, 0.5)
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = largest * 2.35
	_camera.position = center + Vector3(0.0, largest * 0.28, largest * 2.8)
	_camera.look_at(center, Vector3.UP)
