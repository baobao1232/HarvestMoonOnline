extends RefCounted
# Static map geometry, evaluated off-tree. No map scripts or client physics needed.
const CELL := 8.0
const MARGIN := 3.0
var grid := AStarGrid2D.new()
var origin := Vector2.ZERO
var bounds := Rect2()
var ready := false
var unsupported := false

func build(root: Node) -> void:
	var sprite := root.find_child("Map", true, false) as Sprite2D
	if sprite == null or sprite.texture == null:
		return
	var r := sprite.get_rect()
	var t := sprite.global_transform
	bounds = Rect2(t * r.position, Vector2.ZERO)
	for p in [Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
		bounds = bounds.expand(t * p)
	origin = bounds.position
	var dims := Vector2i(ceili(bounds.size.x / CELL), ceili(bounds.size.y / CELL))
	if dims.x < 1 or dims.y < 1 or dims.x * dims.y > 150000:
		return
	grid.region = Rect2i(Vector2i.ZERO, dims)
	grid.cell_size = Vector2(CELL, CELL)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	_collect(root)
	for y in range(dims.y):
		for x in range(dims.x):
			var c := Vector2i(x,y)
			if not bounds.grow(-MARGIN-CELL*0.5).has_point(center(c)):
				grid.set_point_solid(c,true)
	ready = not unsupported
	print("[HVM ANIMAL NAV] grid=", dims, " ready=", ready)

func _collect(n: Node) -> void:
	if n is TileMap or n is TileMapLayer:
		# Do not pretend an unhandled tile collision is walkable.
		unsupported = true
	if n is StaticBody2D and (n.collision_layer & 1) != 0:
		for child in n.get_children():
			if child is CollisionPolygon2D and not child.disabled:
				_mark(child.global_transform * child.polygon)
			elif child is CollisionShape2D and not child.disabled and child.shape != null:
				var s: Shape2D = child.shape
				if s is SegmentShape2D:
					var a: Vector2 = child.global_transform * s.a
					var b: Vector2 = child.global_transform * s.b
					var normal := (b - a).normalized().orthogonal() * 0.5
					_mark(PackedVector2Array([a-normal,b-normal,b+normal,a+normal]))
				elif s is RectangleShape2D or s is CircleShape2D or s is CapsuleShape2D or s is ConvexPolygonShape2D:
					var r := s.get_rect()
					var poly := PackedVector2Array([r.position,Vector2(r.end.x,r.position.y),r.end,Vector2(r.position.x,r.end.y)])
					_mark(child.global_transform * poly)
				else:
					unsupported = true
	for child in n.get_children():
		_collect(child)

func cell(p: Vector2) -> Vector2i:
	return Vector2i(floori((p.x-origin.x)/CELL), floori((p.y-origin.y)/CELL))

func center(c: Vector2i) -> Vector2:
	return origin + (Vector2(c)+Vector2(0.5,0.5))*CELL

func _mark(poly: PackedVector2Array) -> void:
	if poly.size() < 3:
		return
	var r := Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		r = r.expand(p)
	r = r.grow(MARGIN + CELL)
	var lo := cell(r.position)
	var hi := cell(r.end)
	for y in range(maxi(0,lo.y), mini(grid.region.end.y-1,hi.y)+1):
		for x in range(maxi(0,lo.x), mini(grid.region.end.x-1,hi.x)+1):
			var c := Vector2i(x,y)
			var h := CELL*0.5+MARGIN
			var p := center(c)
			var box := PackedVector2Array([p+Vector2(-h,-h),p+Vector2(h,-h),p+Vector2(h,h),p+Vector2(-h,h)])
			if not Geometry2D.intersect_polygons(poly,box).is_empty():
				grid.set_point_solid(c,true)

func valid(c: Vector2i) -> bool:
	return ready and grid.is_in_boundsv(c) and not grid.is_point_solid(c) and bounds.grow(-MARGIN).has_point(center(c))

func snap(p: Vector2) -> Vector2:
	var c := cell(p)
	if valid(c) and bounds.grow(-MARGIN).has_point(p):
		return p
	for r in range(1,5):
		for y in range(-r,r+1):
			for x in range(-r,r+1):
				var n := c+Vector2i(x,y)
				if valid(n): return center(n)
	return Vector2.INF

func route(a: Vector2,b: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	var start := cell(a)
	var end := cell(b)
	if not valid(start) or not valid(end): return out
	var ids := grid.get_id_path(start,end)
	if ids.is_empty(): return out
	# Center first, then follow adjacent cells, never cut corners.
	for id in ids: out.append(center(id))
	out.append(b)
	return out

func step(a: Dictionary, goal: Vector2, speed: float, dt: float) -> Vector2:
	var pos: Vector2 = a.pos
	if not ready or speed <= 0: return pos
	var target := snap(goal)
	if target == Vector2.INF: return pos
	a.nav_age = float(a.get("nav_age", 999.0)) + dt
	var path: PackedVector2Array = a.get("nav_path", PackedVector2Array())
	var last: Vector2 = a.get("nav_goal", Vector2.INF)
	if last == Vector2.INF or (float(a.nav_age) >= 0.25 and last.distance_to(target) >= CELL) or (path.is_empty() and float(a.nav_age) >= 0.75):
		path = route(pos,target)
		a.nav_goal = target
		a.nav_age = 0.0
	var budget := speed*dt
	while not path.is_empty() and budget > 0.001:
		var point: Vector2 = path[0]
		var dist := pos.distance_to(point)
		if dist <= budget:
			pos = point
			budget -= dist
			path.remove_at(0)
		else:
			pos = pos.move_toward(point,budget)
			budget = 0.0
	a.nav_path = path
	return pos
