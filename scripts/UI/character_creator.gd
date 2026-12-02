extends Control

signal create_requested(character_name: String)
signal back_requested

const FARM_ART := preload("res://Assest/Maps/Farm Map (Spring).png")
const PLAYER_SCENE := preload("res://scn/Player/Player.tscn")
const CANVAS := Vector2(1120, 650)
const INK := Color("#402116")
const WOOD := Color("#9d582b")
const PAPER := Color("#ffe7b8")
const GOLD := Color("#ffcc61")
const DIRECTIONS := ["down", "left", "up", "right"]

@export var background_art: Texture2D
@export var preview_background: Texture2D
@export var outfit_icon: Texture2D

var _board := Control.new()
var _name_input := LineEdit.new()
var _preview := AnimatedSprite2D.new()
var _direction := 0
var _status: Label
var _create: Button
var _back: Button
var _busy := false


func _ready() -> void:
	var background := TextureRect.new()
	background.texture = background_art if background_art != null else FARM_ART
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	background.modulate = Color("#bad2b0")
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_board)
	_board.size = CANVAS
	_board.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	resized.connect(_fit)
	_fit()

	_panel(Rect2(0, 25, 1120, 548), WOOD)
	_panel(Rect2(310, 0, 500, 62), WOOD)
	_label("HVM Online", Rect2(26, 32, 170, 32), 24, PAPER)
	_label("Tạo Nhân Vật", Rect2(320, 4, 480, 50), 36, PAPER)
	_panel(Rect2(16, 68, 316, 416), Color("#91bf69"))
	if preview_background != null:
		var art := TextureRect.new()
		art.texture = preview_background
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		_place(art, Rect2(22, 74, 304, 404))
	var player := PLAYER_SCENE.instantiate()
	var base_sprite := player.get_node("AnimatedSprite2D") as AnimatedSprite2D
	_preview.sprite_frames = base_sprite.sprite_frames
	_preview.offset = base_sprite.offset
	player.free()
	_preview.position = Vector2(174, 346)
	_preview.scale = Vector2(6, 6)
	_board.add_child(_preview)
	_turn(0)
	_button("◀", Rect2(43, 419, 58, 44), GOLD).pressed.connect(_turn.bind(-1))
	_button("▶", Rect2(249, 419, 58, 44), GOLD).pressed.connect(_turn.bind(1))

	_panel(Rect2(344, 68, 370, 416), PAPER)
	_label("Ngoại hình", Rect2(357, 84, 344, 42), 25)
	var appearance := ["Kiểu tóc", "Màu tóc", "Khuôn mặt", "Mắt", "Biểu cảm"]
	for index in range(appearance.size()):
		var y := 145 + index * 62
		_panel(Rect2(360, y, 338, 49), Color("#f6d297"))
		_label(appearance[index], Rect2(371, y, 133, 49), 19)
		_label("Mặc định", Rect2(514, y, 168, 49), 19)

	_panel(Rect2(726, 68, 378, 416), PAPER)
	_panel(Rect2(747, 88, 336, 48), WOOD)
	_label("Trang phục", Rect2(747, 88, 336, 48), 25, PAPER)
	_panel(Rect2(793, 162, 244, 257), GOLD)
	if outfit_icon != null:
		var icon := TextureRect.new()
		icon.texture = outfit_icon
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_place(icon, Rect2(844, 177, 142, 168))
	else:
		var outfit := Sprite2D.new()
		outfit.texture = _preview.sprite_frames.get_frame_texture("idle_down", 0)
		outfit.offset = _preview.offset
		outfit.position = Vector2(915, 322)
		outfit.scale = Vector2(4, 4)
		_board.add_child(outfit)
	_label("✓  Bộ nông dân", Rect2(797, 360, 236, 45), 22)

	_panel(Rect2(164, 497, 792, 66), PAPER)
	_label("Tên nhân vật", Rect2(173, 502, 224, 56), 25)
	_name_input.placeholder_text = "Nhập tên hiển thị trong game"
	_name_input.max_length = 20
	_name_input.add_theme_font_size_override("font_size", 22)
	_name_input.add_theme_color_override("font_color", INK)
	_name_input.add_theme_color_override("caret_color", INK)
	_name_input.add_theme_color_override("font_placeholder_color", Color("#805c49"))
	_name_input.add_theme_stylebox_override("normal", _style(Color("#fff6de")))
	_place(_name_input, Rect2(402, 506, 528, 46))
	_name_input.text_submitted.connect(func(_value): _submit())
	_name_input.grab_focus()

	_back = _button("◀  Quay lại", Rect2(15, 591, 195, 54), Color("#f5bd8d"))
	_back.pressed.connect(func(): back_requested.emit())
	_create = _button("✓  Tạo Nhân Vật", Rect2(888, 591, 217, 54), Color("#acdb6b"))
	_create.pressed.connect(_submit)
	_panel(Rect2(224, 591, 650, 54), PAPER)
	_status = _label("Tên từ 3 đến 20 ký tự", Rect2(238, 595, 622, 46), 18)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func _fit() -> void:
	var factor := minf(size.x / CANVAS.x, size.y / CANVAS.y) * 0.96
	_board.scale = Vector2.ONE * factor
	_board.position = (size - CANVAS * factor) / 2.0


func _turn(step: int) -> void:
	_direction = posmod(_direction + step, DIRECTIONS.size())
	_preview.play("idle_" + DIRECTIONS[_direction])


func _submit() -> void:
	if _busy:
		return
	var character_name := _name_input.text.strip_edges()
	if character_name.length() < 3:
		show_error("Tên cần ít nhất 3 ký tự.")
		return
	_busy = true
	_create.disabled = true
	_back.disabled = true
	_name_input.editable = false
	_status.text = "Đang tạo nhân vật…"
	create_requested.emit(character_name)


func show_error(message: String) -> void:
	_busy = false
	_create.disabled = false
	_back.disabled = false
	_name_input.editable = true
	_status.text = message
	_name_input.grab_focus()


func _place(control: Control, rect: Rect2) -> void:
	_board.add_child(control)
	control.position = rect.position
	control.size = rect.size


func _style(color: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.border_color = Color("#76431f")
	box.set_border_width_all(3)
	box.set_corner_radius_all(8)
	box.content_margin_left = 12
	box.content_margin_right = 12
	return box


func _panel(rect: Rect2, color: Color) -> void:
	var panel := Panel.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _style(color))
	_place(panel, rect)


func _label(value: String, rect: Rect2, font_size: int, color := INK) -> Label:
	var label := Label.new()
	label.text = value
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_size_override("font_size", font_size)
	_place(label, rect)
	return label


func _button(value: String, rect: Rect2, color: Color) -> Button:
	var button := Button.new()
	button.text = value
	button.add_theme_font_size_override("font_size", 21)
	for state in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color"]:
		button.add_theme_color_override(state, INK)
	button.add_theme_stylebox_override("normal", _style(color))
	button.add_theme_stylebox_override("hover", _style(color.lightened(0.14)))
	button.add_theme_stylebox_override("pressed", _style(color.darkened(0.14)))
	_place(button, rect)
	return button
