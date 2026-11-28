extends Sprite2D

enum ShadowType {
	PLAYER,
	TREE,
	BUILDING
}

@export var shadow_type : ShadowType = ShadowType.PLAYER

@export var target_path : NodePath
@export var trunk_path : NodePath
@export var foot_path : NodePath
@export var anchor_to_sprite_feet := false

# ----- giữ lại để scene cũ không mất giá trị -----
@export var length_max : float = 0.0
@export var length_min : float = 0.0
@export var foot_offset : float = 0.0

# ----- hình dạng bóng -----
@export var flatten : float = 0.35
@export var min_flatten : float = 0.15
@export var skew_max : float = 1.5
@export var skew_min : float = 0.4
@export var alpha_low : float = 0.25
@export var alpha_high : float = 0.45
@export var lamp_alpha : float = 0.5
@export var lamp_flatten : float = 0.3
@export var lamp_skew_max : float = 1.5
@export var lamp_skew_div : float = 24.0   # nhỏ hơn = bóng ngả dài hơn
var target
var trunk
var foot
var _frame_bottom_padding := {}
var _lamp_revision := -1
var _lamp_base := Vector2.INF
var _cached_lamp := {}


func _ready():
	target = get_node_or_null(target_path)
	trunk = get_node_or_null(trunk_path)
	foot = get_node_or_null(foot_path)

	# auto tìm sprite nếu target sai
	if target and not (target is Sprite2D or target is AnimatedSprite2D):
		var found = target.find_child("*", true, false)
		if found is Sprite2D or found is AnimatedSprite2D:
			target = found

	modulate = Color(0, 0, 0, 0.4)
	z_index = -1
	centered = true

func _process(_delta):

	if ShadowManager.indoor:
		visible = false
		return

	if target == null or not is_instance_valid(target):
		return

	var dir: Vector2 = ShadowManager.sun_dir
	var h: float = clampf(float(ShadowManager.sun_height), 0.0, 1.0)

	# ===== TEXTURE =====
	if target is AnimatedSprite2D:
		if target.sprite_frames == null:
			return
		var tex = target.sprite_frames.get_frame_texture(target.animation, target.frame)
		if tex == null:
			return
		texture = tex
		flip_h = target.flip_h
	elif target is Sprite2D:
		if target.texture == null:
			return
		texture = target.texture
		flip_h = target.flip_h
	else:
		return

	offset = Vector2(0, -texture.get_height() * 0.5)
	if anchor_to_sprite_feet:
		offset.y += _bottom_padding(texture)

	var base: Vector2 = get_base_position()
	var w: float = get_width_scale()

	# ===== TỐI / CHẠNG VẠNG: bóng từ đèn đường =====
	if h < 0.15:
		var reach: float = texture.get_height() * absf(lamp_skew_max) + texture.get_width() * w * 0.5
		var bounds := get_canvas_transform() * Rect2(base - Vector2.ONE * reach, Vector2.ONE * reach * 2.0)
		if not bounds.intersects(get_viewport_rect(), true):
			visible = false
			return
		var lamp := _find_lamp(base)
		if lamp.is_empty():
			visible = false
			return

		var source: Vector2 = lamp.ground_pos if anchor_to_sprite_feet else lamp.pos
		var off: Vector2 = base - source
		var dist: float = off.length()
		if anchor_to_sprite_feet and dist <= 0.01:
			visible = false
			return
		var dir_l: Vector2 = off / dist if dist > 0.01 else Vector2(0, 1)

		# độ dài bóng: xa đèn thì dài hơn, gần chân đèn thì ngắn
		var min_length := 0.0 if anchor_to_sprite_feet else 0.15
		var len_k: float = clampf(dist / lamp_skew_div, min_length, lamp_skew_max)
		var x_axis := Vector2(w, 0.0)
		if anchor_to_sprite_feet:
			# Keep the silhouette wide when the light is directly to either side.
			var side := Vector2(-dir_l.y, dir_l.x)
			x_axis = side * w if side.x >= 0.0 else -side * w

		# cột Y: đỉnh sprite (local y = -1 đơn vị chiều cao) đổ về hướng dir_l
		# dấu "-" vì local y của đỉnh là âm
		var y_axis: Vector2 = -dir_l * len_k

		global_transform = Transform2D(
			x_axis,
			y_axis,
			base
		)
		modulate.a = lamp_alpha * lamp.k * lamp.k
		visible = true
		return

	# ===== BAN NGÀY: bóng mặt trời (như cũ) =====
	var push: float = lerpf(length_max, length_min, h)

	# Bóng player luôn bắt đầu sát chân
	var origin: Vector2 = base
	if not anchor_to_sprite_feet:
		origin += dir * push
		origin.y += -1.0 if shadow_type == ShadowType.PLAYER else foot_offset

	var sx2: float = dir.x * lerpf(skew_max, skew_min, h)
	var sy: float = lerpf(min_flatten, flatten, absf(dir.y)) * lerpf(1.0, 0.6, h)

	global_transform = Transform2D(
		Vector2(w, 0.0),
		Vector2(-sx2, -sy),
		origin
	)

	modulate.a = lerpf(alpha_low, alpha_high, h)
	visible = true

# ===============================
# BASE POSITION
# ===============================
func get_base_position() -> Vector2:

	match shadow_type:

		ShadowType.PLAYER:
			if anchor_to_sprite_feet and target is AnimatedSprite2D:
				var local_feet := Vector2(0, texture.get_height() * 0.5 - _bottom_padding(texture))
				return target.to_global(target.offset + local_feet)
			if foot:
				return foot.global_position
			var parent = target.get_parent()
			if parent:
				return parent.global_position
			return target.global_position

		ShadowType.TREE:
			if trunk:
				return trunk.global_position
			return target.global_position

		ShadowType.BUILDING:
			return target.global_position + Vector2(0, 10)

	return target.global_position


# ===============================
# BỀ NGANG
# ===============================
func _bottom_padding(frame: Texture2D) -> float:
	if not _frame_bottom_padding.has(frame):
		var image := frame.get_image()
		var padding := 0.0
		if image != null and not image.is_empty():
			var bounds := image.get_used_rect()
			if bounds.has_area():
				padding = image.get_height() - bounds.end.y
		_frame_bottom_padding[frame] = padding
	return _frame_bottom_padding[frame]


func get_width_scale() -> float:

	match shadow_type:
		ShadowType.PLAYER:
			return 0.85
		ShadowType.TREE:
			return 1.0
		ShadowType.BUILDING:
			return 1.2

	return 1.0
func _find_lamp(base: Vector2) -> Dictionary:
	ShadowManager.refresh_lamps()
	if _lamp_revision != ShadowManager.lamp_revision or _lamp_base != base:
		_cached_lamp = ShadowManager.nearest_lamp(base)
		_lamp_revision = ShadowManager.lamp_revision
		_lamp_base = base
	return _cached_lamp
