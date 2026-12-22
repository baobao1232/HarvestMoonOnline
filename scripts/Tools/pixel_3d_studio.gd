extends Control
## Standalone pixelated 3D character preview. Does not touch the live character systems.

const MODEL_PATH := "res://Assest/Character/character.glb"
const CONFIG_PATH := "user://pixel_3d_studio.cfg"
const RESOLUTIONS := [64, 96, 128, 160, 192, 256]

var _viewport: SubViewport
var _texture_rect: TextureRect
var _model_root: Node3D
var _camera_pivot: Node3D
var _camera: Camera3D
var _key_light: DirectionalLight3D
var _fill_light: DirectionalLight3D
var _animation_player: AnimationPlayer
var _animation_select: OptionButton
var _resolution_select: OptionButton
var _yaw_slider: HSlider
var _pitch_slider: HSlider
var _zoom_slider: HSlider
var _light_slider: HSlider
var _spin_check: CheckBox
var _status: Label
var _spin_enabled := false
var _playing := true
var _yaw := 0.0
var _pitch := -8.0
var _distance := 4.2
var _light_energy := 1.2
var _camera_size := 2.65

func _ready() -> void:
	_build_interface()
	_build_preview_world()
	_load_character()
	_load_settings()
	_refresh_camera()

func _process(delta: float) -> void:
	if _spin_enabled and is_instance_valid(_camera_pivot):
		_yaw = fposmod(_yaw + delta * 24.0, 360.0)
		_camera_pivot.rotation_degrees.y = _yaw
		if _yaw_slider:
			_yaw_slider.set_value_no_signal(_yaw)

func _build_interface() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.color = Color("#171b24")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	var layout := HBoxContainer.new()
	layout.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layout.add_theme_constant_override("separation", 0)
	add_child(layout)

	var preview_column := VBoxContainer.new()
	preview_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_column.add_theme_constant_override("separation", 8)
	preview_column.add_theme_constant_override("margin_left", 18)
	preview_column.add_theme_constant_override("margin_top", 14)
	preview_column.add_theme_constant_override("margin_right", 18)
	preview_column.add_theme_constant_override("margin_bottom", 14)
	layout.add_child(preview_column)

	var heading := Label.new()
	heading.text = "PIXEL 3D PREVIEW STUDIO"
	heading.add_theme_font_size_override("font_size", 20)
	heading.add_theme_color_override("font_color", Color("#f0f3fa"))
	preview_column.add_child(heading)

	_texture_rect = TextureRect.new()
	_texture_rect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_texture_rect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_texture_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_texture_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_texture_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_texture_rect.custom_minimum_size = Vector2(320, 320)
	preview_column.add_child(_texture_rect)

	_status = Label.new()
	_status.text = "Đang khởi tạo model..."
	_status.add_theme_color_override("font_color", Color("#aab4c5"))
	preview_column.add_child(_status)

	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 310
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _panel_style())
	layout.add_child(panel)

	var controls := VBoxContainer.new()
	controls.add_theme_constant_override("separation", 10)
	controls.add_theme_constant_override("margin_left", 16)
	controls.add_theme_constant_override("margin_top", 16)
	controls.add_theme_constant_override("margin_right", 16)
	controls.add_theme_constant_override("margin_bottom", 16)
	panel.add_child(controls)

	_add_section_title(controls, "ANIMATION")
	_animation_select = OptionButton.new()
	_animation_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_animation_select.item_selected.connect(_on_animation_selected)
	controls.add_child(_animation_select)
	var playback := HBoxContainer.new()
	var play_button := Button.new()
	play_button.text = "Play"
	play_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	play_button.pressed.connect(_play_animation)
	playback.add_child(play_button)
	var pause_button := Button.new()
	pause_button.text = "Pause"
	pause_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pause_button.pressed.connect(_pause_animation)
	playback.add_child(pause_button)
	controls.add_child(playback)

	_add_section_title(controls, "PIXEL RESOLUTION")
	_resolution_select = OptionButton.new()
	for resolution in RESOLUTIONS:
		_resolution_select.add_item("%d × %d" % [resolution, resolution], resolution)
	_resolution_select.item_selected.connect(_on_resolution_selected)
	controls.add_child(_resolution_select)

	_add_section_title(controls, "CAMERA")
	_yaw_slider = _add_slider(controls, "Yaw", 0.0, 360.0, _yaw, 1.0, _on_yaw_changed)
	_pitch_slider = _add_slider(controls, "Pitch", -65.0, 65.0, _pitch, 1.0, _on_pitch_changed)
	_zoom_slider = _add_slider(controls, "Zoom", 2.5, 7.0, _distance, 0.1, _on_zoom_changed)

	_add_section_title(controls, "LIGHTING")
	_light_slider = _add_slider(controls, "Light", 0.2, 2.5, _light_energy, 0.05, _on_light_changed)

	_spin_check = CheckBox.new()
	_spin_check.text = "Auto rotate"
	_spin_check.toggled.connect(func(enabled: bool): _spin_enabled = enabled)
	controls.add_child(_spin_check)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	controls.add_child(spacer)

	var save_button := Button.new()
	save_button.text = "Save preview settings"
	save_button.pressed.connect(_save_settings)
	controls.add_child(save_button)
	var reset_button := Button.new()
	reset_button.text = "Reset view"
	reset_button.pressed.connect(_reset_view)
	controls.add_child(reset_button)

func _build_preview_world() -> void:
	_viewport = SubViewport.new()
	_viewport.name = "PixelViewport"
	_viewport.size = Vector2i(128, 128)
	_viewport.transparent_bg = true
	_viewport.own_world_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_viewport)
	_texture_rect.texture = _viewport.get_texture()

	var world := Node3D.new()
	world.name = "PreviewWorld"
	_viewport.add_child(world)

	_camera_pivot = Node3D.new()
	_camera_pivot.position = Vector3(0.0, 1.05, 0.0)
	world.add_child(_camera_pivot)
	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = _camera_size
	_camera.position = Vector3(0.0, 0.0, _distance)
	_camera_pivot.add_child(_camera)
	_camera.current = true

	_key_light = DirectionalLight3D.new()
	_key_light.rotation_degrees = Vector3(-42.0, -28.0, 0.0)
	_key_light.light_energy = _light_energy
	world.add_child(_key_light)
	_fill_light = DirectionalLight3D.new()
	_fill_light.rotation_degrees = Vector3(-18.0, 145.0, 0.0)
	_fill_light.light_energy = 0.45
	world.add_child(_fill_light)

	var environment := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0, 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#b8c5dc")
	env.ambient_light_energy = 0.55
	environment.environment = env
	world.add_child(environment)

func _load_character() -> void:
	if not ResourceLoader.exists(MODEL_PATH):
		_status.text = "Không tìm thấy model: " + MODEL_PATH
		return
	var packed := load(MODEL_PATH) as PackedScene
	if packed == null:
		_status.text = "Không thể load GLB character.glb"
		return
	_model_root = packed.instantiate() as Node3D
	if _model_root == null:
		_status.text = "Root của GLB không phải Node3D"
		return
	_viewport.get_node("PreviewWorld").add_child(_model_root)
	_animation_player = _find_animation_player(_model_root)
	if _animation_player:
		var names := _animation_player.get_animation_list()
		names.sort()
		for animation_name in names:
			_animation_select.add_item(animation_name)
		if not names.is_empty():
			_animation_player.play(names[0])
			_animation_select.select(0)
		_status.text = "Loaded character.glb • %d animations" % names.size()
	else:
		_status.text = "Đã load model • Không tìm thấy AnimationPlayer"
	_fit_camera_to_model()

func _fit_camera_to_model() -> void:
	if not is_instance_valid(_model_root) or not is_instance_valid(_camera_pivot) or not is_instance_valid(_camera):
		return
	var bounds := AABB()
	var has_bounds := false
	for node in _model_root.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		if mesh_instance.mesh == null:
			continue
		var local_box := mesh_instance.get_aabb()
		for x in [local_box.position.x, local_box.end.x]:
			for y in [local_box.position.y, local_box.end.y]:
				for z in [local_box.position.z, local_box.end.z]:
					var point := mesh_instance.global_transform * Vector3(x, y, z)
					if not has_bounds:
						bounds = AABB(point, Vector3.ZERO)
						has_bounds = true
					else:
						bounds = bounds.expand(point)
	if not has_bounds:
		_status.text = "Đã load GLB nhưng không tìm thấy MeshInstance3D để hiển thị."
		return
	var center := bounds.get_center()
	var extent := bounds.size
	var largest := maxf(extent.x, maxf(extent.y, extent.z))
	if largest <= 0.001:
		largest = 1.0
	_camera_pivot.position = center
	_camera_size = maxf(extent.y, extent.x * 0.72) * 1.35
	_camera_size = maxf(_camera_size, 0.25)
	_camera.size = _camera_size
	_distance = maxf(largest * 2.5, 2.0)
	_camera.position = Vector3(0.0, 0.0, _distance)
	_refresh_camera()

func _find_animation_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for child in node.get_children():
		var found := _find_animation_player(child)
		if found:
			return found
	return null

func _add_section_title(parent: VBoxContainer, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", Color("#79aefb"))
	parent.add_child(label)

func _add_slider(parent: VBoxContainer, caption: String, minimum: float, maximum: float, initial: float, step: float, callback: Callable) -> HSlider:
	var label := Label.new()
	label.text = caption
	label.add_theme_color_override("font_color", Color("#dce3ef"))
	parent.add_child(label)
	var slider := HSlider.new()
	slider.min_value = minimum
	slider.max_value = maximum
	slider.step = step
	slider.value = initial
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.value_changed.connect(callback)
	parent.add_child(slider)
	return slider

func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#222936")
	style.border_color = Color("#343f50")
	style.border_width_left = 1
	style.corner_radius_top_left = 8
	style.corner_radius_bottom_left = 8
	return style

func _on_animation_selected(index: int) -> void:
	if _animation_player:
		_animation_player.play(_animation_select.get_item_text(index))
		_playing = true

func _play_animation() -> void:
	if _animation_player:
		if _animation_player.current_animation.is_empty() and _animation_select.item_count > 0:
			_animation_player.play(_animation_select.get_item_text(_animation_select.selected))
		else:
			_animation_player.play()
		_playing = true

func _pause_animation() -> void:
	if _animation_player:
		_animation_player.pause()
		_playing = false

func _on_resolution_selected(index: int) -> void:
	var resolution := _resolution_select.get_item_id(index)
	_viewport.size = Vector2i(resolution, resolution)

func _on_yaw_changed(value: float) -> void:
	_yaw = value
	_refresh_camera()

func _on_pitch_changed(value: float) -> void:
	_pitch = value
	_refresh_camera()

func _on_zoom_changed(value: float) -> void:
	_distance = value
	_refresh_camera()

func _on_light_changed(value: float) -> void:
	_light_energy = value
	if _key_light:
		_key_light.light_energy = value

func _refresh_camera() -> void:
	if not _camera_pivot or not _camera:
		return
	_camera_pivot.rotation_degrees = Vector3(_pitch, _yaw, 0.0)
	_camera.position = Vector3(0.0, 0.0, _distance)

func _reset_view() -> void:
	_yaw = 0.0
	_pitch = -8.0
	_distance = 4.2
	_camera_size = 2.65
	_camera.size = _camera_size
	_light_energy = 1.2
	_spin_enabled = false
	_yaw_slider.set_value_no_signal(_yaw)
	_pitch_slider.set_value_no_signal(_pitch)
	_zoom_slider.set_value_no_signal(_distance)
	_light_slider.set_value_no_signal(_light_energy)
	_spin_check.button_pressed = false
	if _key_light:
		_key_light.light_energy = _light_energy
	_refresh_camera()

func _save_settings() -> void:
	var config := ConfigFile.new()
	config.set_value("preview", "yaw", _yaw)
	config.set_value("preview", "pitch", _pitch)
	config.set_value("preview", "distance", _distance)
	config.set_value("preview", "light_energy", _light_energy)
	config.set_value("preview", "resolution", _viewport.size.x)
	config.set_value("preview", "animation", _animation_select.get_item_text(_animation_select.selected) if _animation_select.item_count > 0 else "")
	var error := config.save(CONFIG_PATH)
	_status.text = "Đã lưu cấu hình riêng." if error == OK else "Lỗi lưu cấu hình: %s" % error

func _load_settings() -> void:
	var config := ConfigFile.new()
	if config.load(CONFIG_PATH) != OK:
		return
	_yaw = float(config.get_value("preview", "yaw", _yaw))
	_pitch = float(config.get_value("preview", "pitch", _pitch))
	_distance = float(config.get_value("preview", "distance", _distance))
	_light_energy = float(config.get_value("preview", "light_energy", _light_energy))
	var resolution := int(config.get_value("preview", "resolution", 128))
	if resolution in RESOLUTIONS:
		_viewport.size = Vector2i(resolution, resolution)
		for i in range(_resolution_select.item_count):
			if _resolution_select.get_item_id(i) == resolution:
				_resolution_select.select(i)
				break
	_yaw_slider.set_value_no_signal(_yaw)
	_pitch_slider.set_value_no_signal(_pitch)
	_zoom_slider.set_value_no_signal(_distance)
	_light_slider.set_value_no_signal(_light_energy)
	if _key_light:
		_key_light.light_energy = _light_energy
	var saved_animation := str(config.get_value("preview", "animation", ""))
	for i in range(_animation_select.item_count):
		if _animation_select.get_item_text(i) == saved_animation:
			_animation_select.select(i)
			_on_animation_selected(i)
			break
