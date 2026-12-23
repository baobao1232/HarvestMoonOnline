extends Sprite2D

const ShadowProjection = preload("res://scripts/ShadowProjection.gd")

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
# Legacy serialized names retained. Marker selects an explicit origin, not a separate projection.
@export var anchor_to_marker_pixels := false
@export var marker_flip_x := false # obsolete; ignored
@export var marker_flip_y := false # obsolete; ignored
@export var marker_rotation_degrees: float = 0.0 # obsolete; ignored
@export var marker_scale_x: float = 1.0
@export var marker_scale_y: float = 1.0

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
	var renderer_scale := 1.0
	var baked_visual: AnimatedSprite2D
	if target is AnimatedSprite2D:
		var renderer_node := target.get_parent().get_node_or_null("PixelCharacterSprite") as Sprite2D
		if renderer_node != null:
			baked_visual = renderer_node.get_node_or_null("Baked2DCharacter") as AnimatedSprite2D
		var visual_target: AnimatedSprite2D = baked_visual if is_instance_valid(baked_visual) and baked_visual.visible else target
		var tex: Texture2D
		if visual_target.sprite_frames != null and visual_target.sprite_frames.has_animation(visual_target.animation):
			var frame_count: int = visual_target.sprite_frames.get_frame_count(visual_target.animation)
			if frame_count > 0:
				tex = visual_target.sprite_frames.get_frame_texture(visual_target.animation, mini(visual_target.frame, frame_count - 1))
		if tex != null:
			texture = tex
			flip_h = visual_target.flip_h
			if visual_target == baked_visual:
				renderer_scale = absf(renderer_node.scale.x * baked_visual.scale.x)
		else:
			# The old 2D sprite is hidden when the GLB renderer is active.
			# Keep its shadow alive by using the visible 128x128 render texture.
			var pixel_renderer: Sprite2D = target.get_parent().get_node_or_null("PixelCharacterSprite") as Sprite2D
			if not (pixel_renderer is Sprite2D) or not pixel_renderer.visible or pixel_renderer.texture == null:
				return
			texture = pixel_renderer.texture
			flip_h = false
			renderer_scale = absf(pixel_renderer.scale.x)
	elif target is Sprite2D:
		if target.texture == null:
			return
		texture = target.texture
		flip_h = target.flip_h
	else:
		return

	var marker_anchor: bool = anchor_to_marker_pixels and foot != null and shadow_type == ShadowType.PLAYER
	var feet_anchor: bool = anchor_to_sprite_feet or marker_anchor
	var size_x: float = maxf(0.01, marker_scale_x) if marker_anchor else 1.0
	var size_y: float = maxf(0.01, marker_scale_y) if marker_anchor else 1.0
	offset = Vector2(0, -texture.get_height() * 0.5)
	if feet_anchor:
		offset.y += _bottom_padding(texture)

	# Reverse only marker-based animal Down silhouettes, not the light direction.
	var reverse_down: bool = false
	if target is AnimatedSprite2D:
		reverse_down = ShadowProjection.animal_down_reversed(target.animation, marker_anchor)
	if reverse_down:
		offset.y = ShadowProjection.silhouette_offset_y(texture.get_height(), _bottom_padding(texture), true)
	var silhouette_sign: float = -1.0 if reverse_down else 1.0
	var base: Vector2 = get_base_position()
	var w: float = get_width_scale() * size_x * renderer_scale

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

		var source: Vector2 = lamp.ground_pos if feet_anchor else lamp.pos
		var off: Vector2 = base - source
		var dist: float = off.length()
		if feet_anchor and dist <= 0.01:
			visible = false
			return
		var dir_l: Vector2 = off / dist if dist > 0.01 else Vector2(0, 1)

		# độ dài bóng: xa đèn thì dài hơn, gần chân đèn thì ngắn
		var min_length := 0.0 if feet_anchor else 0.15
		var len_k: float = clampf(dist / lamp_skew_div, min_length, lamp_skew_max)
		var x_axis := Vector2(w, 0.0)
		if feet_anchor:
			# Keep the silhouette wide when the light is directly to either side.
			var side := Vector2(-dir_l.y, dir_l.x)
			x_axis = side * w if side.x >= 0.0 else -side * w

		# cột Y: đỉnh sprite (local y = -1 đơn vị chiều cao) đổ về hướng dir_l
		# dấu "-" vì local y của đỉnh là âm
		var y_axis: Vector2 = -dir_l * len_k * size_y * silhouette_sign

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
	if not feet_anchor:
		origin += dir * push
		origin.y += -1.0 if shadow_type == ShadowType.PLAYER else foot_offset

	var axes: Transform2D = ShadowProjection.daylight_axes(dir, h, w, skew_max, skew_min, min_flatten, flatten)
	global_transform = Transform2D(axes.x, axes.y * size_y * renderer_scale * silhouette_sign, origin)

	modulate.a = lerpf(alpha_low, alpha_high, h)
	visible = true

# ===============================
# BASE POSITION
# ===============================
func get_base_position() -> Vector2:
	if anchor_to_marker_pixels and foot != null and shadow_type == ShadowType.PLAYER:
		return foot.global_position

	match shadow_type:

		ShadowType.PLAYER:
			if anchor_to_sprite_feet and target is AnimatedSprite2D:
				# The legacy sprite is only an animation controller when the
				# 3D pixel renderer is active; its old frame bounds are not the
				# visible model's feet. Anchor to the player body origin.
				var pixel_renderer: Sprite2D = target.get_parent().get_node_or_null("PixelCharacterSprite") as Sprite2D
				if pixel_renderer is Sprite2D and pixel_renderer.visible:
					var baked_visual := pixel_renderer.get_node_or_null("Baked2DCharacter") as AnimatedSprite2D
					if is_instance_valid(baked_visual) and baked_visual.visible:
						var baked_texture := baked_visual.sprite_frames.get_frame_texture(baked_visual.animation, baked_visual.frame)
						if baked_texture != null:
							var baked_feet := Vector2(0.0, baked_texture.get_height() * 0.5 - _bottom_padding(baked_texture))
							return baked_visual.to_global(baked_feet)
					if pixel_renderer.texture != null:
						var render_texture: Texture2D = pixel_renderer.texture
						var render_feet_local := Vector2(0.0, render_texture.get_height() * 0.5 - _bottom_padding(render_texture))
						return pixel_renderer.to_global(render_feet_local)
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
		_frame_bottom_padding[frame] = ShadowProjection.bottom_padding(frame)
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
