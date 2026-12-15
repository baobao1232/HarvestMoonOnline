extends Node2D
# Bong bóng chat trên đầu nhân vật. Add làm con của node player rồi gọi setup(text).

@export var max_width := 320.0          # px trước khi nhân scale chữ
@export var head_offset := 42.0         # cách gốc nhân vật bao nhiêu px (lên trên)
@export var lifetime_min := 4.0
@export var lifetime_per_char := 0.06
@export var lifetime_max := 10.0
@export var fade_time := 0.5

@export var border_pixel := 1.0
@export var text_padding := Vector2(3.0, 2.0)
@export var bubble_texture: Texture2D

@onready var panel: Control = %Panel
@onready var label: Label = %Label

var life := 0.0
var shown := false


func _ready():
	add_to_group("chat_bubble")
	z_index = 50
	modulate.a = 0.0                    # ẩn tới khi tính xong kích thước


func setup(text: String):

	var font := label.get_theme_font("font")
	var fs := label.get_theme_font_size("font_size")

	# luôn tắt autowrap của Label (hay tính sai chiều cao), tự ngắt dòng bằng tay
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.custom_minimum_size = Vector2.ZERO
	label.text = _wrap(text, font, fs, max_width)

	life = clamp(lifetime_min + text.length() * lifetime_per_char, lifetime_min, lifetime_max)
	_fit.call_deferred()


# đợi 1 frame cho layout tính xong, rồi ép panel co đúng kích thước nội dung
func _fit():
	await get_tree().process_frame
	if not is_inside_tree():
		return
	label.reset_size()
	var text_size := label.get_combined_minimum_size()
	label.size = text_size
	var p := maxf(border_pixel, 0.25)
	var padding := Vector2(maxf(text_padding.x, p), maxf(text_padding.y, p))
	var visible_text := text_size * label.scale
	panel.size = Vector2(
		maxf(16.0 * p, ceilf(visible_text.x + padding.x * 2.0)),
		maxf(16.0 * p, ceilf(visible_text.y + padding.y * 2.0 + 3.0 * p))
	)
	label.position = Vector2(
		(panel.size.x - visible_text.x) * 0.5,
		(panel.size.y - 3.0 * p - visible_text.y) * 0.5
	)
	_reposition()


func _text_w(s: String, font: Font, fs: int) -> float:
	return font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x


func _wrap(text: String, font: Font, fs: int, max_w: float) -> String:

	var out: Array = []
	var cur := ""

	for word in text.split(" ", false):

		# từ quá dài → cắt theo ký tự
		while _text_w(word, font, fs) > max_w:
			var cut := 1
			while cut < word.length() and _text_w(word.substr(0, cut + 1), font, fs) <= max_w:
				cut += 1
			if cur != "":
				out.append(cur)
				cur = ""
			out.append(word.substr(0, cut))
			word = word.substr(cut)

		var test := word if cur == "" else cur + " " + word

		if cur == "" or _text_w(test, font, fs) <= max_w:
			cur = test
		else:
			out.append(cur)
			cur = word

	if cur != "":
		out.append(cur)

	return "\n".join(out)


# đáy bong bóng nằm trên đầu, căn giữa theo nhân vật
func _reposition():
	var s := panel.size
	panel.position = Vector2(-s.x * 0.5, -s.y - head_offset)
	queue_redraw()
	if not shown:
		shown = true
		modulate.a = 1.0


func _process(delta):
	if not shown:
		return

	life -= delta

	if life <= 0.0:
		queue_free()
	elif life < fade_time:
		modulate.a = life / fade_time

# 16x16 pixel-art: preserve corners, outline and the centered speech tail.
# Only the two side strips and the middle rows are stretched.
func _draw() -> void:
	if not shown or bubble_texture == null or not is_instance_valid(panel):
		return
	var p := maxf(border_pixel, 0.25)
	var w := panel.size.x
	var h := panel.size.y
	var side := (w - 6.0 * p) * 0.5
	var sx: Array[float] = [0.0, 1.0, 6.0, 10.0, 15.0, 16.0]
	var sy: Array[float] = [0.0, 1.0, 13.0, 16.0]
	var dx: Array[float] = [0.0, p, p + side, 5.0 * p + side, w - p, w]
	var dy: Array[float] = [0.0, p, h - 3.0 * p, h]
	for y in range(3):
		for x in range(5):
			var src := Rect2(sx[x], sy[y], sx[x + 1] - sx[x], sy[y + 1] - sy[y])
			var dst := Rect2(panel.position + Vector2(dx[x], dy[y]), Vector2(dx[x + 1] - dx[x], dy[y + 1] - dy[y]))
			draw_texture_rect_region(bubble_texture, dst, src)
