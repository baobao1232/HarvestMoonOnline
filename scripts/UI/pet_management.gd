extends "res://scripts/UI/jeff_shop.gd"

const CHIHUAHUA := preload("res://scripts/Players/chihuahua.gd")

@export var preview_background: Texture2D

var _equip_badge: Label
var _card_name: Label
var _profile_name: Label
var _bond: ProgressBar
var _rename: Button
var _attach: Button
var _detach: Button
var _pet_request_pending := false


func _ready():
	_build()
	get_viewport().size_changed.connect(_queue_layout)
	_queue_layout()


func _build():
	_board = PanelContainer.new()
	add_child(_board)
	var frame := _panel_style("#f4dbab", "#81502d")
	frame.set_border_width_all(6)
	if $BoardArt.texture != null:
		frame.bg_color = Color.TRANSPARENT
		frame.border_color = Color.TRANSPARENT
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		frame.set_content_margin(side, 18)
	_board.add_theme_stylebox_override("panel", frame)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	_board.add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	_label(header, "Quản Lý Thú Cưng", 29).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_close_button = _button(header, "×", _close)
	_close_button.custom_minimum_size = Vector2(46, 40)
	_close_button.add_theme_stylebox_override("normal", _panel_style("#aa3d2d", "#66291e"))

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(body)
	var pets := _pet_panel(body, 235)
	_label(pets, "Danh sách thú cưng", 21)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _panel_style("#ffd58a", "#a9652e"))
	pets.add_child(card)
	var row := HBoxContainer.new()
	card.add_child(row)
	var sprite := _pet_icon(row, _pet_texture(), Vector2(48, 48))
	sprite.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var name := VBoxContainer.new()
	row.add_child(name)
	_card_name = _label(name, "Chihuahua", 18)
	_card_name.clip_text = true
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label(name, "Đồng hành", 15)
	var space := Control.new()
	space.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pets.add_child(space)
	_label(pets, "Số thú cưng: 1", 16)

	var preview := _pet_panel(body, 365)
	_equip_badge = _pet_heading(preview, "Xem trước")
	var stage := PanelContainer.new()
	stage.custom_minimum_size.y = 240
	stage.add_theme_stylebox_override("panel", _panel_style("#bed18b", "#738b4b"))
	preview.add_child(stage)
	if preview_background != null:
		_pet_icon(stage, preview_background, Vector2.ZERO)
	var actors := HBoxContainer.new()
	actors.alignment = BoxContainer.ALIGNMENT_CENTER
	stage.add_child(actors)
	var player = SceneManager.player
	if is_instance_valid(player):
		var anim := player.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
		if anim != null and anim.sprite_frames != null and anim.sprite_frames.has_animation("idle_down"):
			var player_art := anim.sprite_frames.get_frame_texture("idle_down", 0)
			var art := _pet_icon(actors, _crop(player_art), Vector2(125, 150))
			art.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var dog := _pet_icon(actors, _pet_texture(), Vector2(112, 82))
	dog.size_flags_vertical = Control.SIZE_SHRINK_END
	var behavior := _info_box(preview, "Hành vi")
	_label(behavior, "Di chuyển · Chihuahua chạy theo chủ.\nĐứng yên · Nghỉ một nhịp rồi đi dạo quanh chủ.\nVuốt ve · Đứng gần, quay về phía thú cưng và bấm A.", 16)

	var info := VBoxContainer.new()
	info.custom_minimum_size.x = 360
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 6)
	body.add_child(info)
	var profile := _info_box(info, "Thông tin thú cưng")
	_profile_name = _info_row(profile, "Tên thú cưng", "Chihuahua")
	_profile_name.custom_minimum_size.x = 150
	_profile_name.clip_text = true
	_info_row(profile, "Loại", "Đồng hành")
	_info_row(profile, "Tính cách", "Năng động")
	_info_row(profile, "Cấp (Lv.)", "Chưa áp dụng")
	_label(profile, "Độ thân thiết", 15)
	_bond = ProgressBar.new()
	_bond.max_value = 400
	_bond.show_percentage = false
	_bond.custom_minimum_size.y = 22
	_bond.add_theme_stylebox_override("background", _panel_style("#a27a68", "#663c38"))
	_bond.add_theme_stylebox_override("fill", _panel_style("#ef83aa", "#b44872"))
	profile.add_child(_bond)
	var value := _label(_bond, "", 14)
	value.name = "Value"
	value.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	var about := _info_box(info, "Mô tả")
	var description := _label(about, "Chihuahua nhỏ nhắn, lanh lợi và thân thiện. Nó thích chạy theo chủ và đi dạo quanh bạn lúc nghỉ chân.", 16)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.max_lines_visible = 3
	description.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

	var benefits := _info_box(info, "Chỉ số / Lợi ích")
	_info_row(benefits, "Tốc độ theo chân", "Tự điều chỉnh")
	_info_row(benefits, "Độ lanh lợi", "Chưa áp dụng")
	_info_row(benefits, "May mắn", "Chưa áp dụng")
	_info_row(benefits, "Tự nhặt vật phẩm", "Chưa áp dụng")

	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(footer)
	_attach = _button(footer, "Gắn", _set_pet.bind(true))
	_detach = _button(footer, "Tháo", _set_pet.bind(false))
	_rename = _button(footer, "Đổi tên", _open_rename)
	_button(footer, "Về nông trại", _close)
	_status = _label(preview, "", 15)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_show_pet_status()


func _pet_panel(parent: Control, width: float) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = width
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _panel_style("#ffeac4", "#bb814e"))
	parent.add_child(panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	panel.add_child(content)
	return content


func _pet_heading(parent: Control, title: String) -> Label:
	var plate := PanelContainer.new()
	var style := _panel_style("#94532f", "#6c3c24")
	style.set_content_margin(SIDE_TOP, 2)
	style.set_content_margin(SIDE_BOTTOM, 2)
	plate.add_theme_stylebox_override("panel", style)
	parent.add_child(plate)
	var label := _label(plate, title, 17)
	label.add_theme_color_override("font_color", Color("#fff0d2"))
	return label


func _info_box(parent: Control, title: String) -> VBoxContainer:
	var box := PanelContainer.new()
	var style := _panel_style("#fff0ce", "#bb814e")
	style.set_content_margin(SIDE_TOP, 3)
	style.set_content_margin(SIDE_BOTTOM, 3)
	box.add_theme_stylebox_override("panel", style)
	parent.add_child(box)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 2)
	box.add_child(rows)
	_pet_heading(rows, title)
	return rows


func _info_row(parent: Control, key: String, value: String) -> Label:
	var row := HBoxContainer.new()
	parent.add_child(row)
	_label(row, key, 15).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return _label(row, value, 15)


func _pet_icon(parent: Control, texture: Texture2D, dimensions: Vector2) -> TextureRect:
	var icon := TextureRect.new()
	icon.texture = texture
	icon.custom_minimum_size = dimensions
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(icon)
	return icon


func _pet_texture() -> Texture2D:
	var frame := AtlasTexture.new()
	frame.atlas = CHIHUAHUA.SHEETS[3]
	frame.region = Rect2(0, 0, 32, 32)
	return _crop(frame)


func _crop(texture: Texture2D) -> Texture2D:
	if texture == null:
		return null
	var image := texture.get_image()
	var used := image.get_used_rect()
	return ImageTexture.create_from_image(image.get_region(used)) if used.has_area() else texture


func _show_pet_status():
	var equipped: bool = Server.player_data != null and Server.player_data.pet_equipped
	var data = Server.player_data
	var display_name := str(data.pet_name) if data != null else "Chihuahua"
	_card_name.text = display_name
	_profile_name.text = display_name
	_bond.value = int(data.pet_bond) if data != null else 0
	_bond.get_node("Value").text = "%d / 400" % int(_bond.value)
	_rename.disabled = _pet_request_pending
	_equip_badge.text = "Đã trang bị" if equipped else "Chưa trang bị"
	_attach.disabled = equipped or _pet_request_pending
	_detach.disabled = not equipped or _pet_request_pending
	_action = _detach if equipped else _attach
	_action.grab_focus()
	_set_status("Chihuahua đang đi cùng bạn." if equipped else "Chihuahua đang nghỉ.")


func _set_pet(equipped: bool):
	if _pet_request_pending:
		return
	if Server.token.is_empty() or Server.player_data == null:
		_set_status("Cần đăng nhập để đổi thú cưng.", true)
		return
	_pet_request_pending = true
	_show_pet_status()
	_set_status("Đang lưu thú cưng…")
	Server.api("set_pet", {"equipped": equipped}, _on_pet_saved)


func _on_pet_saved(result: Dictionary):
	if UIManager.current_ui != self:
		return
	_pet_request_pending = false
	_show_pet_status()
	if not result.get("ok", false):
		_set_status(str(result.get("msg", "Chưa lưu được thú cưng.")), true)


func _open_rename():
	var dialog := ConfirmationDialog.new()
	dialog.title = "Đổi tên thú cưng"
	dialog.ok_button_text = "Lưu"
	dialog.cancel_button_text = "Hủy"
	var field := LineEdit.new()
	field.max_length = 20
	field.custom_minimum_size.x = 260
	field.text = _card_name.text
	dialog.add_child(field)
	add_child(dialog)
	dialog.confirmed.connect(func():
		_request_care("rename_pet", {"name": field.text.strip_edges()})
		dialog.queue_free()
	)
	dialog.canceled.connect(dialog.queue_free)
	field.text_submitted.connect(func(_text): dialog.get_ok_button().pressed.emit())
	dialog.popup_centered()
	field.grab_focus()
	field.select_all()


func _request_care(action: String, payload: Dictionary):
	if _pet_request_pending:
		return
	if Server.token.is_empty() or Server.player_data == null:
		_set_status("Cần đăng nhập để chăm sóc thú cưng.", true)
		return
	_pet_request_pending = true
	_show_pet_status()
	_set_status("Đang lưu…")
	Server.api(action, payload, _on_care_saved)


func _on_care_saved(result: Dictionary):
	_on_pet_saved(result)
	if UIManager.current_ui != self or not result.get("ok", false):
		return
	_set_status("Đã lưu tên mới.")

func _move_focus(selected: Control, direction: Vector2):
	if not _controls.has(selected):
		_action.grab_focus()
		return
	super._move_focus(selected, direction)


func _close():
	if UIManager.current_ui == self:
		UIManager.open(load("res://scn/UI/FarmOverview.tscn"), null, "farm_overview")
