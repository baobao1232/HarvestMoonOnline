@tool
extends VBoxContainer
const Library = preload("res://scripts/Emotion/library.gd")
var entries: Dictionary = {}
var selected: String = ""
var draft: Dictionary = {}
var listing: ItemList
var list_count: Label
var search: LineEdit
var name_field: LineEdit
var type_field: OptionButton
var fps: SpinBox
var loop: CheckBox
var preview: Control
var icon: Sprite2D
var sample: Sprite2D
var character_viewport: SubViewport
var character_root: Node3D
var character_animation: AnimationPlayer
var frames_list: ItemList
var status: Label
var path_label: Label
var picker: EditorFileDialog
var advanced: VBoxContainer
var extras: Dictionary = {}
var images: Array[Texture2D] = []
var ids: Array[String] = []
var age: float = 0.0
var playing: bool = true
var loading: bool = false
var dirty: bool = false
var zoom: SpinBox
var delete_dialog: ConfirmationDialog
func _button(parent: Node, title: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = title
	parent.add_child(b)
	b.pressed.connect(action)
	return b
func _label(parent: Node, title: String) -> Label:
	var l := Label.new()
	l.text = title
	parent.add_child(l)
	return l
func _number(parent: Node, title: String, low: float, high: float, step: float) -> SpinBox:
	_label(parent, title)
	var s := SpinBox.new()
	s.min_value = low
	s.max_value = high
	s.step = step
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(s)
	return s
func _ready() -> void:
	entries = Library.catalog()
	var bar := HFlowContainer.new()
	add_child(bar)
	_label(bar, "HVM EMOTIONS 02")
	_button(bar, "+ Tạo Emotion", _new)
	_button(bar, "Lưu Emotion", _save)
	_button(bar, "Xóa", func():
		if not selected.is_empty(): delete_dialog.popup_centered())
	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(split)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 180
	split.add_child(left)
	search = LineEdit.new()
	search.placeholder_text = "Tìm emotion..."
	left.add_child(search)
	search.text_changed.connect(func(_v: String): _refresh())
	list_count = _label(left, "")
	listing = ItemList.new()
	listing.custom_minimum_size = Vector2(180, 120)
	listing.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	listing.size_flags_vertical = Control.SIZE_EXPAND_FILL
	listing.fixed_icon_size = Vector2i(40,40)
	listing.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	left.add_child(listing)
	listing.item_selected.connect(_select)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(scroll)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(right)
	var panel := PanelContainer.new()
	panel.custom_minimum_size.y = 220
	right.add_child(panel)
	preview = Control.new()
	preview.clip_contents = true
	panel.add_child(preview)
	preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sample = Sprite2D.new()
	sample.centered = true
	sample.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	preview.add_child(sample)
	sample.texture = _create_character_preview()
	icon = Sprite2D.new()
	preview.add_child(icon)
	preview.resized.connect(_layout)
	var controls := HFlowContainer.new()
	right.add_child(controls)
	_button(controls, "Play / Pause", func(): playing = not playing)
	_button(controls, "Restart", func():
		age = 0.0
		playing = true)
	_button(controls, "Next", func():
		playing = false
		age += 1.0 / maxf(0.1, fps.value))
	zoom = _number(controls, "Zoom", 1, 8, 1)
	zoom.value = 3
	zoom.value_changed.connect(func(_v: float): _layout())
	frames_list = ItemList.new()
	frames_list.custom_minimum_size.y = 78
	frames_list.icon_mode = ItemList.ICON_MODE_TOP
	frames_list.fixed_icon_size = Vector2i(48,48)
	frames_list.max_columns = 0
	frames_list.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	right.add_child(frames_list)
	frames_list.item_selected.connect(func(i: int):
		playing = false
		age = float(i) / maxf(0.1, fps.value))
	var form := GridContainer.new()
	form.columns = 2
	right.add_child(form)
	_label(form, "Tên biểu cảm")
	name_field = LineEdit.new()
	name_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.add_child(name_field)
	name_field.text_changed.connect(func(_v: String): _edit())
	_label(form, "Loại")
	type_field = OptionButton.new()
	for title in ["Tĩnh (1 frame)", "Animation (3 frame ngang)", "Tùy chỉnh"]:
		type_field.add_item(title)
	form.add_child(type_field)
	type_field.item_selected.connect(_type_changed)
	_button(form, "Chọn PNG", func(): picker.popup_centered_ratio(0.8))
	path_label = _label(form, "Chưa chọn ảnh")
	path_label.clip_text = true
	fps = _number(form, "FPS", 0.1, 60, 0.1)
	fps.value_changed.connect(func(_v: float): _edit())
	loop = CheckBox.new()
	loop.text = "Lặp animation"
	right.add_child(loop)
	loop.toggled.connect(func(_v: bool): _edit())
	var toggle := CheckButton.new()
	toggle.text = "Thông số nâng cao"
	right.add_child(toggle)
	advanced = VBoxContainer.new()
	right.add_child(advanced)
	advanced.hide()
	toggle.toggled.connect(func(v: bool): advanced.visible = v)
	var grid := GridContainer.new()
	grid.columns = 2
	advanced.add_child(grid)
	for spec in [["columns","Cột",1,64,1],["rows","Hàng",1,64,1],["count","Số frame",1,256,1],["start","Frame bắt đầu",0,4095,1],["scale","Scale",0.05,12,0.05],["x","Offset X",-512,512,1],["y","Offset Y",-512,512,1],["duration","Thời lượng mặc định",0.1,120,0.1],["priority","Ưu tiên",0,100,1],["cooldown","Cooldown mặc định",0,120,0.1]]:
		var s := _number(grid, str(spec[1]), float(spec[2]), float(spec[3]), float(spec[4]))
		extras[spec[0]] = s
		s.value_changed.connect(func(_v: float): _edit())
	status = _label(self, "")
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	picker = EditorFileDialog.new()
	picker.access = EditorFileDialog.ACCESS_RESOURCES
	picker.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
	picker.add_filter("*.png", "PNG")
	add_child(picker)
	picker.file_selected.connect(_pick)
	delete_dialog = ConfirmationDialog.new()
	delete_dialog.dialog_text = "Xóa emotion khỏi catalog? Không xóa PNG."
	add_child(delete_dialog)
	delete_dialog.confirmed.connect(_delete)
	_refresh()
	if not ids.is_empty(): _select(0)
	else: _new()
func _create_character_preview() -> Texture2D:
	character_viewport = SubViewport.new()
	character_viewport.name = "GLBCharacterPreview"
	character_viewport.size = Vector2i(64, 64)
	character_viewport.transparent_bg = true
	character_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(character_viewport)

	var world := Node3D.new()
	world.name = "PreviewWorld"
	character_viewport.add_child(world)

	var environment_node := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0, 0, 0, 0)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.82, 0.84, 0.92, 1)
	environment.ambient_light_energy = 1.0
	environment_node.environment = environment
	world.add_child(environment_node)

	var camera := Camera3D.new()
	camera.name = "PreviewCamera"
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	world.add_child(camera)
	camera.current = true

	var packed := load("res://Assest/Character/character.glb") as PackedScene
	if packed == null:
		push_error("HVM Emotions: không tải được character.glb cho preview.")
		return null
	character_root = packed.instantiate() as Node3D
	if character_root == null:
		push_error("HVM Emotions: root của character.glb phải là Node3D.")
		return null
	world.add_child(character_root)
	character_animation = _find_animation_player(character_root)
	if character_animation != null and character_animation.has_animation("Idle"):
		character_animation.play("Idle")
	_fit_character_camera(camera)
	return character_viewport.get_texture()


func _find_animation_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for child in node.get_children():
		var found := _find_animation_player(child)
		if found != null:
			return found
	return null


func _fit_character_camera(camera: Camera3D) -> void:
	var bounds := AABB()
	var has_bounds := false
	for node in character_root.find_children("*", "MeshInstance3D", true, false):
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
		camera.position = Vector3(0, 1.0, 3.0)
		camera.look_at(Vector3.ZERO, Vector3.UP)
		return
	var center := bounds.get_center()
	var largest := maxf(bounds.size.y, maxf(bounds.size.x, bounds.size.z))
	largest = maxf(largest, 0.5)
	camera.size = largest * 1.2
	camera.position = center + Vector3(0.0, largest * 0.18, largest * 3.0)
	camera.look_at(center, Vector3.UP)


func _layout() -> void:
	if zoom == null: return
	var z: float = zoom.value
	sample.scale = Vector2.ONE * z
	sample.position = preview.size * Vector2(0.5, 0.67)
	icon.scale = Vector2.ONE * z * float(draft.get("scale", 1))
	icon.position = sample.position + Vector2(float(draft.get("x", 0)), float(draft.get("y", -15)) - 12) * z
func _refresh() -> void:
	listing.clear()
	ids.clear()
	var keys: Array = entries.keys()
	keys.sort()
	var query := search.text.strip_edges().to_lower()
	for k in keys:
		var id := str(k)
		var d: Dictionary = entries[id]
		if not query.is_empty() and not (id + " " + str(d.get("name", ""))).to_lower().contains(query): continue
		var textures := Library.frames(d)
		listing.add_item(str(d.get("name", id)), null if textures.is_empty() else textures[0])
		ids.append(id)
		if id == selected: listing.select(ids.size()-1)
	list_count.text = "%d / %d emotion" % [ids.size(), entries.size()]
	if selected in ids:
		listing.ensure_current_is_visible()
func _select(i: int) -> void:
	if i < 0 or i >= ids.size(): return
	if dirty:
		status.text = "Lưu bản nháp hoặc bấm + Tạo Emotion để bắt đầu lại."
		_refresh()
		return
	selected = ids[i]
	_load(entries[selected])
func _new() -> void:
	selected = ""
	listing.deselect_all()
	_load(Library.defaults("", 1))
func _load(d: Dictionary) -> void:
	loading = true
	draft = d.duplicate(true)
	name_field.text = str(d.get("name", ""))
	fps.value = float(d.get("fps", 6))
	loop.button_pressed = bool(d.get("loop", true))
	for key in extras: extras[key].value = float(d.get(key, Library.defaults("").get(key, 0)))
	var c := int(d.get("count", 1))
	var cols := int(d.get("columns", 1))
	type_field.select(0 if c == 1 and cols == 1 and int(d.get("rows",1)) == 1 else (1 if c == 3 and cols == 3 and int(d.get("rows",1)) == 1 and int(d.get("start",0)) == 0 else 2))
	path_label.text = str(d.get("path", "")).get_file()
	loading = false
	_edit()
	dirty = false
func _type_changed(i: int) -> void:
	if loading: return
	if i < 2:
		loading = true
		extras["columns"].value = 1 if i == 0 else 3
		extras["count"].value = extras["columns"].value
		extras["rows"].value = 1
		extras["start"].value = 0
		loading = false
	else:
		advanced.show()
	_edit()
func _pick(path: String) -> void:
	draft["path"] = path
	path_label.text = path.get_file()
	if name_field.text.strip_edges().is_empty(): name_field.text = path.get_file().get_basename()
	_edit()
func _edit() -> void:
	if loading or status == null: return
	dirty = true
	draft["name"] = name_field.text.strip_edges()
	draft["fps"] = fps.value
	draft["loop"] = loop.button_pressed
	for key in extras: draft[key] = extras[key].value
	images = Library.frames(draft)
	frames_list.clear()
	for i in range(images.size()): frames_list.add_item(str(i+1), images[i])
	icon.texture = null if images.is_empty() else images[0]
	age = 0.0
	_layout()
	status.text = "Chọn PNG / kiểm tra chia frame." if images.is_empty() else "%d frame | Bấm Lưu Emotion" % images.size()
func _process(delta: float) -> void:
	if not is_visible_in_tree() or images.is_empty(): return
	if playing: age += delta
	icon.texture = images[Library.frame_index(draft, age, images.size())]
func _write_catalog(next: Dictionary) -> bool:
	var path: String = Library.PATH
	if FileAccess.file_exists(path) and DirAccess.copy_absolute(ProjectSettings.globalize_path(path), ProjectSettings.globalize_path(path + ".bak")) != OK: return false
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file == null: return false
	file.store_string(JSON.stringify({"version":1,"emotions":next}, "\t"))
	file.close()
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(path + ".tmp"), ProjectSettings.globalize_path(path)) == OK
func _export_scene(id: String) -> bool:
	var folder := "res://scn/Emotions"
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder)) != OK: return false
	var root := Node2D.new()
	root.name = "Emotion"
	root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var animated := AnimatedSprite2D.new()
	animated.name = "AnimatedSprite2D"
	root.add_child(animated)
	animated.owner = root
	var sf := SpriteFrames.new()
	for image in images: sf.add_frame(&"default", image)
	sf.set_animation_speed(&"default", fps.value)
	sf.set_animation_loop(&"default", loop.button_pressed)
	animated.sprite_frames = sf
	animated.autoplay = "default"
	animated.scale = Vector2.ONE * float(draft.get("scale", 1))
	var packed := PackedScene.new()
	var err := packed.pack(root)
	root.free()
	if err != OK: return false
	return ResourceSaver.save(packed, folder.path_join(id + ".tscn")) == OK
func _save() -> void:
	if images.is_empty() or name_field.text.strip_edges().is_empty():
		status.text = "Cần tên và PNG hợp lệ."
		return
	var id: String = selected
	if id.is_empty():
		var re := RegEx.new()
		re.compile("[^a-z0-9_-]+")
		id = re.sub(name_field.text.to_lower(), "_", true).strip_edges()
		if id.is_empty(): id = "emotion"
		var base := id
		var n := 2
		while entries.has(id):
			id = base + "_" + str(n)
			n += 1
	var next := entries.duplicate(true)
	next[id] = draft.duplicate(true)
	if not _write_catalog(next):
		status.text = "Không lưu được catalog."
		return
	entries = next
	selected = id
	dirty = false
	search.set_text("")
	_refresh()
	status.text = "Đã lưu catalog và scene: " + id if _export_scene(id) else "Đã lưu catalog, nhưng xuất scene thất bại: " + id
func _delete() -> void:
	var next := entries.duplicate(true)
	next.erase(selected)
	if not _write_catalog(next):
		status.text = "Không lưu được catalog."
		return
	entries = next
	_new()
	_refresh()
