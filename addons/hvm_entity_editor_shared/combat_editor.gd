@tool
extends VBoxContainer

const Combat = preload("res://scripts/Animals/combat_config.gd")
const Behavior = preload("res://scripts/Animals/behavior_config.gd")
var scene: String = ""
var cfg: Dictionary = {}
var frames: SpriteFrames
var bite: String = ""
var sprite_props: Dictionary = {}
var component_props: Dictionary = {}
var sort_point := Vector2.ZERO
var show_components := true
var drag_origin := Vector2.ZERO
var controls: Dictionary = {}
var enabled: CheckBox
var debug: CheckBox
var frame: SpinBox
var face: OptionButton
var zoom: SpinBox
var preview: Control
var status: Label
var anim_label: Label
var loading := false
var dragging := false
var drag_offset := Vector2.ZERO
var dirty := false
var animation_choice: OptionButton
var copy_face: OptionButton
var auto_button: Button
const DIR_KEYS := ["x", "y", "w", "h", "hit_frame"]

func _label(parent: Node, text: String) -> Label:
	var l := Label.new()
	l.text = text
	parent.add_child(l)
	return l

func _button(parent: Node, text: String, callback: Callable) -> void:
	var b := Button.new()
	b.text = text
	parent.add_child(b)
	b.pressed.connect(callback)

func _spin(parent: Node, key: String, text: String, lo: float, hi: float, step: float) -> SpinBox:
	_label(parent,text)
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(s)
	controls[key] = s
	s.value_changed.connect(func(v: float):
		if loading or cfg.is_empty(): return
		if key in DIR_KEYS:
			var d := _direction()
			d[key] = v
			if key in ["x", "y"]: d.manual_position = true
			_store_direction(d)
			if key == "hit_frame" and not bool(d.get("manual_position", false)):
				_auto_position(_face())
				_refresh_direction()
		else: cfg[key] = v
		dirty = true
		preview.queue_redraw()
	)
	return s

func _ready() -> void:
	var bar := HBoxContainer.new()
	add_child(bar)
	_button(bar,"Lưu Combat",_save)
	_button(bar,"Tải lại (bỏ thay đổi)",func(): open_for(scene,true))
	status = _label(self,"Chọn Animal")
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(body)
	enabled = CheckBox.new()
	enabled.text = "Bật Combat test (server xác nhận HIT/MISS, chưa trừ HP)"
	body.add_child(enabled)
	enabled.toggled.connect(func(v: bool):
		if not loading and not cfg.is_empty():
			cfg.enabled = v
			dirty = true
	)
	debug = CheckBox.new()
	debug.text = "In kết quả HIT/MISS trong console server"
	body.add_child(debug)
	debug.toggled.connect(func(v: bool):
		if not loading and not cfg.is_empty():
			cfg.debug = v
			dirty = true
	)
	var stats := GridContainer.new()
	stats.columns = 2
	body.add_child(stats)
	_spin(stats,"max_hp","HP tối đa (cấu hình)",1,100000,1)
	_spin(stats,"damage","Sát thương (cấu hình)",0,10000,1)
	_spin(stats,"cooldown","Cooldown sau khi cắn (s)",0.1,60,0.1)
	anim_label = _label(body,"Animation cắn: chưa chọn")
	var timing := GridContainer.new()
	timing.columns = 2
	body.add_child(timing)
	frame = _spin(timing,"hit_frame","Frame gây sát thương (từ 1)",1,1,1)
	var row := HBoxContainer.new()
	body.add_child(row)
	_label(row,"Hướng hitbox")
	face = OptionButton.new()
	for name_key in ["down","up","left","right"]:
		face.add_item(name_key)
	row.add_child(face)
	face.item_selected.connect(func(_i: int):
		dragging = false
		if not cfg.is_empty() and not bool(_direction().get("manual_position", false)):
			_auto_position(_face())
		_refresh_direction()
	)
	_label(row,"Zoom")
	zoom = SpinBox.new()
	zoom.min_value = 1.0
	zoom.max_value = 12.0
	zoom.step = 0.5
	zoom.value = 6.0
	row.add_child(zoom)
	zoom.value_changed.connect(func(_v: float): preview.queue_redraw())
	_label(body,"Animation Attack (đổi hướng nếu tên animation có hướng)")
	animation_choice = OptionButton.new()
	body.add_child(animation_choice)
	animation_choice.item_selected.connect(func(i: int):
		if loading or cfg.is_empty(): return
		var selected_anim: String = "" if i == 0 else animation_choice.get_item_text(i)
		var selected_face := Combat.animation_face(selected_anim)
		if not selected_face.is_empty():
			for n in range(face.item_count):
				if face.get_item_text(n) == selected_face: face.select(n)
		var d := _direction()
		d.animation = selected_anim
		_store_direction(d)
		if not bool(d.get("manual_position", false)): _auto_position(_face())
		dirty = true
		_refresh_direction()
	)
	var copy_row := HBoxContainer.new()
	body.add_child(copy_row)
	_label(copy_row,"Nguồn sao chép")
	copy_face = OptionButton.new()
	for name_key in ["down","up","left","right"]: copy_face.add_item(name_key)
	copy_row.add_child(copy_face)
	_button(copy_row,"Sao chép hitbox từ hướng",_copy_hitbox)
	auto_button = Button.new()
	auto_button.text = "Auto hitbox theo hướng"
	copy_row.add_child(auto_button)
	auto_button.pressed.connect(_auto_hitbox_current_face)
	var overlay := CheckBox.new()
	overlay.text = "Hiện Collision / Anchor"
	overlay.button_pressed = true
	body.add_child(overlay)
	overlay.toggled.connect(func(v: bool):
		show_components = v
		preview.queue_redraw()
	)
	preview = Control.new()
	preview.custom_minimum_size = Vector2(280,360)
	preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	preview.mouse_filter = Control.MOUSE_FILTER_STOP
	body.add_child(preview)
	preview.draw.connect(_draw_preview)
	preview.gui_input.connect(_drag)
	var note := _label(body,"Hitbox đỏ: kéo để đổi tâm. Mỗi hướng lưu hitbox và frame riêng. Hitbox mặc định sẽ nằm trước mặt con vật theo hướng đang chọn. Tọa độ tính từ gốc thân, không từ Shadow/Y-Sort Anchor.")
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var hitbox := GridContainer.new()
	hitbox.columns = 2
	body.add_child(hitbox)
	_spin(hitbox,"x","Tâm X (px)",-256,256,1)
	_spin(hitbox,"y","Tâm Y (px)",-256,256,1)
	_spin(hitbox,"w","Rộng (px)",1,256,1)
	_spin(hitbox,"h","Cao (px)",1,256,1)

func open_for(path: String, force: bool = false) -> void:
	if preview == null: return
	if not force and path == scene and dirty: return
	scene = path
	loading = true
	dirty = false
	dragging = false
	cfg.clear()
	frames = null
	bite = ""
	sprite_props.clear()
	component_props.clear()
	sort_point = Vector2.ZERO
	var valid := path.begins_with("res://scn/Animals/") and ResourceLoader.exists(path,"PackedScene")
	if valid:
		cfg = Combat.for_scene(path,Combat.catalog())
		var behavior := Behavior.for_scene(path,Behavior.catalog())
		bite = str(behavior.bite_animation)
		frames = Behavior.animation_frames(path)
		var packed := ResourceLoader.load(path,"PackedScene") as PackedScene
		if packed != null:
			var state := packed.get_state()
			for i in range(state.get_node_count()):
				var node_path: String = str(state.get_node_path(i))
				if node_path.begins_with("./"): node_path = node_path.substr(2)
				if node_path not in ["AnimatedSprite2D", "CollisionShape2D", "Marker2D", "IconAnchor", "YSortAnchor", "Shadow"]: continue
				var props: Dictionary = {}
				for j in range(state.get_node_property_count(i)):
					props[str(state.get_node_property_name(i,j))] = state.get_node_property_value(i,j)
				if node_path == "AnimatedSprite2D": sprite_props = props
				else: component_props[node_path] = props
			sort_point = _sort_anchor_point()
		for key in controls:
			if key in DIR_KEYS: continue
			var spin: SpinBox = controls[key]
			spin.value = float(cfg[key])
			cfg[key] = spin.value
		enabled.button_pressed = bool(cfg.enabled)
		debug.button_pressed = bool(cfg.debug)
		status.text = "Combat — " + path.get_file().get_basename()
		var resolved: Dictionary = {}
		for direction in ["down", "up", "left", "right"]:
			resolved[direction] = Combat.direction_config(cfg, direction)
		var migrated: bool = int(cfg.get("front_layout_version", 0)) < 2
		cfg.directions = resolved
		cfg.front_layout_version = 2
		for direction in ["down", "up", "left", "right"]:
			var d: Dictionary = cfg.directions[direction]
			if not str(d.animation).is_empty():
				var actual := Combat.attack_animation(frames,bite,cfg,direction)
				if not actual.is_empty(): d.animation = actual
			if not bool(d.get("manual_position", false)): _auto_position(direction)
		if migrated:
			status.text += " — đã căn lại 4 hướng, bấm Lưu Combat"
			dirty = true
	else:
		status.text = "Chọn scene Animal (không áp dụng Pet/NPC)."
		anim_label.text = "Animation cắn: chưa chọn"
	for key in controls:
		var spin: SpinBox = controls[key]
		spin.editable = valid
	enabled.disabled = not valid
	debug.disabled = not valid
	auto_button.disabled = not valid
	loading = false
	_refresh_direction()

func _save() -> void:
	if cfg.is_empty(): return
	if bool(cfg.enabled):
		for direction in ["down","up","left","right"]:
			var anim := Combat.attack_animation(frames,bite,cfg,direction)
			if Behavior.animation_duration(frames,anim) <= 0.0:
				status.text = "Animation cắn không hợp lệ: " + direction
				return
	for direction in ["down", "up", "left", "right"]:
		var d := Combat.direction_config(cfg,direction)
		if not bool(d.get("manual_position",false)): _auto_position(direction)
	if Combat.save(scene,cfg):
		dirty = false
		status.text = "Đã lưu Combat. Restart server/client."
	else:
		status.text = "Không lưu được Combat."

func _draw_preview() -> void:
	var center := _preview_origin()
	var z: float = zoom.value
	preview.draw_rect(Rect2(Vector2.ZERO,preview.size),Color(0.12,0.13,0.15))
	preview.draw_line(Vector2(0,center.y),Vector2(preview.size.x,center.y),Color(0.35,0.35,0.35))
	preview.draw_line(Vector2(center.x,0),Vector2(center.x,preview.size.y),Color(0.35,0.35,0.35))
	if cfg.is_empty(): return
	var anim := Combat.attack_animation(frames,bite,cfg,_face())
	if not anim.is_empty():
		var tex := frames.get_frame_texture(anim,clampi(int(frame.value)-1,0,frames.get_frame_count(anim)-1))
		if tex != null:
			var scale: Vector2 = sprite_props.get("scale",Vector2.ONE)
			var offset: Vector2 = sprite_props.get("offset",Vector2.ZERO)
			if bool(sprite_props.get("centered",true)): offset -= tex.get_size()*0.5
			if bool(sprite_props.get("flip_h",false)):
				offset.x = -offset.x-tex.get_width()
				scale.x = -scale.x
			if bool(sprite_props.get("flip_v",false)):
				offset.y = -offset.y-tex.get_height()
				scale.y = -scale.y
			var pos: Vector2 = sprite_props.get("position",Vector2.ZERO)
			preview.draw_set_transform(center+pos*z,float(sprite_props.get("rotation",0.0)),scale*z)
			preview.draw_texture(tex,offset)
			preview.draw_set_transform(Vector2.ZERO)
	var rect := Combat.local_rect(_direction())
	preview.draw_set_transform(center,0.0,Vector2.ONE*z)
	preview.draw_rect(rect,Color(1.0,0.2,0.2,0.22))
	preview.draw_rect(rect,Color(1.0,0.3,0.3),false,1.0/z)
	preview.draw_circle(rect.get_center(),2.0/z,Color(1.0,0.3,0.3))
	preview.draw_set_transform(Vector2.ZERO)
	if show_components: _draw_components(center,z)
	_draw_anchor(center, "Origin (0,0)", Color(1.0,0.85,0.3), Vector2(8,14))

func _drag(event: InputEvent) -> void:
	if cfg.is_empty(): return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			var point: Vector2 = ((event.position-_preview_origin())/zoom.value)
			drag_origin = _preview_origin()
			dragging = Combat.local_rect(_direction()).has_point(point)
			drag_offset = point-Vector2(float(_direction().x),float(_direction().y))
		else:
			dragging = false
			preview.queue_redraw()
	elif event is InputEventMouseMotion and dragging:
		if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			dragging = false
			preview.queue_redraw()
			return
		var point: Vector2 = ((event.position-drag_origin)/zoom.value)-drag_offset
		controls["x"].value = roundf(point.x)
		controls["y"].value = roundf(point.y)

func _face() -> String:
	return face.get_item_text(face.selected)

func _direction() -> Dictionary:
	return Combat.direction_config(cfg,_face())

func _store_direction(d: Dictionary) -> void:
	if not cfg.has("directions"): cfg.directions = {}
	cfg.directions[_face()] = d

func _refresh_direction() -> void:
	if cfg.is_empty():
		animation_choice.clear()
		animation_choice.disabled = true
		preview.queue_redraw()
		return
	loading = true
	var face_name := _face()
	var d := _direction()
	animation_choice.disabled = false
	animation_choice.clear()
	animation_choice.add_item("Auto (Behavior + suffix)")
	animation_choice.select(0)
	if frames != null:
		for name_key in frames.get_animation_names():
			if frames.get_frame_count(name_key) > 0:
				animation_choice.add_item(str(name_key))
				if str(d.animation) == str(name_key): animation_choice.select(animation_choice.item_count-1)
	var anim := Combat.attack_animation(frames,bite,cfg,face_name)
	var count: int = frames.get_frame_count(anim) if not anim.is_empty() else 0
	frame.max_value = maxi(1,count)
	for key in DIR_KEYS:
		var spin: SpinBox = controls[key]
		spin.value = float(d[key])
	frame.editable = count > 1
	anim_label.text = "Attack %s: %s (%d frame)" % [face_name,anim,count]
	if str(d.animation).is_empty() and anim == bite and not anim.ends_with("_" + face_name):
		anim_label.text += " — sprite dùng chung; chọn riêng nếu có"
	loading = false
	preview.queue_redraw()

# Match the sprite preview transform, including transparent padding and offsets.
func _visible_bounds(direction: String) -> Rect2:
	var anim := Combat.attack_animation(frames,bite,cfg,direction)
	if anim.is_empty(): return Rect2()
	var index: int = Combat.attack_frame(frames,anim,cfg,direction)-1
	var tex := frames.get_frame_texture(anim,index)
	if tex == null: return Rect2()
	var tex_size: Vector2 = tex.get_size()
	var used := Rect2(Vector2.ZERO,tex_size)
	var img := tex.get_image()
	if img != null and not img.is_empty() and not img.is_compressed():
		var opaque: Rect2i = img.get_used_rect()
		if opaque.has_area():
			var ratio: Vector2 = tex_size / Vector2(img.get_size())
			used = Rect2(Vector2(opaque.position)*ratio,Vector2(opaque.size)*ratio)
	var sc: Vector2 = sprite_props.get("scale",Vector2.ONE)
	var offset: Vector2 = sprite_props.get("offset",Vector2.ZERO)
	if bool(sprite_props.get("centered",true)): offset -= tex_size*0.5
	if bool(sprite_props.get("flip_h",false)):
		offset.x = -offset.x-tex_size.x
		sc.x = -sc.x
	if bool(sprite_props.get("flip_v",false)):
		offset.y = -offset.y-tex_size.y
		sc.y = -sc.y
	var pos: Vector2 = sprite_props.get("position",Vector2.ZERO)
	var rot: float = float(sprite_props.get("rotation",0.0))
	var points: Array[Vector2] = [used.position,Vector2(used.end.x,used.position.y),used.end,Vector2(used.position.x,used.end.y)]
	var first: Vector2 = pos+((offset+points[0])*sc).rotated(rot)
	var bounds := Rect2(first,Vector2.ZERO)
	for point in points: bounds = bounds.expand(pos+((offset+point)*sc).rotated(rot))
	return bounds

func _auto_position(direction: String) -> void:
	var d := Combat.direction_config(cfg,direction)
	var bounds := _visible_bounds(direction)
	var base := Combat.front_default(direction,float(d.w),float(d.h))
	var center := Vector2(float(base.x),float(base.y))
	if bounds.has_area():
		center = bounds.get_center()
		match direction:
			"left": center.x = bounds.position.x-2.0
			"right": center.x = bounds.end.x+2.0
			"up": center.y = bounds.position.y-2.0
			_: center.y = bounds.end.y+2.0
	d.x = clampf(roundf(center.x),-256.0,256.0)
	d.y = clampf(roundf(center.y),-256.0,256.0)
	d.manual_position = false
	cfg.directions[direction] = d

func _auto_hitbox_current_face() -> void:
	if cfg.is_empty(): return
	_auto_position(_face())
	dirty = true
	_refresh_direction()

func _copy_hitbox() -> void:
	if cfg.is_empty(): return
	var source_face: String = copy_face.get_item_text(copy_face.selected)
	var source := Combat.direction_config(cfg,source_face)
	var dest := _direction()
	var swap: bool = (source_face in ["left","right"]) != (_face() in ["left","right"])
	dest.w = source.h if swap else source.w
	dest.h = source.w if swap else source.h
	_store_direction(dest)
	_auto_position(_face())
	dirty = true
	_refresh_direction()


func _preview_origin() -> Vector2:
	if dragging: return drag_origin
	var center: Vector2 = preview.size * 0.5
	if cfg.is_empty(): return center
	var bounds := _visible_bounds(_face())
	if bounds.has_area(): return center - bounds.get_center() * zoom.value
	return center

func _sort_anchor_point() -> Vector2:
	if component_props.has("YSortAnchor"):
		return component_props["YSortAnchor"].get("position", Vector2.ZERO)
	if frames == null: return Vector2.ZERO
	var normal: Array[StringName] = []
	for anim in frames.get_animation_names():
		var key: String = str(anim).to_lower()
		if key in ["up", "down", "left", "right"] or key.begins_with("idle") or key.begins_with("walk") or key.begins_with("run"):
			normal.append(StringName(anim))
	if normal.is_empty():
		for anim in frames.get_animation_names(): normal.append(StringName(anim))
	var bottom: float = -INF
	var pos: Vector2 = sprite_props.get("position", Vector2.ZERO)
	var scale_value: Vector2 = sprite_props.get("scale", Vector2.ONE)
	var offset: Vector2 = sprite_props.get("offset", Vector2.ZERO)
	var rot: float = float(sprite_props.get("rotation", 0.0))
	for anim in normal:
		for i in range(frames.get_frame_count(anim)):
			var tex := frames.get_frame_texture(anim,i)
			if tex == null: continue
			var img := tex.get_image()
			if img == null or img.is_empty() or img.is_compressed(): continue
			var used := img.get_used_rect()
			if not used.has_area(): continue
			var edge: float = float(used.end.y)
			if bool(sprite_props.get("flip_v",false)): edge = float(img.get_height()-used.position.y)
			if bool(sprite_props.get("centered",true)): edge -= float(img.get_height())*0.5
			var foot: Vector2 = pos + ((offset + Vector2(0,edge))*scale_value).rotated(rot)
			bottom = maxf(bottom,foot.y)
	return Vector2(0,bottom-3.0) if bottom != -INF else Vector2.ZERO

func _draw_anchor(point: Vector2, text: String, tint: Color, label_offset: Vector2) -> void:
	preview.draw_circle(point,3.0,tint)
	preview.draw_arc(point,5.0,0.0,TAU,20,tint,1.0)
	var font: Font = preview.get_theme_default_font()
	preview.draw_string_outline(font,point+label_offset,text,HORIZONTAL_ALIGNMENT_LEFT,-1,12,3,Color(0.08,0.08,0.1))
	preview.draw_string(font,point+label_offset,text,HORIZONTAL_ALIGNMENT_LEFT,-1,12,tint)

func _draw_components(center: Vector2,z: float) -> void:
	if component_props.has("CollisionShape2D"):
		var props: Dictionary = component_props["CollisionShape2D"]
		var shape: Shape2D = props.get("shape") as Shape2D
		var pos: Vector2 = props.get("position",Vector2.ZERO)
		var sc: Vector2 = props.get("scale",Vector2.ONE)
		var rot: float = float(props.get("rotation",0.0))
		var tint := Color(0.2,1.0,0.5,0.95) if not bool(props.get("disabled",false)) else Color(0.65,0.65,0.65,0.85)
		preview.draw_set_transform(center+pos*z,rot,sc*z)
		if shape is RectangleShape2D:
			var rect_shape := shape as RectangleShape2D
			preview.draw_rect(Rect2(-rect_shape.size*0.5,rect_shape.size),tint,false,1.0/z)
		elif shape is CircleShape2D:
			var circle_shape := shape as CircleShape2D
			preview.draw_arc(Vector2.ZERO,circle_shape.radius,0,TAU,48,tint,1.0/z)
		elif shape is CapsuleShape2D:
			var capsule := shape as CapsuleShape2D
			var r: float = capsule.radius
			var half_line: float = maxf(0,capsule.height*0.5-r)
			preview.draw_arc(Vector2(0,-half_line),r,PI,TAU,24,tint,1.0/z)
			preview.draw_arc(Vector2(0,half_line),r,0,PI,24,tint,1.0/z)
			preview.draw_line(Vector2(-r,-half_line),Vector2(-r,half_line),tint,1.0/z)
			preview.draw_line(Vector2(r,-half_line),Vector2(r,half_line),tint,1.0/z)
		preview.draw_set_transform(Vector2.ZERO)
	var sort_pos: Vector2 = center+sort_point*z
	var pink := Color(1.0,0.42,0.72,0.95)
	preview.draw_line(Vector2(0,sort_pos.y),Vector2(preview.size.x,sort_pos.y),pink,1.0)
	_draw_anchor(sort_pos,"Y-Sort (Manual)" if component_props.has("YSortAnchor") else "Y-Sort (Auto)",pink,Vector2(8,-8))
	if component_props.has("Shadow"):
		var shadow_props: Dictionary = component_props.get("Marker2D",{})
		var shadow_pos: Vector2 = shadow_props.get("position",Vector2.ZERO)
		_draw_anchor(center+shadow_pos*z,"Shadow",Color(0.95,0.8,0.4),Vector2(8,26))
	if component_props.has("IconAnchor"):
		var icon_props: Dictionary = component_props["IconAnchor"]
		var icon_pos: Vector2 = icon_props.get("position",Vector2.ZERO)
		_draw_anchor(center+icon_pos*z,"Emotion",Color(0.3,0.85,1.0),Vector2(8,-20))
