@tool
extends VBoxContainer

const SharedShadowProjection = preload("res://scripts/ShadowProjection.gd")

var npc_mode: bool = false
var undo_manager: EditorUndoRedoManager
var entries: Array[Dictionary] = []
var selected_path: String = ""
var source_hash: String = ""
var frames: SpriteFrames
var dirty: bool = false
var rebuilding: bool = false
var group_state: Dictionary = {}
var search: LineEdit
var tree: Tree
var status: Label
var heading: Label
var anims: OptionButton
var player: AnimatedSprite2D
var preview: Control
var zoom: SpinBox
var fps: SpinBox
var loop_box: CheckBox
var frame_list: ItemList
var play_button: Button
var apply_button: Button
var open_button: Button
var edit_buttons: Array[Button] = []
var file_dialog: EditorFileDialog
var sheet_dialog: EditorFileDialog
var atlas_width: SpinBox
var atlas_height: SpinBox
var atlas_row: SpinBox
var atlas_start: SpinBox
var atlas_count: SpinBox
var new_animation_dialog: ConfirmationDialog
var new_animation_name: LineEdit
var duplicate_dialog: ConfirmationDialog
var duplicate_name: LineEdit
var confirm_load: ConfirmationDialog
var pending_path: String = ""
var info: RichTextLabel
var json_path: LineEdit
var json_text: TextEdit
var portrait: TextureRect
var portrait_select: OptionButton
var portrait_paths: Dictionary = {}
var json_loaded_path: String = ""
var json_hash: String = ""
var json_original_id: String = ""
var json_dirty: bool = false
var json_loading: bool = false
var json_status: Label
var geometry_page: VBoxContainer
var geometry_view: Control
var geometry_fields: Dictionary = {}
var geometry_values: Dictionary = {}
var geometry_original: Dictionary = {}
var geometry_loading: bool = false
var geometry_note: Label
var dev_anim_button: Button
var geometry_shape_supported: bool = false
var geometry_has_shadow: bool = false
var geometry_has_behavior: bool = false
var geometry_has_dev: bool = false
var geometry_hour: float = 10.0
var geometry_zoom: float = 4.0
var schedule_weather: OptionButton
var schedule_list: ItemList
var schedule_hour: SpinBox
var schedule_minute: SpinBox
var schedule_map: OptionButton
var schedule_spot: LineEdit
var schedule_state: LineEdit
var schedule_note: Label
var schedule_data: Dictionary = {}
var schedule_index: int = -1
var schedule_maps: Dictionary = {}
var schedule_markers: OptionButton

func configure(is_npc: bool, history: EditorUndoRedoManager) -> void:
	npc_mode = is_npc
	undo_manager = history

func _ready() -> void:
	_expand(self)
	_build()
	_scan()

func _button(parent: Node, caption: String, callback: Callable) -> Button:
	var b := Button.new()
	b.text = caption
	parent.add_child(b)
	b.pressed.connect(callback)
	return b

func _label(parent: Node, caption: String) -> Label:
	var l := Label.new()
	l.text = caption
	parent.add_child(l)
	return l

func _expand(c: Control) -> void:
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL

var spawn_editor: Control
var behavior_editor: Control
var combat_editor: Control
var ecosystem_editor: Control
var entity_tabs: TabContainer

func _open_animal_config() -> void:
	if selected_path.begins_with("res://scn/Animals/"):
		entity_tabs.current_tab = spawn_editor.get_index()
		spawn_editor.call("open_for", selected_path)
	else:
		status.text = "Chọn scene động vật đã lưu trước."

func _entity_tab_changed(index: int) -> void:
	if is_instance_valid(ecosystem_editor) and entity_tabs.get_tab_control(index) == ecosystem_editor:
		ecosystem_editor.call("open_for", selected_path)
	if is_instance_valid(combat_editor) and entity_tabs.get_tab_control(index) == combat_editor:
		combat_editor.call("open_for", selected_path)
	if is_instance_valid(behavior_editor) and entity_tabs.get_tab_control(index) == behavior_editor:
		behavior_editor.call("open_for", selected_path)
	if is_instance_valid(spawn_editor) and entity_tabs.get_tab_control(index) == spawn_editor:
		spawn_editor.call("open_for", selected_path)

func _build() -> void:
	var bar := HFlowContainer.new()
	add_child(bar)
	_label(bar, "HVM NPC EDITOR 03.2" if npc_mode else "HVM ANIMAL EDITOR 03.2")
	_button(bar, "Làm mới", _scan)
	_button(bar, "+ Tạo NPC" if npc_mode else "+ Tạo động vật", _builder_ask)
	_button(bar, "Nhân bản scene", _ask_duplicate)
	open_button = _button(bar, "Mở scene trong Godot", _open_scene)
	apply_button = _button(bar, "Áp dụng & lưu scene", _apply)
	_button(bar, "Bỏ bản nháp", _discard)
	if not npc_mode:
		_button(bar, "Spawn / AI", _open_animal_config)
	var split := HSplitContainer.new()
	_expand(split)
	add_child(split)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 240
	split.add_child(left)
	search = LineEdit.new()
	search.placeholder_text = "Tìm tên / đường dẫn..."
	left.add_child(search)
	search.text_changed.connect(func(_value: String): _fill_tree())
	tree = Tree.new()
	tree.hide_root = true
	_expand(tree)
	left.add_child(tree)
	tree.item_selected.connect(_select)
	tree.item_collapsed.connect(_remember_group)
	var right := VBoxContainer.new()
	_expand(right)
	split.add_child(right)
	heading = _label(right, "Chọn một scene")
	var tabs := TabContainer.new()
	entity_tabs = tabs
	_expand(tabs)
	right.add_child(tabs)
	var animation_tab := VBoxContainer.new()
	animation_tab.name = "Animation"
	tabs.add_child(animation_tab)
	var controls := HBoxContainer.new()
	animation_tab.add_child(controls)
	anims = OptionButton.new()
	anims.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	controls.add_child(anims)
	anims.item_selected.connect(_choose_animation)
	play_button = _button(controls, "Play / Pause", _toggle_play)
	_label(controls, "Zoom")
	zoom = SpinBox.new()
	zoom.min_value = 1
	zoom.max_value = 10
	zoom.value = 4
	controls.add_child(zoom)
	zoom.value_changed.connect(_zoom_changed)
	var vertical := VSplitContainer.new()
	_expand(vertical)
	animation_tab.add_child(vertical)
	var preview_panel := PanelContainer.new()
	preview_panel.custom_minimum_size.y = 230
	_expand(preview_panel)
	vertical.add_child(preview_panel)
	preview = Control.new()
	preview.clip_contents = true
	_expand(preview)
	preview_panel.add_child(preview)
	player = AnimatedSprite2D.new()
	player.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	player.scale = Vector2(4, 4)
	preview.add_child(player)
	player.frame_changed.connect(_geometry_frame_changed)
	preview.resized.connect(_center_preview)
	var bottom := VBoxContainer.new()
	bottom.custom_minimum_size.y = 180
	_expand(bottom)
	vertical.add_child(bottom)
	var settings := HFlowContainer.new()
	bottom.add_child(settings)
	_label(settings, "FPS")
	fps = SpinBox.new()
	fps.min_value = 0.1
	fps.max_value = 120
	fps.step = 0.1
	settings.add_child(fps)
	fps.value_changed.connect(_fps_changed)
	loop_box = CheckBox.new()
	loop_box.text = "Lặp"
	settings.add_child(loop_box)
	loop_box.toggled.connect(_loop_changed)
	edit_buttons.append(_button(settings, "+ Animation", _ask_animation))
	if not npc_mode:
		edit_buttons.append(_button(settings, "Xóa Animation", _ask_remove_animation))
	edit_buttons.append(_button(settings, "+ Frame PNG", _choose_files))
	edit_buttons.append(_button(settings, "Xóa frame", _remove_frame))
	edit_buttons.append(_button(settings, "←", func(): _move_frame(-1)))
	edit_buttons.append(_button(settings, "→", func(): _move_frame(1)))
	var atlas_settings := HFlowContainer.new()
	bottom.add_child(atlas_settings)
	atlas_width = _spin(atlas_settings, "W", 1, 512, 32)
	atlas_height = _spin(atlas_settings, "H", 1, 512, 32)
	atlas_row = _spin(atlas_settings, "Hàng", 0, 999, 0)
	atlas_start = _spin(atlas_settings, "Cột", 0, 999, 0)
	atlas_count = _spin(atlas_settings, "Frame", 1, 256, 4)
	edit_buttons.append(_button(atlas_settings, "Thêm từ sheet", _choose_sheet))
	frame_list = ItemList.new()
	frame_list.custom_minimum_size.y = 95
	frame_list.max_columns = 0
	frame_list.fixed_column_width = 92
	frame_list.fixed_icon_size = Vector2i(64, 64)
	frame_list.icon_mode = ItemList.ICON_MODE_TOP
	frame_list.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_expand(frame_list)
	bottom.add_child(frame_list)
	frame_list.item_selected.connect(_frame_selected)
	info = RichTextLabel.new()
	info.name = "Thông tin scene"
	_expand(info)
	tabs.add_child(info)
	if npc_mode:
		_build_json(tabs)
		_build_schedule(tabs)
	_build_components(tabs)
	if not npc_mode:
		behavior_editor = preload("res://addons/hvm_entity_editor_shared/behavior_editor.gd").new()
		behavior_editor.name = "Behavior"
		tabs.add_child(behavior_editor)
		combat_editor = preload("res://addons/hvm_entity_editor_shared/combat_editor.gd").new()
		combat_editor.name = "Combat"
		tabs.add_child(combat_editor)
		ecosystem_editor = preload("res://addons/hvm_entity_editor_shared/ecosystem_editor.gd").new()
		ecosystem_editor.name = "Ecosystem"
		tabs.add_child(ecosystem_editor)
		spawn_editor = preload("res://addons/hvm_entity_editor_shared/animal_config.gd").new()
		spawn_editor.name = "Spawn"
		tabs.add_child(spawn_editor)
		tabs.tab_changed.connect(_entity_tab_changed)
	status = _label(self, "")
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	file_dialog = EditorFileDialog.new()
	file_dialog.access = EditorFileDialog.ACCESS_RESOURCES
	file_dialog.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILES
	file_dialog.add_filter("*.png", "PNG frames")
	add_child(file_dialog)
	file_dialog.files_selected.connect(_add_files)
	sheet_dialog = EditorFileDialog.new()
	sheet_dialog.access = EditorFileDialog.ACCESS_RESOURCES
	sheet_dialog.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
	sheet_dialog.add_filter("*.png", "Sprite sheet")
	add_child(sheet_dialog)
	sheet_dialog.file_selected.connect(_add_sheet)
	new_animation_dialog = ConfirmationDialog.new()
	new_animation_dialog.title = "Thêm animation"
	new_animation_name = LineEdit.new()
	new_animation_name.placeholder_text = "idle_down, walk_left..."
	new_animation_dialog.add_child(new_animation_name)
	add_child(new_animation_dialog)
	new_animation_dialog.confirmed.connect(_add_animation)
	duplicate_dialog = ConfirmationDialog.new()
	duplicate_dialog.title = "Nhân bản scene (không tự spawn)"
	duplicate_name = LineEdit.new()
	duplicate_name.placeholder_text = "Tên file mới, ví dụ Cow"
	duplicate_dialog.add_child(duplicate_name)
	add_child(duplicate_dialog)
	duplicate_dialog.confirmed.connect(_duplicate)
	confirm_load = ConfirmationDialog.new()
	confirm_load.dialog_text = "Bỏ thay đổi scene chưa lưu và chuyển scene?"
	add_child(confirm_load)
	confirm_load.confirmed.connect(_confirm_switch)
	confirm_load.canceled.connect(_cancel_switch)
	_set_enabled()
	_builder_load()

func _pet_sheets_available() -> bool:
	for direction in ["right", "left", "up", "down"]:
		if not ResourceLoader.exists("res://Assest/Character/Animals/pet/chihuahua/%s.png" % direction):
			return false
	return true

func _scan() -> void:
	entries.clear()
	var folder: String = "res://scn/NPC" if npc_mode else "res://scn/Animals"
	_scan_folder(folder)
	if not npc_mode and _pet_sheets_available():
		entries.append({"path": "pet:chihuahua", "name": "Chihuahua", "group": "Pets"})
	_fill_tree()
	status.text = "Tìm thấy %d scene / preview. Không tự thêm vào map." % entries.size()

func _scan_folder(folder: String) -> void:
	var d := DirAccess.open(folder)
	if d == null:
		return
	for sub in d.get_directories():
		if not sub.begins_with("."):
			_scan_folder(folder.path_join(sub))
	for file in d.get_files():
		if file.get_extension().to_lower() != "tscn":
			continue
		var path: String = folder.path_join(file)
		var key: String = file.get_basename().to_lower()
		var group: String = "NPC" if npc_mode else "Wild"
		if not npc_mode:
			var lower: String = folder.to_lower()
			if lower.contains("/pet") or key.contains("chihuahua"):
				group = "Pets"
			elif lower.contains("/farm") or key in ["ga", "ga_con", "cow", "sheep", "chicken", "bo", "cuu", "de"]:
				group = "Farm"
		entries.append({"path": path, "name": file.get_basename(), "group": group})

func _fill_tree() -> void:
	rebuilding = true
	tree.clear()
	var root := tree.create_item()
	var query: String = search.text.strip_edges().to_lower()
	var groups: Array[String] = []
	if npc_mode:
		groups.append("NPC")
	else:
		groups.append("Wild")
		groups.append("Farm")
		groups.append("Pets")
	for group in groups:
		var found: Array[Dictionary] = []
		for entry in entries:
			if entry["group"] == group and (query.is_empty() or str(entry["name"]).to_lower().contains(query) or str(entry["path"]).to_lower().contains(query)):
				found.append(entry)
		if found.is_empty() and not query.is_empty():
			continue
		var header := tree.create_item(root)
		header.set_text(0, "%s (%d)" % [group, found.size()])
		header.set_selectable(0, false)
		header.set_metadata(0, group)
		for entry in found:
			var row := tree.create_item(header)
			row.set_text(0, str(entry["name"]))
			row.set_metadata(0, entry["path"])
			row.set_tooltip_text(0, str(entry["path"]))
			if entry["path"] == selected_path:
				row.select(0)
		header.collapsed = bool(group_state.get(group, false)) if query.is_empty() else false
	rebuilding = false

func _remember_group(item: TreeItem) -> void:
	if not rebuilding and search.text.strip_edges().is_empty() and item.get_parent() == tree.get_root():
		group_state[str(item.get_metadata(0))] = item.collapsed

func _select() -> void:
	if rebuilding:
		return
	var item := tree.get_selected()
	if item == null:
		return
	var path: String = str(item.get_metadata(0))
	# Never clear/rebuild the Tree while it is emitting item_selected.
	call_deferred("_switch_entry", path)

func _switch_entry(path: String) -> void:
	if rebuilding or confirm_load.visible:
		return
	var item := tree.get_selected()
	if item == null or str(item.get_metadata(0)) != path or path == selected_path:
		return
	if dirty:
		pending_path = path
		confirm_load.dialog_text = "Bản nháp %s chưa lưu. Bỏ thay đổi và chuyển sang %s?" % [selected_path.get_file().get_basename(), path.get_file().get_basename()]
		confirm_load.popup_centered()
	else:
		_load_entry(path)

func _confirm_switch() -> void:
	var target: String = pending_path
	pending_path = ""
	if not target.is_empty():
		call_deferred("_load_entry", target)

func _cancel_switch() -> void:
	pending_path = ""
	call_deferred("_fill_tree")

func _load_entry(path: String) -> void:
	selected_path = path
	if is_instance_valid(ecosystem_editor):
		ecosystem_editor.call("open_for", path)
	if is_instance_valid(combat_editor):
		combat_editor.call("open_for", path)
	if is_instance_valid(behavior_editor):
		behavior_editor.call("open_for", path)
	if is_instance_valid(spawn_editor):
		spawn_editor.call("set_species", path)
	dirty = false
	frames = null
	player.stop()
	player.sprite_frames = null
	var note: String = ""
	if path == "pet:chihuahua":
		frames = SpriteFrames.new()
		frames.remove_animation(&"default")
		for row in range(4):
			var sheet := load("res://Assest/Character/Animals/pet/chihuahua/%s.png" % ["right", "left", "up", "down"][row]) as Texture2D
			if sheet == null or sheet.get_width() < 128 or sheet.get_height() < 32:
				continue
			var key := StringName(str(row))
			frames.add_animation(key)
			for col in range(4):
				var tile := AtlasTexture.new()
				tile.atlas = sheet
				tile.region = Rect2(col * 32, 0, 32, 32)
				frames.add_frame(key, tile)
		note = "Chihuahua: 4 file theo hướng, 4 frame 32x32 mỗi hướng. Chỉ preview."
	else:
		source_hash = FileAccess.get_sha256(path)
		var scene := ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
		if scene != null:
			var state := scene.get_state()
			for i in range(state.get_node_count()):
				if state.get_node_type(i) == &"AnimatedSprite2D" and str(state.get_node_path(i)) in ["AnimatedSprite2D", "./AnimatedSprite2D"]:
					for j in range(state.get_node_property_count(i)):
						if state.get_node_property_name(i, j) == &"sprite_frames":
							var original := state.get_node_property_value(i, j) as SpriteFrames
							if original != null:
								frames = original.duplicate(true) as SpriteFrames
							break
					if frames != null:
						break
			note = path + "\nPreview không chạy script AI. Mở scene để chỉnh collision, shadow hoặc thuộc tính gốc bằng Inspector."
		if npc_mode:
			note += "\nNPCManager hiện đăng ký Karen, Ann, Jeff. Scene nhân bản không tự đăng ký NPC mới."
	heading.text = "Chihuahua (preview)" if path == "pet:chihuahua" else path.get_file().get_basename()
	info.text = note
	_refresh_animations()
	_load_geometry()
	_builder_load()
	_set_enabled()
	_fill_tree()
	status.text = "Đã tải animation." if frames != null else "Scene không có SpriteFrames trực tiếp để chỉnh."
	if npc_mode and is_instance_valid(schedule_note) and not json_loaded_path.is_empty() and path.get_file().get_basename().to_lower() != json_original_id.to_lower():
		schedule_note.text = "Đang giữ bản nháp JSON của NPC khác. Lưu hoặc bỏ bản nháp trước khi tải NPC này."

func _refresh_animations(preferred: String = "") -> void:
	rebuilding = true
	anims.clear()
	frame_list.clear()
	player.sprite_frames = frames
	if frames != null:
		for a in frames.get_animation_names():
			anims.add_item(str(a))
		if anims.item_count > 0:
			var index: int = 0
			for i in range(anims.item_count):
				if anims.get_item_text(i) == preferred:
					index = i
			anims.select(index)
			rebuilding = false
			_choose_animation(index)
			return
	rebuilding = false

func _current_animation() -> StringName:
	if anims.selected < 0:
		return &""
	return StringName(anims.get_item_text(anims.selected))

func _choose_animation(index: int) -> void:
	if frames == null or index < 0:
		return
	var key := StringName(anims.get_item_text(index))
	player.stop()
	player.animation = key
	if frames.get_frame_count(key) > 0:
		player.frame = 0
	rebuilding = true
	fps.set_value_no_signal(frames.get_animation_speed(key))
	loop_box.set_pressed_no_signal(frames.get_animation_loop(key))
	frame_list.clear()
	for i in range(frames.get_frame_count(key)):
		frame_list.add_item("%d  ×%.2f" % [i + 1, frames.get_frame_duration(key, i)], frames.get_frame_texture(key, i))
	rebuilding = false
	_center_preview()
	if is_instance_valid(builder_preview):
		builder_preview.queue_redraw()
	if is_instance_valid(geometry_view):
		geometry_view.queue_redraw()

func _center_preview() -> void:
	player.position = preview.size * 0.5

func _zoom_changed(value: float) -> void:
	player.scale = Vector2(value, value)

func _toggle_play() -> void:
	if frames == null or _current_animation() == &"" or frames.get_frame_count(_current_animation()) == 0:
		return
	if player.is_playing():
		player.pause()
	else:
		player.play(_current_animation())

func _frame_selected(index: int) -> void:
	player.pause()
	player.frame = index
	if is_instance_valid(geometry_view):
		geometry_view.queue_redraw()

func _editable() -> bool:
	return frames != null and not selected_path.begins_with("pet:") and not selected_path.is_empty()

func _set_enabled() -> void:
	var enabled: bool = _editable()
	apply_button.disabled = not enabled
	open_button.disabled = selected_path.is_empty() or selected_path.begins_with("pet:")
	fps.editable = enabled
	loop_box.disabled = not enabled
	for b in edit_buttons:
		b.disabled = not enabled

func _mark_dirty() -> void:
	dirty = true
	status.text = "Bản nháp animation chưa lưu."

func _fps_changed(value: float) -> void:
	if not rebuilding and _editable() and _current_animation() != &"":
		frames.set_animation_speed(_current_animation(), value)
		_mark_dirty()

func _loop_changed(value: bool) -> void:
	if not rebuilding and _editable() and _current_animation() != &"":
		frames.set_animation_loop(_current_animation(), value)
		_mark_dirty()

func _choose_files() -> void:
	if _editable() and _current_animation() != &"":
		file_dialog.popup_centered_ratio(0.7)

func _add_files(paths: PackedStringArray) -> void:
	if not _editable() or _current_animation() == &"":
		return
	var key := _current_animation()
	for path in paths:
		var tex := load(path) as Texture2D
		if tex != null:
			frames.add_frame(key, tex)
	_mark_dirty()
	_choose_animation(anims.selected)

func _remove_frame() -> void:
	if not _editable() or frame_list.get_selected_items().is_empty():
		return
	var key := _current_animation()
	if frames.get_frame_count(key) <= 1:
		status.text = "Không xóa frame cuối của animation."
		return
	frames.remove_frame(key, frame_list.get_selected_items()[0])
	_mark_dirty()
	_choose_animation(anims.selected)

func _move_frame(step: int) -> void:
	if not _editable() or frame_list.get_selected_items().is_empty():
		return
	var key := _current_animation()
	var index: int = frame_list.get_selected_items()[0]
	var target: int = index + step
	if target < 0 or target >= frames.get_frame_count(key):
		return
	var tex := frames.get_frame_texture(key, index)
	var duration: float = frames.get_frame_duration(key, index)
	frames.remove_frame(key, index)
	frames.add_frame(key, tex, duration, target)
	_mark_dirty()
	_choose_animation(anims.selected)
	frame_list.select(target)
	_frame_selected(target)

func _open_scene() -> void:
	if not selected_path.is_empty() and not selected_path.begins_with("pet:"):
		EditorInterface.open_scene_from_path(selected_path)
		status.text = "Đã yêu cầu mở scene. Chọn lại tab plugin để áp dụng animation. Lưu scene sẽ lưu cả các chỉnh sửa khác trong scene."

func _apply() -> void:
	if not _editable() or not dirty:
		status.text = "Không có thay đổi scene cần lưu."
		return
	var root := EditorInterface.get_edited_scene_root()
	if root == null or root.scene_file_path != selected_path:
		status.text = "Bấm Mở scene trong Godot trước, rồi quay lại tab plugin."
		return
	if FileAccess.get_sha256(selected_path) != source_hash:
		status.text = "Scene đã thay đổi trên đĩa. Bỏ bản nháp, tải lại rồi chỉnh tiếp."
		return
	var sprite := root.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if sprite == null or sprite.sprite_frames == null:
		status.text = "Không tìm thấy AnimatedSprite2D gốc. Không lưu."
		return
	for animation in frames.get_animation_names():
		if frames.get_frame_count(animation) == 0 and not sprite.sprite_frames.has_animation(animation):
			status.text = "Animation mới chưa có frame: " + str(animation)
			return
	var backup: String = _backup(ProjectSettings.globalize_path(selected_path))
	if backup.is_empty():
		status.text = "Không tạo được backup; đã hủy lưu."
		return
	if bool(builder_data.get("Audio", false)) and _builder_diff("audio_path"):
		var audio_path: String = str(builder_data.get("audio_path", "")).strip_edges()
		if not audio_path.is_empty() and (not ResourceLoader.exists(audio_path) or not (load(audio_path) is AudioStream)):
			status.text = "Đường dẫn audio không hợp lệ."
			return
	if bool(builder_data.get("Shadow", false)) and float(builder_data.get("shadow_alpha", 0.45)) < float(builder_data.get("shadow_alpha_low", 0.25)):
		status.text = "Alpha cao của bóng không được thấp hơn alpha thấp."
		return
	var replacement := frames.duplicate(true) as SpriteFrames
	undo_manager.create_action("HVM: cập nhật SpriteFrames", UndoRedo.MERGE_DISABLE, root)
	undo_manager.add_do_property(sprite, "sprite_frames", replacement)
	undo_manager.add_undo_property(sprite, "sprite_frames", sprite.sprite_frames)
	if not replacement.has_animation(sprite.animation):
		var fallback: StringName = StringName(replacement.get_animation_names()[0])
		for candidate in replacement.get_animation_names():
			if replacement.get_frame_count(candidate) > 0:
				fallback = StringName(candidate)
				break
		undo_manager.add_do_property(sprite, "animation", fallback)
		undo_manager.add_undo_property(sprite, "animation", sprite.animation)
	if not sprite.autoplay.is_empty() and not replacement.has_animation(sprite.autoplay):
		undo_manager.add_do_property(sprite, "autoplay", "")
		undo_manager.add_undo_property(sprite, "autoplay", sprite.autoplay)
	_append_geometry_action(root)
	_builder_apply(root)
	undo_manager.commit_action()
	var result: Error = EditorInterface.save_scene()
	if result != OK:
		status.text = "Không lưu được scene (%s). Có thể Undo trong editor. Backup: %s" % [result, backup]
		return
	_load_entry(selected_path)
	status.text = "Đã lưu scene. Backup: " + backup

func _backup(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var folder: String = ProjectSettings.globalize_path("res://project.godot").get_base_dir().get_base_dir().path_join("_HVM_EDITOR_BACKUPS")
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		return ""
	var dest: String = folder.path_join(path.get_file() + "." + str(Time.get_unix_time_from_system()).replace(".", "_") + ".bak")
	if FileAccess.file_exists(dest) or DirAccess.copy_absolute(path, dest) != OK:
		return ""
	return dest

func _discard() -> void:
	if not selected_path.is_empty():
		_load_entry(selected_path)

func _ask_duplicate() -> void:
	if selected_path.is_empty() or selected_path.begins_with("pet:") or dirty:
		status.text = "Chọn scene đã lưu (không có bản nháp) để nhân bản."
		return
	duplicate_name.text = selected_path.get_file().get_basename() + "_new"
	duplicate_dialog.popup_centered(Vector2i(420, 130))

func _duplicate() -> void:
	if selected_path.is_empty() or selected_path.begins_with("pet:") or dirty:
		return
	var new_name: String = duplicate_name.text.strip_edges()
	var regex := RegEx.new()
	regex.compile("^[A-Za-z0-9_]+$")
	if regex.search(new_name) == null:
		status.text = "Tên file chỉ dùng chữ, số, gạch dưới."
		return
	var target: String = selected_path.get_base_dir().path_join(new_name + ".tscn")
	if FileAccess.file_exists(target):
		status.text = "Scene đã tồn tại, không ghi đè."
		return
	var raw: String = FileAccess.get_file_as_string(selected_path)
	var end: int = raw.find("\n")
	if end < 0 or not raw.begins_with("[gd_scene"):
		status.text = "Không đọc được scene nguồn."
		return
	regex.compile(" uid=\"[^\"]+\"")
	var header: String = regex.sub(raw.substr(0, end), "", true)
	var out := FileAccess.open(target, FileAccess.WRITE)
	if out == null:
		status.text = "Không tạo được scene."
		return
	out.store_string(header + raw.substr(end))
	out.close()
	EditorInterface.get_resource_filesystem().scan()
	_scan()
	status.text = "Đã nhân bản " + target + " (chưa đăng ký spawn)."

func _build_json(tabs: TabContainer) -> void:
	var page := VBoxContainer.new()
	page.name = "Hồ sơ NPC (JSON)"
	tabs.add_child(page)
	var line := HFlowContainer.new()
	page.add_child(line)
	json_path = LineEdit.new()
	json_path.text = "D:/Xamp/htdocs/hvm/npc-data"
	json_path.placeholder_text = "Thư mục npc-data"
	json_path.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(json_path)
	_button(line, "Tải JSON NPC đang chọn", _load_json)
	_button(line, "Kiểm tra / Preview", _validate_json_preview)
	_button(line, "Lưu JSON", _save_json)
	_button(line, "Bỏ JSON", _discard_json)
	var split := HSplitContainer.new()
	_expand(split)
	page.add_child(split)
	json_text = TextEdit.new()
	json_text.placeholder_text = "Chọn Ann, Jeff hoặc Karen rồi tải JSON. Không tạo dữ liệu giả nếu file chưa tồn tại."
	_expand(json_text)
	json_text.editable = false
	split.add_child(json_text)
	json_text.text_changed.connect(_json_changed)
	var side := VBoxContainer.new()
	side.custom_minimum_size.x = 210
	split.add_child(side)
	_label(side, "Avatar / biểu cảm")
	portrait_select = OptionButton.new()
	side.add_child(portrait_select)
	portrait_select.item_selected.connect(_show_portrait)
	portrait = TextureRect.new()
	portrait.custom_minimum_size = Vector2(180, 180)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	side.add_child(portrait)
	json_status = _label(side, "Chưa tải JSON. Tắt server và Apache trước khi lưu.")
	json_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

func _json_changed() -> void:
	if not json_loading:
		json_dirty = true
		json_status.text = "JSON chưa lưu. Đang chỉnh: " + json_loaded_path

func _load_json() -> void:
	if selected_path.is_empty():
		json_status.text = "Chọn NPC trước."
		return
	if json_dirty:
		json_status.text = "JSON đang có thay đổi. Lưu hoặc dùng nút Bỏ JSON trước khi tải NPC khác."
		return
	var key: String = selected_path.get_file().get_basename().to_lower()
	var path: String = json_path.text.strip_edges().path_join(key + ".json")
	if not FileAccess.file_exists(path):
		json_status.text = "Không tìm thấy: " + path
		return
	var raw: String = FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(raw)
	if not (parsed is Dictionary) or str(parsed.get("id", "")).to_lower() != key:
		json_status.text = "JSON không hợp lệ hoặc ID không khớp NPC."
		return
	json_loaded_path = path
	json_hash = FileAccess.get_sha256(path)
	json_original_id = str(parsed.get("id", ""))
	json_loading = true
	json_text.text = raw
	json_text.editable = true
	json_loading = false
	json_dirty = false
	_validate_json_preview()

func _json_error(data: Variant) -> String:
	if not (data is Dictionary):
		return "JSON gốc phải là object."
	var key: String = json_loaded_path.get_file().get_basename().to_lower()
	if str(data.get("id", "")) != json_original_id or json_original_id.to_lower() != key:
		return "ID không được đổi."
	if not (data.get("name", "") is String) or str(data.get("name", "")).strip_edges().is_empty():
		return "Thiếu tên NPC."
	for field in ["profile", "movement", "portraits", "schedule_rules", "schedule", "dialog_rules", "dialog", "gifts", "interaction", "friendship"]:
		if data.has(field) and not (data[field] is Dictionary):
			return field + " phải là object."
	for field in ["schedule_overrides", "heart_events", "other_events", "rival_events"]:
		if data.has(field) and not (data[field] is Array):
			return field + " phải là array."
	var move: Dictionary = data.get("movement", {})
	var move_speed = move.get("speed", 40)
	if not (move_speed is float or move_speed is int) or float(move_speed) <= 0:
		return "movement.speed phải là số dương."
	var schedule: Dictionary = data.get("schedule", {})
	for weather in schedule:
		if not (schedule[weather] is Array):
			return "schedule.%s phải là array." % weather
		for entry in schedule[weather]:
			if not (entry is Dictionary):
				return "Mỗi mục lịch phải là object."
			var hour = entry.get("hour", 0)
			var minute = entry.get("minute", 0)
			if not (hour is float or hour is int) or not (minute is float or minute is int):
				return "Giờ/phút phải là số."
			if int(hour) < 0 or int(hour) > 23 or int(minute) < 0 or int(minute) > 59:
				return "Giờ/phút ngoài giới hạn."
	var portraits: Dictionary = data.get("portraits", {})
	for face in portraits:
		if not (portraits[face] is String):
			return "Đường dẫn avatar phải là chuỗi."
	return ""

func _validate_json_preview() -> void:
	if json_loaded_path.is_empty():
		return
	var parser := JSON.new()
	if parser.parse(json_text.text) != OK:
		json_status.text = "JSON lỗi dòng %d: %s" % [parser.get_error_line(), parser.get_error_message()]
		return
	var problem: String = _json_error(parser.data)
	if not problem.is_empty():
		json_status.text = problem
		return
	var data: Dictionary = parser.data
	portrait_paths = data.get("portraits", {})
	portrait_select.clear()
	portrait.texture = null
	for face in portrait_paths:
		portrait_select.add_item(str(face))
	if portrait_select.item_count > 0:
		portrait_select.select(0)
		_show_portrait(0)
	json_status.text = "%s\n%s\nKiểm tra cấu trúc cơ bản: OK." % [str(data.get("name", "")), json_loaded_path]
	if is_instance_valid(schedule_weather):
		_schedule_refresh()

func _show_portrait(index: int) -> void:
	portrait.texture = null
	var key: String = portrait_select.get_item_text(index)
	var path: String = str(portrait_paths.get(key, ""))
	if path.begins_with("res://") and ResourceLoader.exists(path):
		portrait.texture = load(path) as Texture2D

func _discard_json() -> void:
	json_dirty = false
	json_loaded_path = ""
	json_hash = ""
	json_loading = true
	json_text.clear()
	json_text.editable = false
	json_loading = false
	portrait_select.clear()
	portrait.texture = null
	json_status.text = "Đã bỏ JSON đang chỉnh. Tải lại từ file nếu cần."
	if is_instance_valid(schedule_weather):
		_schedule_refresh()

func _save_json() -> void:
	if json_loaded_path.is_empty() or not json_dirty:
		json_status.text = "Chưa có thay đổi JSON để lưu."
		return
	if selected_path.get_file().get_basename().to_lower() != json_loaded_path.get_file().get_basename().to_lower():
		json_status.text = "NPC đang chọn khác JSON đang chỉnh. Chọn lại NPC đúng trước khi lưu."
		return
	if FileAccess.get_sha256(json_loaded_path) != json_hash:
		json_status.text = "File đã thay đổi bên ngoài. Không ghi đè."
		return
	var parser := JSON.new()
	if parser.parse(json_text.text) != OK:
		json_status.text = "JSON lỗi dòng %d: %s" % [parser.get_error_line(), parser.get_error_message()]
		return
	var problem: String = _json_error(parser.data)
	if not problem.is_empty():
		json_status.text = problem
		return
	var backup: String = _backup(json_loaded_path)
	if backup.is_empty():
		json_status.text = "Không tạo được backup."
		return
	var temp: String = json_loaded_path + ".hvm_tmp"
	if FileAccess.file_exists(temp):
		json_status.text = "File tạm đã tồn tại. Không ghi đè."
		return
	var out := FileAccess.open(temp, FileAccess.WRITE)
	if out == null:
		json_status.text = "Không ghi được file tạm."
		return
	out.store_string(json_text.text)
	out.close()
	if FileAccess.get_file_as_string(temp) != json_text.text:
		DirAccess.remove_absolute(temp)
		json_status.text = "Ghi file tạm lỗi."
		return
	if DirAccess.rename_absolute(temp, json_loaded_path) != OK:
		DirAccess.remove_absolute(temp)
		json_status.text = "Không thay được JSON. Backup: " + backup
		return
	json_hash = FileAccess.get_sha256(json_loaded_path)
	json_dirty = false
	_validate_json_preview()
	json_status.text = "Đã lưu JSON. Khởi động lại server/client. Backup: " + backup

func _spin(parent: Node, caption: String, min_n: int, max_n: int, initial: int) -> SpinBox:
	_label(parent, caption)
	var spin := SpinBox.new()
	spin.min_value = min_n
	spin.max_value = max_n
	spin.step = 1
	spin.value = initial
	parent.add_child(spin)
	return spin

func _ask_animation() -> void:
	if _editable():
		new_animation_name.clear()
		new_animation_dialog.popup_centered(Vector2i(380, 120))

func _add_animation() -> void:
	if not _editable():
		return
	var key := StringName(new_animation_name.text.strip_edges())
	var regex := RegEx.new()
	regex.compile("^[A-Za-z0-9_]+$")
	if regex.search(str(key)) == null or frames.has_animation(key):
		status.text = "Tên animation không hợp lệ hoặc bị trùng."
		return
	frames.add_animation(key)
	_mark_dirty()
	_refresh_animations(str(key))

func _ask_remove_animation() -> void:
	if not _editable() or _current_animation() == &"":
		return
	if frames.get_animation_names().size() <= 1:
		status.text = "Tạo animation khác trước khi xóa animation cuối cùng."
		return
	var key: StringName = _current_animation()
	var path: String = selected_path
	var dialog := ConfirmationDialog.new()
	dialog.title = "Xóa animation"
	dialog.dialog_text = "Xóa toàn bộ animation '%s' khỏi bản nháp? PNG gốc không bị xóa." % str(key)
	add_child(dialog)
	dialog.confirmed.connect(func():
		if selected_path == path and _editable() and frames.has_animation(key) and frames.get_animation_names().size() > 1:
			player.stop()
			frames.remove_animation(key)
			_mark_dirty()
			_refresh_animations()
			dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered(Vector2i(420, 140))

func _choose_sheet() -> void:
	if _editable() and _current_animation() != &"":
		sheet_dialog.popup_centered_ratio(0.7)

func _add_sheet(path: String) -> void:
	if not _editable() or _current_animation() == &"":
		return
	var sheet := load(path) as Texture2D
	if sheet == null:
		status.text = "Không tải được sprite sheet."
		return
	var w: int = int(atlas_width.value)
	var h: int = int(atlas_height.value)
	var row: int = int(atlas_row.value)
	var col: int = int(atlas_start.value)
	var count: int = int(atlas_count.value)
	if (col + count) * w > sheet.get_width() or (row + 1) * h > sheet.get_height():
		status.text = "Vùng frame vượt quá sprite sheet. Hàng / cột tính từ 0."
		return
	var key := _current_animation()
	for i in range(count):
		var tile := AtlasTexture.new()
		tile.atlas = sheet
		tile.region = Rect2((col + i) * w, row * h, w, h)
		frames.add_frame(key, tile)
	_mark_dirty()
	_choose_animation(anims.selected)

# Phase 02: edit only properties understood by the existing runtime.
func _geometry_frame_changed() -> void:
	if is_instance_valid(builder_preview) and builder_preview.is_visible_in_tree():
		builder_preview.queue_redraw()
	if is_instance_valid(geometry_view) and geometry_view.is_visible_in_tree():
		geometry_view.queue_redraw()

func _geometry_number(key: String, title: String, lo: float, hi: float, step: float) -> void:
	var row := HBoxContainer.new()
	geometry_page.add_child(row)
	var l := _label(row, title)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var spin := SpinBox.new()
	spin.min_value = lo
	spin.max_value = hi
	spin.step = step
	spin.custom_minimum_size.x = 100
	row.add_child(spin)
	geometry_fields[key] = spin
	spin.value_changed.connect(func(v: float): _geometry_changed(key, v))

func _geometry_check(key: String, title: String) -> void:
	var check := CheckBox.new()
	check.text = title
	geometry_page.add_child(check)
	geometry_fields[key] = check
	check.toggled.connect(func(v: bool): _geometry_changed(key, v))

func _scene_props(state: SceneState, path: String) -> Dictionary:
	for i in range(state.get_node_count()):
		if str(state.get_node_path(i)).trim_prefix("./") == path or (path == "." and i == 0):
			var result: Dictionary = {"_exists": true}
			for j in range(state.get_node_property_count(i)):
				result[str(state.get_node_property_name(i, j))] = state.get_node_property_value(i, j)
			return result
	return {}

func _load_geometry() -> void:
	geometry_loading = true
	geometry_values = {"cx": 0.0, "cy": 0.0, "cw": 12.0, "ch": 8.0, "disabled": false, "create_shape": false, "foot_x": 0.0, "foot_y": 0.0, "flatten": 0.35, "alpha_low": 0.25, "alpha_high": 0.45, "walk_speed": 20, "run_speed": 90, "icon_time": 3.0, "dev_mode": false}
	geometry_shape_supported = false
	geometry_has_shadow = false
	geometry_has_behavior = false
	geometry_has_dev = false
	var scene: PackedScene = null
	if not selected_path.begins_with("pet:"):
		scene = ResourceLoader.load(selected_path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if scene != null:
		var state := scene.get_state()
		var collision := _scene_props(state, "CollisionShape2D")
		var shape = collision.get("shape")
		geometry_shape_supported = not collision.is_empty() and (shape == null or shape is RectangleShape2D)
		var pos: Vector2 = collision.get("position", Vector2.ZERO)
		geometry_values["cx"] = pos.x
		geometry_values["cy"] = pos.y
		geometry_values["disabled"] = collision.get("disabled", false)
		if shape is RectangleShape2D:
			geometry_values["cw"] = shape.size.x
			geometry_values["ch"] = shape.size.y
		var sprite := _scene_props(state, "AnimatedSprite2D")
		geometry_values["sprite_pos"] = sprite.get("position", Vector2.ZERO)
		geometry_values["sprite_scale"] = sprite.get("scale", Vector2.ONE)
		geometry_values["sprite_offset"] = sprite.get("offset", Vector2.ZERO)
		geometry_values["sprite_centered"] = sprite.get("centered", true)
		geometry_values["sprite_flip_h"] = sprite.get("flip_h", false)
		geometry_values["sprite_flip_v"] = sprite.get("flip_v", false)
		var shadow := _scene_props(state, "Shadow")
		var marker := _scene_props(state, "Marker2D")
		var shadow_script = shadow.get("script")
		geometry_has_shadow = not marker.is_empty() and shadow_script is Script and shadow_script.resource_path == "res://scripts/ShadowCaster.gd" and str(shadow.get("foot_path", "")) == "../Marker2D"
		var foot: Vector2 = marker.get("position", Vector2.ZERO)
		geometry_values["foot_x"] = foot.x
		geometry_values["foot_y"] = foot.y
		for key in ["flatten", "alpha_low", "alpha_high"]:
			geometry_values[key] = shadow.get(key, geometry_values[key])
		var shadow_defaults: Dictionary = {"shadow_type": 0, "length_max": 0.0, "length_min": 0.0, "foot_offset": 0.0, "min_flatten": 0.15, "skew_max": 1.5, "skew_min": 0.4, "anchor_to_sprite_feet": false}
		for key in shadow_defaults:
			geometry_values[key] = shadow.get(key, shadow_defaults[key])
		var root := _scene_props(state, ".")
		var script = root.get("script")
		geometry_has_behavior = script is Script and script.resource_path == "res://scripts/Animals/soc.gd"
		for key in ["walk_speed", "run_speed", "icon_time", "dev_mode"]:
			geometry_values[key] = root.get(key, geometry_values[key])
		geometry_has_dev = not npc_mode and selected_path.begins_with("res://scn/Animals/") and frames != null
		if geometry_has_dev:
			geometry_values["dev_mode"] = bool(root.get("metadata/hvm_dev_mode", geometry_values["dev_mode"]))
			geometry_values["dev_animation"] = str(root.get("metadata/hvm_dev_animation", sprite.get("animation", "")))
		geometry_values["has_shape"] = shape != null
	for key in geometry_fields:
		var field: Control = geometry_fields[key]
		var enabled: bool = geometry_shape_supported if key in ["cx", "cy", "cw", "ch", "disabled", "create_shape"] else (geometry_has_shadow if key in ["foot_x", "foot_y", "flatten", "alpha_low", "alpha_high"] else geometry_has_behavior)
		if key == "dev_mode": enabled = geometry_has_dev
		if key == "create_shape" and bool(geometry_values.get("has_shape", false)):
			enabled = false
		if field is SpinBox:
			field.set_value_no_signal(float(geometry_values[key]))
			field.editable = enabled
		elif field is CheckBox:
			field.set_pressed_no_signal(bool(geometry_values[key]))
			field.disabled = not enabled
	geometry_original = geometry_values.duplicate(true)
	geometry_note.text = "Dev Mode: đứng yên tại spawn trong game. Lưu scene rồi restart server/client."
	if geometry_has_dev:
		geometry_note.text += "\nAnimation test: " + str(geometry_values.get("dev_animation", ""))
	geometry_page.visible = geometry_has_behavior or geometry_has_dev
	dev_anim_button.disabled = not geometry_has_dev
	geometry_loading = false
	geometry_view.queue_redraw()

func _geometry_changed(key: String, value: Variant) -> void:
	if geometry_loading or not _editable():
		return
	geometry_values[key] = value
	_builder_sync_component(key, value)
	_mark_dirty()
	status.text = "Bản nháp scene chưa lưu."
	geometry_view.queue_redraw()

# Editor-only daylight adapter: same sun curve as ShadowManager.gd and
# same texture silhouette, offset, transform and alpha as ShadowCaster.gd.
# Do not instantiate gameplay scripts or change the runtime autoload.
func _draw_daylight_shadow(tex: Texture2D, center: Vector2, z: float, canvas: Control = null, values: Dictionary = {}) -> void:
	var target_canvas: Control = geometry_view if canvas == null else canvas
	var data: Dictionary = geometry_values if values.is_empty() else values
	var k: float = clampf((geometry_hour - 6.0) / 12.0, 0.0, 1.0)
	var angle: float = lerpf(PI, 0.0, k)
	var dir := Vector2(cos(angle), sin(angle)).normalized()
	var h: float = sin(k * PI)
	if h < 0.15:
		return # no preview street lamp, same as runtime without a lamp
	var kind: int = int(data.get("shadow_type", 0))
	var marker_anchor: bool = bool(data.get("anchor_to_marker_pixels", false)) and kind == 0
	var anchor: bool = bool(data.get("anchor_to_sprite_feet", false)) or marker_anchor
	var base := Vector2(float(data["foot_x"]), float(data["foot_y"]))
	var padding: float = SharedShadowProjection.bottom_padding(tex) if anchor else 0.0
	if anchor and not marker_anchor and kind == 0:
		base = Vector2(data.get("sprite_pos", Vector2.ZERO)) + (Vector2(data.get("sprite_offset", Vector2.ZERO)) + Vector2(0, tex.get_height() * 0.5 - padding)) * Vector2(data.get("sprite_scale", Vector2.ONE))
	if not anchor:
		base += dir * lerpf(float(data.get("length_max", 0.0)), float(data.get("length_min", 0.0)), h)
		base.y += -1.0 if kind == 0 else float(data.get("foot_offset", 0.0))
	var w: float = 0.85 if kind == 0 else (1.2 if kind == 2 else 1.0)
	var size_x: float = maxf(0.01, float(data.get("marker_scale_x", 1.0))) if marker_anchor else 1.0
	var size_y: float = maxf(0.01, float(data.get("marker_scale_y", 1.0))) if marker_anchor else 1.0
	var axes: Transform2D = SharedShadowProjection.daylight_axes(dir, h, w * size_x, float(data.get("skew_max", 1.5)), float(data.get("skew_min", 0.4)), float(data.get("min_flatten", 0.15)), float(data["flatten"]))
	var x_axis: Vector2 = axes.x
	if bool(data.get("sprite_flip_h", false)):
		x_axis = -x_axis
	var reverse_down: bool = SharedShadowProjection.animal_down_reversed(_current_animation(), marker_anchor and not npc_mode)
	var silhouette_sign: float = -1.0 if reverse_down else 1.0
	target_canvas.draw_set_transform_matrix(Transform2D(x_axis * z, axes.y * size_y * z * silhouette_sign, center + base * z))
	var offset := Vector2(-tex.get_width() * 0.5, SharedShadowProjection.silhouette_offset_y(tex.get_height(), padding, reverse_down) - tex.get_height() * 0.5)
	target_canvas.draw_texture(tex, offset, Color(0, 0, 0, lerpf(float(data["alpha_low"]), float(data["alpha_high"]), h)))
	target_canvas.draw_set_transform_matrix(Transform2D.IDENTITY)

func _geometry_property(node: Object, prop: String, value: Variant) -> void:
	if node == null or node.get(prop) == value:
		return
	undo_manager.add_do_property(node, prop, value)
	undo_manager.add_undo_property(node, prop, node.get(prop))

func _append_geometry_action(root: Node) -> void:
	if geometry_values == geometry_original:
		return
	if geometry_has_behavior:
		for key in ["walk_speed", "run_speed"]:
			_geometry_property(root, key, int(geometry_values[key]))
		_geometry_property(root, "icon_time", float(geometry_values["icon_time"]))
		_geometry_property(root, "dev_mode", bool(geometry_values["dev_mode"]))
	if geometry_has_dev:
		_append_dev_meta(root, "hvm_dev_mode", bool(geometry_values["dev_mode"]))
		_append_dev_meta(root, "hvm_dev_animation", str(geometry_values.get("dev_animation", "")))

func _append_dev_meta(root: Node, key: String, value: Variant) -> void:
	if root.has_meta(key) and root.get_meta(key) == value: return
	undo_manager.add_do_method(root, "set_meta", key, value)
	if root.has_meta(key):
		undo_manager.add_undo_method(root, "set_meta", key, root.get_meta(key))
	else:
		undo_manager.add_undo_method(root, "remove_meta", key)

func _pick_dev_animation() -> void:
	if not geometry_has_dev or not _editable(): return
	var selected := _current_animation()
	if selected == &"" or frames.get_frame_count(selected) == 0: return
	geometry_values["dev_animation"] = str(selected)
	_mark_dirty()
	geometry_note.text = "Dev Mode: đứng yên tại spawn trong game. Lưu scene rồi restart server/client.\nAnimation test: " + str(selected)

# Schedule editor shares the existing JSON draft, preserving unknown fields and overrides.
func _build_schedule(tabs: TabContainer) -> void:
	var page := VBoxContainer.new()
	page.name = "Lịch sinh hoạt"
	tabs.add_child(page)
	var bar := HFlowContainer.new()
	page.add_child(bar)
	_button(bar, "Tải JSON NPC", _load_json)
	_button(bar, "Đọc lại bản nháp JSON", _schedule_refresh)
	_button(bar, "Lưu JSON", _save_json)
	_label(bar, "Lịch theo thời tiết")
	schedule_weather = OptionButton.new()
	bar.add_child(schedule_weather)
	schedule_weather.item_selected.connect(func(_i: int): _schedule_fill())
	var split := HSplitContainer.new()
	_expand(split)
	page.add_child(split)
	schedule_list = ItemList.new()
	schedule_list.custom_minimum_size = Vector2(340, 230)
	_expand(schedule_list)
	split.add_child(schedule_list)
	schedule_list.item_selected.connect(_schedule_select)
	var edit := VBoxContainer.new()
	edit.custom_minimum_size.x = 280
	split.add_child(edit)
	var times := HFlowContainer.new()
	edit.add_child(times)
	schedule_hour = _spin(times, "Giờ", 0, 23, 6)
	schedule_minute = _spin(times, "Phút", 0, 59, 0)
	_label(edit, "Map (tên scene thật)")
	schedule_map = OptionButton.new()
	edit.add_child(schedule_map)
	_label(edit, "Spot (ví dụ counter)")
	schedule_spot = LineEdit.new()
	edit.add_child(schedule_spot)
	schedule_markers = OptionButton.new()
	edit.add_child(schedule_markers)
	schedule_map.item_selected.connect(func(_i: int): _schedule_marker_options())
	schedule_markers.item_selected.connect(_schedule_marker_selected)
	_label(edit, "State (giữ theo JSON hiện có)")
	schedule_state = LineEdit.new()
	edit.add_child(schedule_state)
	var actions := HFlowContainer.new()
	edit.add_child(actions)
	_button(actions, "+ Mốc mới", func(): _schedule_change(true))
	_button(actions, "Cập nhật mốc", func(): _schedule_change(false))
	_button(actions, "Xóa mốc", _schedule_remove)
	schedule_note = _label(edit, "Tải JSON trước. Chỉ sửa lịch cơ sở; override ngày/thời tiết được giữ nguyên.")
	schedule_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for folder in ["res://scn/Maps", "res://scn/House/Interior"]:
		_schedule_scan_maps(folder)
	for key in schedule_maps:
		schedule_map.add_item(key)
	_schedule_marker_options()

func _schedule_scan_maps(folder: String) -> void:
	var d := DirAccess.open(folder)
	if d == null:
		return
	for file in d.get_files():
		if file.get_extension() == "tscn":
			var path: String = folder.path_join(file)
			var scene := ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
			if scene != null and scene.get_state().get_node_count() > 0:
				var key: String = str(scene.get_state().get_node_name(0))
				if not FileAccess.file_exists(folder.path_join(key + ".tscn")) and not FileAccess.file_exists(folder.path_join(key.to_lower() + ".tscn")):
					continue
				if not schedule_maps.has(key):
					schedule_maps[key] = path

func _schedule_refresh() -> void:
	var old: String = schedule_weather.get_item_text(schedule_weather.selected) if schedule_weather.selected >= 0 else "sunny"
	schedule_weather.clear()
	schedule_list.clear()
	schedule_data = {}
	schedule_index = -1
	if json_loaded_path.is_empty():
		schedule_note.text = "Chưa tải JSON NPC."
		return
	var data = JSON.parse_string(json_text.text)
	var problem: String = _json_error(data)
	if not problem.is_empty():
		schedule_note.text = problem
		return
	schedule_data = data
	var keys: Array = ["sunny", "rain", "snow", "festival"]
	for key in data.get("schedule", {}):
		if not keys.has(key):
			keys.append(key)
	for key in keys:
		schedule_weather.add_item(str(key))
		if str(key) == old:
			schedule_weather.select(schedule_weather.item_count - 1)
	if schedule_weather.selected < 0:
		schedule_weather.select(0)
	_schedule_fill()
	_schedule_marker_options()

func _schedule_key() -> String:
	return schedule_weather.get_item_text(schedule_weather.selected) if schedule_weather.selected >= 0 else ""

func _schedule_rows() -> Array:
	return schedule_data.get("schedule", {}).get(_schedule_key(), [])

func _schedule_fill() -> void:
	schedule_list.clear()
	schedule_index = -1
	for entry in _schedule_rows():
		schedule_list.add_item("%02d:%02d   %s / %s   [%s]" % [int(entry.get("hour", 0)), int(entry.get("minute", 0)), str(entry.get("map", "")), str(entry.get("spot", "")), str(entry.get("state", ""))])
	schedule_note.text = "%d mốc | %d override được giữ nguyên. Chọn mốc để chỉnh." % [schedule_list.item_count, schedule_data.get("schedule_overrides", []).size()]

func _schedule_select(index: int) -> void:
	var rows := _schedule_rows()
	if index < 0 or index >= rows.size():
		return
	schedule_index = index
	var entry: Dictionary = rows[index]
	schedule_hour.value = int(entry.get("hour", 0))
	schedule_minute.value = int(entry.get("minute", 0))
	schedule_spot.text = str(entry.get("spot", ""))
	schedule_state.text = str(entry.get("state", ""))
	schedule_map.select(-1)
	for i in range(schedule_map.item_count):
		if schedule_map.get_item_text(i) == str(entry.get("map", "")):
			schedule_map.select(i)
			break
	_schedule_marker_options()
	if schedule_map.selected < 0:
		schedule_note.text = "Map cũ chưa nhận diện: " + str(entry.get("map", ""))

func _schedule_current() -> bool:
	if schedule_data.is_empty() or selected_path.get_file().get_basename().to_lower() != json_original_id.to_lower():
		schedule_note.text = "Tải JSON đúng NPC trước."
		return false
	if JSON.parse_string(json_text.text) != schedule_data:
		schedule_note.text = "JSON đã thay đổi. Bấm Đọc lại bản nháp JSON."
		return false
	return true

func _schedule_change(add: bool) -> void:
	if not _schedule_current():
		return
	if schedule_map.selected < 0 or _schedule_key().is_empty():
		schedule_note.text = "Chọn map hợp lệ."
		return
	var rows: Array = _schedule_rows().duplicate(true)
	if not add and (schedule_index < 0 or schedule_index >= rows.size()):
		schedule_note.text = "Chọn mốc cần cập nhật."
		return
	var entry: Dictionary = {} if add else rows[schedule_index].duplicate(true)
	var map_name: String = schedule_map.get_item_text(schedule_map.selected)
	if entry.has("pos") and str(entry.get("map", "")) != map_name:
		entry.erase("pos")
	entry["hour"] = int(schedule_hour.value)
	entry["minute"] = int(schedule_minute.value)
	entry["map"] = map_name
	entry["spot"] = schedule_spot.text.strip_edges()
	entry["state"] = schedule_state.text.strip_edges()
	for i in range(rows.size()):
		if (add or i != schedule_index) and int(rows[i].get("hour", 0)) == entry["hour"] and int(rows[i].get("minute", 0)) == entry["minute"]:
			schedule_note.text = "Trùng mốc giờ."
			return
	if add:
		rows.append(entry)
	else:
		rows[schedule_index] = entry
	_schedule_commit(rows)

func _schedule_remove() -> void:
	if not _schedule_current():
		return
	var rows: Array = _schedule_rows().duplicate(true)
	if schedule_index < 0 or schedule_index >= rows.size():
		return
	rows.remove_at(schedule_index)
	_schedule_commit(rows)

func _schedule_commit(rows: Array) -> void:
	rows.sort_custom(func(a: Dictionary, b: Dictionary): return int(a.get("hour", 0)) * 60 + int(a.get("minute", 0)) < int(b.get("hour", 0)) * 60 + int(b.get("minute", 0)))
	var data: Dictionary = schedule_data.duplicate(true)
	if not data.has("schedule"):
		data["schedule"] = {}
	data["schedule"][_schedule_key()] = rows
	json_text.text = JSON.stringify(data, "\t")
	json_dirty = true
	json_status.text = "Lịch chưa lưu."
	_schedule_refresh()
	schedule_note.text = "Đã cập nhật bản nháp. Bấm Lưu JSON để áp dụng."

func _schedule_marker_options() -> void:
	schedule_markers.clear()
	schedule_markers.add_item("Chọn marker NPC (nếu có)")
	if schedule_map.selected < 0 or json_original_id.is_empty():
		return
	var key: String = schedule_map.get_item_text(schedule_map.selected)
	var path: String = str(schedule_maps.get(key, ""))
	if path.is_empty():
		return
	var packed := ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if packed == null:
		return
	var state := packed.get_state()
	var prefix: String = json_original_id.to_lower() + "_"
	for i in range(state.get_node_count()):
		var marker_name: String = str(state.get_node_name(i))
		if state.get_node_type(i) == &"Marker2D" and marker_name.to_lower().begins_with(prefix):
			var spot: String = marker_name.substr(prefix.length())
			schedule_markers.add_item(spot)

func _schedule_marker_selected(index: int) -> void:
	if index > 0:
		schedule_spot.text = schedule_markers.get_item_text(index)

# Component drafts are applied with the existing scene UndoRedo transaction.
var builder_box: VBoxContainer
var builder_controls: Dictionary = {}
var builder_data: Dictionary = {}
var builder_before: Dictionary = {}
var builder_busy: bool = false
var builder_dialog: ConfirmationDialog
var builder_id: LineEdit
var builder_group: OptionButton
var builder_assets: OptionButton
var builder_width: SpinBox
var builder_height: SpinBox
var builder_note: Label
var builder_preview: Control
var builder_zoom: float = 4.0
var builder_drag_target: OptionButton
var builder_dragging: bool = false
const BuilderEmotionLibrary = preload("res://scripts/Emotion/library.gd")
var builder_emotion_picker: OptionButton
var builder_emotion_texture: Texture2D
var builder_emotion_config: Dictionary = {}

func _build_components(tabs: TabContainer) -> void:
	var page := HSplitContainer.new()
	page.name = "Components"
	_expand(page)
	tabs.add_child(page)
	var canvas := VBoxContainer.new()
	_expand(canvas)
	page.add_child(canvas)
	var toolbar := HFlowContainer.new()
	canvas.add_child(toolbar)
	var z := _spin(toolbar, "Zoom", 1, 10, 4)
	z.value_changed.connect(func(value: float):
		builder_zoom = value
		builder_preview.queue_redraw())
	var hour := _spin(toolbar, "Giờ mặt trời", 6, 18, 10)
	hour.value_changed.connect(func(value: float):
		geometry_hour = value
		builder_preview.queue_redraw())
	builder_drag_target = OptionButton.new()
	for key in ["NameLabel", "Shadow", "CollisionShape2D", "Detect", "InteractionArea", "IconAnchor"]:
		builder_drag_target.add_item("Emotion" if key == "IconAnchor" else key)
	if not npc_mode:
		builder_drag_target.add_item("YSortAnchor")
	toolbar.add_child(builder_drag_target)
	builder_preview = Control.new()
	builder_preview.custom_minimum_size = Vector2(280, 260)
	builder_preview.clip_contents = true
	builder_preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_expand(builder_preview)
	canvas.add_child(builder_preview)
	geometry_view = builder_preview
	builder_preview.draw.connect(_builder_draw)
	builder_preview.gui_input.connect(_builder_drag)
	builder_preview.resized.connect(builder_preview.queue_redraw)
	var scroll := ScrollContainer.new()
	_expand(scroll)
	page.add_child(scroll)
	builder_box = VBoxContainer.new()
	builder_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	builder_box.custom_minimum_size.x = 300
	scroll.add_child(builder_box)
	builder_note = _label(builder_box, "Chọn scene để chỉnh component.")
	builder_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var component_specs: Array = [["NameLabel", "Tên hiển thị"], ["Shadow", "Bóng game (ShadowCaster)"], ["CollisionShape2D", "Va chạm"], ["Detect", "Vùng phát hiện"], ["InteractionArea", "Vùng tương tác"], ["IconAnchor", "Emotion – vị trí hiển thị"], ["Audio", "Âm thanh"]]
	if not npc_mode:
		component_specs.append(["YSortAnchor", "Y-Sort Anchor – tùy chỉnh thủ công"])
	for spec in component_specs:
		builder_box.add_child(HSeparator.new())
		var check := CheckBox.new()
		check.text = str(spec[1])
		builder_box.add_child(check)
		builder_controls[spec[0]] = check
		check.toggled.connect(_builder_changed.bind(str(spec[0])))
		var prefix: String = str(spec[0])
		if prefix == "NameLabel":
			var edit := LineEdit.new()
			edit.placeholder_text = "Tên trên đầu"
			builder_box.add_child(edit)
			builder_controls["label_text"] = edit
			edit.text_changed.connect(_builder_changed.bind("label_text"))
			_builder_number("label_size", "Cỡ chữ", 1, 64, 12)
		if prefix != "Audio":
			_builder_number(prefix + "_x", "Offset X", -512, 512, 0)
			_builder_number(prefix + "_y", "Offset Y", -512, 512, 0)
		if prefix == "YSortAnchor":
			_label(builder_box, "Chấm hồng và đường ngang: điểm sắp xếp Y-Sort. Bật tùy chỉnh, chọn YSortAnchor trên preview rồi kéo. Tắt để dùng Auto Anchor.").autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_button(builder_box, "Auto Anchor (trở về tự động)", _builder_sort_auto)
			_button(builder_box, "Reset offset (0, 0)", _builder_sort_reset)
		if prefix == "IconAnchor":
			_label(builder_box, "Bật Emotion, chọn icon mẫu rồi chọn Emotion trên preview để kéo. Offset của icon trong thư viện vẫn được giữ.").autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			builder_emotion_picker = OptionButton.new()
			builder_box.add_child(builder_emotion_picker)
			builder_emotion_picker.item_selected.connect(_builder_emotion_selected)
			_button(builder_box, "Làm mới danh sách Emotion", _builder_emotion_refresh)
		if prefix in ["CollisionShape2D", "Detect", "InteractionArea"]:
			_builder_number(prefix + "_w", "Rộng", 1, 512, 16)
			_builder_number(prefix + "_h", "Cao", 1, 512, 12)
		if prefix == "Shadow":
			_label(builder_box, "Chấm vàng = gốc bóng. Kéo trực tiếp khi chọn Shadow.").autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_builder_number("shadow_flatten", "Độ dẹt", 0.01, 2, 0.35)
			_builder_number("shadow_alpha_low", "Alpha thấp", 0, 1, 0.25)
			_builder_number("shadow_alpha", "Alpha cao", 0, 1, 0.45)
			_builder_number("marker_scale_x", "Scale bóng X", 0.01, 4, 1)
			_builder_number("marker_scale_y", "Scale bóng Y", 0.01, 4, 1)
			_button(builder_box, "Reset scale bóng", _builder_reset_shadow_orientation)
			_button(builder_box, "Canh gốc bóng theo chân sprite", _builder_snap_shadow)
		if prefix == "CollisionShape2D":
			var disabled_check := CheckBox.new()
			disabled_check.text = "Tắt va chạm vật lý"
			builder_box.add_child(disabled_check)
			builder_controls["collision_disabled"] = disabled_check
			disabled_check.toggled.connect(_builder_changed.bind("collision_disabled"))
		if prefix == "Audio":
			var edit := LineEdit.new()
			edit.placeholder_text = "res://...ogg / wav (tùy chọn)"
			builder_box.add_child(edit)
			builder_controls["audio_path"] = edit
			edit.text_changed.connect(_builder_changed.bind("audio_path"))
	# Keep the unique AI controls from the former geometry tab.
	geometry_page = VBoxContainer.new()
	builder_box.add_child(HSeparator.new())
	builder_box.add_child(geometry_page)
	geometry_note = _label(geometry_page, "Hành vi / AI")
	geometry_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label(geometry_page, "Hành vi / kiểm thử trong game")
	_geometry_number("walk_speed", "Tốc độ đi", 0, 500, 1)
	_geometry_number("run_speed", "Tốc độ chạy", 0, 500, 1)
	_geometry_number("icon_time", "Thời gian cảnh báo (giây)", 0, 60, 0.1)
	_geometry_check("dev_mode", "Đứng yên trong game (Dev Mode)")
	dev_anim_button = _button(geometry_page, "Dùng animation đang chọn để test", _pick_dev_animation)
	builder_dialog = ConfirmationDialog.new()
	builder_dialog.title = "Tạo entity mới"
	add_child(builder_dialog)
	var form := VBoxContainer.new()
	builder_dialog.add_child(form)
	builder_id = LineEdit.new()
	builder_id.placeholder_text = "ID scene (chữ, số, _)"
	form.add_child(builder_id)
	builder_group = OptionButton.new()
	for group in (["NPC"] if npc_mode else ["Wild", "Farm", "Pets"]):
		builder_group.add_item(group)
	form.add_child(builder_group)
	builder_assets = OptionButton.new()
	form.add_child(builder_assets)
	builder_width = _spin(form, "Frame rộng", 1, 512, 32)
	builder_height = _spin(form, "Frame cao", 1, 512, 32)
	_label(form, "Chọn thư mục sprite hoặc scene trống. Mỗi PNG được cắt theo hàng ngang / dọc đúng kích thước frame.")
	builder_dialog.confirmed.connect(_builder_create)

func _builder_number(key: String, title: String, lo: float, hi: float, initial: float) -> void:
	var row := HBoxContainer.new()
	builder_box.add_child(row)
	var label := _label(row, title)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var spin := SpinBox.new()
	spin.min_value = lo
	spin.max_value = hi
	spin.step = 0.01
	spin.value = initial
	row.add_child(spin)
	builder_controls[key] = spin
	spin.value_changed.connect(_builder_changed.bind(key))

func _builder_changed(value: Variant, key: String) -> void:
	if builder_busy or not _editable():
		return
	builder_data[key] = value
	if key == "YSortAnchor":
		var sx := builder_controls["YSortAnchor_x"] as SpinBox
		var sy := builder_controls["YSortAnchor_y"] as SpinBox
		if not bool(value):
			var point: Vector2 = _builder_sort_auto_point()
			sx.set_value_no_signal(point.x)
			sy.set_value_no_signal(point.y)
			builder_data["YSortAnchor_x"] = sx.value
			builder_data["YSortAnchor_y"] = sy.value
		sx.editable = bool(value)
		sy.editable = bool(value)
	_builder_sync_geometry(key, value)
	_mark_dirty()
	builder_preview.queue_redraw()
	if is_instance_valid(geometry_view):
		geometry_view.queue_redraw()

func _builder_load() -> void:
	builder_busy = true
	builder_data.clear()
	var scene: PackedScene = null
	if _editable():
		scene = ResourceLoader.load(selected_path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	var state: SceneState = scene.get_state() if scene != null else null
	var component_keys: Array[String] = ["NameLabel", "Shadow", "CollisionShape2D", "Detect", "InteractionArea", "IconAnchor", "Audio"]
	if not npc_mode:
		component_keys.append("YSortAnchor")
	for key in component_keys:
		var props: Dictionary = _scene_props(state, key) if state != null else {}
		if key == "NameLabel" and npc_mode and props.is_empty() and state != null:
			props = _scene_props(state, "Name")
			builder_data["label_node_name"] = "Name" if not props.is_empty() else "NameLabel"
		builder_data[key] = not props.is_empty()
		builder_data[key + "_managed"] = bool(props.get("metadata/hvm_builder", false))
		var pos: Vector2 = props.get("position", Vector2.ZERO)
		if key == "YSortAnchor":
			if props.is_empty():
				pos = _builder_sort_auto_point()
			# This dedicated marker is safe to remove to restore Auto Anchor.
			builder_data[key + "_managed"] = true
		if key == "NameLabel":
			pos = Vector2(float(props.get("offset_left", -24)), float(props.get("offset_top", -36)))
			builder_data["label_text"] = str(props.get("text", selected_path.get_file().get_basename()))
			builder_data["label_size"] = int(props.get("theme_override_font_sizes/font_size", 12))
			builder_data["label_scale"] = props.get("scale", Vector2.ONE)
		if key == "Shadow":
			var foot: Dictionary = _scene_props(state, "Marker2D") if state != null else {}
			pos = foot.get("position", Vector2.ZERO)
			builder_data["shadow_flatten"] = float(props.get("flatten", 0.35))
			builder_data["shadow_alpha"] = float(props.get("alpha_high", 0.45))
			builder_data["shadow_alpha_low"] = float(props.get("alpha_low", 0.25))
			for setting in _shadow_orientation_defaults():
				builder_data[setting] = props.get(setting, _shadow_orientation_defaults()[setting])
		if key == "IconAnchor":
			if props.is_empty():
				pos = Vector2.ZERO
			builder_data["emotion_anchor_scale"] = props.get("scale", Vector2.ONE)
			builder_data["emotion_anchor_rotation"] = float(props.get("rotation", 0.0))
		if key == "CollisionShape2D":
			builder_data["collision_disabled"] = bool(props.get("disabled", false))
		if key != "Audio":
			builder_data[key + "_x"] = pos.x
			builder_data[key + "_y"] = pos.y
		if key in ["CollisionShape2D", "Detect", "InteractionArea"]:
			var shape_props: Dictionary = props if key == "CollisionShape2D" else (_scene_props(state, key + "/CollisionShape2D") if state != null else {})
			var shape = shape_props.get("shape")
			var sz: Vector2 = shape.size if shape is RectangleShape2D else Vector2(16, 12)
			builder_data[key + "_rect_supported"] = shape == null or shape is RectangleShape2D
			builder_data[key + "_w"] = sz.x
			builder_data[key + "_h"] = sz.y
		if key == "Audio":
			var stream = props.get("stream")
			builder_data["audio_path"] = stream.resource_path if stream is AudioStream else ""
	for key in builder_controls:
		var control: Control = builder_controls[key]
		var value: Variant = builder_data.get(key)
		if control is CheckBox:
			control.set_pressed_no_signal(bool(value))
			# Existing nodes may be referenced by gameplay scripts. Never silently delete them.
			control.disabled = not _editable() or (key != "collision_disabled" and not str(key).begins_with("marker_") and bool(value) and not bool(builder_data.get(key + "_managed", false)))
		elif control is SpinBox:
			control.set_value_no_signal(float(value))
			control.editable = _editable()
			if key in ["YSortAnchor_x", "YSortAnchor_y"]:
				control.editable = control.editable and bool(builder_data.get("YSortAnchor", false))
			if key.ends_with("_w") or key.ends_with("_h"):
				control.editable = control.editable and bool(builder_data.get(str(key).trim_suffix("_w").trim_suffix("_h") + "_rect_supported", true))
		elif control is LineEdit:
			control.text = str(value)
			control.editable = _editable()
	builder_before = builder_data.duplicate(true)
	builder_note.text = "Thêm node còn thiếu; node gốc được bảo vệ; node do Builder tạo có thể gỡ. Chỉnh xong bấm Áp dụng & lưu scene. Vùng phát hiện/tương tác mới chưa có AI xử lý."
	builder_busy = false
	_builder_emotion_refresh()
	builder_preview.queue_redraw()

func _builder_add_node(parent: Node, child: Node, root: Node) -> void:
	child.set_meta("hvm_builder", true)
	undo_manager.add_do_method(parent, "add_child", child, true)
	undo_manager.add_do_method(child, "set_owner", root)
	undo_manager.add_undo_method(parent, "remove_child", child)
	undo_manager.add_do_reference(child)

func _builder_apply(root: Node) -> void:
	var component_keys: Array[String] = ["NameLabel", "CollisionShape2D", "Shadow", "Detect", "InteractionArea", "IconAnchor", "Audio"]
	if not npc_mode:
		component_keys.append("YSortAnchor")
	for key in component_keys:
		if builder_data == builder_before and key != "Shadow":
			continue
		var existing: Node = root.get_node_or_null(str(builder_data.get("label_node_name", key)) if key == "NameLabel" else key)
		if not bool(builder_data.get(key, false)):
			if existing != null and bool(builder_before.get(key + "_managed", false)):
				undo_manager.add_do_method(root, "remove_child", existing)
				undo_manager.add_undo_method(root, "add_child", existing, true)
				undo_manager.add_undo_method(existing, "set_owner", root)
				for child in existing.get_children():
					if child.owner == root:
						undo_manager.add_undo_method(child, "set_owner", root)
				undo_manager.add_undo_reference(existing)
			continue
		var pos := Vector2(float(builder_data.get(key + "_x", 0)), float(builder_data.get(key + "_y", 0)))
		if key == "NameLabel":
			var label := existing as Label
			if existing == null:
				label = Label.new()
				label.name = "Name" if npc_mode else key
				label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if npc_mode else HORIZONTAL_ALIGNMENT_LEFT
				label.size = Vector2(48, 18)
				label.position = pos
				label.mouse_filter = Control.MOUSE_FILTER_IGNORE
				label.add_theme_color_override("font_outline_color", Color.BLACK)
				label.add_theme_constant_override("outline_size", 2)
				_builder_add_node(root, label, root)
			if label != null:
				if not npc_mode and label.horizontal_alignment != HORIZONTAL_ALIGNMENT_LEFT:
					_geometry_property(label, "horizontal_alignment", HORIZONTAL_ALIGNMENT_LEFT)
				if not npc_mode and label.vertical_alignment != VERTICAL_ALIGNMENT_TOP:
					_geometry_property(label, "vertical_alignment", VERTICAL_ALIGNMENT_TOP)
				if existing == null or _builder_diff(key + "_x") or _builder_diff(key + "_y"):
					_geometry_property(label, "position", pos)
				if existing == null or _builder_diff("label_text"):
					_geometry_property(label, "text", str(builder_data["label_text"]))
				if existing == null or _builder_diff("label_size"):
					_geometry_property(label, "theme_override_font_sizes/font_size", int(builder_data["label_size"]))
		elif key == "Shadow":
			var marker := root.get_node_or_null("Marker2D") as Node2D
			var shadow := existing as Sprite2D
			if existing == null:
				if marker == null:
					marker = Marker2D.new()
					marker.name = "Marker2D"
					_builder_add_node(root, marker, root)
				shadow = Sprite2D.new()
				shadow.name = "Shadow"
				shadow.set_script(load("res://scripts/ShadowCaster.gd"))
				shadow.set("target_path", NodePath("../AnimatedSprite2D"))
				shadow.set("foot_path", NodePath("../Marker2D"))
				shadow.z_index = -1
				_builder_add_node(root, shadow, root)
			if shadow != null and shadow.get_script() != null and shadow.get_script().resource_path == "res://scripts/ShadowCaster.gd":
				if marker != null and (existing == null or _builder_diff(key + "_x") or _builder_diff(key + "_y")):
					_geometry_property(marker, "position", pos)
				if existing == null or _builder_diff("shadow_flatten"):
					_geometry_property(shadow, "flatten", float(builder_data["shadow_flatten"]))
				if existing == null or _builder_diff("shadow_alpha"):
					_geometry_property(shadow, "alpha_high", float(builder_data["shadow_alpha"]))
				if existing == null or _builder_diff("shadow_alpha_low"):
					_geometry_property(shadow, "alpha_low", float(builder_data["shadow_alpha_low"]))
				if marker != null and str(shadow.get("foot_path")) == "../Marker2D" and int(shadow.get("shadow_type")) == 0:
					_geometry_property(shadow, "anchor_to_marker_pixels", true)
					_geometry_property(shadow, "anchor_to_sprite_feet", false)
					_geometry_property(shadow, "marker_flip_x", false)
					_geometry_property(shadow, "marker_flip_y", false)
					_geometry_property(shadow, "marker_rotation_degrees", 0.0)
					for setting in _shadow_orientation_defaults():
						_geometry_property(shadow, str(setting), builder_data[setting])
		elif key in ["CollisionShape2D", "Detect", "InteractionArea"]:
			var shape_node: CollisionShape2D = null
			var area: Area2D = null
			if key == "CollisionShape2D":
				shape_node = existing as CollisionShape2D
				if existing == null:
					shape_node = CollisionShape2D.new()
					shape_node.name = key
					_builder_add_node(root, shape_node, root)
			else:
				area = existing as Area2D
				if existing == null:
					area = Area2D.new()
					area.name = key
					area.collision_layer = 0
					area.collision_mask = 1
					_builder_add_node(root, area, root)
				if area != null:
					shape_node = area.get_node_or_null("CollisionShape2D") as CollisionShape2D
					if shape_node == null and area.get_node_or_null("CollisionShape2D") == null:
						shape_node = CollisionShape2D.new()
						shape_node.name = "CollisionShape2D"
						_builder_add_node(area, shape_node, root)
			if shape_node != null:
				if key == "CollisionShape2D" and (existing == null or _builder_diff("collision_disabled")):
					_geometry_property(shape_node, "disabled", bool(builder_data["collision_disabled"]))
				var target: Node2D = area if area != null else shape_node
				if existing == null or _builder_diff(key + "_x") or _builder_diff(key + "_y"):
					_geometry_property(target, "position", pos)
				if shape_node.shape == null or (shape_node.shape is RectangleShape2D and (_builder_diff(key + "_w") or _builder_diff(key + "_h"))):
					var rectangle := RectangleShape2D.new()
					rectangle.size = Vector2(float(builder_data[key + "_w"]), float(builder_data[key + "_h"]))
					_geometry_property(shape_node, "shape", rectangle)
		elif key in ["IconAnchor", "YSortAnchor"]:
			var anchor := existing as Node2D
			if existing == null:
				anchor = Marker2D.new()
				anchor.name = key
				_builder_add_node(root, anchor, root)
			if anchor != null and (existing == null or _builder_diff(key + "_x") or _builder_diff(key + "_y")):
				_geometry_property(anchor, "position", pos)
		elif key == "Audio":
			var audio := existing as AudioStreamPlayer2D
			if existing == null:
				audio = AudioStreamPlayer2D.new()
				audio.name = key
				_builder_add_node(root, audio, root)
			if audio != null and (existing == null or _builder_diff("audio_path")):
				var path: String = str(builder_data["audio_path"]).strip_edges()
				var stream: AudioStream = load(path) as AudioStream if not path.is_empty() else null
				_geometry_property(audio, "stream", stream)

func _builder_diff(key: String) -> bool:
	return builder_data.get(key) != builder_before.get(key)

func _builder_ask() -> void:
	if dirty or json_dirty:
		status.text = "Lưu hoặc bỏ bản nháp trước khi tạo scene."
		return
	builder_id.clear()
	builder_assets.clear()
	builder_assets.add_item("Scene trống (import sau)")
	builder_assets.set_item_metadata(0, "")
	if not npc_mode:
		var base: String = "res://Assest/Character/Animals"
		for category in ["wild", "farm", "pet"]:
			var folder: String = base.path_join(category)
			var dir := DirAccess.open(folder)
			if dir == null:
				continue
			for sub in dir.get_directories():
				builder_assets.add_item(category + "/" + sub)
				builder_assets.set_item_metadata(builder_assets.item_count - 1, folder.path_join(sub))
	builder_dialog.popup_centered(Vector2i(540, 320))

func _builder_create() -> void:
	var id: String = builder_id.text.strip_edges()
	var regex := RegEx.new()
	regex.compile("^[A-Za-z0-9_]+$")
	if regex.search(id) == null:
		status.text = "ID chỉ gồm chữ, số, gạch dưới."
		return
	var group: String = builder_group.get_item_text(builder_group.selected)
	var folder: String = "res://scn/NPC" if npc_mode else "res://scn/Animals/" + ("pet" if group == "Pets" else group.to_lower())
	var path: String = folder.path_join(id + ".tscn")
	for entry in entries:
		if str(entry["path"]).get_file().get_basename().to_lower() == id.to_lower():
			status.text = "ID scene đã tồn tại."
			return
	if FileAccess.file_exists(path):
		status.text = "Scene đã tồn tại."
		return
	var sprite_frames := SpriteFrames.new()
	var asset_dir: String = str(builder_assets.get_item_metadata(builder_assets.selected))
	if not asset_dir.is_empty():
		var dir := DirAccess.open(asset_dir)
		if dir == null:
			status.text = "Thư mục sprite không tồn tại."
			return
		var w: int = int(builder_width.value)
		var h: int = int(builder_height.value)
		for file in dir.get_files():
			if file.get_extension().to_lower() != "png":
				continue
			var tex := load(asset_dir.path_join(file)) as Texture2D
			if tex == null or tex.get_width() % w != 0 or tex.get_height() % h != 0:
				status.text = "Kích thước frame không khớp: " + file
				return
			var anim := StringName(file.get_basename())
			if not sprite_frames.has_animation(anim):
				sprite_frames.add_animation(anim)
			for y in range(int(tex.get_height() / h)):
				for x in range(int(tex.get_width() / w)):
					var tile := AtlasTexture.new()
					tile.atlas = tex
					tile.region = Rect2(x * w, y * h, w, h)
					sprite_frames.add_frame(anim, tile)
		if sprite_frames.get_animation_names().size() > 1:
			sprite_frames.remove_animation(&"default")
	var root := CharacterBody2D.new()
	root.name = id
	root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var sprite := AnimatedSprite2D.new()
	sprite.name = "AnimatedSprite2D"
	sprite.position.y = -builder_height.value * 0.5
	sprite.sprite_frames = sprite_frames
	sprite.animation = StringName(sprite_frames.get_animation_names()[0])
	root.add_child(sprite)
	sprite.owner = root
	var scene := PackedScene.new()
	var result: Error = scene.pack(root)
	if result == OK:
		result = DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	if result == OK:
		result = ResourceSaver.save(scene, path)
	root.free()
	if result != OK:
		status.text = "Tạo scene thất bại: " + str(result)
		return
	EditorInterface.get_resource_filesystem().scan()
	_scan()
	_load_entry(path)
	status.text = "Đã tạo " + path + ". Chưa đăng ký vào map hoặc AI."

func _builder_geometry_map() -> Dictionary:
	return {}

func _builder_sync_geometry(key: String, value: Variant) -> void:
	var mapping: Dictionary = _builder_geometry_map()
	if not mapping.has(key):
		return
	var target: String = str(mapping[key])
	if not geometry_fields.has(target):
		return
	if (key.begins_with("Collision") and not geometry_shape_supported) or (not key.begins_with("Collision") and not geometry_has_shadow):
		return
	geometry_values[target] = value
	var spin := geometry_fields[target] as SpinBox
	if spin != null:
		spin.set_value_no_signal(float(value))

func _builder_sync_component(key: String, value: Variant) -> void:
	var mapping: Dictionary = _builder_geometry_map()
	for source in mapping:
		if mapping[source] != key or not builder_data.has(source):
			continue
		builder_data[source] = value
		var spin := builder_controls[source] as SpinBox
		if spin != null:
			spin.set_value_no_signal(float(value))
	if is_instance_valid(builder_preview):
		builder_preview.queue_redraw()

func _builder_draw() -> void:
	var center: Vector2 = builder_preview.size * 0.5
	var z: float = builder_zoom
	builder_preview.draw_line(Vector2(0, center.y), Vector2(builder_preview.size.x, center.y), Color(0.5, 0.5, 0.5, 0.5))
	builder_preview.draw_line(Vector2(center.x, 0), Vector2(center.x, builder_preview.size.y), Color(0.5, 0.5, 0.5, 0.5))
	if builder_data.is_empty():
		return
	if frames != null and _current_animation() != &"" and frames.get_frame_count(_current_animation()) > 0:
		var tex: Texture2D = frames.get_frame_texture(_current_animation(), clampi(player.frame, 0, frames.get_frame_count(_current_animation()) - 1))
		if tex != null:
			var data: Dictionary = geometry_values.duplicate(true)
			data["alpha_low"] = float(builder_data.get("shadow_alpha_low", 0.25))
			data["anchor_to_marker_pixels"] = not bool(builder_before.get("Shadow", false)) or (geometry_has_shadow and int(data.get("shadow_type", 0)) == 0)
			if bool(data["anchor_to_marker_pixels"]):
				data["anchor_to_sprite_feet"] = false
			data["foot_x"] = float(builder_data.get("Shadow_x", 0))
			data["foot_y"] = float(builder_data.get("Shadow_y", 0))
			data["flatten"] = float(builder_data.get("shadow_flatten", 0.35))
			data["alpha_high"] = float(builder_data.get("shadow_alpha", 0.45))
			for setting in _shadow_orientation_defaults():
				data[setting] = builder_data.get(setting, _shadow_orientation_defaults()[setting])
			if bool(builder_data.get("Shadow", false)):
				_draw_daylight_shadow(tex, center, z, builder_preview, data)
			var sprite_scale: Vector2 = Vector2(data.get("sprite_scale", Vector2.ONE))
			var pos: Vector2 = center + Vector2(data.get("sprite_pos", Vector2.ZERO)) * z
			var offset: Vector2 = Vector2(data.get("sprite_offset", Vector2.ZERO))
			if bool(data.get("sprite_centered", true)):
				offset -= tex.get_size() * 0.5
			if bool(data.get("sprite_flip_h", false)):
				offset.x = -offset.x - tex.get_width()
				sprite_scale.x = -sprite_scale.x
			if bool(data.get("sprite_flip_v", false)):
				offset.y = -offset.y - tex.get_height()
				sprite_scale.y = -sprite_scale.y
			builder_preview.draw_set_transform_matrix(Transform2D(Vector2(sprite_scale.x * z, 0), Vector2(0, sprite_scale.y * z), pos))
			builder_preview.draw_texture(tex, offset)
			builder_preview.draw_set_transform_matrix(Transform2D.IDENTITY)
	for key in ["CollisionShape2D", "Detect", "InteractionArea"]:
		if not bool(builder_data.get(key, false)) or not bool(builder_data.get(key + "_rect_supported", true)):
			continue
		var pos := center + Vector2(float(builder_data[key + "_x"]), float(builder_data[key + "_y"])) * z
		var size_px := Vector2(float(builder_data[key + "_w"]), float(builder_data[key + "_h"])) * z
		var tint := Color(0.2, 1, 0.5, 0.85) if key == "CollisionShape2D" else (Color(1, 0.75, 0.2, 0.85) if key == "Detect" else Color(0.3, 0.7, 1, 0.85))
		if key == "CollisionShape2D" and bool(builder_data.get("collision_disabled", false)):
			tint = Color(1, 0.4, 0.3, 0.9)
		builder_preview.draw_rect(Rect2(pos - size_px * 0.5, size_px), tint, false, 1.5)
	if bool(builder_data.get("NameLabel", false)):
		var pos := center + Vector2(float(builder_data["NameLabel_x"]), float(builder_data["NameLabel_y"])) * z
		var font: Font = builder_preview.get_theme_default_font()
		var font_size: int = clampi(int(float(builder_data["label_size"]) * z * Vector2(builder_data.get("label_scale", Vector2.ONE)).y), 8, 128)
		var label_text: String = str(builder_data["label_text"])
		if npc_mode:
			builder_preview.draw_string_outline(font, pos + Vector2(0, font_size), label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 3, Color.BLACK)
			builder_preview.draw_string(font, pos + Vector2(0, font_size), label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color.WHITE)
		else:
			var actual_size: int = maxi(1, int(builder_data["label_size"]))
			var label_scale: Vector2 = Vector2(builder_data.get("label_scale", Vector2.ONE)) * z
			builder_preview.draw_set_transform_matrix(Transform2D(Vector2(label_scale.x, 0), Vector2(0, label_scale.y), pos))
			var baseline := Vector2(0, font.get_ascent(actual_size))
			builder_preview.draw_string_outline(font, baseline, label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, actual_size, 2, Color.BLACK)
			builder_preview.draw_string(font, baseline, label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, actual_size, Color.WHITE)
			builder_preview.draw_set_transform_matrix(Transform2D.IDENTITY)
	if bool(builder_data.get("IconAnchor", false)):
		var pos := center + Vector2(float(builder_data["IconAnchor_x"]), float(builder_data["IconAnchor_y"])) * z
		if builder_emotion_texture != null:
			var anchor_scale: Vector2 = builder_data.get("emotion_anchor_scale", Vector2.ONE)
			var anchor_rotation: float = float(builder_data.get("emotion_anchor_rotation", 0.0))
			var anchor_transform := Transform2D(anchor_rotation, anchor_scale * z, 0.0, pos)
			var icon_offset := Vector2(float(builder_emotion_config.get("x", 0)), float(builder_emotion_config.get("y", -15)))
			var icon_scale: float = maxf(0.01, float(builder_emotion_config.get("scale", 1)))
			var icon_size: Vector2 = builder_emotion_texture.get_size() * icon_scale
			builder_preview.draw_set_transform_matrix(anchor_transform)
			builder_preview.draw_texture_rect(builder_emotion_texture, Rect2(icon_offset - icon_size * 0.5, icon_size), false)
			builder_preview.draw_set_transform_matrix(Transform2D.IDENTITY)
		builder_preview.draw_circle(pos, 3, Color(0.3, 0.85, 1.0))
		builder_preview.draw_arc(pos, 6, 0, TAU, 20, Color(0.3, 0.85, 1.0), 1.0)
	if bool(builder_data.get("Shadow", false)):
		var pos := center + Vector2(float(builder_data["Shadow_x"]), float(builder_data["Shadow_y"])) * z
		builder_preview.draw_circle(pos, 3, Color(0.95, 0.8, 0.4))
		builder_preview.draw_arc(pos, 5, 0, TAU, 16, Color(0.95, 0.8, 0.4), 1.0)
	if not npc_mode and builder_data.has("YSortAnchor_x"):
		var sort_pos: Vector2 = center + Vector2(float(builder_data["YSortAnchor_x"]), float(builder_data["YSortAnchor_y"])) * z
		var tint := Color(1.0, 0.42, 0.72, 0.95)
		builder_preview.draw_line(Vector2(0.0, sort_pos.y), Vector2(builder_preview.size.x, sort_pos.y), tint, 1.0)
		builder_preview.draw_circle(sort_pos, 4.0, tint)
		builder_preview.draw_arc(sort_pos, 6.0, 0.0, TAU, 24, Color.WHITE, 1.0)
		var sort_text: String = "Y-Sort (Manual)" if bool(builder_data.get("YSortAnchor", false)) else "Y-Sort (Auto)"
		builder_preview.draw_string(builder_preview.get_theme_default_font(), sort_pos + Vector2(9.0, -5.0), sort_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, tint)

func _builder_sort_auto_point() -> Vector2:
	# Same frame selection and visible-foot convention as Animal runtime.
	if frames == null:
		return Vector2.ZERO
	var normal: Array[StringName] = []
	for anim in frames.get_animation_names():
		var name_key: String = str(anim).to_lower()
		if name_key in ["up", "down", "left", "right"] or name_key.begins_with("idle") or name_key.begins_with("walk") or name_key.begins_with("run"):
			normal.append(StringName(anim))
	if normal.is_empty():
		for anim in frames.get_animation_names():
			normal.append(StringName(anim))
	var sprite_pos: Vector2 = geometry_values.get("sprite_pos", Vector2.ZERO)
	var sprite_scale: Vector2 = geometry_values.get("sprite_scale", Vector2.ONE)
	var sprite_offset: Vector2 = geometry_values.get("sprite_offset", Vector2.ZERO)
	var bottom: float = -INF
	for anim in normal:
		for i in range(frames.get_frame_count(anim)):
			var tex: Texture2D = frames.get_frame_texture(anim, i)
			if tex == null:
				continue
			var img: Image = tex.get_image()
			if img == null or img.is_empty():
				continue
			var used: Rect2i = img.get_used_rect()
			if not used.has_area():
				continue
			var edge: float = float(used.end.y)
			if bool(geometry_values.get("sprite_flip_v", false)):
				edge = float(img.get_height() - used.position.y)
			if bool(geometry_values.get("sprite_centered", true)):
				edge -= float(img.get_height()) * 0.5
			var foot: Vector2 = sprite_pos + (sprite_offset + Vector2(0.0, edge)) * sprite_scale
			bottom = maxf(bottom, foot.y)
	return Vector2(0.0, bottom - 3.0) if bottom != -INF else Vector2.ZERO

func _builder_sort_auto() -> void:
	if npc_mode or not _editable():
		return
	var point: Vector2 = _builder_sort_auto_point()
	var check := builder_controls["YSortAnchor"] as CheckBox
	check.button_pressed = false
	var sx := builder_controls["YSortAnchor_x"] as SpinBox
	var sy := builder_controls["YSortAnchor_y"] as SpinBox
	sx.value = point.x
	sy.value = point.y
	builder_preview.queue_redraw()

func _builder_sort_reset() -> void:
	if npc_mode or not _editable():
		return
	var check := builder_controls["YSortAnchor"] as CheckBox
	check.button_pressed = true
	var sx := builder_controls["YSortAnchor_x"] as SpinBox
	var sy := builder_controls["YSortAnchor_y"] as SpinBox
	sx.value = 0.0
	sy.value = 0.0
	builder_preview.queue_redraw()

func _builder_drag(event: InputEvent) -> void:
	if not _editable() or builder_drag_target == null:
		return
	var key: String = builder_drag_target.get_item_text(builder_drag_target.selected)
	if key == "Emotion":
		key = "IconAnchor"
	if not bool(builder_data.get(key, false)):
		builder_dragging = false
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		builder_dragging = event.pressed
	elif not (event is InputEventMouseMotion):
		return
	if not builder_dragging:
		return
	var point: Vector2 = (builder_preview.get_local_mouse_position() - builder_preview.size * 0.5) / builder_zoom
	for axis in ["x", "y"]:
		var field: String = key + "_" + axis
		var spin := builder_controls.get(field) as SpinBox
		if spin != null and spin.editable:
			spin.value = clampf(point.x if axis == "x" else point.y, spin.min_value, spin.max_value)
	builder_preview.accept_event()

func _builder_snap_shadow() -> void:
	if not _editable() or not bool(builder_data.get("Shadow", false)) or frames == null:
		return
	var animation: StringName = _current_animation()
	if animation == &"" or frames.get_frame_count(animation) == 0:
		return
	var tex: Texture2D = frames.get_frame_texture(animation, clampi(player.frame, 0, frames.get_frame_count(animation) - 1))
	if tex == null:
		return
	# Same bottom-center contact as the game Player/Pet, no per-frame horizontal shifting.
	var point := Vector2(0.0, tex.get_height() * 0.5 - SharedShadowProjection.bottom_padding(tex))
	var feet: Vector2 = Vector2(geometry_values.get("sprite_pos", Vector2.ZERO)) + (point + Vector2(geometry_values.get("sprite_offset", Vector2.ZERO))) * Vector2(geometry_values.get("sprite_scale", Vector2.ONE))
	var x_spin := builder_controls["Shadow_x"] as SpinBox
	var y_spin := builder_controls["Shadow_y"] as SpinBox
	x_spin.value = feet.x
	y_spin.value = feet.y
	_mark_dirty()


func _shadow_orientation_defaults() -> Dictionary:
	return {"marker_scale_x": 1.0, "marker_scale_y": 1.0}

func _builder_reset_shadow_orientation() -> void:
	if not _editable() or not bool(builder_data.get("Shadow", false)):
		return
	var defaults: Dictionary = _shadow_orientation_defaults()
	for setting in defaults:
		var control: Control = builder_controls[setting]
		if control is CheckBox:
			control.set_pressed_no_signal(bool(defaults[setting]))
		elif control is SpinBox:
			control.set_value_no_signal(float(defaults[setting]))
		builder_data[setting] = defaults[setting]
	_mark_dirty()
	builder_preview.queue_redraw()


func _builder_emotion_refresh() -> void:
	if not is_instance_valid(builder_emotion_picker):
		return
	var previous: String = str(builder_emotion_picker.get_item_metadata(builder_emotion_picker.selected)) if builder_emotion_picker.selected >= 0 else "alert"
	var catalog: Dictionary = BuilderEmotionLibrary.catalog()
	builder_emotion_picker.clear()
	builder_emotion_picker.add_item("Chỉ hiện điểm neo")
	builder_emotion_picker.set_item_metadata(0, "")
	var keys: Array = catalog.keys()
	keys.sort()
	var chosen: int = 0
	for id in keys:
		var d: Dictionary = catalog[id]
		builder_emotion_picker.add_item(str(d.get("name", id)) + " (" + str(id) + ")")
		var index: int = builder_emotion_picker.item_count - 1
		builder_emotion_picker.set_item_metadata(index, str(id))
		if str(id) == previous:
			chosen = index
	if chosen == 0 and not previous.is_empty() and builder_emotion_picker.item_count > 1:
		chosen = 1
	builder_emotion_picker.select(chosen)
	_builder_emotion_selected(chosen)

func _builder_emotion_selected(index: int) -> void:
	builder_emotion_texture = null
	builder_emotion_config = {}
	if index > 0:
		var id: String = str(builder_emotion_picker.get_item_metadata(index))
		builder_emotion_config = BuilderEmotionLibrary.catalog().get(id, {})
		var images: Array[Texture2D] = BuilderEmotionLibrary.frames(builder_emotion_config)
		if not images.is_empty():
			builder_emotion_texture = images[images.size() - 1]
	if is_instance_valid(builder_preview):
		builder_preview.queue_redraw()
