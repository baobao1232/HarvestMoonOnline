extends Node
# Server owns simulation. One set of animals per Net room; no client input RPC.
const EmotionLibrary = preload("res://scripts/Emotion/library.gd")
const EmotionPlayer = preload("res://scripts/Emotion/player.gd")
const Behavior = preload("res://scripts/Animals/behavior_config.gd")
const Navigation = preload("res://scripts/Animals/animal_navigation.gd")
var navigation_cache: Dictionary = {}
var behaviors: Dictionary = {}
var alert_duration := 3.0
var alert_cooldown := 1.0
const CONFIG := "res://data/animal_framework.json"
var definitions: Array = []
var rooms: Dictionary = {}
var visuals: Dictionary = {}
var elapsed := 0.0
var visual_map: Node
var net
var placed_nodes: Dictionary = {}
var placed_cache: Dictionary = {}
var last_snapshot_signature := ""

func _ready() -> void:
	net = get_parent()
	behaviors = Behavior.catalog()
	alert_duration = clampf(float(EmotionLibrary.catalog().get("alert", {}).get("duration", 3.0)), 0.1, 120.0)
	alert_cooldown = clampf(float(EmotionLibrary.catalog().get("alert", {}).get("cooldown", 1.0)), 0.0, 120.0)
	if FileAccess.file_exists(CONFIG):
		var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG))
		if raw is Dictionary:
			var items: Variant = raw.get("animals", [])
			if items is Array:
				for item in items:
					if item is Dictionary:
						definitions.append(item)

func _process(delta: float) -> void:
	if net.is_server:
		elapsed += delta
		if elapsed >= 0.1:
			var step: float = minf(elapsed, 0.25)
			elapsed = 0.0
			_tick_server(step)
	elif net.online:
		var current := get_tree().current_scene
		if current != visual_map:
			clear_visuals()
			placed_nodes.clear()
			visual_map = current
		for entry: Dictionary in visuals.values():
			var node: Node2D = entry.node
			if is_instance_valid(node):
				node.global_position = node.global_position.lerp(entry.target, 1.0 - exp(-14.0 * delta))
	else:
		clear_visuals()

func _tick_server(dt: float) -> void:
	for room in rooms.keys():
		if not net._rooms.has(room):
			rooms.erase(room)
	for room in net._rooms:
		var members: Dictionary = net._rooms[room]
		if members.is_empty():
			continue
		var first: Dictionary = net.players[members.keys()[0]]
		if not rooms.has(room):
			var initial: Dictionary = {}
			for d: Dictionary in definitions:
				if not d.get("enabled", false) or not net.same_map(str(d.get("map", "")), first.map):
					continue
				var scene: String = str(d.get("scene", ""))
				var id: String = str(d.get("spawn_id", scene))
				if id.is_empty() or initial.has(id) or initial.size() >= 128 or not scene.begins_with("res://scn/Animals/") or not ResourceLoader.exists(scene, "PackedScene"):
					continue
				var origin := Vector2(float(d.get("x", 0)), float(d.get("y", 0)))
				initial[id] = {"d": d, "origin": origin, "pos": origin, "dir": Vector2.DOWN, "timer": 0.0, "state": "idle", "face": "down"}
			# Map-placed wild animals also belong to the server, not local AI.
			for d: Dictionary in _placed_definitions(str(first.map)):
				var id: String = str(d.spawn_id)
				if initial.has(id) or initial.size() >= 128:
					continue
				var origin := Vector2(float(d.x), float(d.y))
				initial[id] = {"d": d, "origin": origin, "pos": origin, "dir": Vector2.DOWN, "timer": 0.0, "state": "idle", "face": "down"}
			rooms[room] = initial
			print("[HVM ANIMAL] room=", room, " instances=", initial.keys())
		var states: Dictionary = rooms[room]
		var nav = _navigation(str(first.map)) if not states.is_empty() else null
		var snapshot: Dictionary = {}
		for id in states:
			var a: Dictionary = states[id]
			var d: Dictionary = a.d
			var pos: Vector2 = a.pos
			var cfg: Dictionary = Behavior.for_scene(str(d.get("scene", "")), behaviors)
			if not a.get("nav_initialized", false):
				a.nav_initialized = true
				if bool(cfg.avoid_obstacles) and nav != null and nav.ready:
					var safe: Vector2 = nav.snap(pos)
					if safe != Vector2.INF:
						a.pos = safe
						a.origin = safe
						pos = safe
			var nearest := Vector2.INF
			var nearest_peer: int = 0
			var distance: float = clampf(float(cfg.chase_range) if str(a.state) in ["angry", "chase"] else float(d.get("detect", 48)), 0, 512)
			for peer in members:
				var p: Dictionary = net.players[peer]
				if p.get("has_pos", false) and pos.distance_to(p.pos) < distance and (int(a.get("target_peer", 0)) == 0 or int(a.get("target_peer", 0)) == int(peer)):
					nearest = p.pos
					nearest_peer = int(peer)
					distance = pos.distance_to(nearest)
			var temperament: String = str(cfg.personality)
			if temperament == "inherit": temperament = str(d.get("temperament", "shy"))
			var detected: bool = nearest != Vector2.INF
			var old_stress: float = float(a.get("stress", 0.0))
			var stress: float = clampf(old_stress + dt * (float(cfg.stress_gain) if detected else -float(cfg.stress_decay)), 0, 100)
			a.stress = stress
			a.emotion_age = float(a.get("emotion_age", 999.0)) + dt
			var event: String = ""
			if detected and not bool(a.get("emotion_detected", false)) and temperament in ["shy", "defensive", "aggressive"]:
				event = str(cfg.alert)
			if detected and old_stress < float(cfg.fear_at) and stress >= float(cfg.fear_at) and temperament in ["shy", "defensive"]:
				event = str(cfg.fear)
			var can_chase: bool = bool(cfg.react) and temperament in ["defensive", "aggressive"]
			var was_chasing: bool = str(a.state) in ["angry", "chase"]
			var angry: bool = can_chase and detected and nearest.distance_to(Vector2(a.origin)) <= float(cfg.chase_range) and (temperament == "aggressive" or stress >= float(cfg.anger_at) or was_chasing)
			a.calm_left = maxf(0.0, float(a.get("calm_left", 0.0)) - dt)
			if float(a.calm_left) > 0.0 or bool(a.get("returning", false)):
				angry = false
			if was_chasing:
				a.chase_age = float(a.get("chase_age", 0.0)) + dt
				if float(a.chase_age) >= float(cfg.chase_timeout): angry = false
			if angry and not was_chasing:
				a.target_peer = nearest_peer
				a.chase_age = 0.0
				a.angry_left = float(cfg.angry_time)
				event = str(cfg.angry)
			if was_chasing and not angry:
				event = str(cfg.lost)
				a.target_peer = 0
				a.returning = bool(cfg.return_home)
				a.calm_left = float(cfg.calm_time)
				a.stress = 0.0
				a.timer = 0.0
				a.state = "idle"
			if not event.is_empty() and (float(a.emotion_age) >= float(cfg.cooldown) or (angry and not was_chasing)):
				a.emotion_id = event
				a.emotion_seq = int(a.get("emotion_seq", 0)) + 1
				a.emotion_age = 0.0
				a.emotion_duration = float(cfg.duration) if behaviors.has(str(d.get("scene", "")).to_lower()) else alert_duration
			a.emotion_detected = detected
			var speed := 0.0
			if angry:
				a.dir = (nearest - pos).normalized()
				a.angry_left = maxf(0.0, float(a.get("angry_left", 0.0)) - dt)
				a.state = "angry" if float(a.angry_left) > 0.0 else "chase"
				if a.state == "chase": speed = clampf(float(d.get("run", 90)), 0, 200)
				var facing: Vector2 = a.dir
				if facing.length_squared() > 0.001:
					a.face = ("right" if facing.x > 0 else "left") if absf(facing.x) > absf(facing.y) else ("down" if facing.y > 0 else "up")
			elif detected and temperament in ["shy", "defensive"]:
				a.state = "flee"
				a.dir = (pos - nearest).normalized()
				speed = clampf(float(d.get("run", 90)), 0, 200)
				a.timer = 0.0
			else:
				a.timer -= dt
				if a.timer <= 0.0:
					a.state = "idle" if randf() < 0.35 else "wander"
					a.dir = Vector2.from_angle(randf() * TAU)
					a.timer = randf_range(1.0, 3.0)
				if a.state == "wander": speed = clampf(float(d.get("walk", 20)), 0, 100)
			var radius: float = clampf(float(cfg.chase_range) if angry or bool(a.get("returning", false)) else float(d.get("radius", 48)), 1, 512)
			var direction: Vector2 = a.dir
			var origin: Vector2 = a.origin
			var goal: Vector2 = pos + direction * radius
			if a.state == "chase": goal = nearest
			if float(a.calm_left) > 0.0 and not bool(a.get("returning", false)):
				a.state = "idle"
				speed = 0.0
			if bool(a.get("returning", false)):
				if pos.distance_to(origin) <= 3.0:
					a.returning = false
					a.state = "idle"
					speed = 0.0
				else:
					a.state = "return"
					goal = origin
					speed = clampf(float(d.get("walk", 20)), 0, 100)
			if goal.distance_to(origin) > radius: goal = origin + (goal-origin).normalized()*radius
			var next: Vector2 = pos
			if speed > 0.0:
				if bool(cfg.avoid_obstacles):
					if nav != null: next = nav.step(a, goal, speed, dt)
				else:
					next = pos.move_toward(goal,speed*dt)
			if next.distance_to(origin) > maxf(radius, pos.distance_to(origin)) + 0.01:
				next = pos
				a.nav_age = 999.0
			if speed <= 0.0:
				a.nav_path = PackedVector2Array()
				a.nav_age = 999.0
			var movement: Vector2 = next - pos
			a.pos = next
			if movement.length_squared() > 0.001:
				a.face = ("right" if movement.x > 0 else "left") if absf(movement.x) > absf(movement.y) else ("down" if movement.y > 0 else "up")
			elif a.state not in ["angry", "chase", "return"]:
				a.state = "idle"
			snapshot[id] = {"scene": str(d.get("scene", "")), "pos": a.pos, "face": a.face, "state": a.state, "emotion_seq": int(a.get("emotion_seq", 0)), "emotion_age": float(a.get("emotion_age", alert_duration)), "emotion_id": str(a.get("emotion_id", "alert")), "emotion_duration": float(a.get("emotion_duration", alert_duration))}
		for peer in members:
			var p: Dictionary = net.players[peer]
			net.cl_animals.rpc_id(peer, p.revision, p.map, snapshot)

func _navigation(path: String):
	var key := path.to_lower()
	if navigation_cache.has(key): return navigation_cache[key]
	var packed := load(path) as PackedScene
	if packed == null: return null
	var root := packed.instantiate()
	var nav := Navigation.new()
	nav.build(root)
	root.free()
	navigation_cache[key] = nav
	return nav

# Only public map-placed wild animals are migrated here. Pets and farm livestock stay separate.
func _is_map_animal(node: Node) -> bool:
	if not node is Node2D:
		return false
	var path: String = node.scene_file_path.to_lower()
	if not path.begins_with("res://scn/animals/"):
		return false
	return not path.get_file().get_basename() in ["ga", "ga_con"] and not path.contains("/farm/") and not path.contains("/pet/")

func _collect_placed(root: Node, node: Node, result: Dictionary) -> void:
	if node != root and _is_map_animal(node):
		result["map:" + str(root.get_path_to(node))] = node
		return
	for child in node.get_children():
		_collect_placed(root, child, result)

func _placed_definitions(path: String) -> Array:
	if net.same_map(path, net.PRIVATE_FARM):
		return []
	var key: String = path.to_lower()
	if placed_cache.has(key):
		return placed_cache[key]
	var result: Array = []
	var packed := load(path) as PackedScene
	if packed == null:
		return result
	# Off-tree instance: map and animal _ready/_process never run on server.
	var map_root := packed.instantiate()
	var found: Dictionary = {}
	_collect_placed(map_root, map_root, found)
	for id in found:
		var node: Node2D = found[id]
		var pos: Vector2 = node.global_position
		var walk: Variant = node.get("walk_speed")
		var run: Variant = node.get("run_speed")
		result.append({"spawn_id": str(id), "scene": node.scene_file_path, "x": pos.x, "y": pos.y, "walk": 20 if walk == null else walk, "run": 90 if run == null else run, "radius": 80, "detect": 48, "temperament": "shy"})
	map_root.free()
	placed_cache[key] = result
	return result

# Called before the destination map enters the tree, so legacy AI never starts.
func prepare_map(map_root: Node, path: String) -> void:
	clear_visuals()
	placed_nodes.clear()
	visual_map = map_root
	if net.same_map(path, net.PRIVATE_FARM):
		return
	_collect_placed(map_root, map_root, placed_nodes)
	for id in placed_nodes:
		var node: Node2D = placed_nodes[id]
		_strip_gameplay(node)
		_prepare_visual(node)
		node.hide()

func _prepare_visual(node: Node2D) -> void:
	# Network interpolation is done explicitly, not twice by physics interpolation.
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var label := node.get_node_or_null("NameLabel") as Label
	if label != null:
		# Components preview uses the stored top-left point as the text origin.
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		label.vertical_alignment = VERTICAL_ALIGNMENT_TOP

func _remove_visual(id: Variant) -> void:
	var node: Node2D = visuals[id].node
	if is_instance_valid(node):
		if placed_nodes.get(id) == node:
			EmotionPlayer.clear_emotion(node)
			node.hide()
		else:
			node.queue_free()
	visuals.erase(id)

func clear_visuals() -> void:
	for id in visuals.keys():
		_remove_visual(id)
	last_snapshot_signature = ""

func receive(path: String, snapshot: Dictionary) -> void:
	var current := get_tree().current_scene
	if current == null or not net.same_map(current.scene_file_path, path):
		return
	if current != visual_map:
		clear_visuals()
		placed_nodes.clear()
		visual_map = current
	for id in visuals.keys():
		if not snapshot.has(id):
			_remove_visual(id)
	for id in snapshot:
		var s: Dictionary = snapshot[id]
		if not visuals.has(id):
			var placed: Node2D = placed_nodes.get(id) as Node2D
			if is_instance_valid(placed):
				placed.global_position = s.pos
				placed.show()
				visuals[id] = {"node": placed, "target": s.pos}
		if not visuals.has(id):
			var scene: String = str(s.get("scene", id))
			if not scene.begins_with("res://scn/Animals/") or not ResourceLoader.exists(scene, "PackedScene"):
				continue
			var packed := load(scene) as PackedScene
			if packed == null:
				continue
			var instance := packed.instantiate() as Node2D
			if instance == null:
				continue
			_strip_gameplay(instance)
			_prepare_visual(instance)
			var parent: Node = current.find_child("YSort", true, false)
			if parent == null:
				parent = current
			parent.add_child(instance)
			instance.global_position = s.pos
			instance.reset_physics_interpolation()
			visuals[id] = {"node": instance, "target": s.pos}
		var entry: Dictionary = visuals[id]
		entry.target = s.pos
		var node: Node2D = entry.node
		if not is_instance_valid(node):
			visuals.erase(id)
			continue
		var emotion_seq := int(s.get("emotion_seq", 0))
		if emotion_seq > 0 and emotion_seq != int(entry.get("emotion_seq", 0)):
			entry.emotion_seq = emotion_seq
			EmotionPlayer.show_emotion(node, str(s.get("emotion_id", "alert")), float(s.get("emotion_age", 0.0)), true, float(s.get("emotion_duration", -1.0)))
		var sprite := node.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
		if sprite == null or sprite.sprite_frames == null:
			continue
		var face: String = str(s.face)
		var candidates: Array = ["idle_" + face, face] if s.state == "idle" else (["run_" + face, "walk_" + face, face] if s.state in ["flee", "chase"] else ["walk_" + face, face])
		if s.state == "angry":
			candidates = ["angry_" + face, "angry", "idle_" + face, face]
		for name_key in candidates:
			if sprite.sprite_frames.has_animation(name_key):
				if sprite.animation != name_key or not sprite.is_playing():
					sprite.play(name_key)
				if s.state == "idle" and name_key == face:
					sprite.pause()
				break
	var signature: String = str(snapshot.keys())
	if signature != last_snapshot_signature:
		last_snapshot_signature = signature
		print("[HVM ANIMAL] snapshot map=", path, " ids=", signature, " visuals=", visuals.size())

func _strip_gameplay(node: Node) -> void:
	# Preserve the visual ShadowCaster only; legacy AI and signal handlers must not run.
	var script := node.get_script() as Script
	if script != null and script.resource_path != "res://scripts/ShadowCaster.gd":
		for connection in node.get_incoming_connections():
			var sig: Signal = connection.signal
			var callback: Callable = connection.callable
			if sig.is_connected(callback):
				sig.disconnect(callback)
		node.set_script(null)
	if node is CollisionObject2D:
		node.collision_layer = 0
		node.collision_mask = 0
	if node is Area2D:
		node.monitoring = false
		node.monitorable = false
	for child in node.get_children():
		_strip_gameplay(child)
