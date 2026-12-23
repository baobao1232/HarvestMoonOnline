extends Node
## Standalone GLB -> true 2D pixel sprite-sheet baker.
## Run tools/CharacterSpriteBaker.tscn with F6 from the Godot editor.
## The game continues using its existing character until baked sheets are reviewed.

const MODEL_PATH := "res://Assest/Character/character.glb"
const OUTPUT_DIR := "res://generated/character_pixel"
const DIRECTIONS := {
	"down": 0.0,
	"left": -90.0,
	"up": 180.0,
	"right": 90.0,
}
const CLIPS := {
	"idle": "Idle",
	"run": "Run",
	"hoe": "Hoe",
	"water": "Water",
	"sickle": "Sickle",
	"chop": "Chop",
}
const FRAME_COUNTS := {
	"idle": 4,
	"run": 6,
	"hoe": 4,
	"water": 4,
	"sickle": 4,
	"chop": 4,
}
const FRAME_SIZE := 64
const PALETTE_SOURCE_PATHS := [
	"res://Assest/Character/idle_animation.png",
	"res://Assest/Character/Run_animation.png",
]

var _game_palette: Array[Color] = []
var _viewport: SubViewport
var _pivot: Node3D
var _camera: Camera3D
var _animation_player: AnimationPlayer


func _ready() -> void:
	call_deferred("_bake")


func _bake() -> void:
	var model_scene := load(MODEL_PATH) as PackedScene
	if model_scene == null:
		push_error("CharacterSpriteBaker: không tải được model: " + MODEL_PATH)
		get_tree().quit(1)
		return

	_setup_render_scene(model_scene)
	_load_reference_palette()
	if _animation_player == null:
		push_error("CharacterSpriteBaker: GLB không có AnimationPlayer.")
		get_tree().quit(1)
		return

	var absolute_output := ProjectSettings.globalize_path(OUTPUT_DIR)
	var dir_error := DirAccess.make_dir_recursive_absolute(absolute_output)
	if dir_error != OK and dir_error != ERR_ALREADY_EXISTS:
		push_error("CharacterSpriteBaker: không tạo được thư mục output.")
		get_tree().quit(1)
		return

	var baked_count := 0
	for action in CLIPS:
		var clip_name: String = CLIPS[action]
		if not _animation_player.has_animation(clip_name):
			push_warning("Bỏ qua clip không tồn tại trong GLB: " + clip_name)
			continue
		for direction in DIRECTIONS:
			var sheet := await _bake_clip_direction(action, clip_name, direction)
			if sheet == null:
				continue
			var output_path := OUTPUT_DIR.path_join("%s_%s.png" % [action, direction])
			var save_error := sheet.save_png(output_path)
			if save_error != OK:
				push_error("Không lưu được sprite sheet: " + output_path)
			else:
				baked_count += 1
				print("Sprite sheet: ", output_path)

	print("CharacterSpriteBaker hoàn tất: ", baked_count, " sprite sheets tại ", OUTPUT_DIR)
	get_tree().quit()


func _setup_render_scene(model_scene: PackedScene) -> void:
	_viewport = SubViewport.new()
	_viewport.name = "PixelBakeViewport"
	_viewport.size = Vector2i(FRAME_SIZE, FRAME_SIZE)
	_viewport.transparent_bg = true
	_viewport.msaa_3d = Viewport.MSAA_DISABLED
	_viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_viewport)

	var world := Node3D.new()
	world.name = "PixelWorld"
	_viewport.add_child(world)

	_pivot = Node3D.new()
	_pivot.name = "CharacterPivot"
	world.add_child(_pivot)

	var model := model_scene.instantiate() as Node3D
	if model == null:
		push_error("CharacterSpriteBaker: root của GLB không phải Node3D.")
		return
	_pivot.add_child(model)
	_apply_pixel_material_filter(model)
	_animation_player = _find_animation_player(model)

	_camera = Camera3D.new()
	_camera.name = "PixelCamera"
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = 2.5
	_camera.position = Vector3(0.0, 0.7, 4.5)
	_camera.current = true
	world.add_child(_camera)

	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-43.0, -29.0, 0.0)
	key.light_energy = 1.25
	world.add_child(key)

	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20.0, 143.0, 0.0)
	fill.light_energy = 0.35
	world.add_child(fill)

	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.0, 0.0, 0.0, 0.0)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.8, 0.82, 0.9)
	environment.ambient_light_energy = 0.8
	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	world.add_child(world_environment)

	_fit_camera(model)


func _bake_clip_direction(action: String, clip_name: String, direction: String) -> Image:
	var animation := _animation_player.get_animation(clip_name)
	var frame_count: int = FRAME_COUNTS.get(action, 4)
	var sheet := Image.create(FRAME_SIZE * frame_count, FRAME_SIZE, false, Image.FORMAT_RGBA8)
	_pivot.rotation_degrees.y = float(DIRECTIONS[direction])
	_animation_player.play(clip_name)

	for frame_index in range(frame_count):
		var sample_time := 0.0
		if frame_count > 1 and animation.length > 0.0:
			sample_time = animation.length * float(frame_index) / float(frame_count)
		_animation_player.seek(sample_time, true)
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var frame := _viewport.get_texture().get_image()
		if frame == null or frame.is_empty():
			push_warning("Frame render rỗng: %s/%s" % [action, direction])
			continue
		frame.convert(Image.FORMAT_RGBA8)
		_quantize_to_game_palette(frame)
		sheet.blit_rect(frame, Rect2i(0, 0, FRAME_SIZE, FRAME_SIZE), Vector2i(frame_index * FRAME_SIZE, 0))

	return sheet


func _fit_camera(model: Node3D) -> void:
	var bounds := AABB()
	var has_bounds := false
	for node in model.find_children("*", "MeshInstance3D", true, false):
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
		push_warning("Không tìm thấy mesh bounds; dùng camera mặc định.")
		return

	var center := bounds.get_center()
	var largest := maxf(bounds.size.y, maxf(bounds.size.x, bounds.size.z))
	largest = maxf(largest, 0.5)
	_camera.size = largest * 2.35
	_camera.position = center + Vector3(0.0, largest * 0.28, largest * 2.8)
	_camera.look_at(center, Vector3.UP)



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
		if found != null:
			return found
	return null


## Build the palette from the existing in-game 2D character sprites.
## This keeps the baked GLB character inside the same color family as HVM.
func _load_reference_palette() -> void:
	var seen: Dictionary = {}
	_game_palette.clear()
	for source_path in PALETTE_SOURCE_PATHS:
		var reference := Image.load_from_file(ProjectSettings.globalize_path(source_path))
		if reference == null or reference.is_empty():
			push_warning("Không đọc được palette tham chiếu: " + source_path)
			continue
		for y in range(reference.get_height()):
			for x in range(reference.get_width()):
				var color := reference.get_pixel(x, y)
				if color.a < 0.5:
					continue
				var key := color.to_rgba32()
				if not seen.has(key):
					seen[key] = true
					_game_palette.append(Color(color.r, color.g, color.b, 1.0))
	if _game_palette.is_empty():
		push_warning("Không có palette tham chiếu; sprite sheet giữ màu render gốc.")
	else:
		print("HVM palette loaded: ", _game_palette.size(), " colors from existing character sprites.")


## Map every opaque rendered pixel to its closest color in the existing sprite palette.
## No dithering is applied, preserving clean, readable pixel clusters.
func _quantize_to_game_palette(image: Image) -> void:
	if _game_palette.is_empty():
		return
	for y in range(image.get_height()):
		for x in range(image.get_width()):
			var source := image.get_pixel(x, y)
			if source.a < 0.5:
				image.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
				continue
			var best_color: Color = _game_palette[0]
			var best_distance := INF
			for palette_color in _game_palette:
				var dr: float = source.r - palette_color.r
				var dg: float = source.g - palette_color.g
				var db: float = source.b - palette_color.b
				# Slightly favor green/blue distinctions common in the game's sprite palette.
				var distance := dr * dr * 0.30 + dg * dg * 0.59 + db * db * 0.11
				if distance < best_distance:
					best_distance = distance
					best_color = palette_color
			image.set_pixel(x, y, best_color)
