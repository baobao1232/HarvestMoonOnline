extends Control
const DIRS = ["down", "left", "right", "up"]
var ACTS = ["idle", "run", "use_hoe", "pickup"]
var COUNTS = [4, 8, 8, 8]
var FPS = [8, 10, 12, 10]
const PARTS = ["body","head","vai-trai","tay-trai","vai-phai","tay-phai","daugoi-trai","chan-trai","daugoi-phai","chan-phai"]
const PARENTS = [-1,0,0,2,0,4,0,6,0,8]
var joint_overlay: Control
var axis_drag := -1
var axis_origin := Vector2.ZERO
var axis_screen := Vector2.ZERO
var axis_start_value: Array = []
var axis_parent := Basis.IDENTITY
const MOVE_AXES = [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
const AXIS_COLORS = [Color("ff6267"), Color("65df85"), Color("649aff")]
var pixel_sprites: Array[Sprite3D] = []
var pixel_images: Dictionary = {}
var original_pixel_images: Dictionary = {}
var pixel_texture: ImageTexture
var pixel_snap: CheckButton
var saved_signature := ""
var pending_signature := ""
var save_wait := 0.0
var save_indicator: Label
var rig: Skeleton3D
var timeline: HSlider
var time_label: Label
var skeleton_only: CheckButton
var drag_tool: OptionButton
var clip_player: AnimationPlayer
var custom_keys: Dictionary = {}
var copied_key: Array = []
var timeline_buttons: HBoxContainer
var clip_config := "user://phase05_clips.json"
var new_keys_path := "user://phase05_keys.json"
var pose_values: Array = []
var last_frame := -1
var dirty := true
var drag_start := Vector3.ZERO
var drag_initial: Array = []
var drag_mouse := Vector2.ZERO
var drag_joint := -1
var clip_fps: SpinBox
var clip_count: SpinBox
var clip_name: LineEdit
var clip_loop: CheckButton
var loops: Array = [true,true,false,false]
var debug_material: StandardMaterial3D

var vp: SubViewport
var cam: Camera3D
var root: Node3D
var sprites: Array[Sprite3D] = []
var attachments: Array[BoneAttachment3D] = []
var yaw := 0.0
var pitch := 0.0
var view_size := 32.0
var dragging := false
var view_tabs: TabContainer
var textures: Dictionary = {}
var original_textures: Dictionary = {}
var asset_dialog: FileDialog
var asset_thumbnail: TextureRect
var asset_label: Label
var asset_target := ""
const ASSET_DIR = "user://phase04_asset_overrides/"
var points: Array[Vector3] = []
var base_locals: Array[Vector3] = []
var edits: Dictionary = {}
var assembly: Dictionary = {}
var assembly_mode: CheckButton
var selected_drag := false
var drag_plane := Plane()
var drag_last := Vector3.ZERO
var assembly_scale: SpinBox
var pan := Vector3.ZERO

var dir: OptionButton
var act: OptionButton
var part: OptionButton
var frame: SpinBox
var play: CheckButton
var status: Label
var preview: TextureRect
var zoom: HSlider
var sliders: Array[SpinBox] = []
var updating := false
var exporting := false
var elapsed := 0.0
var last_dir := -1
var controls: VBoxContainer
var debug_rig: Node3D
var debug_toggle: CheckButton
var debug_lines: MeshInstance3D
var orbit: HSlider
var large_view: SubViewport
var large_cam: Camera3D
var large_preview: TextureRect
func _ready() -> void:
	get_window().title = "HVM Character Studio — Phase 06.1 FIX01"
	vp = SubViewport.new()
	vp.size = Vector2i(64,64)
	vp.transparent_bg = true
	vp.own_world_3d = false
	vp.world_3d = World3D.new()
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	root = Node3D.new()
	vp.add_child(root)
	cam = Camera3D.new()
	vp.add_child(cam)
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 64.0
	cam.position = Vector3(0,0,100)
	cam.current = true
	rig = Skeleton3D.new()
	root.add_child(rig)
	for i in range(PARTS.size()):
		rig.add_bone(PARTS[i])
		if PARENTS[i] >= 0:
			rig.set_bone_parent(i,PARENTS[i])
		var mount := BoneAttachment3D.new()
		mount.bone_name = PARTS[i]
		rig.add_child(mount)
		mount.bone_idx = i
		attachments.append(mount)
		var sp := Sprite3D.new()
		sp.name = "Sprite_" + PARTS[i]
		sp.pixel_size = 1.0
		sp.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		sp.shaded = false
		sp.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
		mount.add_child(sp)
		sprites.append(sp)
		for d in DIRS:
			var key: String = str(PARTS[i])+"/"+str(d)
			var img := _load_cropped_image("res://assets/" + PARTS[i] + "/" + d + ".png")
			if img != null:
				pixel_images[key] = img
				textures[key] = ImageTexture.create_from_image(img)
	original_textures = textures.duplicate()
	original_pixel_images = pixel_images.duplicate(true)
	for key in original_textures:
		var path: String = ASSET_DIR + str(key) + ".png"
		if FileAccess.file_exists(path):
			var replacement_img := _load_cropped_image(path)
			if replacement_img != null:
				pixel_images[key] = replacement_img
				textures[key] = ImageTexture.create_from_image(replacement_img)
	debug_lines = MeshInstance3D.new()
	root.add_child(debug_lines)
	debug_lines.layers = 2
	cam.cull_mask = 4
	for source in sprites:
		var pixel := Sprite3D.new()
		pixel.pixel_size = source.pixel_size
		pixel.shaded = false
		pixel.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		pixel.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
		pixel.layers = 4
		root.add_child(pixel)
		pixel_sprites.append(pixel)
	large_view = SubViewport.new()
	large_view.size = Vector2i(640,640)
	large_view.world_3d = vp.world_3d
	large_view.transparent_bg = true
	large_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(large_view)
	large_cam = Camera3D.new()
	large_view.add_child(large_cam)
	large_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	large_cam.size = view_size
	large_cam.current = true
	large_cam.cull_mask = 3
	large_cam.position = Vector3(0,0,100)
	_load_edits()
	_load_phase05()
	_build_ui()
	_layout(0)
	_sync()
	_pose(0,0)
	_backup_before_upgrade()
	saved_signature = _data_signature()
	pending_signature = saved_signature
	_load_reference_clips()
	get_tree().auto_accept_quit = false
	get_window().close_requested.connect(_close_studio)

# Coordinates are screen-pixel joint positions in the 64x64 output.
# Inferred assembly because the supplied parts overlap at their source positions.
func _layout(d: int) -> void:
	last_dir = d
	var side := d == 1 or d == 2
	var sgn := -1.0 if d == 1 else 1.0
	var xy: Array[Vector2] = [Vector2(32,34),Vector2(32,29),Vector2(27,31),Vector2(25,34),Vector2(37,31),Vector2(39,34),Vector2(29,36),Vector2(29,40),Vector2(35,36),Vector2(35,40)]
	if side:
		xy = [Vector2(32,34),Vector2(32,29),Vector2(30-sgn,31),Vector2(29-sgn,34),Vector2(34+sgn,31),Vector2(35+sgn,34),Vector2(31,36),Vector2(31,40),Vector2(33,36),Vector2(33,40)]
	var depths := [0.0,4.0,1.0,2.0,1.0,2.0,-1.0,-0.5,-1.0,-0.5]
	if side:
		depths = [0.0,4.0,2.5,3.0,-2.5,-2.0,1.5,2.0,-1.5,-1.0] if d == 1 else [0.0,4.0,-2.5,-2.0,2.5,3.0,-1.5,-1.0,1.5,2.0]
	points.clear()
	base_locals.clear()
	for i in range(PARTS.size()):
		points.append(Vector3(xy[i].x-32,32-xy[i].y,depths[i]))
	for i in range(PARTS.size()):
		var p: Vector3 = points[i]
		if PARENTS[i] >= 0:
			p -= points[PARENTS[i]]
		base_locals.append(p)
		var sp := sprites[i]
		sp.texture = textures.get(PARTS[i]+"/"+DIRS[d])
		if sp.texture != null:
			var sz := sp.texture.get_size()
			var anchor := Vector2(sz.x/2.0, 1.0)
			if i == 0:
				anchor.y = sz.y/2.0
			elif i == 1:
				anchor.y = sz.y - 1.0
			sp.offset = Vector2.ZERO
			sp.position = Vector3(sz.x/2.0-anchor.x, anchor.y-sz.y/2.0, 0)
			sp.rotation_degrees = Vector3.ZERO
			sp.scale = Vector3.ONE
	_apply_assembly()

# Anatomical labels: when facing the viewer, character-left is screen-right.
# Keep legacy slot IDs and save keys intact to preserve existing assemblies.
func _anatomical_label(i: int) -> String:
	var names := ["Thân", "Đầu", "Vai trái", "Tay trái", "Vai phải", "Tay phải", "Đầu gối trái", "Chân trái", "Đầu gối phải", "Chân phải"]
	var front_map := [0,1,4,5,2,3,8,9,6,7]
	return names[front_map[i]] if last_dir == 0 else names[i]

func _refresh_part_labels() -> void:
	if part == null:
		return
	for i in range(PARTS.size()):
		part.set_item_text(i, _anatomical_label(i))

func _assembly_key(i: int) -> String:
	return "%d/%d" % [last_dir,i]

func _assembly_value(i: int) -> Array:
	return assembly.get(_assembly_key(i),[0.0,0.0,0.0,0.0,0.0,0.0,1.0])

func _apply_assembly() -> void:
	for i in range(sprites.size()):
		var sp := sprites[i]
		var e := _assembly_value(i)
		var local_rest := base_locals[i] + Vector3(float(e[0]), float(e[1]), float(e[2])) if i < base_locals.size() else Vector3(float(e[0]), float(e[1]), float(e[2]))
		rig.set_bone_rest(i, Transform3D(Basis.IDENTITY, local_rest))
		rig.set_bone_pose_position(i, local_rest)
		sp.rotation_degrees = Vector3(float(e[3]), float(e[4]), float(e[5]))
		sp.scale = Vector3.ONE * float(e[6])

# Canonical motion: forward is +Z, Y is vertical. Convert motion to each
# saved camera-space rest rig without modifying its assembly offsets.
func _view_basis(d: int) -> Basis:
	return Basis(Vector3.UP, deg_to_rad([0.0,-90.0,90.0,180.0][d]))

func _sample_table(a: int, t: float, i: int) -> Vector3:
	# Authored contact / recoil / passing / flight poses, not planar sine swings.
	var table: Array = []
	if a == 1:
		match i:
			2: table = [Vector3(-42,0,-8),Vector3(-24,0,-8),Vector3(12,0,-8),Vector3(44,0,-8),Vector3(42,0,-8),Vector3(24,0,-8),Vector3(-12,0,-8),Vector3(-44,0,-8)]
			4: return _sample_table(a,fposmod(t+0.5,1.0),2) * Vector3(1,1,-1)
			3: table = [Vector3(-55,0,0),Vector3(-75,0,0),Vector3(-85,0,0),Vector3(-60,0,0),Vector3(-45,0,0),Vector3(-35,0,0),Vector3(-45,0,0),Vector3(-60,0,0)]
			5: return _sample_table(a,fposmod(t+0.5,1.0),3)
			6: table = [Vector3(40,0,0),Vector3(12,0,0),Vector3(-30,0,0),Vector3(-50,0,0),Vector3(-35,0,0),Vector3(0,0,0),Vector3(38,0,0),Vector3(55,0,0)]
			8: return _sample_table(a,fposmod(t+0.5,1.0),6)
			7: table = [Vector3(10,0,0),Vector3(45,0,0),Vector3(80,0,0),Vector3(95,0,0),Vector3(65,0,0),Vector3(25,0,0),Vector3(8,0,0),Vector3(5,0,0)]
			9: return _sample_table(a,fposmod(t+0.5,1.0),7)
			0: return Vector3(12,0,0)
			1: return Vector3(-9,0,0)
	elif a == 2:
		match i:
			0: table = [Vector3(0,0,0),Vector3(-8,-12,0),Vector3(-12,-18,0),Vector3(30,12,0),Vector3(40,8,0),Vector3(20,0,0),Vector3(0,0,0),Vector3.ZERO]
			4: table = [Vector3(-15,0,10),Vector3(-95,0,15),Vector3(-155,0,15),Vector3(-75,0,5),Vector3(-25,0,5),Vector3(-15,0,10),Vector3(-15,0,10),Vector3(-15,0,10)]
			2: return _sample_table(a,t,4)*Vector3(0.75,1,-1)
			3,5: return Vector3(-25,0,0)
			6,8: return Vector3(-15,0,0)
			7,9: return Vector3(25,0,0)
	elif a == 3:
		var k := sin(PI*clampf(t,0,1))
		match i:
			0: return Vector3(38*k,0,0)
			1: return Vector3(-20*k,0,0)
			2,4: return Vector3(-48*k,0,0)
			3,5: return Vector3(-12*k,0,0)
			6,8: return Vector3(-45*k,0,0)
			7,9: return Vector3(85*k,0,0)
	if table.is_empty():
		return Vector3.ZERO
	var q: float = t * (table.size() if a == 1 else table.size()-1)
	var lo := mini(int(floor(q)),table.size()-1)
	var hi := (lo+1)%table.size() if a == 1 else mini(lo+1,table.size()-1)
	var low: Vector3 = table[lo]
	return low.lerp(table[hi],q-floor(q))

func _template(a: int, f: float, i: int) -> Array:
	var t := f / float(COUNTS[a] if loops[a] else maxi(COUNTS[a]-1,1))
	var v := _sample_table(a,t,i)
	var rot := _view_basis(last_dir) * Basis.from_euler(v*PI/180.0) * _view_basis(last_dir).inverse()
	var r := rot.get_euler()*180.0/PI
	var off := Vector3.ZERO
	if i == 0:
		if a == 1:
			off.y = [0.0,-0.5,0.4,1.1,0.0,-0.5,0.4,1.1][int(t*8.0)%8]
		elif a == 2 or a == 3:
			off.y = -2.0*sin(PI*t)
	return [off.x,off.y,off.z,r.x,r.y,r.z]

func _interpolated_keys(source: Dictionary,a: int,f: float,i: int) -> Array:
	var before := -1
	var after := -1
	for k in range(COUNTS[a]):
		if not source.has(_key(a,k,i)):
			continue
		if k <= f: before = k
		if k >= f and after == -1: after = k
	if before == -1 and after == -1: return []
	if loops[a]:
		if before == -1:
			for k in range(COUNTS[a]-1,-1,-1):
				if source.has(_key(a,k,i)):
					before=k-COUNTS[a]; break
		if after == -1:
			for k in range(COUNTS[a]):
				if source.has(_key(a,k,i)):
					after=k+COUNTS[a]; break
	else:
		if before == -1: before = after
		if after == -1: after = before
	var x: Array = source[_key(a,posmod(before,COUNTS[a]),i)]
	var y: Array = source[_key(a,posmod(after,COUNTS[a]),i)]
	if before == after: return x.duplicate()
	var w := (f-before)/float(after-before)
	var pos := Vector3(float(x[0]),float(x[1]),float(x[2])).lerp(Vector3(float(y[0]),float(y[1]),float(y[2])),w)
	var qa := Quaternion.from_euler(Vector3(float(x[3]),float(x[4]),float(x[5]))*PI/180.0)
	var qb := Quaternion.from_euler(Vector3(float(y[3]),float(y[4]),float(y[5]))*PI/180.0)
	var ang := qa.slerp(qb,w).get_euler()*180.0/PI
	return [pos.x,pos.y,pos.z,ang.x,ang.y,ang.z]

func _value_at(a: int,f: float,i: int) -> Array:
	var custom := _interpolated_keys(custom_keys,a,f,i)
	if not custom.is_empty(): return custom
	var v := _template(a,f,i)
	var old := _interpolated_keys(edits,a,f,i)
	if not old.is_empty():
		for j in range(6): v[j] += float(old[j])
	return v

func _build_clip_player() -> void:
	if clip_player != null:
		clip_player.free()
	clip_player = AnimationPlayer.new()
	clip_player.name = "MotionPlayer"
	rig.add_child(clip_player)
	clip_player.root_node = NodePath("..")
	var lib := AnimationLibrary.new()
	for a in range(ACTS.size()):
		var clip := Animation.new()
		clip.length = float(COUNTS[a])/float(FPS[a])
		clip.loop_mode = Animation.LOOP_LINEAR if loops[a] else Animation.LOOP_NONE
		for i in range(PARTS.size()):
			var rtrack := clip.add_track(Animation.TYPE_ROTATION_3D)
			var ptrack := clip.add_track(Animation.TYPE_POSITION_3D)
			clip.track_set_path(rtrack,NodePath(".:"+PARTS[i]))
			clip.track_set_path(ptrack,NodePath(".:"+PARTS[i]))
			for f in range(COUNTS[a]):
				var v := _value_at(a,f,i)
				clip.rotation_track_insert_key(rtrack,float(f)/float(FPS[a]),Quaternion.from_euler(Vector3(v[3],v[4],v[5])*PI/180.0))
				clip.position_track_insert_key(ptrack,float(f)/float(FPS[a]),rig.get_bone_rest(i).origin+Vector3(v[0],v[1],v[2]))
		lib.add_animation(ACTS[a],clip)
	clip_player.add_animation_library("",lib)

func _pose(a: int, f: float) -> void:
	_apply_assembly()
	pose_values.clear()
	var resting := assembly_mode.button_pressed and not exporting
	for i in range(PARTS.size()):
		var v: Array = [0.0,0.0,0.0,0.0,0.0,0.0] if resting else _value_at(a,f,i)
		pose_values.append(v)
		rig.set_bone_pose_position(i,rig.get_bone_rest(i).origin+Vector3(v[0],v[1],v[2]))
		rig.set_bone_pose_rotation(i,Quaternion.from_euler(Vector3(v[3],v[4],v[5])*PI/180.0))
	rig.force_update_all_bone_transforms()
	for i in range(sprites.size()):
		attachments[i].transform = rig.get_bone_global_pose(i)
		var sp := sprites[i]
		if not resting:
			# Visual-only compensation: 3D joint positions remain untouched.
			# Project bone up axis onto export plane; prevent edge-on sprites.
			var b := attachments[i].global_transform.basis.orthonormalized()
			var axis := Vector2(b.y.x,b.y.y)
			var roll := atan2(-axis.x,axis.y) if axis.length_squared()>0.0001 else 0.0
			var e := _assembly_value(i)
			var visual_basis := Basis(Vector3(0,0,1),roll)*Basis.from_euler(Vector3(e[3],e[4],e[5])*PI/180.0)
			sp.basis = b.inverse()*visual_basis*float(e[6])
			# Keep the existing anchor at rest, rotate its lever in 3D.
	if debug_toggle.button_pressed or skeleton_only.button_pressed or not assembly_mode.button_pressed:
		var mesh := ImmediateMesh.new()
		if debug_material == null:
			debug_material = StandardMaterial3D.new()
			debug_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			debug_material.albedo_color = Color("edc76b")
			debug_material.no_depth_test = true
		mesh.surface_begin(Mesh.PRIMITIVE_LINES,debug_material)
		for i in range(PARTS.size()):
			var pt := rig.get_bone_global_pose(i).origin
			if PARENTS[i]>=0:
				mesh.surface_add_vertex(rig.get_bone_global_pose(PARENTS[i]).origin)
				mesh.surface_add_vertex(pt)
			for axis in [Vector3.RIGHT,Vector3.UP,Vector3.BACK]:
				mesh.surface_add_vertex(pt-axis*0.35)
				mesh.surface_add_vertex(pt+axis*0.35)
		mesh.surface_end()
		debug_lines.mesh = mesh
	debug_lines.visible = debug_toggle.button_pressed or skeleton_only.button_pressed or not assembly_mode.button_pressed
	_update_pixel_render()
	if joint_overlay != null:
		joint_overlay.queue_redraw()

func _key(a: int,f: int,i: int) -> String:
	return "%d/%d/%d/%d" % [last_dir,a,f,i]
func _option(label: String, items: Array) -> OptionButton:
	var l := Label.new()
	l.text = label
	controls.add_child(l)
	var o := OptionButton.new()
	for item in items:
		o.add_item(str(item))
	controls.add_child(o)
	return o
func _button(label: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = label
	controls.add_child(b)
	b.pressed.connect(cb)
func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color("252b29")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.add_theme_constant_override("separation",16)
	add_child(row)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.x = 320
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	row.add_child(scroll)
	controls = VBoxContainer.new()
	controls.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(controls)
	var sec1 := Label.new()
	sec1.text = "=== Cấu hình ==="
	controls.add_child(sec1)
	dir = _option("Hướng",DIRS)
	act = _option("Animation",ACTS)
	part = _option("Xương / bộ phận",PARTS)
	var asset_title := Label.new()
	asset_title.text = "ASSET • bộ phận / hướng đang chọn"
	asset_title.modulate = Color("8ed3b2")
	controls.add_child(asset_title)
	asset_thumbnail = TextureRect.new()
	asset_thumbnail.custom_minimum_size = Vector2(0,80)
	asset_thumbnail.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	asset_thumbnail.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	asset_thumbnail.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	controls.add_child(asset_thumbnail)
	asset_label = Label.new()
	asset_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	controls.add_child(asset_label)
	_button("Chọn asset PNG...", _choose_asset)
	_button("Khôi phục asset gốc", _reset_asset)
	asset_dialog = FileDialog.new()
	asset_dialog.access = FileDialog.ACCESS_FILESYSTEM
	asset_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	asset_dialog.filters = PackedStringArray(["*.png ; PNG sprite"])
	add_child(asset_dialog)
	asset_dialog.file_selected.connect(_replace_asset)
	assembly_mode = CheckButton.new()
	assembly_mode.text = "Ráp khớp nhân vật (mọi animation)"
	assembly_mode.button_pressed = true
	controls.add_child(assembly_mode)
	assembly_mode.toggled.connect(func(v):
		if v:
			play.set_pressed_no_signal(false)
		_sync()
	)
	play = CheckButton.new()
	play.text = "Phát animation"
	controls.add_child(play)
	play.toggled.connect(func(v):
		if v:
			assembly_mode.set_pressed_no_signal(false)
			elapsed = float(frame.value) / float(FPS[act.selected])
			if not loops[act.selected] and frame.value>=COUNTS[act.selected]-1:
				elapsed=0.0
				frame.set_value_no_signal(0)
		_sync()
	)
	frame = SpinBox.new()
	frame.max_value = 3
	frame.step = 1
	controls.add_child(frame)
	var sec2 := Label.new()
	sec2.text = "=== Chỉnh bộ phận đã chọn ==="
	controls.add_child(sec2)
	for label in ["X (pixel)","Y (pixel)","Z (depth)","Rotation X","Rotation Y","Rotation Z"]:
		var l := Label.new()
		l.text = label
		controls.add_child(l)
		var sp := SpinBox.new()
		sp.min_value = -180
		sp.max_value = 180
		sp.step = 0.1
		controls.add_child(sp)
		sliders.append(sp)
		sp.value_changed.connect(_edit)
	var scale_label := Label.new()
	scale_label.text = "Scale sprite (chế độ ráp)"
	controls.add_child(scale_label)
	assembly_scale = SpinBox.new()
	assembly_scale.min_value = 0.1
	assembly_scale.max_value = 5.0
	assembly_scale.step = 0.05
	assembly_scale.value = 1.0
	controls.add_child(assembly_scale)
	assembly_scale.value_changed.connect(_edit)
	_button("Reset bộ phận đang chọn",_clear_edit)
	_button("Lưu ráp nhân vật + keyframe",_save_edits)
	_button("Xuất 4 hướng / tất cả animation",_export)
	debug_toggle = CheckButton.new()
	debug_toggle.text = "Hiện xương (preview 3D)"
	debug_toggle.button_pressed = false
	controls.add_child(debug_toggle)
	status = Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.text = "Phase 05 • Rig XYZ / keyframe / sprite projection"
	controls.add_child(status)
	var views := VBoxContainer.new()
	views.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(views)
	var label := Label.new()
	label.text = "Ráp: kéo sprite • Animation: kéo chấm khớp • Phải: xoay • Cuộn: zoom"
	views.add_child(label)
	var toolbar := HBoxContainer.new()
	views.add_child(toolbar)
	var save_top := Button.new()
	save_top.text = "Lưu tất cả (Ctrl+S)"
	toolbar.add_child(save_top)
	save_indicator = Label.new()
	save_indicator.text = "Đã nạp"
	toolbar.add_child(save_indicator)
	save_top.pressed.connect(_save_edits)
	var reset := Button.new()
	reset.text = "Reset camera"
	toolbar.add_child(reset)
	reset.pressed.connect(func(): yaw = 0.0; pitch = 0.0; view_size = 32.0; pan = Vector3.ZERO; _update_camera())
	skeleton_only = CheckButton.new()
	skeleton_only.text = "Chỉ xương 3D"
	toolbar.add_child(skeleton_only)
	skeleton_only.toggled.connect(func(v): large_cam.cull_mask = 2 if v else 3)
	var axis_view := OptionButton.new()
	for label_text in ["Camera tự do","Front","Side","Top"]: axis_view.add_item(label_text)
	toolbar.add_child(axis_view)
	axis_view.item_selected.connect(func(i):
		if i==0: return
		yaw=90.0 if i==2 else 0.0
		pitch=89.0 if i==3 else 0.0
		_update_camera()
	)
	var front := Button.new()
	front.text = "Xoay 90°"
	toolbar.add_child(front)
	front.pressed.connect(func(): yaw += 90.0; _update_camera())
	view_tabs = TabContainer.new()
	view_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	views.add_child(view_tabs)
	large_preview = TextureRect.new()
	large_preview.name = "Preview 3D"
	large_preview.texture = large_view.get_texture()
	large_preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	large_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	large_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	large_preview.mouse_filter = Control.MOUSE_FILTER_STOP
	view_tabs.add_child(large_preview)
	large_preview.gui_input.connect(_orbit_input)
	joint_overlay = Control.new()
	joint_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	large_preview.add_child(joint_overlay)
	joint_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	joint_overlay.draw.connect(_draw_joints)
	preview = TextureRect.new()
	preview.name = "Pixel 2D (64x64)"
	pixel_texture = ImageTexture.create_from_image(Image.create(vp.size.x,vp.size.y,false,Image.FORMAT_RGBA8))
	preview.texture = pixel_texture
	preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	view_tabs.add_child(preview)
	var pixel_bar := HBoxContainer.new()
	views.add_child(pixel_bar)
	pixel_snap = CheckButton.new()
	pixel_snap.text = "Pixel grid snap"
	pixel_snap.button_pressed = true
	pixel_bar.add_child(pixel_snap)
	var pixel_res := OptionButton.new()
	for n in [64,128,256]: pixel_res.add_item(str(n),n)
	pixel_bar.add_child(pixel_res)
	pixel_res.item_selected.connect(func(i):
		if exporting: return
		var n := pixel_res.get_item_id(i)
		vp.size = Vector2i(n,n)
		preview.name = "Pixel 2D (%dx%d)" % [n,n]
	)
	var motion_bar := HBoxContainer.new()
	views.add_child(motion_bar)
	var play_btn := Button.new()
	play_btn.text = "▶ / II"
	motion_bar.add_child(play_btn)
	play_btn.pressed.connect(func(): play.button_pressed = not play.button_pressed)
	drag_tool = OptionButton.new()
	for mode in ["Move XYZ", "Rotate XYZ", "IK tay/chân"]: drag_tool.add_item(mode)
	motion_bar.add_child(drag_tool)
	drag_tool.tooltip_text = "Giữ Alt: kéo trục X / Y / Z để chỉ di chuyển khớp trên một trục."
	var key_btn := Button.new()
	key_btn.text = "+ Key"
	motion_bar.add_child(key_btn)
	key_btn.pressed.connect(_insert_key)
	var del_btn := Button.new()
	del_btn.text = "− Key"
	motion_bar.add_child(del_btn)
	del_btn.pressed.connect(_delete_key)
	var copy_btn := Button.new()
	copy_btn.text = "Copy"
	motion_bar.add_child(copy_btn)
	copy_btn.pressed.connect(func(): copied_key = _value_at(act.selected,int(frame.value),part.selected))
	var paste_btn := Button.new()
	paste_btn.text = "Paste"
	motion_bar.add_child(paste_btn)
	paste_btn.pressed.connect(_paste_key)
	time_label = Label.new()
	motion_bar.add_child(time_label)
	timeline = HSlider.new()
	timeline.step = 1
	timeline.max_value = 3
	views.add_child(timeline)
	timeline.value_changed.connect(func(v):
		play.set_pressed_no_signal(false)
		assembly_mode.set_pressed_no_signal(false)
		frame.set_value_no_signal(v)
		_sync()
	)
	var keys_scroll := ScrollContainer.new()
	keys_scroll.custom_minimum_size.y = 42
	keys_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	views.add_child(keys_scroll)
	timeline_buttons = HBoxContainer.new()
	keys_scroll.add_child(timeline_buttons)
	var clip_bar := HBoxContainer.new()
	views.add_child(clip_bar)
	clip_name = LineEdit.new()
	clip_name.placeholder_text = "Tên animation mới"
	clip_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clip_bar.add_child(clip_name)
	var add_clip := Button.new()
	add_clip.text = "+ Clip"
	clip_bar.add_child(add_clip)
	add_clip.pressed.connect(_add_clip)
	var rename_clip := Button.new()
	rename_clip.text = "Đổi tên"
	clip_bar.add_child(rename_clip)
	rename_clip.pressed.connect(_rename_clip)
	var remove_clip := Button.new()
	remove_clip.text = "Xóa clip mới"
	clip_bar.add_child(remove_clip)
	remove_clip.pressed.connect(_remove_clip)
	var settings_bar := HBoxContainer.new()
	views.add_child(settings_bar)
	var fps_label := Label.new()
	fps_label.text = "FPS"
	settings_bar.add_child(fps_label)
	clip_fps = SpinBox.new()
	clip_fps.min_value = 1
	clip_fps.max_value = 60
	settings_bar.add_child(clip_fps)
	clip_fps.value_changed.connect(_clip_settings)
	var count_label := Label.new()
	count_label.text = "Frames"
	settings_bar.add_child(count_label)
	clip_count = SpinBox.new()
	clip_count.min_value = 2
	clip_count.max_value = 64
	settings_bar.add_child(clip_count)
	clip_count.value_changed.connect(_clip_settings)
	clip_loop = CheckButton.new()
	clip_loop.text = "Loop"
	settings_bar.add_child(clip_loop)
	clip_loop.toggled.connect(func(_v): _clip_settings(0))
	var bake := Button.new()
	bake.text = "Lưu AnimationLibrary"
	settings_bar.add_child(bake)
	bake.pressed.connect(_bake_library)
	_update_camera()
	dir.item_selected.connect(func(i):
		if not exporting: _layout(i); _sync()
	)
	act.item_selected.connect(func(i):
		frame.set_block_signals(true)
		frame.max_value = COUNTS[i]-1
		frame.set_block_signals(false)
		frame.set_value_no_signal(0)
		elapsed = 0.0
		assembly_mode.set_pressed_no_signal(false)
		play.set_pressed_no_signal(true)
		_sync()
	)
	part.item_selected.connect(func(_i): _sync())
	frame.value_changed.connect(func(_v): _sync())
func _sync() -> void:
	if updating or exporting: return
	_refresh_part_labels()
	_refresh_asset_ui()
	updating = true
	var e: Array = _assembly_value(part.selected) if assembly_mode.button_pressed else _value_at(act.selected,int(frame.value),part.selected)
	assembly_scale.editable = assembly_mode.button_pressed
	assembly_scale.set_value_no_signal(float(e[6]) if e.size() > 6 else 1.0)
	for i in range(6):
		sliders[i].set_value_no_signal(e[i])
	updating = false
	_refresh_timeline()
func _edit(_v: float) -> void:
	if updating or exporting:
		return
	play.button_pressed = false
	var e := []
	for s in sliders:
		e.append(s.value)
	if assembly_mode.button_pressed:
		e.append(assembly_scale.value)
		assembly[_assembly_key(part.selected)] = e
	else:
		custom_keys[_key(act.selected,int(frame.value),part.selected)] = e
	_refresh_timeline()
func _clear_edit() -> void:
	if exporting: return
	if assembly_mode.button_pressed:
		assembly.erase(_assembly_key(part.selected))
	else:
		custom_keys.erase(_key(act.selected,int(frame.value),part.selected))
	_refresh_timeline()
	_sync()
func _input(_event: InputEvent) -> void:
	if exporting: get_viewport().set_input_as_handled()

func _shortcut_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.ctrl_pressed and event.keycode == KEY_S and not exporting:
		_save_edits()
		get_viewport().set_input_as_handled()

func _save_edits() -> void:
	if exporting: return
	var ok := _save_json("user://phase04_assembly.json",assembly)
	ok = _save_json(new_keys_path,custom_keys) and ok
	ok = _save_json(clip_config,{"names":ACTS,"counts":COUNTS,"fps":FPS,"loops":loops}) and ok
	status.text = "Đã lưu bố cục, asset, keyframe" if ok else "Lỗi lưu dữ liệu, kiểm tra user://"
	if ok:
		saved_signature = _data_signature()
		pending_signature = saved_signature
		save_indicator.text = "Đã lưu"
	else:
		save_indicator.text = "Lỗi lưu"
func _load_edits() -> void:
	if FileAccess.file_exists("user://phase04_assembly.json"):
		var saved = JSON.parse_string(FileAccess.get_file_as_string("user://phase04_assembly.json"))
		if saved is Dictionary:
			assembly = saved
	if FileAccess.file_exists("user://phase04_keyframes.json"):
		var data = JSON.parse_string(FileAccess.get_file_as_string("user://phase04_keyframes.json"))
		if data is Dictionary:
			edits = data
func _update_camera() -> void:
	var y := deg_to_rad(yaw)
	var p := deg_to_rad(pitch)
	var target := Vector3(0,-2,0) + pan
	large_cam.position = target + Vector3(sin(y)*cos(p),sin(p),cos(y)*cos(p))*100.0
	large_cam.look_at(target)
	large_cam.size = view_size

func _view_point(pos: Vector2) -> Vector2:
	var side := minf(large_preview.size.x,large_preview.size.y)
	var origin := (large_preview.size-Vector2.ONE*side)*0.5
	return (pos-origin)*640.0/maxf(side,1.0)

func _ray_hit(pos: Vector2):
	var q := _view_point(pos)
	return drag_plane.intersects_ray(large_cam.project_ray_origin(q),large_cam.project_ray_normal(q))

func _pick_part(pos: Vector2) -> int:
	var q := _view_point(pos)
	if skeleton_only.button_pressed or not assembly_mode.button_pressed:
		var nearest_distance := 14.0
		var idx := -1
		for i in range(PARTS.size()):
			var distance := _joint_screen(i).distance_to(pos)
			if not large_cam.is_position_behind(rig.get_bone_global_pose(i).origin) and distance<nearest_distance:
				nearest_distance=distance
				idx=i
		return idx
	var ray_o := large_cam.project_ray_origin(q)
	var ray_d := large_cam.project_ray_normal(q)
	var best := INF
	var result := -1
	for i in range(sprites.size()):
		var sp := sprites[i]
		if sp.texture == null:
			continue
		var normal := sp.global_transform.basis.z.normalized()
		var hit = Plane(normal,sp.global_position).intersects_ray(ray_o,ray_d)
		if hit == null:
			continue
		var local: Vector3 = sp.to_local(hit)
		var sz := sp.texture.get_size()
		var pixel := Vector2(local.x,-local.y)+sz*0.5
		if not Rect2(Vector2.ZERO,sz).has_point(pixel):
			continue
		var im := sp.texture.get_image()
		if im.get_pixelv(Vector2i(pixel)).a < 0.1:
			continue
		var dist := ray_o.distance_to(hit)
		if dist < best:
			best = dist
			result = i
	return result

func _axis_vector(i: int) -> Vector2:
	var pos := rig.get_bone_global_pose(part.selected).origin
	var side := minf(large_preview.size.x,large_preview.size.y)
	return (large_cam.unproject_position(pos + MOVE_AXES[i]) - large_cam.unproject_position(pos))*side/640.0

func _axis_display(i: int) -> Vector2:
	var v := _axis_vector(i)
	# End-on axes have no screen projection: use a diagonal depth handle.
	if v.length() < 0.2:
		return Vector2(1,-1).normalized()*62.0
	return v.normalized()*62.0

func _pick_axis(pos: Vector2) -> int:
	var center := _joint_screen(part.selected)
	var best := 11.0
	var result := -1
	for i in range(3):
		var v := _axis_display(i)
		var t := clampf((pos-center).dot(v)/v.length_squared(),0.28,1.0)
		var distance := pos.distance_to(center+v*t)
		if distance < best:
			best = distance
			result = i
	return result

func _begin_axis_drag(i: int, pos: Vector2) -> void:
	play.set_pressed_no_signal(false)
	_pose(act.selected,int(frame.value))
	axis_drag = i
	selected_drag = true
	drag_joint = part.selected
	axis_origin = pos
	axis_screen = _axis_vector(i)
	if axis_screen.length() < 0.2:
		axis_screen = _axis_display(i).normalized()*minf(large_preview.size.x,large_preview.size.y)/view_size
	axis_parent = Basis.IDENTITY if PARENTS[drag_joint]<0 else rig.get_bone_global_pose(PARENTS[drag_joint]).basis
	axis_start_value = (_assembly_value(drag_joint) if assembly_mode.button_pressed else _value_at(act.selected,int(frame.value),drag_joint)).duplicate()

func _move_axis(pos: Vector2) -> void:
	var amount := (pos-axis_origin).dot(axis_screen)/maxf(axis_screen.length_squared(),0.0001)
	var delta: Vector3 = axis_parent.inverse()*(MOVE_AXES[axis_drag]*amount)
	var e := axis_start_value.duplicate()
	e[0] += delta.x
	e[1] += delta.y
	e[2] += delta.z
	if assembly_mode.button_pressed:
		assembly[_assembly_key(drag_joint)] = e
	else:
		custom_keys[_key(act.selected,int(frame.value),drag_joint)] = e
	_sync()
	_pose(act.selected,int(frame.value))

func _orbit_input(event: InputEvent) -> void:
	if exporting:
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			view_size = clampf(view_size*0.85,8.0,100.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			view_size = clampf(view_size/0.85,8.0,100.0)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			selected_drag = false
			axis_drag = -1
			if event.pressed and event.alt_pressed:
				var chosen := _pick_axis(event.position)
				if chosen >= 0:
					_begin_axis_drag(chosen,event.position)
				large_preview.accept_event()
				return
			if event.pressed:
				play.set_pressed_no_signal(false)
				_pose(act.selected,int(frame.value))
				var picked := _pick_part(event.position)
				if picked >= 0:
					part.select(picked)
					_sync()
					play.button_pressed = false
					drag_plane = Plane(large_cam.global_transform.basis.z.normalized(),rig.get_bone_global_pose(picked).origin)
					var hit = _ray_hit(event.position)
					if hit != null:
						drag_last = hit
						selected_drag = true
						drag_joint = picked
						drag_start = hit
						drag_mouse = event.position
						drag_initial = _value_at(act.selected,int(frame.value),picked)
		_update_camera()
		large_preview.accept_event()
	elif event is InputEventMouseMotion:
		if event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			yaw -= event.relative.x*0.45
			pitch = clampf(pitch+event.relative.y*0.45,-80.0,80.0)
			_update_camera()
		elif event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
			var factor := view_size/maxf(1.0,minf(large_preview.size.x,large_preview.size.y))
			pan += (-large_cam.global_transform.basis.x*event.relative.x+large_cam.global_transform.basis.y*event.relative.y)*factor
			_update_camera()
		elif selected_drag and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			if axis_drag >= 0:
				_move_axis(event.position)
				large_preview.accept_event()
				return
			if event.alt_pressed:
				selected_drag = false
				large_preview.accept_event()
				return
			var hit = _ray_hit(event.position)
			if hit != null:
				var idx := drag_joint
				var parent_basis := Basis.IDENTITY if PARENTS[idx]<0 else rig.get_bone_global_pose(PARENTS[idx]).basis
				var move_delta: Vector3 = parent_basis.inverse()*(hit-drag_last)
				if assembly_mode.button_pressed:
					var e := _assembly_value(idx)
					e[0]+=move_delta.x
					e[1]+=move_delta.y
					e[2]+=move_delta.z
					assembly[_assembly_key(idx)] = e
				elif drag_tool.selected == 2 and idx in [3,5,7,9]:
					_solve_ik(idx,_limb_tip(idx)+hit-drag_last)
				else:
					var e := drag_initial.duplicate()
					if drag_tool.selected == 1:
						var mouse_delta: Vector2 = event.position-drag_mouse
						var axis_y := parent_basis.inverse()*large_cam.global_transform.basis.y
						var axis_x := parent_basis.inverse()*large_cam.global_transform.basis.x
						var initial := Quaternion.from_euler(Vector3(e[3],e[4],e[5])*PI/180.0)
						var q := Quaternion(axis_y.normalized(),mouse_delta.x*0.012)*Quaternion(axis_x.normalized(),mouse_delta.y*0.012)*initial
						var r := q.get_euler()*180.0/PI
						e[3]=r.x; e[4]=r.y; e[5]=r.z
					else:
						var m: Vector3 = parent_basis.inverse()*(hit-drag_start)
						e[0]+=m.x; e[1]+=m.y; e[2]+=m.z
					custom_keys[_key(act.selected,int(frame.value),idx)] = e
				drag_last = hit
				_sync()
				_pose(act.selected,int(frame.value))
		large_preview.accept_event()


func _process(delta: float) -> void:
	if exporting or act == null: return
	_autosave_tick(delta)
	if play.button_pressed:
		if assembly_mode.button_pressed:
			assembly_mode.set_pressed_no_signal(false)
		elapsed += delta
		var a := act.selected
		var f: float = elapsed*float(FPS[a])
		if loops[a]: f = fposmod(f,float(COUNTS[a]))
		elif f>=COUNTS[a]-1:
			f = COUNTS[a]-1
			play.set_pressed_no_signal(false)
		frame.set_value_no_signal(floor(f))
		_pose(a,f)
		if last_frame != int(frame.value):
			last_frame=int(frame.value)
			_sync()
		_update_time()
	else:
		_pose(act.selected,int(frame.value))
		_update_time()

func _export() -> void:
	if exporting:
		return
	exporting = true
	var old_d := dir.selected
	play.set_pressed_no_signal(false)
	var folder := "user://phase04_export/"+str(Time.get_ticks_msec())
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	var frames := SpriteFrames.new()
	frames.remove_animation("default")
	var failed := false
	for a in range(ACTS.size()):
		var n := vp.size.x
		var sheet := Image.create(COUNTS[a]*n,4*n,false,Image.FORMAT_RGBA8)
		for d in range(4):
			_layout(d)
			var name_key: String = ACTS[a]+"_"+DIRS[d]
			frames.add_animation(name_key)
			frames.set_animation_speed(name_key,FPS[a])
			frames.set_animation_loop(name_key,loops[a])
			for f in range(COUNTS[a]):
				_pose(a,f)
				await get_tree().process_frame
				var im := _composite_image(n)
				if im == null or im.is_empty():
					failed = true
					break
				sheet.blit_rect(im,Rect2i(0,0,n,n),Vector2i(f*n,d*n))
				frames.add_frame(name_key,ImageTexture.create_from_image(im))
			if failed:
				break
		if failed or sheet.save_png(folder+"/"+ACTS[a]+".png") != OK:
			failed = true
			break
	if not failed:
		failed = ResourceSaver.save(frames,folder+"/character_frames.res") != OK
	_layout(old_d)
	exporting = false
	_sync()
	status.text = "Xuất lỗi" if failed else "Đã xuất: "+ProjectSettings.globalize_path(folder)
	if not failed:
		OS.shell_open(ProjectSettings.globalize_path(folder))


func _load_cropped_image(path: String) -> Image:
	var image := Image.new()
	if image.load(path) != OK or image.is_empty():
		return null
	image.convert(Image.FORMAT_RGBA8)
	var rect := image.get_used_rect()
	if not rect.has_area():
		return null
	return image.get_region(rect)

func _composite_image(size: int) -> Image:
	var image := Image.create(size,size,false,Image.FORMAT_RGBA8)
	image.fill(Color(0,0,0,0))
	var scale := float(size) / 64.0
	var center := Vector2(float(size) * 0.5, float(size) * 0.5)
	var draw_list: Array = []
	for i in range(sprites.size()):
		var src := sprites[i]
		if src.texture == null or not src.visible:
			continue
		var key: String = str(PARTS[i]) + "/" + str(DIRS[last_dir])
		var part_image: Image = pixel_images.get(key)
		if part_image == null:
			continue
		draw_list.append({"index":i, "z":src.global_transform.origin.z, "img":part_image})
	draw_list.sort_custom(func(a,b): return float(a["z"]) < float(b["z"]))
	for item in draw_list:
		var i: int = int(item["index"])
		var src := sprites[i]
		var part_image: Image = item["img"]
		var w := part_image.get_width()
		var h := part_image.get_height()
		var anchor_px := Vector2(float(w) * 0.5, float(h) * 0.5)
		var tr := src.global_transform
		var basis: Basis = tr.basis
		var ux := Vector2(basis.x.x, -basis.x.y) * scale
		var uy := Vector2(basis.y.x, -basis.y.y) * scale
		var origin2 := center + Vector2(tr.origin.x, -tr.origin.y) * scale
		if pixel_snap != null and pixel_snap.button_pressed:
			var corner: Vector2 = origin2 - ux * anchor_px.x + uy * anchor_px.y
			origin2 += corner.round() - corner
		var det := ux.x * uy.y - ux.y * uy.x
		if absf(det) < 0.000001:
			continue
		var corners := [
			origin2 + ux * (0.0 - anchor_px.x) + uy * (anchor_px.y - 0.0),
			origin2 + ux * (float(w) - anchor_px.x) + uy * (anchor_px.y - 0.0),
			origin2 + ux * (0.0 - anchor_px.x) + uy * (anchor_px.y - float(h)),
			origin2 + ux * (float(w) - anchor_px.x) + uy * (anchor_px.y - float(h))
		]
		var min_x := size - 1
		var min_y := size - 1
		var max_x := 0
		var max_y := 0
		for c in corners:
			min_x = mini(min_x, int(floor(c.x)) - 1)
			min_y = mini(min_y, int(floor(c.y)) - 1)
			max_x = maxi(max_x, int(ceil(c.x)) + 1)
			max_y = maxi(max_y, int(ceil(c.y)) + 1)
		min_x = clampi(min_x, 0, size - 1)
		min_y = clampi(min_y, 0, size - 1)
		max_x = clampi(max_x, 0, size - 1)
		max_y = clampi(max_y, 0, size - 1)
		for y in range(min_y, max_y + 1):
			for x in range(min_x, max_x + 1):
				var p := Vector2(float(x) + 0.5, float(y) + 0.5) - origin2
				var lx := (p.x * uy.y - p.y * uy.x) / det
				var ly := (-p.x * ux.y + p.y * ux.x) / det
				var src_x := int(floor(lx + anchor_px.x))
				var src_y := int(floor(anchor_px.y - ly))
				if src_x < 0 or src_y < 0 or src_x >= w or src_y >= h:
					continue
				var col := part_image.get_pixel(src_x, src_y)
				if col.a <= 0.0:
					continue
				image.set_pixel(x, y, col)
	return image

func _present_composited_image(image: Image) -> void:
	if image == null or image.is_empty():
		return
	if pixel_texture == null or pixel_texture.get_width() != image.get_width() or pixel_texture.get_height() != image.get_height():
		pixel_texture = ImageTexture.create_from_image(image)
		if preview != null:
			preview.texture = pixel_texture
	else:
		pixel_texture.update(image)

func _asset_texture(path: String) -> Texture2D:
	var img := _load_cropped_image(path)
	return ImageTexture.create_from_image(img) if img != null else null

func _current_asset_key() -> String:
	return PARTS[part.selected] + "/" + DIRS[dir.selected]

func _refresh_asset_ui() -> void:
	if asset_thumbnail == null or part == null or dir == null:
		return
	var key := _current_asset_key()
	asset_thumbnail.texture = textures.get(key)
	asset_label.text = _anatomical_label(part.selected) + " • " + key + ".png • " + ("Asset thay thế" if FileAccess.file_exists(ASSET_DIR + key + ".png") else "Asset gốc")

func _choose_asset() -> void:
	if exporting:
		return
	asset_target = _current_asset_key()
	asset_dialog.popup_centered_ratio(0.75)

func _replace_asset(path: String) -> void:
	if exporting or not original_textures.has(asset_target):
		return
	var img := _load_cropped_image(path)
	if img == null:
		status.text = "PNG không hợp lệ hoặc hoàn toàn trong suốt."
		return
	var tex := ImageTexture.create_from_image(img)
	var image := Image.new()
	if image.load(path) != OK:
		return
	var destination := ASSET_DIR + asset_target + ".png"
	var err := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(destination.get_base_dir()))
	if err != OK or image.save_png(destination) != OK:
		status.text = "Không lưu được asset thay thế."
		return
	textures[asset_target] = tex
	pixel_images[asset_target] = img
	_layout(dir.selected)
	_sync()
	status.text = "Đã thay và lưu asset: " + asset_target

func _reset_asset() -> void:
	if exporting:
		return
	var key := _current_asset_key()
	var path := ASSET_DIR + key + ".png"
	if FileAccess.file_exists(path):
		if DirAccess.remove_absolute(ProjectSettings.globalize_path(path)) != OK:
			status.text = "Không xóa được asset thay thế."
			return
	textures[key] = original_textures.get(key)
	pixel_images[key] = original_pixel_images.get(key)
	_layout(dir.selected)
	_sync()
	status.text = "Đã khôi phục asset gốc: " + key

func _save_json(path: String,data) -> bool:
	var temp := path + ".tmp"
	var file := FileAccess.open(temp,FileAccess.WRITE)
	if file == null: return false
	file.store_string(JSON.stringify(data))
	file.flush()
	var err := file.get_error()
	file.close()
	if err != OK: return false
	if FileAccess.file_exists(path):
		if DirAccess.copy_absolute(ProjectSettings.globalize_path(path),ProjectSettings.globalize_path(path+".last.bak")) != OK:
			return false
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(temp),ProjectSettings.globalize_path(path)) == OK

func _load_phase05() -> void:
	for path in ["user://phase04_assembly.json","user://phase04_keyframes.json"]:
		if FileAccess.file_exists(path) and not FileAccess.file_exists(path+".pre05.bak"):
			DirAccess.copy_absolute(ProjectSettings.globalize_path(path),ProjectSettings.globalize_path(path+".pre05.bak"))
	if FileAccess.file_exists(new_keys_path):
		var data = JSON.parse_string(FileAccess.get_file_as_string(new_keys_path))
		if data is Dictionary: custom_keys = data
	if FileAccess.file_exists(clip_config):
		var c = JSON.parse_string(FileAccess.get_file_as_string(clip_config))
		if c is Dictionary and c.has_all(["names","counts","fps","loops"]):
			if c.names is Array and c.names.size()>=4 and c.counts.size()==c.names.size() and c.fps.size()==c.names.size() and c.loops.size()==c.names.size():
				ACTS=c.names; COUNTS=c.counts; FPS=c.fps; loops=c.loops
				for i in range(ACTS.size()):
					COUNTS[i]=clampi(int(COUNTS[i]),2,64)
					FPS[i]=clampi(int(FPS[i]),1,60)

func _update_time() -> void:
	if timeline==null: return
	timeline.set_value_no_signal(frame.value)
	time_label.text = "%02d / %02d" % [int(frame.value)+1,int(COUNTS[act.selected])]

func _refresh_timeline() -> void:
	if timeline_buttons==null: return
	var a := act.selected
	var i := part.selected
	var prior := updating
	updating = true
	frame.set_block_signals(true)
	frame.max_value = COUNTS[a]-1
	frame.set_block_signals(false)
	timeline.set_block_signals(true)
	timeline.max_value = COUNTS[a]-1
	timeline.set_block_signals(false)
	clip_fps.set_value_no_signal(FPS[a])
	clip_count.set_value_no_signal(COUNTS[a])
	clip_loop.set_pressed_no_signal(loops[a])
	for child in timeline_buttons.get_children():
		timeline_buttons.remove_child(child)
		child.queue_free()
	for f in range(COUNTS[a]):
		var b := Button.new()
		var has_key := custom_keys.has(_key(a,f,i)) or edits.has(_key(a,f,i))
		b.text = ("◆ " if has_key else "· ")+str(f+1)
		b.toggle_mode = true
		b.button_pressed = f==int(frame.value)
		b.pressed.connect(_goto_frame.bind(f))
		timeline_buttons.add_child(b)
	updating = prior
	_update_time()

func _goto_frame(f: int) -> void:
	if exporting: return
	play.set_pressed_no_signal(false)
	assembly_mode.set_pressed_no_signal(false)
	frame.set_value_no_signal(f)
	_sync()

func _insert_key() -> void:
	if exporting: return
	play.set_pressed_no_signal(false)
	assembly_mode.set_pressed_no_signal(false)
	custom_keys[_key(act.selected,int(frame.value),part.selected)] = _value_at(act.selected,int(frame.value),part.selected)
	_sync()

func _delete_key() -> void:
	if exporting: return
	custom_keys.erase(_key(act.selected,int(frame.value),part.selected))
	# Legacy keys remain intact; deletion only affects Phase 05 keys.
	_sync()

func _paste_key() -> void:
	if exporting or copied_key.is_empty(): return
	play.set_pressed_no_signal(false)
	assembly_mode.set_pressed_no_signal(false)
	custom_keys[_key(act.selected,int(frame.value),part.selected)] = copied_key.duplicate()
	_sync()

func _clip_settings(_v: float) -> void:
	if updating or exporting or clip_count==null or clip_loop==null: return
	var a := act.selected
	FPS[a]=int(clip_fps.value)
	COUNTS[a]=int(clip_count.value)
	loops[a]=clip_loop.button_pressed
	_sync()

func _valid_name(n: String) -> bool:
	if n.is_empty() or ACTS.has(n): return false
	for c in n:
		if not (str(c).is_valid_identifier() or str(c).is_valid_int()): return false
	return true

func _add_clip() -> void:
	if exporting: return
	var n := clip_name.text.strip_edges()
	if not _valid_name(n): status.text="Tên clip: chữ, số, gạch dưới; không trùng."; return
	ACTS.append(n); COUNTS.append(8); FPS.append(12); loops.append(true)
	act.add_item(n)
	act.select(ACTS.size()-1)
	_goto_frame(0)

func _rename_clip() -> void:
	if exporting or act.selected<4: return
	var n := clip_name.text.strip_edges()
	if not _valid_name(n): return
	ACTS[act.selected]=n
	act.set_item_text(act.selected,n)

func _remove_clip() -> void:
	if exporting or act.selected<4: return
	# Only remove the last custom clip; indices of saved keyframes stay stable.
	var a := act.selected
	if a!=ACTS.size()-1: status.text="Chỉ xóa clip mới cuối danh sách để giữ index key."; return
	for source in [custom_keys]:
		for k in source.keys():
			if str(k).split("/")[1]==str(a): source.erase(k)
	ACTS.pop_back(); COUNTS.pop_back(); FPS.pop_back(); loops.pop_back()
	act.remove_item(a); act.select(0); _goto_frame(0)

func _bake_library() -> void:
	if exporting: return
	_build_clip_player()
	var path: String = "user://phase05_motion_"+DIRS[last_dir]+".tres"
	var err := ResourceSaver.save(clip_player.get_animation_library(""),path)
	status.text = "Đã lưu position + rotation tracks: "+ProjectSettings.globalize_path(path) if err==OK else "Lỗi lưu library"

# Virtual terminal tip gives the existing shoulder/arm or thigh/shin pair
# a second segment without changing the persisted ten-bone hierarchy.
func _limb_tip(i: int) -> Vector3:
	var length := 2.5
	if sprites[i].texture != null:
		length = maxf(1.0,sprites[i].texture.get_height()-1.0)*float(_assembly_value(i)[6])
	return rig.get_bone_global_pose(i)*Vector3(0,-length,0)

func _solve_ik(end_idx: int,target: Vector3) -> void:
	var a := act.selected
	var f := int(frame.value)
	for iteration in range(8):
		for joint in [end_idx,PARENTS[end_idx]]:
			var g := rig.get_bone_global_pose(joint)
			var u := _limb_tip(end_idx)-g.origin
			var v := target-g.origin
			if u.length_squared()<0.00001 or v.length_squared()<0.00001: continue
			var world_q := Quaternion(u.normalized(),v.normalized())
			var parent_q := rig.get_bone_global_pose(PARENTS[joint]).basis.get_rotation_quaternion()
			var local_q := (parent_q.inverse()*world_q*parent_q*rig.get_bone_pose_rotation(joint)).normalized()
			var e := _value_at(a,f,joint)
			var ang := local_q.get_euler()*180.0/PI
			e[3]=ang.x; e[4]=ang.y; e[5]=ang.z
			custom_keys[_key(a,f,joint)] = e
			rig.set_bone_pose_rotation(joint,local_q)
			rig.force_update_all_bone_transforms()
		if _limb_tip(end_idx).distance_to(target)<0.05: break


func _joint_screen(i: int) -> Vector2:
	var side := minf(large_preview.size.x,large_preview.size.y)
	var origin := (large_preview.size-Vector2.ONE*side)*0.5
	return origin + large_cam.unproject_position(rig.get_bone_global_pose(i).origin)*side/640.0

func _draw_joints() -> void:
	if assembly_mode.button_pressed and not debug_toggle.button_pressed and not skeleton_only.button_pressed and not Input.is_key_pressed(KEY_ALT) and axis_drag < 0: return
	for i in range(PARTS.size()):
		if large_cam.is_position_behind(rig.get_bone_global_pose(i).origin): continue
		var pos := _joint_screen(i)
		var selected := i == part.selected
		joint_overlay.draw_circle(pos,7.0 if selected else 5.5,Color("182222"))
		joint_overlay.draw_circle(pos,5.0 if selected else 3.5,Color("69e6ff") if selected else Color("ffd36a"))
		if selected:
			joint_overlay.draw_string(ThemeDB.fallback_font,pos+Vector2(10,-8),_anatomical_label(i),HORIZONTAL_ALIGNMENT_LEFT,-1,13,Color.WHITE)
	if Input.is_key_pressed(KEY_ALT) or axis_drag >= 0:
		var center := _joint_screen(part.selected)
		for i in range(3):
			var tip := center + _axis_display(i)
			var c: Color = Color.WHITE if axis_drag == i else AXIS_COLORS[i]
			joint_overlay.draw_line(center,tip,Color("182222"),7.0,true)
			joint_overlay.draw_line(center,tip,c,3.0,true)
			joint_overlay.draw_circle(tip,6.0,c)
			joint_overlay.draw_string(ThemeDB.fallback_font,tip+Vector2(8,-5),["X","Y","Z"][i],HORIZONTAL_ALIGNMENT_LEFT,-1,15,c)

func _update_pixel_render() -> void:
	if preview == null:
		return
	var image := _composite_image(vp.size.x)
	_present_composited_image(image)

func _data_signature() -> String:
	return JSON.stringify([assembly,custom_keys,ACTS,COUNTS,FPS,loops])

func _autosave_tick(delta: float) -> void:
	var current := _data_signature()
	if current == saved_signature: return
	if current != pending_signature:
		pending_signature = current
		save_wait = 0.7
		save_indicator.text = "Chưa lưu"
		return
	save_wait -= delta
	if save_wait <= 0.0 and not selected_drag:
		_save_edits()
		save_wait = 2.0

func _close_studio() -> void:
	if exporting: return
	if _data_signature() != saved_signature: _save_edits()
	if _data_signature() == saved_signature:
		get_tree().quit()
	else:
		status.text = "Chưa lưu được dữ liệu; Studio vẫn mở để tránh mất chỉnh sửa."

func _backup_before_upgrade() -> void:
	var folder := "user://backup_pre051"
	if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(folder)): return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	for path in ["user://phase04_assembly.json","user://phase04_keyframes.json",new_keys_path,clip_config]:
		if FileAccess.file_exists(path):
			DirAccess.copy_absolute(ProjectSettings.globalize_path(path),ProjectSettings.globalize_path(folder.path_join(path.get_file())))
	for key in original_textures:
		var path: String = ASSET_DIR + str(key) + ".png"
		if FileAccess.file_exists(path):
			var dest: String = folder.path_join("assets").path_join(str(key)+".png")
			DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dest.get_base_dir()))
			DirAccess.copy_absolute(ProjectSettings.globalize_path(path),ProjectSettings.globalize_path(dest))


func _load_reference_clips() -> int:
	var data = JSON.parse_string(FileAccess.get_file_as_string("res://motion_library/reference_clips.json"))
	if not data is Array:
		return 0
	var added: int = 0
	for entry in data:
		var n: String = str(entry.name)
		if ACTS.has(n):
			continue
		var idx: int = ACTS.size()
		ACTS.append(n)
		COUNTS.append(int(entry.count))
		FPS.append(int(entry.fps))
		loops.append(bool(entry.loop))
		for k in entry["keys"].keys():
			var bits: PackedStringArray = str(k).split("/")
			custom_keys["%s/%d/%s/%s" % [bits[0],idx,bits[1],bits[2]]] = entry["keys"][k]
		act.add_item(n)
		added += 1
	return added
