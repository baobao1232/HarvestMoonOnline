extends CharacterBody2D

const SHEETS: Array[Texture2D] = [
	preload("res://Assest/Character/Animals/pet/chihuahua/right.png"),
	preload("res://Assest/Character/Animals/pet/chihuahua/left.png"),
	preload("res://Assest/Character/Animals/pet/chihuahua/up.png"),
	preload("res://Assest/Character/Animals/pet/chihuahua/down.png"),
]
const FOLLOW_DISTANCE := 23.0

var companion_owner: CharacterBody2D
var remote_replica := false
var remote_owner_name := ""
var _remote_target := Vector2.ZERO
var _last_owner_position: Vector2
var _heading := Vector2.DOWN
var _target: Vector2
var _idle_time := 0.65
var _wandering := false
var _walk_time := 0.0
var _sprite: AnimatedSprite2D
var _placed := false


func _ready():
	motion_mode = MOTION_MODE_FLOATING
	collision_layer = 0
	collision_mask = 0 if remote_replica else companion_owner.collision_mask
	z_index = companion_owner.z_index
	hide()
	if not remote_replica:
		var hitbox := CollisionShape2D.new()
		var circle := CircleShape2D.new()
		circle.radius = 5.0
		hitbox.shape = circle
		add_child(hitbox)
	_sprite = AnimatedSprite2D.new()
	_sprite.name = "PetSprite"
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite.position.y = -16
	_sprite.sprite_frames = SpriteFrames.new()
	for row in 4:
		var direction := StringName(str(row))
		_sprite.sprite_frames.add_animation(direction)
		for column in 4:
			var atlas := AtlasTexture.new()
			atlas.atlas = SHEETS[row]
			atlas.region = Rect2(column * 32, 0, 32, 32)
			_sprite.sprite_frames.add_frame(direction, atlas)
	_sprite.animation = &"3"
	add_child(_sprite)

	var shadow := preload("res://scripts/ShadowCaster.gd").new()
	shadow.name = "Shadow"
	shadow.target_path = NodePath("../PetSprite")
	shadow.anchor_to_sprite_feet = true
	shadow.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(shadow)

	var data = SaveManager.player
	var owner_name := str(data.name) if data != null and not str(data.name).is_empty() else "Chủ"
	_add_name_line("NameLabel", "Chihuahua", -30, Color.WHITE)
	_add_name_line("OwnerLabel", remote_owner_name if remote_replica else owner_name, -22, Color("#7ddcff"))
	_last_owner_position = companion_owner.global_position


func _add_name_line(node_name: String, caption: String, height: float, tint: Color):
	var line := Label.new()
	line.name = node_name
	line.text = caption
	line.position = Vector2(-44, height)
	line.size = Vector2(352, 32)
	line.scale = Vector2(0.25, 0.25)
	line.z_index = 2
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	line.add_theme_font_size_override("font_size", 28)
	line.add_theme_constant_override("outline_size", 6)
	line.add_theme_color_override("font_color", tint)
	line.add_theme_color_override("font_outline_color", Color("#172026"))
	add_child(line)


func _place_near_owner(owner_position: Vector2) -> bool:
	for index in 8:
		var direction := (-_heading).rotated(TAU * index / 8.0)
		var spot := owner_position + direction * FOLLOW_DISTANCE
		if test_move(Transform2D(0.0, spot), Vector2.ZERO, null, 0.08, true):
			continue
		global_position = spot
		_target = spot
		_wandering = false
		_idle_time = 0.65
		collision_layer = companion_owner.collision_layer
		show()
		return true
	return false


func _physics_process(delta: float):
	if not is_instance_valid(companion_owner) or not companion_owner.is_inside_tree():
		queue_free()
		return
	if remote_replica:
		global_position = global_position.lerp(_remote_target, 1.0 - exp(-18.0 * delta))
		return
	var owner_position := companion_owner.global_position
	var movement := owner_position - _last_owner_position
	_last_owner_position = owner_position
	if not _placed or movement.length() > 96.0 or global_position.distance_to(owner_position) > 140.0:
		collision_layer = 0
		hide()
		_placed = _place_near_owner(owner_position)
		if not _placed:
			return
	var owner_moving := movement.length_squared() > 0.01
	var distance := global_position.distance_to(owner_position)
	if owner_moving:
		_heading = movement.normalized()
		_target = owner_position - _heading * FOLLOW_DISTANCE
		_wandering = false
		_idle_time = randf_range(0.65, 1.3)
	elif distance > 42.0:
		_target = owner_position - global_position.direction_to(owner_position) * FOLLOW_DISTANCE
	elif not _wandering and global_position.distance_to(_target) < 5.0:
		_idle_time -= delta
		if _idle_time <= 0.0:
			var angle := owner_position.direction_to(global_position).angle() + randf_range(0.85, 2.4) * (-1 if randf() < 0.5 else 1)
			_target = owner_position + Vector2.from_angle(angle) * randf_range(14.0, 32.0)
			_wandering = true

	var offset := _target - global_position
	var pace := 34.0 if _wandering else maxf(65.0, movement.length() / maxf(delta, 0.001) + 18.0)
	velocity = offset.normalized() * minf(pace, offset.length() * 8.0) if offset.length() > 3.0 else Vector2.ZERO
	move_and_slide()
	if _wandering and (offset.length() < 5.0 or get_slide_collision_count() > 0):
		_wandering = false
		_idle_time = randf_range(0.65, 1.8)
		_target = global_position
	elif not owner_moving and distance < 42.0 and get_slide_collision_count() > 0:
		_target = global_position

	var actual := get_real_velocity()
	if actual.length_squared() > 4.0:
		_walk_time += delta * (11.0 if owner_moving else 7.0)
		var row := 0 if actual.x > 0 else 1
		if absf(actual.y) > absf(actual.x):
			row = 3 if actual.y > 0 else 2
		_sprite.animation = StringName(str(row))
		_sprite.frame = int(_walk_time) % 4
	else:
		_walk_time = 0.0
		_sprite.frame = 0


func snapshot() -> Vector3:
	if not _placed:
		return Vector3.INF
	return Vector3(global_position.x, global_position.y, int(str(_sprite.animation)) * 4 + _sprite.frame)


func apply_snapshot(state: Vector3):
	_remote_target = Vector2(state.x, state.y)
	if not visible or global_position.distance_to(_remote_target) > 96.0:
		global_position = _remote_target
	var frame := clampi(int(state.z), 0, 15)
	_sprite.animation = StringName(str(floori(frame / 4.0)))
	_sprite.frame = frame % 4
	show()


func set_display_name(pet_name: String):
	$NameLabel.text = pet_name if not pet_name.is_empty() else "Chihuahua"


func react_to_petting(gain := 0):
	if not visible or has_node("PetHeart"):
		return
	var heart := Label.new()
	heart.name = "PetHeart"
	heart.text = "♥ +%d" % gain if gain > 0 else "♥"
	heart.position = Vector2(-4, -39)
	heart.add_theme_font_size_override("font_size", 9)
	heart.add_theme_color_override("font_color", Color("#ff82ad"))
	add_child(heart)
	var tween := heart.create_tween().set_parallel()
	tween.tween_property(heart, "position:y", -50.0, 0.8)
	tween.tween_property(heart, "modulate:a", 0.0, 0.8)
	tween.finished.connect(heart.queue_free)
