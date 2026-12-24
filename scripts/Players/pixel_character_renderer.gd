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
var _layer_sprites: Dictionary = {}
var _layer_textures: Dictionary = {}
var _layer_base_positions: Dictionary = {}
var _layer_direction := ""
var _using_layer_character := false
var _layer_phase := 0.0

const LAYER_PARTS := ["body", "head", "vai-trai", "tay-trai", "vai-phai", "tay-phai", "daugoi-trai", "chan-trai", "daugoi-phai", "chan-phai"]
const LAYER_DIRECTIONS := ["down", "left", "right", "up"]
const LAYER_BASE_POINTS := [
	Vector2(32, 34), Vector2(32, 29), Vector2(27, 31), Vector2(25, 34),
	Vector2(37, 31), Vector2(39, 34), Vector2(29, 36), Vector2(29, 40),
	Vector2(35, 36), Vector2(35, 40)
]
const LAYER_SIDE_POINTS := [
	Vector2(32, 34), Vector2(32, 29), Vector2(30, 31), Vector2(29, 34),
	Vector2(34, 31), Vector2(35, 34), Vector2(31, 36), Vector2(31, 40),
	Vector2(33, 36), Vector2(33, 40)
]
const LAYER_BASE_DEPTHS := [0.0, 4.0, 1.0, 2.0, 1.0, 2.0, -1.0, -0.5, -1.0, -0.5]
const LAYER_LEFT_DEPTHS := [0.0, 4.0, 2.5, 3.0, -2.5, -2.0, 1.5, 2.0, -1.5, -1.0]
const LAYER_RIGHT_DEPTHS := [0.0, 4.0, -2.5, -2.0, 2.5, 3.0, -1.5, -1.0, 1.5, 2.0]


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
	_using_layer_character = _build_layer_character()
	if _using_layer_character:
		texture = null
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		if _controller:
			_controller.hide()
		print("PixelCharacterRenderer: đang dùng nhân vật pixel ghép từ 10 bộ phận 2D.")
		return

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
	if not _controller:
		return
	_sync_direction()
	if _using_layer_character:
		_sync_layer_character()
	elif _using_baked_sheets:
		_sync_baked_animation()
	else:
		_sync_model_animation()

func _build_layer_character() -> bool:
	var loaded: Dictionary = {}
	for part in LAYER_PARTS:
		for direction in LAYER_DIRECTIONS:
			var path := "res://Assest/Character/layer-character/%s/%s.png" % [part, direction]
			if not ResourceLoader.exists(path):
				push_warning("PixelCharacterRenderer: thiếu layer " + path)
				return false
			var image := Image.new()
			if image.load(path) != OK or image.is_empty():
				push_warning("PixelCharacterRenderer: không đọc được layer " + path)
				return false
			image.convert(Image.FORMAT_RGBA8)
			var used := image.get_used_rect()
			if not used.has_area():
				push_warning("PixelCharacterRenderer: layer rỗng " + path)
				return false
			var cropped := image.get_region(used)
			loaded[part + "/" + direction] = ImageTexture.create_from_image(cropped)

	for part in LAYER_PARTS:
		var layer := Sprite2D.new()
		layer.name = "PixelLayer_" + part
		layer.centered = true
		layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		layer.texture_repeat = CanvasItem.TEXTURE_REPEAT_DISABLED
		layer.scale = Vector2(2.0, 2.0)
		layer.z_as_relative = true
		add_child(layer)
		_layer_sprites[part] = layer
	_layer_textures = loaded
	_set_layer_direction(_last_direction)
	return true


func _set_layer_direction(direction: String) -> void:
	var dir_index := LAYER_DIRECTIONS.find(direction)
	if dir_index < 0:
		dir_index = 0
	var side := direction == "left" or direction == "right"
	var points: Array = LAYER_SIDE_POINTS if side else LAYER_BASE_POINTS
	var depths: Array = LAYER_LEFT_DEPTHS if direction == "left" else (LAYER_RIGHT_DEPTHS if direction == "right" else LAYER_BASE_DEPTHS)
	for i in range(LAYER_PARTS.size()):
		var part: String = LAYER_PARTS[i]
		var layer: Sprite2D = _layer_sprites[part]
		var key := part + "/" + direction
		layer.texture = _layer_textures.get(key)
		if layer.texture == null:
			continue
		var size := layer.texture.get_size()
		var anchor_y := size.y * 0.5 if i == 0 else size.y - 1.0
		layer.position = Vector2((points[i].x - 32.0) * 2.0, (32.0 - points[i].y) * 2.0 + (anchor_y - size.y * 0.5) * 2.0)
		_layer_base_positions[part] = layer.position
		layer.z_index = int(round(float(depths[i]) * 10.0))
		layer.rotation = 0.0
		layer.visible = true
	_layer_direction = direction


func _sync_layer_character() -> void:
	if _last_direction != _layer_direction:
		_set_layer_direction(_last_direction)
	var action := _resolve_action()
	var frame_count := maxi(1, _controller.sprite_frames.get_frame_count(_controller.animation))
	var progress := (float(_controller.frame) + _controller.frame_progress) / float(frame_count)
	_layer_phase = progress * TAU
	var swing := sin(_layer_phase)
	var run_amount := 1.0 if action == "run" else 0.0
	var use_amount := 1.0 if action in ["hoe", "water", "sickle", "swing"] else 0.0
	for part in LAYER_PARTS:
		var layer: Sprite2D = _layer_sprites[part]
		layer.position = _layer_base_positions.get(part, Vector2.ZERO)
		layer.rotation = 0.0
		if part in ["tay-trai", "tay-phai", "vai-trai", "vai-phai"]:
			var side_sign := -1.0 if part.ends_with("trai") else 1.0
			layer.rotation = swing * 0.13 * run_amount * side_sign
			if use_amount > 0.0 and part in ["tay-trai", "tay-phai"]:
				layer.rotation += -0.35 * use_amount * side_sign * (0.5 + 0.5 * sin(_layer_phase))
		elif part in ["chan-trai", "chan-phai", "daugoi-trai", "daugoi-phai"]:
			var side_sign := -1.0 if part.ends_with("trai") else 1.0
			layer.position.y += sin(_layer_phase + (PI if side_sign > 0.0 else 0.0)) * 1.25 * run_amount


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
