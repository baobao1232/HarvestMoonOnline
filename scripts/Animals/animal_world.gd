extends Node
# Server owns simulation. One set of animals per Net room; no client input RPC.
const EmotionLibrary = preload("res://scripts/Emotion/library.gd")
const EmotionPlayer = preload("res://scripts/Emotion/player.gd")
const Behavior = preload("res://scripts/Animals/behavior_config.gd")
const Combat = preload("res://scripts/Animals/combat_config.gd")
var combat_catalog: Dictionary = {}
const Ecosystem = preload("res://scripts/Animals/ecosystem_config.gd")
var ecosystem_catalog: Dictionary = {}
const Navigation = preload("res://scripts/Animals/animal_navigation.gd")
var navigation_cache: Dictionary = {}
var behaviors: Dictionary = {}
var alert_duration := 3.0
var alert_cooldown := 1.0
const CONFIG := "res://data/animal_framework.json"
var definitions: Array = []
var rooms: Dictionary = {}
var livestock_polls: Dictionary = {}
var livestock_request_seq: int = 0
var visuals: Dictionary = {}
var elapsed := 0.0
var visual_map: Node
var net
var placed_nodes: Dictionary = {}
var placed_cache: Dictionary = {}
var last_snapshot_signature := ""
var debug_enabled := false
var animation_cache: Dictionary = {}
var dev_cache: Dictionary = {}
# Leave room for the RPC header, revision, map path and ENet overhead.
const SNAPSHOT_BUDGET := 1000
var snapshot_sequence: int = 0
var incoming_sequence: int = -1
var incoming_count: int = 0
var incoming_parts: Dictionary = {}
var oversized_warned: bool = false

func _ready() -> void:
	net = get_parent()
	behaviors = Behavior.catalog()
	combat_catalog = Combat.catalog()
	ecosystem_catalog = Ecosystem.catalog()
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
		_update_player_hurt_debug()
		var current := get_tree().current_scene
		if current != visual_map:
			clear_visuals()
			placed_nodes.clear()
			visual_map = current
		for entry: Dictionary in visuals.values():
			var node: Node2D = entry.node
			if is_instance_valid(node):
				_set_visual_position(node, node.global_position.lerp(entry.target, 1.0 - exp(-14.0 * delta)))
				if entry.has("action_anim"):
					var action_sprite := node.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
					if action_sprite != null and action_sprite.sprite_frames != null:
						entry.action_age = float(entry.action_age) + delta
						if entry.has("natural_spec"):
							Ecosystem.pose_sequence(action_sprite, str(entry.action_anim), entry.natural_spec, float(entry.action_age))
						else:
							Behavior.pose_animation(action_sprite,str(entry.action_anim),float(entry.action_age))
	else:
		clear_visuals()

func _tick_server(dt: float) -> void:
	for room in rooms.keys():
		if not net._rooms.has(room):
			rooms.erase(room)
			livestock_polls.erase(room)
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
		if net.same_map(str(first.map), net.PRIVATE_FARM):
			_poll_livestock(str(room), first)
		var nav = _navigation(str(first.map)) if not states.is_empty() else null
		var snapshot: Dictionary = {}
		for id in states:
			var a: Dictionary = states[id]
			var d: Dictionary = a.d
			var pos: Vector2 = a.pos
			var scene_path: String = str(d.get("scene", ""))
			var cfg: Dictionary = Behavior.for_scene(scene_path, behaviors)
			var combat: Dictionary = Combat.for_scene(scene_path, combat_catalog)
			if bool(combat.enabled):
				cfg.bite_cooldown = clampf(float(combat.cooldown), 0.1, 60.0)
				if not a.has("hp"):
					a.hp = clampi(int(combat.max_hp), 1, 100000)
			if not animation_cache.has(scene_path):
				animation_cache[scene_path] = Behavior.animation_frames(scene_path)
			var frames: SpriteFrames = animation_cache[scene_path]
			var dev: Dictionary = _dev_settings(scene_path)
			if bool(dev.get("enabled", false)) and not bool(d.get("owned_livestock", false)):
				# Bypass all AI, navigation, stress and reactions on the server.
				a.pos = a.origin
				a.state = "dev"
				snapshot[id] = {"a":"dev", "b":0.0, "c":0.0, "d":"-", "e":"DEV", "f":false, "g":float(cfg.anger_at), "h":"", "i":scene_path, "j":a.origin, "k":"down", "l":"dev", "m":0, "n":999.0, "o":"", "p":0.0, "q":str(dev.get("animation", ""))}
				continue
			var eco := Ecosystem.for_scene(scene_path, ecosystem_catalog)
			var livestock: bool = bool(d.get("owned_livestock", false)) or str(eco.kind) == "livestock"
			if livestock: eco["kind"] = "livestock"
			if livestock:
				# Livestock never treat nearby players as threats. Keep physical collision.
				if str(a.state) in ["angry", "chase", "attack", "flee", "return"]:
					a.state = "idle"
					a.timer = 0.0
				for key in ["target_peer", "memory_peer", "memory_left", "stress", "calm_left"]:
					a[key] = 0
				a.returning = false
				a.emotion_detected = false
			if TimeManager.synced and not Ecosystem.is_present(eco, int(TimeManager.season), str(WeatherManager.current_weather), int(TimeManager.hour) * 60 + int(TimeManager.minute)):
				if not bool(a.get("eco_hidden", false)):
					states[id] = {"d": d, "origin": a.origin, "pos": a.origin, "dir": Vector2.DOWN, "timer": 0.0, "state": "idle", "face": "down", "eco_hidden": true}
					print("[HVM ECOSYSTEM] despawn ", id)
				continue
			if bool(a.get("eco_hidden", false)):
				a.erase("eco_hidden")
				print("[HVM ECOSYSTEM] spawn ", id)
			var owned: bool = bool(d.get("owned_livestock", false))
			if not a.get("nav_initialized", false):
				a.nav_initialized = true
				if (bool(cfg.avoid_obstacles) or owned) and nav != null and nav.ready:
					var safe: Vector2 = _livestock_safe_spawn(nav, pos, states, id, members) if owned else nav.snap(pos)
					if safe != Vector2.INF:
						a.pos = safe
						a.origin = safe
						pos = safe
						if owned:
							a.nav_path = PackedVector2Array()
							a.nav_goal = Vector2.INF
							a.timer = 0.0
							print("[HVM LIVESTOCK] ", id, " safe spawn=", safe)
					elif owned:
						push_warning("[HVM LIVESTOCK] no free navigation cell for " + str(id))
				elif owned:
					push_warning("[HVM LIVESTOCK] farm navigation unavailable for " + str(id))
			# Owned farm animals sleep outdoors at night until housing is implemented.
			if bool(d.get("owned_livestock", false)) and TimeManager.synced and (TimeManager.hour >= 20 or TimeManager.hour < 6):
				a.state = "sleep"
				_wander_reset(a)
				a.erase("natural_age")
				a.nav_path = PackedVector2Array()
				a.nav_age = 999.0
				var sleep_anim: String = ""
				if frames != null:
					for candidate in ["sleep_" + str(a.face), "ngu_" + str(a.face), "sleep", "ngu"]:
						if frames.has_animation(candidate) and frames.get_frame_count(candidate) > 0:
							sleep_anim = candidate
							break
				snapshot[id] = {"a":"sleep","b":0.0,"c":0.0,"d":"-","e":"calm","f":false,"g":float(cfg.anger_at),"h":"","i":scene_path,"j":a.pos,"k":a.face,"l":"sleep","m":0,"n":999.0,"o":"","p":0.0,"q":sleep_anim}
				continue
			var nearest := Vector2.INF
			var nearest_peer: int = 0
			var distance: float = clampf(float(cfg.chase_range) if str(a.state) in ["angry", "chase", "attack"] else float(d.get("detect", 48)), 0, 512)
			for peer in members:
				var p: Dictionary = net.players[peer]
				if not livestock and p.get("has_pos", false) and pos.distance_to(p.pos) < distance and (int(a.get("target_peer", 0)) == 0 or int(a.get("target_peer", 0)) == int(peer)):
					nearest = p.pos
					nearest_peer = int(peer)
					distance = pos.distance_to(nearest)
			var temperament: String = str(cfg.personality)
			if temperament == "inherit": temperament = str(d.get("temperament", "shy"))
			if livestock: temperament = "calm"
			var detected: bool = nearest != Vector2.INF
			# Remember the last nearby player across brief breaks in detection.
			var memory: float = maxf(0.0, float(a.get("memory_left", 0.0)) - dt)
			var remembered: int = int(a.get("memory_peer", 0))
			if detected:
				remembered = nearest_peer
				memory = clampf(float(cfg.stress_memory), 0.0, 30.0)
			if not members.has(remembered):
				remembered = 0
				memory = 0.0
			var pursued: bool = detected
			if not detected and memory > 0.0 and remembered != 0 and temperament in ["shy", "defensive", "aggressive"]:
				var remembered_player: Dictionary = net.players.get(remembered, {})
				if bool(remembered_player.get("has_pos", false)):
					var remembered_pos: Vector2 = remembered_player.pos
					var extended: float = clampf(float(d.get("detect", 48)) * float(cfg.pursuit_factor), 0.0, 512.0)
					if pos.distance_to(remembered_pos) <= extended:
						pursued = true
						nearest = remembered_pos
						nearest_peer = remembered
			a.memory_left = memory
			a.memory_peer = remembered if memory > 0.0 else 0
			var old_stress: float = float(a.get("stress", 0.0))
			var change: float = float(cfg.stress_gain) if pursued else (0.0 if memory > 0.0 else -float(cfg.stress_decay))
			var stress: float = clampf(old_stress + dt * change, 0, 100)
			a.stress = stress
			a.emotion_age = float(a.get("emotion_age", 999.0)) + dt
			var event: String = ""
			if detected and not bool(a.get("emotion_detected", false)) and temperament in ["shy", "defensive", "aggressive"]:
				event = str(cfg.alert)
			if detected and old_stress < float(cfg.fear_at) and stress >= float(cfg.fear_at) and temperament in ["shy", "defensive"]:
				event = str(cfg.fear)
			var can_chase: bool = bool(cfg.react) and temperament in ["defensive", "aggressive"]
			var was_chasing: bool = str(a.state) in ["angry", "chase", "attack"]
			var angry: bool = can_chase and pursued and nearest.distance_to(Vector2(a.origin)) <= float(cfg.chase_range) and (temperament == "aggressive" or stress >= float(cfg.anger_at) or was_chasing)
			a.calm_left = maxf(0.0, float(a.get("calm_left", 0.0)) - dt)
			if float(a.calm_left) > 0.0 or bool(a.get("returning", false)):
				angry = false
			if was_chasing and str(a.state) != "angry":
				a.chase_age = float(a.get("chase_age", 0.0)) + dt
				if float(a.chase_age) >= float(cfg.chase_timeout): angry = false
			if angry and not was_chasing:
				a.target_peer = nearest_peer
				a.chase_age = 0.0
				a.action_anim = str(cfg.threat_animation)
				a.action_duration = Behavior.animation_duration(frames, str(a.action_anim))
				a.action_age = 0.0
				a.bite_wait = 0.0
				a.state = "angry" if float(a.action_duration) > 0.0 else "chase"
				event = str(cfg.angry)
			if was_chasing and not angry:
				event = str(cfg.lost)
				a.target_peer = 0
				a.returning = bool(cfg.return_home)
				a.calm_left = float(cfg.calm_time)
				a.stress = 0.0
				a.memory_left = 0.0
				a.memory_peer = 0
				a.timer = 0.0
				a.state = "idle"
			if not event.is_empty() and (float(a.emotion_age) >= float(cfg.cooldown) or (angry and not was_chasing)):
				a.emotion_id = event
				a.emotion_seq = int(a.get("emotion_seq", 0)) + 1
				a.emotion_age = 0.0
				a.emotion_duration = float(cfg.duration) if behaviors.has(str(d.get("scene", "")).to_lower()) else alert_duration
			a.emotion_detected = detected
			# Routine yields to threats, return-home, and nearby players.
			if str(a.state) in ["sleep", "feed"]:
				a.state = "idle"
				a.timer = 0.0
			# Ambient actions never grant food, products or care credit.
			var actions: Array[Dictionary] = Ecosystem.natural_actions(eco)
			var natural_ok: bool = not actions.is_empty() and not pursued and not angry and not was_chasing and not bool(a.get("returning", false)) and float(a.calm_left) <= 0.0
			if not natural_ok:
				a.erase("natural_age")
				a.erase("natural_wait_after")
				a.natural_wait_left = maxf(float(a.get("natural_wait_left", 0.0)), 1.5)
				if str(a.state) == "natural":
					a.state = "idle"
					a.timer = 0.0
			else:
				a.natural_wait_left = maxf(0.0, float(a.get("natural_wait_left", 0.0)) - dt)
				if a.has("natural_age"):
					a.natural_age = float(a.natural_age) + dt
					if float(a.natural_age) >= float(a.natural_duration):
						a.erase("natural_age")
						a.natural_wait_left = maxf(0.0, float(a.get("natural_wait_after", 0.0)))
						a.erase("natural_wait_after")
						_wander_rest(a, 1.2, 3.0)
				elif str(a.state) == "idle" and float(a.get("timer", 0.0)) <= dt and float(a.natural_wait_left) <= 0.0 and int(a.get("walks_since_action", 0)) >= 1:
					# One configured action attempt after a completed walk/rest cycle.
					var due: Array[int] = []
					for i in range(actions.size()):
						if bool(actions[i].get("enabled", false)): due.append(i)
					due.shuffle()
					var previous: int = int(a.get("ambient_last", -1))
					if due.size() > 1 and due.has(previous):
						due.erase(previous)
						due.append(previous)
					for i in due:
						var natural: Dictionary = actions[i]
						var wait_min: float = maxf(0.0, float(natural.get("wait_min", 3.0)))
						var wait_max: float = maxf(wait_min, float(natural.get("wait_max", 8.0)))
						var chance: float = clampf(float(natural.get("chance", 30.0)), 0.0, 100.0)
						if randf() * 100.0 > chance:
							a.natural_wait_left = randf_range(wait_min, wait_max)
							break
						var anim: String = str(natural.get("anim", ""))
						var mirrored := false
						if bool(natural.get("directional", false)):
							var picked: Dictionary = Ecosystem.direction_pick(frames, anim, str(a.face))
							anim = str(picked.anim)
							mirrored = bool(picked.flip)
						if anim.is_empty() or frames == null or not frames.has_animation(anim) or frames.get_frame_count(anim) <= 0:
							a.natural_wait_left = randf_range(wait_min, wait_max)
							break
						var low := clampi(int(natural.get("repeat_min", 3)), 1, 50)
						var repeats := randi_range(low, maxi(low, clampi(int(natural.get("repeat_max", 4)), 1, 50)))
						var count: int = frames.get_frame_count(anim)
						var limits: Vector2i = Ecosystem.direction_range(natural, str(a.face), count)
						var spec := Vector4i(int(natural.get("mode", 2)), limits.x, limits.y, repeats)
						var order := Ecosystem.sequence(frames, anim, spec.x, spec.y, spec.z, spec.w)
						var duration := Ecosystem.sequence_duration(frames, anim, order)
						if duration > 0.0:
							a.natural_age = 0.0
							a.natural_wait_after = randf_range(wait_min, wait_max)
							_wander_reset(a)
							a.ambient_last = i
							a.walks_since_action = 0
							a.natural_duration = duration
							a.natural_anim = anim
							a.natural_spec = spec
							a.natural_flip = mirrored
							break
						a.natural_wait_left = randf_range(wait_min, wait_max)
				if a.has("natural_age"):
					a.state = "natural"
					a.nav_path = PackedVector2Array()
					a.nav_age = 999.0
					snapshot[id] = {"a":"natural","b":stress,"c":memory,"d":"-","e":temperament,"f":can_chase,"g":float(cfg.anger_at),"h":str(cfg.angry),"i":scene_path,"j":a.pos,"k":a.face,"l":"natural","m":int(a.get("emotion_seq",0)),"n":float(a.get("emotion_age",alert_duration)),"o":str(a.get("emotion_id","alert")),"p":float(a.get("emotion_duration",alert_duration)),"q":str(a.natural_anim),"r":float(a.natural_age),"u":a.natural_spec,"v":bool(a.get("natural_flip", false))}
					continue
			var speed := 0.0
			var combat_goal := Vector2.INF
			if angry:
				a.dir = (nearest - pos).normalized()
				# Only wait for the actual one-shot animation. No arbitrary angry delay.
				if a.state in ["angry", "attack"] and was_chasing:
					a.action_age = float(a.get("action_age", 0.0)) + dt
					if a.state == "attack" and bool(combat.enabled):
						_combat_hit(a, combat, frames, members, str(id))
					if float(a.action_age) >= float(a.get("action_duration", 0.0)):
						if a.state == "attack": a.bite_wait = maxf(0.1,float(cfg.bite_cooldown)) + (dt if bool(combat.enabled) else 0.0)
						a.state = "chase"
				if a.state == "chase":
					a.bite_wait = maxf(0.0,float(a.get("bite_wait",0.0))-dt)
					var next_face := _combat_face(nearest - pos, str(a.face))
					if bool(combat.enabled):
						var plan := _combat_plan(combat, frames, str(cfg.bite_animation), pos, nearest, next_face, clampf(float(cfg.attack_distance),8.0,64.0))
						next_face = str(plan.face)
						combat_goal = Vector2(plan.goal)
					var next_bite: String = Combat.attack_animation(frames,str(cfg.bite_animation),combat,next_face) if bool(combat.enabled) else str(cfg.bite_animation)
					var bite_duration: float = Behavior.animation_duration(frames,next_bite)
					var in_range: bool = _combat_overlaps(combat,pos,next_face,nearest) if bool(combat.enabled) else pos.distance_to(nearest) <= float(cfg.attack_distance) + 2.0
					if in_range and bite_duration > 0.0 and float(a.bite_wait) <= 0.0:
						a.state = "attack"
						a.action_anim = next_bite
						a.action_duration = bite_duration
						a.action_age = 0.0
						if bool(combat.enabled):
							a.attack_face = next_face
							a.attack_peer = nearest_peer
							a.hit_checked = false
							_combat_hit(a, combat, frames, members, str(id))
					else:
						speed = clampf(float(d.get("run", 90)), 0, 200)
				var facing: Vector2 = a.dir
				if a.state == "attack" and bool(combat.enabled):
					a.face = str(a.get("attack_face", a.face))
				elif facing.length_squared() > 0.001:
					a.face = ("right" if facing.x > 0 else "left") if absf(facing.x) > absf(facing.y) else ("down" if facing.y > 0 else "up")
			elif pursued and temperament in ["shy", "defensive"]:
				a.state = "flee"
				a.dir = (pos - nearest).normalized()
				speed = clampf(float(d.get("run", 90)), 0, 200)
				a.timer = 0.0
			else:
				if not str(a.state) in ["idle", "wander"]:
					_wander_rest(a, 1.5, 3.5)
				if str(a.state) == "idle":
					a.timer = float(a.get("timer", 0.0)) - dt
					if float(a.timer) <= 0.0 and float(a.calm_left) <= 0.0 and not bool(a.get("returning", false)):
						var walk_speed: float = clampf(float(d.get("walk", 20)), 0.0, 100.0)
						var reach: float = clampf(float(d.get("radius", _wander_radius(walk_speed))), 24.0, 512.0) if owned else _wander_radius(walk_speed)
						var target: Vector2 = _wander_pick(a, nav, reach, walk_speed, owned or bool(cfg.avoid_obstacles))
						if target.is_finite():
							a.wander_goal = target
							a.nav_goal = Vector2.INF
							a.state = "wander"
							a.wander_left = clampf(pos.distance_to(target) / maxf(walk_speed, 1.0) * 3.0 + 3.0, 4.0, 30.0)
						else:
							_wander_rest(a, 2.0, 5.0)
				if str(a.state) == "wander":
					a.wander_left = float(a.get("wander_left", 0.0)) - dt
					var committed: Vector2 = a.get("wander_goal", Vector2.INF)
					if not committed.is_finite() or pos.distance_to(committed) <= 1.5 or float(a.wander_left) <= 0.0:
						_wander_rest(a, 2.0, 5.0)
					else:
						speed = clampf(float(d.get("walk", 20)), 0, 100)
			var radius: float = clampf(float(cfg.chase_range), 1, 512) if angry or bool(a.get("returning", false)) else (clampf(float(d.get("radius", _wander_radius(float(d.get("walk", 20))))), 24.0, 512.0) if owned else _wander_radius(float(d.get("walk", 20))))
			var direction: Vector2 = a.dir
			var origin: Vector2 = a.origin
			var goal: Vector2 = pos + direction * radius
			if str(a.state) == "wander": goal = a.get("wander_goal", pos)
			elif a.has("wander_goal"): _wander_reset(a)
			if a.state == "chase":
				var stop_distance: float = clampf(float(cfg.attack_distance), 8.0, 64.0)
				if bool(combat.enabled):
					if combat_goal.is_finite():
						goal = combat_goal
						if pos.distance_to(goal) <= 0.25: speed = 0.0
					else:
						speed = 0.0
				else:
					goal = nearest - direction * stop_distance
					if pos.distance_to(nearest) <= stop_distance: speed = 0.0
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
			var prior_path: PackedVector2Array = a.get("nav_path", PackedVector2Array())
			var prior_goal: Vector2 = a.get("nav_goal", Vector2.INF)
			if speed > 0.0:
				if owned or bool(cfg.avoid_obstacles):
					if nav != null and nav.ready: next = nav.step(a, goal, speed, dt)
				else:
					next = pos.move_toward(goal,speed*dt)
			# Dynamic bodies are not in the static navigation grid. Reject steps
			# that cross their personal space, while allowing escape from overlap.
			for peer in members:
				var other: Dictionary = net.players[peer]
				if other.get("has_pos", false):
					var clearance: float = maxf(8.0, float(cfg.attack_distance)) if angry and int(peer) == nearest_peer else 8.0
					if _blocked_step(pos, next, other.pos, clearance):
						next = pos
						break
			for other_id in states:
				if other_id != id and _blocked_step(pos, next, states[other_id].pos, 8.0):
					next = pos
					break
			if next.distance_to(origin) > maxf(radius, pos.distance_to(origin)) + 0.01:
				next = pos
				a.nav_age = 999.0
			var movement: Vector2 = next - pos
			a.pos = next
			if str(a.state) == "wander":
				if movement.length_squared() <= 0.001:
					a.wander_blocked = float(a.get("wander_blocked", 0.0)) + dt
					a.nav_path = prior_path
					a.nav_goal = prior_goal
					if float(a.wander_blocked) >= 0.6:
						_wander_rest(a, 2.0, 4.5)
				else:
					a.wander_blocked = 0.0
					a.wander_travel = float(a.get("wander_travel", 0.0)) + movement.length()
					var target_face: String = _combat_face(movement, str(a.face))
					# Require stable direction before changing the displayed walk animation.
					if target_face == str(a.get("wander_face", "")):
						a.wander_face_age = float(a.get("wander_face_age", 0.0)) + dt
					else:
						a.wander_face = target_face
						a.wander_face_age = 0.0
					if float(a.wander_face_age) >= 0.15 or str(a.get("wander_last_face", "")) == "":
						a.face = target_face
						a.wander_last_face = target_face
			else:
				if speed <= 0.0 or movement.length_squared() <= 0.001:
					a.nav_path = PackedVector2Array()
					a.nav_age = 999.0
				if movement.length_squared() > 0.001:
					a.face = ("right" if movement.x > 0 else "left") if absf(movement.x) > absf(movement.y) else ("down" if movement.y > 0 else "up")
				elif a.state not in ["angry", "chase", "attack", "return", "flee"]:
					a.state = "idle"
			var debug_peer: int = int(a.get("target_peer", 0))
			if debug_peer == 0: debug_peer = int(a.get("memory_peer", 0))
			var debug_name: String = str(net.players.get(debug_peer, {}).get("name", "-"))
			snapshot[id] = {"a": a.state, "b": float(a.stress), "c": float(a.get("memory_left", 0.0)), "d": debug_name, "e": temperament, "f": can_chase, "g": float(cfg.anger_at), "h": str(cfg.angry), "i": str(d.get("scene", "")), "j": a.pos, "k": a.face, "l": "idle" if a.state in ["chase", "wander"] and movement.length_squared() <= 0.001 else a.state, "m": int(a.get("emotion_seq", 0)), "n": float(a.get("emotion_age", alert_duration)), "o": str(a.get("emotion_id", "alert")), "p": float(a.get("emotion_duration", alert_duration))}
			if a.state in ["angry", "attack"]:
				snapshot[id]["q"] = str(a.get("action_anim", ""))
				snapshot[id]["r"] = float(a.get("action_age", 0.0))
		for id in snapshot:
			var data: Dictionary = states[id].d
			if bool(data.get("owned_livestock", false)):
				snapshot[id]["s"] = str(data.get("animal_name", ""))
				snapshot[id]["t"] = int(data.get("age_days", 0))
				snapshot[id]["w"] = int(data.get("cold", 0))
				snapshot[id]["x"] = bool(data.get("sick", false))
				snapshot[id]["y"] = int(data.get("happiness", 50))
				snapshot[id]["hunger"] = int(data.get("hunger", 0))
				snapshot[id]["friendship"] = int(data.get("friendship", 0))
				snapshot[id]["sex"] = str(data.get("sex", ""))
				snapshot[id]["feed_item"] = str(data.get("feed_item", ""))
				snapshot[id]["product_stock"] = data.get("product_stock", {})
				snapshot[id]["pregnant_until"] = data.get("pregnant_until", null)
		snapshot_sequence += 1
		var packets: Array[Dictionary] = _snapshot_packets(snapshot, snapshot_sequence)
		for peer in members:
			var p: Dictionary = net.players[peer]
			for packet in packets:
				net.cl_animals.rpc_id(peer, p.revision, p.map, packet)

# Combat: server validates one hit per attack, then commits HP through Net.
func _combat_face(direction: Vector2, fallback: String) -> String:
	if direction.length_squared() <= 0.001: return fallback
	if absf(direction.x) > absf(direction.y): return "right" if direction.x > 0.0 else "left"
	return "down" if direction.y > 0.0 else "up"

# Body Hurtbox, separate from the 11x4 foot collision. Measured from Player.tscn
# and opaque idle frames: sprite position (-1,-13), body union x=-13..11, y=-25..3.
const PLAYER_HURTBOX := Rect2(-13.0, -25.0, 24.0, 28.0)

func _combat_overlaps(cfg: Dictionary, origin: Vector2, face: String, target: Vector2) -> bool:
	var attack := Combat.local_rect(Combat.direction_config(cfg, face))
	attack.position += origin
	var hurt := PLAYER_HURTBOX
	hurt.position += target
	return attack.intersects(hurt)

func _combat_plan(cfg: Dictionary, frames: SpriteFrames, base: String, pos: Vector2, target: Vector2, preferred: String, clearance: float) -> Dictionary:
	var result := {"face":preferred,"goal":Vector2.INF}
	var faces: Array[String] = [preferred]
	for face_key in ["down","up","left","right"]:
		if face_key != preferred: faces.append(face_key)
	# Keep a valid current position; never start an attack solely from chase distance.
	for face_key in faces:
		if Combat.attack_animation(frames,base,cfg,face_key).is_empty(): continue
		if _combat_overlaps(cfg,pos,face_key,target):
			return {"face":face_key,"goal":pos}
	var best := INF
	var hurt := PLAYER_HURTBOX
	hurt.position += target
	for face_key in faces:
		if Combat.attack_animation(frames,base,cfg,face_key).is_empty(): continue
		var attack := Combat.local_rect(Combat.direction_config(cfg,face_key))
		# All origins at which the two rectangles overlap (inset by half a pixel).
		var lo := hurt.position - attack.end + Vector2(0.5,0.5)
		var hi := hurt.end - attack.position - Vector2(0.5,0.5)
		var candidates: Array[Vector2] = [pos.clamp(lo,hi), (lo+hi)*0.5, lo, hi, Vector2(lo.x,hi.y), Vector2(hi.x,lo.y)]
		for i in range(24):
			var radial := target + Vector2.from_angle(TAU*float(i)/24.0)*(clearance+0.5)
			candidates.append(radial.clamp(lo,hi))
		for candidate in candidates:
			if candidate.distance_to(target) < clearance + 0.01: continue
			if not _combat_overlaps(cfg,candidate,face_key,target): continue
			var score := pos.distance_squared_to(candidate)
			if score < best:
				best = score
				result = {"face":face_key,"goal":candidate}
	return result

func _combat_hit(a: Dictionary, cfg: Dictionary, frames: SpriteFrames, members: Dictionary, id: String) -> void:
	if bool(a.get("hit_checked", false)): return
	var anim: String = str(a.get("action_anim", ""))
	var hit_frame: int = Combat.attack_frame(frames, anim, cfg, str(a.attack_face))
	var hit_at: float = Combat.hit_time(frames, anim, hit_frame)
	if hit_at < 0.0 or float(a.action_age) + 0.000001 < hit_at: return
	a.hit_checked = true
	var peer: int = int(a.get("attack_peer", 0))
	var target: Dictionary = net.players.get(peer, {})
	var hit := false
	if members.has(peer) and bool(target.get("has_pos", false)):
		hit = _combat_overlaps(cfg, Vector2(a.pos), str(a.attack_face), Vector2(target.pos))
	if hit:
		var away: Vector2 = Vector2(target.pos) - Vector2(a.pos)
		if away.length_squared() < 0.001:
			match str(a.attack_face):
				"up": away = Vector2.UP
				"left": away = Vector2.LEFT
				"right": away = Vector2.RIGHT
				_: away = Vector2.DOWN
		net.apply_animal_hit(peer, int(cfg.damage), away.normalized())
	if bool(cfg.debug):
		var attack_rect := Combat.local_rect(Combat.direction_config(cfg,str(a.attack_face)))
		attack_rect.position += Vector2(a.pos)
		var target_pos: Vector2 = target.get("pos",Vector2.INF)
		print("[HVM COMBAT GEOMETRY] attack=",attack_rect," player_origin=",target_pos," hurtbox_local=",PLAYER_HURTBOX)
		print("[HVM COMBAT] ", "HIT" if hit else "MISS", " animal=", id, " peer=", peer, " frame=", hit_frame, " direction=", str(a.attack_face), " damage_config=", clampi(int(cfg.damage), 0, 10000), " (hit validation; HP commit via API)")

func _snapshot_packets(snapshot: Dictionary, sequence: int) -> Array[Dictionary]:
	var groups: Array[Dictionary] = []
	var group: Dictionary = {}
	for id in snapshot:
		group[id] = snapshot[id]
		var probe: Dictionary = {"_seq": sequence, "_part": 127, "_total": 128, "_data": group}
		if var_to_bytes(probe).size() > SNAPSHOT_BUDGET and group.size() > 1:
			group.erase(id)
			groups.append(group)
			group = {id: snapshot[id]}
	if not group.is_empty() or groups.is_empty():
		groups.append(group)
	var packets: Array[Dictionary] = []
	for i in range(groups.size()):
		var packet: Dictionary = {"_seq": sequence, "_part": i, "_total": groups.size(), "_data": groups[i]}
		if var_to_bytes(packet).size() > SNAPSHOT_BUDGET and not oversized_warned:
			oversized_warned = true
			push_warning("HVM Animal: single snapshot entry exceeds packet budget")
		packets.append(packet)
	return packets

# Compact keys reduce repeated ENet dictionary field names. Accept the old
# long-key format as well when reading snapshots.
# Read saved scene settings once per server run, including legacy soc.gd export.
func _dev_settings(path: String) -> Dictionary:
	if dev_cache.has(path): return dev_cache[path]
	var result: Dictionary = {"enabled":false, "animation":""}
	var packed := load(path) as PackedScene
	if packed != null:
		var root := packed.instantiate()
		if root != null:
			var enabled: bool = false
			for property in root.get_property_list():
				if str(property.name) == "dev_mode":
					enabled = bool(root.get("dev_mode"))
					break
			result.enabled = bool(root.get_meta("hvm_dev_mode", enabled))
			var sprite := root.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
			if sprite != null:
				result.animation = str(root.get_meta("hvm_dev_animation", str(sprite.animation)))
			root.free()
	dev_cache[path] = result
	return result

func _decode_snapshot_entry(raw: Dictionary) -> Dictionary:
	if raw.has("scene"):
		return raw
	var keys := ["ai_state", "stress", "memory", "debug_target", "personality", "react", "anger_at", "angry_mapping", "scene", "pos", "face", "state", "emotion_seq", "emotion_age", "emotion_id", "emotion_duration", "action_anim", "action_age", "animal_name", "age_days", "natural_spec", "natural_flip", "cold", "sick", "happiness"]
	var result: Dictionary = {}
	for i in range(keys.size()):
		var key := String.chr(97 + i)
		if raw.has(key):
			result[keys[i]] = raw[key]
	for key in ["hunger", "friendship", "sex", "feed_item", "product_stock", "pregnant_until"]:
		if raw.has(key):
			result[key] = raw[key]
	return result

func _blocked_step(start: Vector2, finish: Vector2, center: Vector2, clearance: float) -> bool:
	var delta: Vector2 = finish - start
	if delta.length_squared() < 0.000001:
		return false
	var initial: Vector2 = start - center
	# If already intersecting, permit motion outward, not deeper inside.
	if initial.length_squared() < clearance * clearance:
		return initial.dot(delta) < 0.0 or finish.distance_squared_to(center) <= initial.length_squared()
	var t: float = clampf((center - start).dot(delta) / delta.length_squared(), 0.0, 1.0)
	return (start + delta * t).distance_squared_to(center) < clearance * clearance - 0.001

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
		var parent: Node = _visual_parent(map_root)
		if node.get_parent() != parent:
			var old_transform: Transform2D = node.global_transform
			# Runtime-only reparent; the original packed-scene owner is not needed.
			node.owner = null
			node.get_parent().remove_child(node)
			parent.add_child(node)
			node.global_transform = old_transform
		_prepare_visual(node)
		_attach_sort_anchor(node)
		_set_body_collision(node, false)
		node.hide()

func _prepare_visual(node: Node2D) -> void:
	# Use the common feet projection with the configured marker as origin.
	var shadow := node.get_node_or_null("Shadow") as Sprite2D
	if shadow != null and shadow.get_script() != null and shadow.get_script().resource_path == "res://scripts/ShadowCaster.gd":
		if int(shadow.get("shadow_type")) == 0 and str(shadow.get("foot_path")) == "../Marker2D" and node.get_node_or_null("Marker2D") is Node2D:
			shadow.set("anchor_to_marker_pixels", true)
	# The visual sort anchor owns Z=1; the body inherits it without adding Z.
	node.z_as_relative = true
	node.z_index = 0
	node.y_sort_enabled = false
	var body_sprite := node.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if body_sprite != null:
		body_sprite.z_as_relative = true
		body_sprite.z_index = 0
		body_sprite.y_sort_enabled = false
	# Network interpolation is done explicitly, not twice by physics interpolation.
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var label := node.get_node_or_null("NameLabel") as Label
	if label != null:
		# Components preview uses the stored top-left point as the text origin.
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		label.vertical_alignment = VERTICAL_ALIGNMENT_TOP

# Player.tscn: idle frame bottom = 48, centered 64px frame, sprite Y=-13.
# Its visible feet are 3px below the existing Player sort origin. Keep that
# established sort convention; do not move or modify Player/Animal hitboxes.
const PLAYER_SORT_FOOT_BIAS := 3.0

func _visual_foot_y(node: Node2D) -> float:
	var sprite := node.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if sprite == null or sprite.sprite_frames == null:
		return node.global_position.y + PLAYER_SORT_FOOT_BIAS
	var frames := sprite.sprite_frames
	var normal: Array[StringName] = []
	for anim in frames.get_animation_names():
		var name_key: String = str(anim).to_lower()
		if name_key in ["up", "down", "left", "right"] or name_key.begins_with("idle") or name_key.begins_with("walk") or name_key.begins_with("run"):
			normal.append(StringName(anim))
	if normal.is_empty():
		for anim in frames.get_animation_names():
			normal.append(StringName(anim))
	var bottom: float = -INF
	for anim in normal:
		for i in range(frames.get_frame_count(anim)):
			var tex := frames.get_frame_texture(anim, i)
			if tex == null:
				continue
			var img := tex.get_image()
			if img == null or img.is_empty():
				continue
			var used := img.get_used_rect()
			if not used.has_area():
				continue
			var edge: float = float(used.end.y)
			if sprite.flip_v:
				edge = float(img.get_height() - used.position.y)
			if sprite.centered:
				edge -= float(img.get_height()) * 0.5
			var foot: Vector2 = sprite.global_transform * (sprite.offset + Vector2(0.0, edge))
			bottom = maxf(bottom, foot.y)
	return bottom if bottom != -INF else node.global_position.y + PLAYER_SORT_FOOT_BIAS

func _attach_sort_anchor(node: Node2D) -> void:
	# Sort the actor subtree at the visible foot line, not the padded sprite
	# or physics origin. The actor's original world transform is preserved.
	var parent := node.get_parent() as Node2D
	if parent == null or node.has_meta("hvm_sort_anchor"):
		return
	var original: Transform2D = node.global_transform
	var sort_point := Vector2(original.origin.x, _visual_foot_y(node) - PLAYER_SORT_FOOT_BIAS)
	var manual := node.get_node_or_null("YSortAnchor") as Marker2D
	if manual != null:
		# This marker is the actual sort origin, not a physical or shadow offset.
		sort_point = manual.global_position
	var anchor := Node2D.new()
	anchor.name = "HVMAnimalSortAnchor"
	anchor.z_as_relative = true
	anchor.z_index = 1
	anchor.y_sort_enabled = false
	anchor.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	parent.add_child(anchor, true)
	anchor.global_position = sort_point
	node.owner = null
	parent.remove_child(node)
	anchor.add_child(node)
	node.global_transform = original
	node.set_meta("hvm_sort_anchor", anchor)

func _set_visual_position(node: Node2D, pos: Vector2) -> void:
	var anchor := node.get_parent() as Node2D
	if node.has_meta("hvm_sort_anchor") and is_instance_valid(anchor) and node.get_meta("hvm_sort_anchor") == anchor:
		# Translation only: the body, collision and all visual children retain
		# exactly the same world positions as in the existing interpolation.
		anchor.global_position += pos - node.global_position
	else:
		node.global_position = pos

func _visual_parent(map_root: Node) -> Node:
	var parent := map_root.find_child("YSort", true, false) as Node2D
	if parent == null:
		return map_root
	parent.y_sort_enabled = true
	return parent

func _set_body_collision(node: Node2D, enabled: bool) -> void:
	# Local movement uses the existing world collision bit. Server remains
	# authoritative for animal motion. Detect areas stay disabled.
	if node is PhysicsBody2D:
		node.collision_layer = 1 if enabled else 0
		node.collision_mask = 0

func _remove_visual(id: Variant) -> void:
	var node: Node2D = visuals[id].node
	if is_instance_valid(node):
		if placed_nodes.get(id) == node:
			EmotionPlayer.clear_emotion(node)
			var debug_label := node.get_node_or_null("HVMAnimalDebug")
			if debug_label != null: debug_label.hide()
			_set_body_collision(node, false)
			node.hide()
		else:
			var anchor := node.get_parent() as Node2D
			if node.has_meta("hvm_sort_anchor") and is_instance_valid(anchor) and node.get_meta("hvm_sort_anchor") == anchor:
				anchor.queue_free()
			else:
				node.queue_free()
	visuals.erase(id)

func clear_visuals() -> void:
	for id in visuals.keys():
		_remove_visual(id)
	last_snapshot_signature = ""
	incoming_sequence = -1
	incoming_count = 0
	incoming_parts.clear()

func receive(path: String, snapshot: Dictionary) -> void:
	var current := get_tree().current_scene
	if current == null or not net.same_map(current.scene_file_path, path):
		return
	if current != visual_map:
		clear_visuals()
		placed_nodes.clear()
		visual_map = current
	# A lost chunk must never be interpreted as a missing animal.
	# Commit only complete snapshots; newer ticks replace incomplete ones.
	if snapshot.has("_seq"):
		var sequence: int = int(snapshot.get("_seq", -1))
		var part: int = int(snapshot.get("_part", -1))
		var total: int = int(snapshot.get("_total", 0))
		var data: Variant = snapshot.get("_data")
		if sequence < 0 or total < 1 or total > 128 or part < 0 or part >= total or not data is Dictionary:
			return
		if sequence < incoming_sequence:
			return
		if sequence > incoming_sequence:
			incoming_sequence = sequence
			incoming_count = total
			incoming_parts.clear()
		if incoming_count != total:
			return
		incoming_parts[part] = data
		if incoming_parts.size() != total:
			return
		var complete: Dictionary = {}
		for i in range(total):
			complete.merge(incoming_parts[i], true)
		incoming_parts.clear()
		incoming_count = 0
		snapshot = complete
	for id in visuals.keys():
		if not snapshot.has(id):
			_remove_visual(id)
	for id in snapshot:
		var s: Dictionary = _decode_snapshot_entry(snapshot[id])
		if visuals.has(id) and str(id).begins_with("owned:") and str(visuals[id].get("scene", "")) != str(s.get("scene", "")):
			_remove_visual(id)
		if not visuals.has(id):
			var placed: Node2D = placed_nodes.get(id) as Node2D
			if is_instance_valid(placed):
				_set_visual_position(placed, s.pos)
				_set_body_collision(placed, true)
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
			var parent: Node = _visual_parent(current)
			if str(id).begins_with("owned:"):
				_ensure_livestock_shadow(instance)
			_prepare_visual(instance)
			parent.add_child(instance)
			_attach_sort_anchor(instance)
			_set_body_collision(instance, true)
			if str(id).begins_with("owned:"):
				_ensure_livestock_collision(instance)
			_set_visual_position(instance, s.pos)
			instance.reset_physics_interpolation()
			visuals[id] = {"node": instance, "target": s.pos, "scene": scene}
		var entry: Dictionary = visuals[id]
		entry.target = s.pos
		if str(id).begins_with("owned:"):
			entry.livestock_data = s
		var node: Node2D = entry.node
		if not is_instance_valid(node):
			visuals.erase(id)
			continue
		if str(id).begins_with("owned:"):
			var name_label := node.get_node_or_null("NameLabel") as Label
			if name_label != null:
				name_label.text = "%s · %d ngày" % [str(s.get("animal_name", "")), int(s.get("age_days", 0))]
				if bool(s.get("sick", false)): name_label.text += " · Bệnh"
				elif int(s.get("cold", 0)) >= 40: name_label.text += " · Lạnh"
				if int(s.get("hunger", 0)) >= 40: name_label.text += " · Đói"
				var stock: Variant = s.get("product_stock", {})
				if stock is Dictionary:
					for product in stock.values():
						if product is Dictionary and int(product.get("amount", 0)) > 0:
							name_label.text += " · Có sản phẩm"
							break
				if s.get("pregnant_until", null) != null: name_label.text += " · Mang thai"
		_update_debug(node, s)
		var emotion_seq := int(s.get("emotion_seq", 0))
		if emotion_seq > 0 and emotion_seq != int(entry.get("emotion_seq", 0)):
			entry.emotion_seq = emotion_seq
			EmotionPlayer.show_emotion(node, str(s.get("emotion_id", "alert")), float(s.get("emotion_age", 0.0)), true, float(s.get("emotion_duration", -1.0)))
		var sprite := node.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
		if sprite == null or sprite.sprite_frames == null:
			continue
		entry.erase("natural_spec")
		if not entry.has("base_flip_h"): entry.base_flip_h = sprite.flip_h
		sprite.flip_h = bool(entry.base_flip_h)
		if str(s.state) == "natural" and s.get("natural_spec") is Vector4i:
			entry.natural_spec = s.natural_spec
			sprite.flip_h = bool(entry.base_flip_h) != bool(s.get("natural_flip", false))
			entry.action_anim = str(s.get("action_anim", ""))
			entry.action_age = float(s.get("action_age", 0.0))
			Ecosystem.pose_sequence(sprite, str(entry.action_anim), entry.natural_spec, float(entry.action_age))
			continue
		if str(s.state) == "dev":
			entry.erase("action_anim")
			entry.erase("action_age")
			var chosen: String = str(s.get("action_anim", ""))
			if not sprite.sprite_frames.has_animation(chosen) or sprite.sprite_frames.get_frame_count(chosen) == 0:
				chosen = ""
				for candidate in sprite.sprite_frames.get_animation_names():
					if sprite.sprite_frames.get_frame_count(candidate) > 0:
						chosen = str(candidate)
						break
			if not chosen.is_empty() and (str(entry.get("dev_anim", "")) != chosen or str(sprite.animation) != chosen):
				entry.dev_anim = chosen
				sprite.stop()
				sprite.play(chosen)
			continue
		entry.erase("dev_anim")
		if str(s.state) in ["sleep", "feed"]:
			entry.erase("action_anim")
			entry.erase("action_age")
			var routine_anim: String = str(s.get("action_anim", ""))
			if not sprite.sprite_frames.has_animation(routine_anim) or sprite.sprite_frames.get_frame_count(routine_anim) == 0:
				routine_anim = "idle_" + str(s.face)
				if not sprite.sprite_frames.has_animation(routine_anim): routine_anim = str(s.face)
			if sprite.sprite_frames.has_animation(routine_anim) and sprite.sprite_frames.get_frame_count(routine_anim) > 0:
				if str(entry.get("routine_state", "")) != str(s.state) or str(sprite.animation) != routine_anim:
					sprite.stop()
					sprite.play(routine_anim)
					if routine_anim == str(s.face): sprite.pause()
			entry.routine_state = str(s.state)
			continue
		entry.erase("routine_state")
		if str(s.state) in ["angry", "attack"] and Behavior.animation_duration(sprite.sprite_frames,str(s.get("action_anim", ""))) > 0.0:
			entry.action_anim = str(s.action_anim)
			entry.action_age = float(s.get("action_age",0.0))
			Behavior.pose_animation(sprite,str(entry.action_anim),float(entry.action_age))
			continue
		entry.erase("action_anim")
		entry.erase("action_age")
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

func _set_debug_rect(line: Line2D, rect: Rect2) -> void:
	line.points = PackedVector2Array([rect.position,Vector2(rect.end.x,rect.position.y),rect.end,Vector2(rect.position.x,rect.end.y),rect.position])

func _update_player_hurt_debug() -> void:
	var player = SceneManager.player
	if not is_instance_valid(player): return
	var line := player.get_node_or_null("HVMPlayerHurtOutline") as Line2D
	if not debug_enabled:
		if line != null: line.hide()
		return
	if line == null:
		line = Line2D.new()
		line.name = "HVMPlayerHurtOutline"
		line.width = 0.65
		line.default_color = Color(0.3,0.85,1.0,0.9)
		line.z_index = 30
		player.add_child(line)
		_set_debug_rect(line,PLAYER_HURTBOX)
	line.show()

func find_owned_livestock(player_pos: Vector2, face: String) -> Dictionary:
	var facing := Vector2.DOWN
	match face:
		"up": facing = Vector2.UP
		"left": facing = Vector2.LEFT
		"right": facing = Vector2.RIGHT
	var best := {}
	var best_distance := 36.0
	for id in visuals:
		if not str(id).begins_with("owned:"):
			continue
		var entry: Dictionary = visuals[id]
		var node: Node2D = entry.get("node") as Node2D
		if not is_instance_valid(node):
			continue
		var delta: Vector2 = Vector2(entry.get("target", node.global_position)) - player_pos
		var distance := delta.length()
		if distance > best_distance or distance < 0.001 or facing.dot(delta / distance) < 0.2:
			continue
		best_distance = distance
		var data: Dictionary = entry.get("livestock_data", {})
		var stock: Variant = data.get("product_stock", {})
		var ready := false
		if stock is Dictionary:
			for product in stock.values():
				if product is Dictionary and int(product.get("amount", 0)) > 0:
					ready = true
					break
		best = {"id":str(id).trim_prefix("owned:"), "product_ready":ready, "hunger":int(data.get("hunger", 0))}
	return best

func toggle_debug() -> bool:
	debug_enabled = not debug_enabled
	for entry: Dictionary in visuals.values():
		var node: Node2D = entry.node
		if is_instance_valid(node):
			var label := node.get_node_or_null("HVMAnimalDebug") as Label
			if label != null: label.visible = debug_enabled
			var outline := node.get_node_or_null("HVMCombatOutline") as Line2D
			if outline != null: outline.visible = debug_enabled
	_update_player_hurt_debug()
	return debug_enabled

func _update_debug(node: Node2D, s: Dictionary) -> void:
	var label := node.get_node_or_null("HVMAnimalDebug") as Label
	var outline := node.get_node_or_null("HVMCombatOutline") as Line2D
	if not debug_enabled:
		if label != null: label.hide()
		if outline != null: outline.hide()
		return
	var combat := Combat.for_scene(str(s.get("scene","")),combat_catalog)
	if bool(combat.enabled):
		if outline == null:
			outline = Line2D.new()
			outline.name = "HVMCombatOutline"
			outline.width = 0.65
			outline.default_color = Color(1.0,0.2,0.2,0.9)
			outline.z_index = 30
			node.add_child(outline)
		_set_debug_rect(outline,Combat.local_rect(Combat.direction_config(combat,str(s.get("face","down")))))
		outline.show()
	elif outline != null: outline.hide()
	if label == null:
		label = Label.new()
		label.name = "HVMAnimalDebug"
		label.scale = Vector2(0.25,0.25)
		label.z_index = 30
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", 12)
		label.add_theme_color_override("font_color", Color.WHITE)
		label.add_theme_color_override("font_outline_color", Color.BLACK)
		label.add_theme_constant_override("outline_size", 2)
		node.add_child(label)
	var emotion: String = str(s.get("emotion_id", "")) if float(s.get("emotion_age", 999.0)) < float(s.get("emotion_duration", 0.0)) else "-"
	label.text = "%s | %s\nS %.0f/%.0f | M %.1fs\n%s | %s" % [str(s.get("ai_state", s.get("state", "idle"))).to_upper(), str(s.get("personality", "")), float(s.get("stress", 0.0)), float(s.get("anger_at", 80.0)), float(s.get("memory", 0.0)), emotion, "R:ON" if bool(s.get("react", false)) else "R:OFF"]
	label.size = label.get_combined_minimum_size()
	var top := -16.0
	var name_label := node.get_node_or_null("NameLabel") as Label
	if name_label != null and name_label.visible: top = minf(top,name_label.position.y)
	var icon_anchor := node.get_node_or_null("IconAnchor") as Node2D
	if icon_anchor != null: top = minf(top,icon_anchor.position.y - 8.0)
	label.position = Vector2(-label.size.x * label.scale.x * 0.5,top - label.size.y * label.scale.y - 2.0)
	label.show()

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

# Private farm ownership is derived from authenticated Net room, never client input.
func _poll_livestock(room: String, first: Dictionary) -> void:
	var now := Time.get_ticks_msec()
	var poll: Dictionary = livestock_polls.get(room, {})
	if bool(poll.get("pending", false)) or now < int(poll.get("next", 0)): return
	var cid: String = str(first.character_id)
	var generation: int = int(first.generation)
	livestock_request_seq += 1
	var seq: int = livestock_request_seq
	livestock_polls[room] = {"pending":true,"seq":seq,"next":now + 5000}
	var body := JSON.stringify({"cid":cid,"generation":generation,"at":int(Time.get_unix_time_from_system())})
	var signature: String = Crypto.new().hmac_digest(HashingContext.HASH_SHA256, net._auth_secret, ("hvm-livestock-room:" + body).to_utf8_buffer()).hex_encode()
	Server._post("livestock_room.php", {"body":body,"signature":signature}, func(response: Dictionary):
		var current: Dictionary = livestock_polls.get(room, {})
		if int(current.get("seq", -1)) != seq: return
		current.pending = false
		if not rooms.has(room) or not net._rooms.has(room): return
		var authorized := false
		for peer in net._rooms[room]:
			var player: Dictionary = net.players.get(peer, {})
			if str(player.get("character_id", "")) == cid and int(player.get("generation", -1)) == generation: authorized = true
		if not authorized or not bool(response.get("ok", false)): return
		var animals: Variant = response.get("animals", [])
		if animals is Array: _sync_livestock(rooms[room], animals))

func _sync_livestock(states: Dictionary, animals: Array) -> void:
	var wanted: Dictionary = {}
	var used_slots: Dictionary = {}
	for existing_id in states:
		if str(existing_id).begins_with("owned:"):
			var existing: Dictionary = states[existing_id]
			used_slots[int(existing.get("farm_slot", -1))] = true
	for row in animals:
		if not row is Dictionary: continue
		var base: String = str(row.get("scene_path", ""))
		if not Ecosystem.valid_animal_scene(base): continue
		var id: String = "owned:" + str(row.get("id", ""))
		var age: int = int(row.get("age_days", 0))
		var scene_path: String = Ecosystem.growth_scene(base, age, ecosystem_catalog)
		wanted[id] = true
		if not states.has(id):
			if states.size() >= 128: continue
			var slot: int = -1
			for candidate in range(32):
				if not used_slots.has(candidate):
					slot = candidate
					break
			if slot < 0: continue
			used_slots[slot] = true
			var origin := Vector2(151 + 24 * (slot % 8), 178 + 24 * floori(float(slot) / 8.0))
			states[id] = {"d":{"scene":scene_path,"owned_livestock":true,"temperament":"calm"},"farm_slot":slot,"origin":origin,"pos":origin,"dir":Vector2.DOWN,"timer":0.0,"state":"idle","face":"down"}
		var animal: Dictionary = states[id]
		var species_cfg := Ecosystem.for_scene(scene_path, ecosystem_catalog)
		var behavior: Dictionary = species_cfg.get("behavior", {}) if species_cfg.get("behavior", {}) is Dictionary else {}
		animal.d.walk = clampf(float(behavior.get("walk", 20.0)), 1.0, 100.0)
		animal.d.radius = clampf(float(behavior.get("radius", 64.0)), 24.0, 512.0)
		animal.d.rest_min = clampf(float(behavior.get("rest_min", 1.5)), 0.1, 30.0)
		animal.d.rest_max = clampf(float(behavior.get("rest_max", 3.5)), animal.d.rest_min, 60.0)
		if str(animal.d.scene) != scene_path:
			animal.d.scene = scene_path
			animal.erase("natural_age")
			animal.erase("natural_waits")
			animal.erase("natural_wait_after")
			animal.erase("natural_wait_left")
			animal.state = "idle"
			animal.timer = 0.0
			animal.nav_initialized = false
			_wander_reset(animal)
			animal.nav_path = PackedVector2Array()
		animal.d.animal_name = str(row.get("name", ""))
		animal.d.age_days = age
		animal.d.cold = int(row.get("cold", 0))
		animal.d.sick = bool(row.get("sick", false))
		animal.d.happiness = int(row.get("happiness", 50))
		animal.d.hunger = int(row.get("hunger", 0))
		animal.d.friendship = int(row.get("friendship", 0))
		animal.d.sex = str(row.get("sex", ""))
		animal.d.feed_item = str(row.get("feed_item", ""))
		animal.d.product_stock = row.get("product_stock", {})
		animal.d.pregnant_until = row.get("pregnant_until", null)
	for id in states.keys():
		if str(id).begins_with("owned:") and not wanted.has(id): states.erase(id)

# Owned animals need a free walkable cell, not merely the first nearby cell.
func _livestock_safe_spawn(nav, preferred: Vector2, states: Dictionary, id: Variant, members: Dictionary) -> Vector2:
	var start: Vector2i = nav.cell(preferred)
	# Scan near the preferred slot first, then farther out if a building covers it.
	var limit: int = maxi(nav.grid.region.size.x, nav.grid.region.size.y)
	for ring in range(mini(limit, 64) + 1):
		for y in range(maxi(nav.grid.region.position.y, start.y - ring), mini(nav.grid.region.end.y - 1, start.y + ring) + 1):
			for x in range(maxi(nav.grid.region.position.x, start.x - ring), mini(nav.grid.region.end.x - 1, start.x + ring) + 1):
				if maxi(absi(x - start.x), absi(y - start.y)) != ring: continue
				var cell := Vector2i(x,y)
				if not nav.valid(cell): continue
				var point: Vector2 = nav.center(cell)
				var free := true
				for other_id in states:
					if other_id != id and point.distance_to(Vector2(states[other_id].pos)) < 16.0:
						free = false
						break
				if not free: continue
				for peer in members:
					var player: Dictionary = net.players.get(peer, {})
					if bool(player.get("has_pos", false)) and point.distance_to(Vector2(player.pos)) < 16.0:
						free = false
						break
				if free: return point
	return Vector2.INF

# Autonomous ambient locomotion; authored speed remains the only motion tuning input.
func _wander_radius(speed: float) -> float:
	return clampf(speed * 5.0, 32.0, 128.0)

func _wander_reset(a: Dictionary) -> void:
	for key in ["wander_goal", "wander_left", "wander_blocked", "wander_travel", "wander_face", "wander_face_age", "wander_last_face", "livestock_goal"]:
		a.erase(key)
	a.nav_path = PackedVector2Array()
	a.nav_goal = Vector2.INF
	a.nav_age = 999.0

func _wander_rest(a: Dictionary, low: float, high: float) -> void:
	if str(a.state) == "wander":
		var history: Array = a.get("wander_history", [])
		history.append(Vector2(a.pos))
		var old_goal: Vector2 = a.get("wander_goal", Vector2.INF)
		if old_goal.is_finite(): history.append(old_goal)
		while history.size() > 8: history.pop_front()
		a.wander_history = history
		if float(a.get("wander_travel", 0.0)) >= 4.0:
			a.walks_since_action = int(a.get("walks_since_action", 0)) + 1
	_wander_reset(a)
	a.state = "idle"
	var d: Dictionary = a.get("d", {})
	var rest_low: float = maxf(0.1, float(d.get("rest_min", low)))
	var rest_high: float = maxf(rest_low, float(d.get("rest_max", high)))
	a.timer = randf_range(rest_low, rest_high)

func _wander_pick(a: Dictionary, nav, radius: float, speed: float, use_nav: bool) -> Vector2:
	if speed <= 0.0 or (use_nav and (nav == null or not nav.ready)): return Vector2.INF
	var pos: Vector2 = a.pos
	var origin: Vector2 = a.origin
	var history: Array = a.get("wander_history", [])
	var best := Vector2.INF
	var best_score: float = -INF
	for attempt in range(12):
		var distance: float = randf_range(clampf(speed * 0.8, 8.0, 24.0), clampf(speed * 2.5, 20.0, 64.0))
		var candidate: Vector2 = pos + Vector2.from_angle(randf() * TAU) * distance
		if candidate.distance_to(origin) > radius:
			candidate = origin + (candidate - origin).normalized() * radius
		if use_nav:
			candidate = nav.snap(candidate)
		if not candidate.is_finite() or candidate.distance_to(origin) > radius or pos.distance_to(candidate) < 6.0: continue
		var score: float = randf_range(0.0, 8.0)
		for previous in history:
			score -= maxf(0.0, 18.0 - candidate.distance_to(Vector2(previous)))
		if use_nav:
			var route: PackedVector2Array = nav.route(pos, candidate)
			if route.is_empty(): continue
			var valid_route := true
			for point in route:
				if point.distance_to(origin) > maxf(radius, pos.distance_to(origin)) + 0.01:
					valid_route = false
					break
			if not valid_route: continue
			score -= float(route.size()) * 0.3
		if score > best_score:
			best_score = score
			best = candidate
	return best

func _ensure_livestock_collision(node: Node2D) -> void:
	# Restore the world collision bit stripped from authored physics bodies.
	# Shapes, offsets, sizes and disabled/one-way settings belong to Animal Editor.
	_restore_livestock_authored_bodies(node)

func _restore_livestock_authored_bodies(node: Node) -> void:
	if node is PhysicsBody2D:
		var has_shape: bool = false
		for child in node.get_children():
			if child is CollisionShape2D and not child.disabled and child.shape != null:
				has_shape = true
			elif child is CollisionPolygon2D and not child.disabled and child.polygon.size() >= 3:
				has_shape = true
		if has_shape:
			node.collision_layer = 1
			node.collision_mask = 0
		else:
			node.collision_layer = 0
			node.collision_mask = 0
	for child in node.get_children():
		if not child is Area2D:
			_restore_livestock_authored_bodies(child)

func _ensure_livestock_shadow(node: Node2D) -> void:
	# Called before entering the tree so ShadowCaster resolves its target in _ready.
	# Preserve any authored ShadowCaster, including its marker/scale settings.
	if node.get_node_or_null("Shadow") != null: return
	var sprite := node.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if sprite == null: return
	var shadow := Sprite2D.new()
	shadow.name = "Shadow"
	shadow.set_script(preload("res://scripts/ShadowCaster.gd"))
	shadow.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	shadow.set("target_path", NodePath("../AnimatedSprite2D"))
	shadow.set("anchor_to_sprite_feet", true)
	if node.get_node_or_null("Marker2D") is Marker2D:
		shadow.set("foot_path", NodePath("../Marker2D"))
		shadow.set("anchor_to_marker_pixels", true)
	node.add_child(shadow)
