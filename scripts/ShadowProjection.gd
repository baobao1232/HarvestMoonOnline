extends RefCounted

# Shared by ShadowCaster and Components; preserve the original game projection.
static func daylight_axes(dir: Vector2, h: float, width: float, skew_max: float, skew_min: float, min_flatten: float, flatten: float) -> Transform2D:
	var sx: float = dir.x * lerpf(skew_max, skew_min, h)
	var sy: float = lerpf(min_flatten, flatten, absf(dir.y)) * lerpf(1.0, 0.6, h)
	return Transform2D(Vector2(width, 0.0), Vector2(-sx, -sy), Vector2.ZERO)

static func bottom_padding(frame: Texture2D) -> float:
	var image := frame.get_image()
	if image != null and not image.is_empty():
		var bounds := image.get_used_rect()
		if bounds.has_area():
			return float(image.get_height() - bounds.end.y)
	return 0.0

# Animal Down frames need their silhouette reversed inside the same projected footprint.
static func animal_down_reversed(animation: StringName, marker_anchor: bool) -> bool:
	var name: String = str(animation).to_lower()
	return marker_anchor and (name == "down" or name.begins_with("down_") or name.ends_with("_down") or name.contains("_down_"))

static func silhouette_offset_y(height: float, padding: float, reversed: bool) -> float:
	return height * 0.5 - padding if reversed else -height * 0.5 + padding
