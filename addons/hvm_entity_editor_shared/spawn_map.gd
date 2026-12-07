@tool
extends Control

signal point_clicked(world: Vector2)
signal point_moved(index: int, world: Vector2)
signal point_selected(index: int)
signal cursor_changed(world: Vector2)

var pictures: Array[Dictionary] = []
var barriers: Array[Dictionary] = []
var placed: Array[Dictionary] = []
var points: Array = []
var icons: Dictionary = {}
var selected := -1
var bounds := Rect2()
var zoom := 1.0
var pan := Vector2.ZERO
var show_collision := true
var add_mode := false
var dragging := -1
var panning := false
var drag_start := Vector2.ZERO
var drag_world := Vector2.ZERO
var map_path := ""
var map_ok := false

func _ready() -> void:
	clip_contents = true
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_filter = Control.MOUSE_FILTER_STOP
	resized.connect(_resize_map)

func _resize_map() -> void:
	if map_ok:
		fit_map()

func load_map(path: String) -> bool:
	map_path = path
	pictures.clear()
	barriers.clear()
	placed.clear()
	icons.clear()
	bounds = Rect2()
	map_ok = false
	var packed := ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if packed == null:
		queue_redraw()
		return false
	# Detached scene: never add to tree, so gameplay _ready/_process do not run.
	var root := packed.instantiate()
	if not root is Node2D:
		if root != null:
			root.free()
		queue_redraw()
		return false
	_collect(root, Transform2D.IDENTITY, true, false, 0)
	root.free()
	pictures.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.z) < int(b.z) or (int(a.z) == int(b.z) and int(a.order) < int(b.order)))
	map_ok = bounds.has_area()
	fit_map()
	return map_ok

func _collect(node: Node, parent_transform: Transform2D, parent_visible: bool, static_body: bool, parent_z: int) -> void:
	if node is CanvasLayer or node is Control or node is Camera2D:
		return
	var tr := parent_transform
	var visible_node := parent_visible
	var z := parent_z
	if node is Node2D:
		tr = parent_transform * node.transform
		visible_node = parent_visible and node.visible
		z = parent_z + node.z_index if node.z_as_relative else node.z_index
	if node is CollisionObject2D:
		static_body = node is StaticBody2D and node.collision_layer != 0
	if node.scene_file_path.begins_with("res://scn/Animals/"):
		placed.append({"scene":node.scene_file_path, "pos":tr.origin})
	if visible_node and node is Sprite2D and node.texture != null and not str(node.name).to_lower().contains("shadow"):
		var tex: Texture2D = node.texture
		var rect: Rect2 = node.get_rect()
		var src := Rect2(Vector2.ZERO, tex.get_size())
		if node.region_enabled:
			src = node.region_rect
		var frame_size := src.size / Vector2(node.hframes, node.vframes)
		src.position += Vector2(node.frame_coords) * frame_size
		src.size = frame_size
		var sample: Texture2D = tex
		if node.region_enabled or node.hframes > 1 or node.vframes > 1:
			var atlas := AtlasTexture.new()
			atlas.atlas = tex
			atlas.region = src
			sample = atlas
		var draw_tr := _flip_transform(tr, rect, node.flip_h, node.flip_v)
		pictures.append({"texture":sample, "rect":rect, "tr":draw_tr, "z":z, "order":pictures.size(), "color":node.modulate * node.self_modulate})
		if node.name == &"Map" and not bounds.has_area():
			bounds = _transformed_bounds(tr, rect)
	elif visible_node and node is AnimatedSprite2D and node.sprite_frames != null:
		var frames: SpriteFrames = node.sprite_frames
		if frames.has_animation(node.animation) and frames.get_frame_count(node.animation) > 0:
			var tex: Texture2D = frames.get_frame_texture(node.animation, clampi(node.frame, 0, frames.get_frame_count(node.animation)-1))
			if tex != null:
				var rect := Rect2(node.offset - tex.get_size() * 0.5 if node.centered else node.offset, tex.get_size())
				pictures.append({"texture":tex, "rect":rect, "tr":_flip_transform(tr, rect, node.flip_h, node.flip_v), "z":z, "order":pictures.size(), "color":node.modulate * node.self_modulate})
	if static_body and node is CollisionPolygon2D and not node.disabled:
		_add_barrier(node.polygon, tr, true)
	elif static_body and node is CollisionShape2D and not node.disabled and node.shape != null:
		var shape: Shape2D = node.shape
		var polygon := PackedVector2Array()
		var closed := true
		if shape is RectangleShape2D:
			var half: Vector2 = shape.size * 0.5
			polygon = PackedVector2Array([Vector2(-half.x,-half.y),Vector2(half.x,-half.y),half,Vector2(-half.x,half.y)])
		elif shape is CircleShape2D:
			for i in range(32):
				polygon.append(Vector2.from_angle(TAU * i / 32.0) * shape.radius)
		elif shape is CapsuleShape2D:
			for i in range(32):
				var unit := Vector2.from_angle(TAU * i / 32.0)
				polygon.append(unit * shape.radius + Vector2(0.0, signf(unit.y) * maxf(0.0, shape.height * 0.5 - shape.radius)))
		elif shape is ConvexPolygonShape2D:
			polygon = shape.points
		elif shape is SegmentShape2D:
			polygon = PackedVector2Array([shape.a, shape.b])
			closed = false
		if polygon.size() >= 2:
			_add_barrier(polygon, tr, closed)
	for child in node.get_children():
		_collect(child, tr, visible_node, static_body, z)

func _flip_transform(tr: Transform2D, rect: Rect2, horizontal: bool, vertical: bool) -> Transform2D:
	var center := rect.get_center()
	var scale_vec := Vector2(-1.0 if horizontal else 1.0, -1.0 if vertical else 1.0)
	var flip := Transform2D(Vector2(scale_vec.x,0), Vector2(0,scale_vec.y), center - center * scale_vec)
	return tr * flip

func _transformed_bounds(tr: Transform2D, rect: Rect2) -> Rect2:
	var result := Rect2(tr * rect.position, Vector2.ZERO)
	for p in [Vector2(rect.end.x,rect.position.y), rect.end, Vector2(rect.position.x,rect.end.y)]:
		result = result.expand(tr * p)
	return result

func _add_barrier(poly: PackedVector2Array, tr: Transform2D, closed: bool) -> void:
	var result := PackedVector2Array()
	for p in poly:
		result.append(tr * p)
	barriers.append({"poly":result,"closed":closed})

func fit_map() -> void:
	if map_ok and size.x > 0 and size.y > 0:
		zoom = clampf(minf((size.x-24)/bounds.size.x,(size.y-24)/bounds.size.y),0.05,8.0)
		pan = size * 0.5 - bounds.get_center() * zoom
	queue_redraw()

func world_to_screen(p: Vector2) -> Vector2:
	return p * zoom + pan

func screen_to_world(p: Vector2) -> Vector2:
	return (p - pan) / zoom

func point_allowed(p: Vector2) -> bool:
	if not map_ok or not bounds.has_point(p):
		return false
	for barrier in barriers:
		var poly: PackedVector2Array = barrier.poly
		if barrier.closed and poly.size() >= 3 and Geometry2D.is_point_in_polygon(p, poly):
			return false
		for i in range(poly.size() if barrier.closed else poly.size()-1):
			var nearest := Geometry2D.get_closest_point_to_segment(p, poly[i], poly[(i+1)%poly.size()])
			if nearest.distance_to(p) < 2.0:
				return false
	return true

func set_points(rows: Array, index: int) -> void:
	points = rows
	selected = index
	if map_ok:
		for d in rows:
			if d.get("map","") == map_path:
				_icon_for(str(d.get("scene","")))
	queue_redraw()

func _icon_for(path: String) -> Texture2D:
	if icons.has(path):
		return icons[path]
	var result: Texture2D = null
	var packed := ResourceLoader.load(path, "PackedScene") as PackedScene
	if packed != null:
		var root := packed.instantiate()
		if root == null:
			icons[path] = null
			return null
		var sprite := root.find_child("AnimatedSprite2D",true,false) as AnimatedSprite2D
		if sprite != null and sprite.sprite_frames != null:
			var frames := sprite.sprite_frames
			for key in [&"idle_down", &"down", sprite.animation]:
				if frames.has_animation(key) and frames.get_frame_count(key)>0:
					result = frames.get_frame_texture(key,0)
					break
		root.free()
	icons[path] = result
	return result

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,size),Color("20252b"))
	if not map_ok:
		draw_string(get_theme_default_font(),Vector2(12,24),"Chọn map có Sprite2D Map để xem preview.",HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color.WHITE)
		return
	var view := Transform2D(Vector2(zoom,0),Vector2(0,zoom),pan)
	for pic in pictures:
		draw_set_transform_matrix(view * pic.tr)
		draw_texture_rect(pic.texture,pic.rect,false,pic.color)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	if show_collision:
		for barrier in barriers:
			var poly := PackedVector2Array()
			for p in barrier.poly:
				poly.append(world_to_screen(p))
			if barrier.closed and poly.size()>=3:
				draw_colored_polygon(poly,Color(1,0.18,0.15,0.18))
				poly.append(poly[0])
			draw_polyline(poly,Color(1,0.35,0.3,0.85),1.5,true)
	for p in placed:
		var screen := world_to_screen(p.pos)
		draw_circle(screen,5,Color("e7a76c"),false,2.0,true)
		draw_string(get_theme_default_font(),screen+Vector2(8,4),str(p.scene).get_file().get_basename()+" (scene cũ)",HORIZONTAL_ALIGNMENT_LEFT,-1,12,Color("ffdd9c"))
	for i in range(points.size()):
		var d: Dictionary = points[i]
		if d.get("map", "") != map_path:
			continue
		var world := Vector2(float(d.get("x",0)),float(d.get("y",0)))
		if i == dragging:
			world = drag_world
		var screen := world_to_screen(world)
		var active: bool = d.get("enabled",false)
		var tint := Color("f6d36c") if active else Color("a2a9b0")
		if i == selected:
			var radius := float(d.get("radius",48))*zoom
			var detect := float(d.get("detect",48))*zoom
			draw_circle(screen,radius,Color(0.2,0.6,1.0,0.12))
			draw_arc(screen,radius,0,TAU,64,Color("72c9ff"),1.5,true)
			if detect > 0:
				draw_arc(screen,detect,0,TAU,64,Color("f6d36c"),1.5,true)
		var icon: Texture2D = icons.get(str(d.get("scene","")),null)
		if icon != null:
			var icon_size := icon.get_size()*clampf(zoom,0.65,3.0)
			draw_texture_rect(icon,Rect2(screen-Vector2(icon_size.x*0.5,icon_size.y),icon_size),false,Color.WHITE if active else Color(1,1,1,0.55))
		draw_circle(screen,6 if i==selected else 4,tint,true,-1,true)
		draw_circle(screen,6 if i==selected else 4,Color("272b30"),false,1.5,true)
		draw_string(get_theme_default_font(),screen+Vector2(8,13),str(d.get("scene","")).get_file().get_basename()+" #"+str(i+1),HORIZONTAL_ALIGNMENT_LEFT,-1,12,tint)
	if dragging >= 0 and not point_allowed(drag_world):
		draw_circle(world_to_screen(drag_world),8,Color.RED,false,2.0,true)

func _hit(p: Vector2) -> int:
	var best := -1
	var distance := 16.0
	for i in range(points.size()):
		var d: Dictionary = points[i]
		if d.get("map", "") != map_path:
			continue
		var s := world_to_screen(Vector2(float(d.get("x",0)),float(d.get("y",0))))
		var dist := p.distance_to(s)
		if dist < distance:
			distance = dist
			best = i
	return best

func _gui_input(event: InputEvent) -> void:
	if not map_ok:
		return
	if event is InputEventMouseButton:
		var p: Vector2 = event.position
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			var anchor := screen_to_world(p)
			zoom = clampf(zoom*(1.2 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1.0/1.2),0.05,12.0)
			pan = p-anchor*zoom
			queue_redraw()
		elif event.button_index in [MOUSE_BUTTON_MIDDLE,MOUSE_BUTTON_RIGHT]:
			panning = event.pressed
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				if add_mode:
					point_clicked.emit(screen_to_world(p).round())
				else:
					dragging = _hit(p)
					if dragging >= 0:
						point_selected.emit(dragging)
						drag_start = p
						var d: Dictionary = points[dragging]
						drag_world = Vector2(float(d.get("x",0)),float(d.get("y",0)))
			elif dragging >= 0:
				var index := dragging
				dragging = -1
				if p.distance_to(drag_start)>2:
					point_moved.emit(index,screen_to_world(p).round())
				queue_redraw()
		accept_event()
	elif event is InputEventMouseMotion:
		if panning and not (event.button_mask & (MOUSE_BUTTON_MASK_MIDDLE | MOUSE_BUTTON_MASK_RIGHT)):
			panning = false
		if dragging >= 0 and not (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
			dragging = -1
			queue_redraw()
		if panning:
			pan += event.relative
			queue_redraw()
		elif dragging >= 0:
			drag_world = screen_to_world(event.position).round()
			queue_redraw()
		cursor_changed.emit(screen_to_world(event.position).round())
		accept_event()
