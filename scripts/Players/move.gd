extends CharacterBody2D

signal use_finished(item)

@export var speed = 200

var dpad = null
var last_dir := "down"
var show_timer := 0.0
var is_showing_item := false
var block_anim_timer := 0.0
var current_item_id := ""

@onready var cam: Camera2D = $Camera2D
@onready var anim = $AnimatedSprite2D
@onready var ray = $RayCast2D
@onready var item_show = $ItemShow
@onready var tool_overlay = get_node_or_null("ToolOverlay")   # NEW

@export var dat_scene: PackedScene

# realtime sync
var sync_timer := 0.0
var prev_anim := ""

# ===============================
# READY
# ===============================
const CHIHUAHUA := preload("res://scripts/Players/chihuahua.gd")
var _pet: CharacterBody2D
var _pet_needs_sync := true
var _petting_pending := false


func refresh_companion():
	_pet_needs_sync = true


func _remove_companion():
	if is_instance_valid(_pet):
		_pet.hide()
		_pet.queue_free()
	_pet = null
	_pet_needs_sync = true


func _sync_companion():
	_pet_needs_sync = false
	var enabled: bool = SaveManager.player != null and SaveManager.player.pet_equipped
	if enabled and not is_instance_valid(_pet):
		_pet = CHIHUAHUA.new()
		_pet.name = "Chihuahua"
		_pet.companion_owner = self
		get_parent().add_child(_pet)
	elif not enabled and is_instance_valid(_pet):
		_remove_companion()
		_pet_needs_sync = false
	if is_instance_valid(_pet):
		_pet.set_display_name(SaveManager.player.pet_name)


func _ready():

	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING

	add_to_group("player")
	Dbg.p("ANIMS:", anim.sprite_frames.get_animation_names())

	add_to_group("local_player")

	if is_instance_valid(SaveManager) and is_instance_valid(SaveManager.player):
		UIManager.update_player_name(SaveManager.player.name)

	# CAMERA
	cam.make_current()
	cam.position = Vector2.ZERO
	cam.limit_enabled = true
	cam.position_smoothing_enabled = false

	_setup_camera_limit()

	# NEW: 1 handler duy nhất cho mọi anim không loop (raihat, use_*)
	if not anim.animation_finished.is_connected(_on_anim_finished):
		anim.animation_finished.connect(_on_anim_finished)
	
	tree_exiting.connect(_remove_companion)
	apply_equipment.call_deferred()

# ===============================
# CAMERA LIMIT
# ===============================
func _setup_camera_limit():

	var current_scene := get_tree().current_scene
	if current_scene == null:
		return
	var map = current_scene.get_node_or_null("Map")
	if map == null or map.texture == null:
		return

	var size = map.texture.get_size() * map.scale

	cam.limit_left = 0
	cam.limit_top = 0
	cam.limit_right = size.x
	cam.limit_bottom = size.y


# ===============================
# PHYSICS
# ===============================
# Short collision-aware displacement, independent of input and tool animation.
var _was_fainted: bool = false
var _hurt_remaining: float = 0.0
var _hurt_direction: Vector2 = Vector2.ZERO
const HURT_SECONDS := 0.12
const HURT_DISTANCE := 8.0

func apply_combat_knockback(away: Vector2) -> void:
	if not away.is_finite() or away.length_squared() < 0.001: return
	_hurt_direction = away.normalized()
	_hurt_remaining = HURT_SECONDS

func _physics_process(delta):

	if not is_inside_tree():
		return

	if not is_instance_valid(SaveManager) or not is_instance_valid(SaveManager.player):
		return

	if _pet_needs_sync:
		_sync_companion()
	_sync_net(delta)
	if int(SaveManager.player.hp) <= 0:
		_was_fainted = true
		_hurt_remaining = 0.0
		velocity = Vector2.ZERO
		if anim.sprite_frames.has_animation("faint"):
			if anim.animation != "faint": anim.play("faint")
		else: anim.pause()
		return
	if _was_fainted:
		_was_fainted = false
		anim.play("idle_" + last_dir)
	if Client.changing_map:
		_hurt_remaining = 0.0
	if _hurt_remaining > 0.0:
		var step: float = minf(float(delta), _hurt_remaining)
		_hurt_remaining = maxf(0.0, _hurt_remaining - step)
		# move_and_collide uses the existing body collision mask, no teleport.
		velocity = Vector2.ZERO
		move_and_collide(_hurt_direction * (HURT_DISTANCE / HURT_SECONDS) * step)
		return

	var is_locked := Client.changing_map or DialogManager.is_showing or UIManager.input_mode != "player"
	if is_locked:
		velocity = Vector2.ZERO
		if not is_showing_item:
			update_animation(Vector2.ZERO)

	# INPUT
	if dpad == null:
		dpad = get_tree().get_first_node_in_group("dpad")

	var dir: Vector2 = Vector2.ZERO

	if not is_locked and dpad:
		dir = dpad.direction

	if block_anim_timer > 0:
		block_anim_timer -= delta

	# ===============================
	# SHOW ITEM / USE TOOL (PRIORITY CAO NHẤT)
	# ===============================
	if is_showing_item:

		show_timer -= delta

		if show_timer <= 0:
			_end_use()   # FIX: timer chốt an toàn cũng dọn tool overlay

		if is_showing_item:
			velocity = Vector2.ZERO   # FIX: không trượt tiếp
			return

		if item_show:
			item_show.visible = false

	# ===============================
	# MOVE
	# ===============================
	if is_locked:
		return

	velocity = dir * speed

	move_and_slide()

	update_animation(dir)


# ===============================
# ANIMATION
# ===============================
func update_animation(dir: Vector2):

	if is_showing_item or block_anim_timer > 0:
		return

	var target_anim := ""

	if dir == Vector2.ZERO:
		target_anim = "idle_" + last_dir
	else:
		if abs(dir.x) > abs(dir.y):
			last_dir = "right" if dir.x > 0 else "left"
		else:
			last_dir = "down" if dir.y > 0 else "up"

		target_anim = "run_" + last_dir

	if anim.animation != target_anim:
		anim.play(target_anim)

	update_raycast()


# ===============================
# RAYCAST
# ===============================
func update_raycast():

	match last_dir:
		"down":
			ray.target_position = Vector2(0, 16)
		"up":
			ray.target_position = Vector2(0, -16)
		"left":
			ray.target_position = Vector2(-32, 0)
		"right":
			ray.target_position = Vector2(32, 0)


# ===============================
# SNAP CAMERA
# ===============================
func snap_camera():

	if cam == null:
		return

	cam.position = Vector2.ZERO


# ===============================
# HOTBAR VISUAL ONLY (NO LOGIC)
# ===============================
func show_hotbar_item(item):

	if item_show == null:
		return

	if item == null:
		current_item_id = ""
		item_show.visible = false
		return

	current_item_id = item.id

	item_show.visible = true
	item_show.modulate.a = 1.0

	if item_show.has_method("set_item"):
		item_show.set_item(item)
	elif item_show is TextureRect:
		item_show.texture = item.icon


func get_shown_item_id() -> String:
	# NEW: đang vung tool thì vẫn báo item cho remote
	if String(anim.animation).begins_with("use_"):
		return current_item_id
	if item_show and item_show.visible:
		return current_item_id
	return ""


func _sync_net(delta):
	sync_timer -= delta
	if sync_timer <= 0:
		sync_timer = 0.05
		var pet_state: Vector3 = _pet.snapshot() if is_instance_valid(_pet) else Vector3.INF
		Net.send_state(global_position, anim.animation, get_shown_item_id(), pet_state, SaveManager.player.pet_name)


# ===============================
# SHOW ITEM ANIM (VISUAL ONLY)
# ===============================
func play_show_item_anim():

	if not anim.sprite_frames or not anim.sprite_frames.has_animation("showitem"):
		Dbg.p("❌ NO SHOWITEM ANIM")
		return

	is_showing_item = true
	show_timer = 1.5
	block_anim_timer = 0.5

	anim.play("showitem")
	anim.frame = 0

	if item_show:
		item_show.visible = true

	Dbg.p("🎬 PLAY SHOWITEM FORCED")


func cancel_show_item():

	if not is_showing_item:
		return

	Dbg.p("🛑 CANCEL SHOW ITEM")

	_end_use()   # FIX: dùng chung hàm dọn

	if item_show:
		item_show.visible = false


func play_raihat_anim():

	if is_showing_item:
		return

	if not anim.sprite_frames or not anim.sprite_frames.has_animation("raihat"):
		Dbg.p("❌ Không có anim raihat")
		return

	is_showing_item = true
	show_timer = 5.0   # NEW: chốt an toàn, kết thúc thật ở animation_finished
	block_anim_timer = 0.4

	anim.play("raihat")
	anim.frame = 0


# ===============================
# NEW: USE TOOL
# ===============================
func play_use_anim(item):

	if is_showing_item or item == null:
		return

	var an: String
	if item.use_anim != "":
		an = "use_%s_%s" % [item.use_anim, last_dir]   # use_water_down
	else:
		an = "use_" + last_dir                          # use_down

	if not anim.sprite_frames.has_animation(an):
		Dbg.p("❌ NO ANIM:", an)
		return

	is_showing_item = true
	show_timer = 5.0
	block_anim_timer = 0.3
	current_item_id = item.id
	velocity = Vector2.ZERO

	if item_show:
		item_show.visible = false

	Dbg.p("▶ PLAY:", an)
	anim.play(an)
	anim.frame = 0

	if tool_overlay:
		tool_overlay.set_tool(item)
		
func _end_use():
	is_showing_item = false
	show_timer = 0
	if tool_overlay:
		tool_overlay.set_tool(null)

func _on_anim_finished():
	var an := String(anim.animation)

	if an == "raihat" or an.begins_with("use_"):
		var item_id := current_item_id
		_end_use()
		anim.play("idle_" + last_dir)
		use_finished.emit(item_id)

# ===============================
# INTERACT (nút A)
# ===============================
func _process(_delta):
	if SaveManager.player != null and int(SaveManager.player.hp) <= 0: return
	if Client.changing_map:
		return

	if not Input.is_action_just_pressed("interact"):
		return

	if UIManager.input_mode != "player":
		return

	if DialogManager.is_showing:
		DialogManager.next()
		return

	if is_showing_item:
		return

	if _can_pet_companion():
		_pet_companion()
		return

	if is_instance_valid(Net.animal_world):
		var livestock: Dictionary = Net.animal_world.find_owned_livestock(global_position, last_dir)
		if not livestock.is_empty():
			Net.request_livestock_action(str(livestock.id), "collect" if bool(livestock.product_ready) else "care")
			return

	var peer := Net.nearby_trade_peer(global_position)
	if peer != 0:
		UIManager.open(preload("res://scn/UI/PlayerTrade.tscn"), null, "trade")
		UIManager.current_ui.open_interaction(peer)
		return

	var target = get_interact_target()
	if target != null:
		target.interact()


func _can_pet_companion() -> bool:
	if not is_instance_valid(_pet) or not _pet.visible:
		return false
	var offset := _pet.global_position - global_position
	var facing := Vector2.ZERO
	match last_dir:
		"up": facing = Vector2.UP
		"down": facing = Vector2.DOWN
		"left": facing = Vector2.LEFT
		"right": facing = Vector2.RIGHT
	if offset.length() > 30.0 or facing.dot(offset.normalized()) < 0.65:
		return false
	var query := PhysicsRayQueryParameters2D.create(global_position, _pet.global_position, collision_mask, [get_rid()])
	var hit := get_world_2d().direct_space_state.intersect_ray(query)
	return hit.is_empty() or hit.get("collider") == _pet


func _pet_companion():
	if _petting_pending or Server.token.is_empty() or Server.player_data == null:
		return
	_petting_pending = true
	var companion := _pet
	Server.api("pet_pet", {}, func(result):
		_petting_pending = false
		if result.get("ok", false) and is_instance_valid(companion) and companion == _pet:
			companion.react_to_petting(int(result.get("pet_gain", 0)))
	)


func get_interact_target():

	if ray != null:
		ray.force_raycast_update()
		if ray.is_colliding():
			var node = ray.get_collider()
			for i in 2:
				if node == null:
					break
				if node.has_method("interact"):
					return node
				node = node.get_parent()

	var doors := get_tree().get_nodes_in_group("door")
	Dbg.p("DOORS IN GROUP:", doors.size())
	for d in doors:
		Dbg.p("DOOR dist:", global_position.distance_to(d.shape.global_position))
		if d.can_interact(self):
			return d

	return null

# ===============================
# EQUIPMENT LAYER
# ===============================
func apply_equipment():
	var gear := {}
	for key in preload("res://scripts/Players/equipment_visual.gd").SLOT_BONES:
		var id := EquipData.get_id(key)
		if not id.is_empty():
			gear[key] = id
	preload("res://scripts/Players/equipment_visual.gd").apply(self, gear)
	Net.set_visible_equipment(gear)
