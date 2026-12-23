@tool
extends VBoxContainer
const Eco = preload("res://scripts/Animals/ecosystem_config.gd")
var scene := ""
var enabled: CheckBox
var kind: OptionButton
var seasons: Array[CheckBox] = []
var weather: Array[CheckBox] = []
var all_day: CheckBox
var start_hour: SpinBox
var end_hour: SpinBox
var status: Label
var save_button: Button
var wild_panel: VBoxContainer
var livestock_note: Label
var life_panel: VBoxContainer
var root_panel: VBoxContainer
var role_note: Label
var stage_owners: Array[String] = []
var life_fields: Dictionary = {}
var feed_item_choice: OptionButton
var species_key_field: LineEdit
var breeding_enabled: CheckBox
var breeding_chance: SpinBox
var breeding_happiness: SpinBox
var offspring_scene_field: LineEdit
var incubation_days: SpinBox
var behavior_walk: SpinBox
var behavior_radius: SpinBox
var behavior_rest_min: SpinBox
var behavior_rest_max: SpinBox
var growth_rows: VBoxContainer
var growth_entries: Array[Dictionary] = []
var natural_enabled: CheckBox
var natural_anim: OptionButton
var natural_directional: CheckBox
var natural_direction: OptionButton
var natural_face := "down"
var natural_sync: CheckBox
var natural_ranges: Dictionary = {}
var natural_mode: OptionButton
var natural_fields: Dictionary = {}
var natural_timeline: HBoxContainer
var natural_range_panel: VBoxContainer
var natural_summary: Label
var natural_repeat_row: VBoxContainer
var natural_anchor: int = -1
var natural_frame_buttons: Array[Button] = []
var preview_sprite: AnimatedSprite2D
var preview_age := 0.0
var preview_order := PackedInt32Array()
var preview_running := false
var product_rows: VBoxContainer
var product_entries: Array[Dictionary] = []
var item_choices: Dictionary = {}
var feed_item_choices: Dictionary = {}
var action_list: OptionButton
var action_entries: Array[Dictionary] = []
var action_index := -1
var action_panel: VBoxContainer
var loading_action := false
const Behavior = preload("res://scripts/Animals/behavior_config.gd")

func _check(parent: Node, title: String) -> CheckBox:
	var c := CheckBox.new()
	c.text = title
	parent.add_child(c)
	return c

func _label(parent: Node, title: String) -> void:
	var l := Label.new()
	l.text = title
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)

func _hour(parent: Node, title: String) -> SpinBox:
	_label(parent,title)
	var s := SpinBox.new()
	s.min_value = 0
	s.max_value = 23
	s.step = 1
	parent.add_child(s)
	return s

func _ready() -> void:
	status = Label.new()
	add_child(status)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(body)
	_label(body,"Phân loại Animal")
	kind = OptionButton.new()
	kind.add_item("Hoang dã / Wildlife")
	kind.add_item("Vật nuôi / Livestock")
	body.add_child(kind)
	livestock_note = Label.new()
	livestock_note.text = "Vật nuôi tồn tại quanh năm, không phụ thuộc mùa, thời tiết hoặc giờ xuất hiện. Quyền sở hữu và chăm sóc sẽ thuộc Animal Farm."
	livestock_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(livestock_note)
	wild_panel = VBoxContainer.new()
	body.add_child(wild_panel)
	enabled = _check(wild_panel,"Bật điều kiện xuất hiện (Wildlife)")
	kind.item_selected.connect(func(_index: int): _update_kind())
	_label(wild_panel,"Mùa xuất hiện")
	for title in ["Xuân","Hạ","Thu","Đông"]: seasons.append(_check(wild_panel,title))
	_label(wild_panel,"Thời tiết")
	for title in ["SUNNY","RAIN","SNOW"]: weather.append(_check(wild_panel,title))
	all_day = _check(wild_panel,"Cả ngày")
	start_hour = _hour(wild_panel,"Giờ bắt đầu (0–23)")
	end_hour = _hour(wild_panel,"Giờ kết thúc (0–23, có thể qua nửa đêm)")
	_label(wild_panel,"Giờ bắt đầu = giờ kết thúc: cả ngày. Dev Mode ưu tiên hơn lịch xuất hiện.")
	life_panel = VBoxContainer.new()
	body.add_child(life_panel)
	role_note = Label.new()
	role_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	life_panel.add_child(role_note)
	root_panel = VBoxContainer.new()
	life_panel.add_child(root_panel)
	var behavior_panel := VBoxContainer.new()
	life_panel.add_child(behavior_panel)
	_label(behavior_panel,"Species Behavior – chuyển động riêng theo từng giai đoạn")
	_label(behavior_panel,"Tốc độ đi")
	behavior_walk = SpinBox.new()
	behavior_walk.min_value = 1
	behavior_walk.max_value = 100
	behavior_walk.step = 1
	behavior_panel.add_child(behavior_walk)
	_label(behavior_panel,"Bán kính đi lang thang")
	behavior_radius = SpinBox.new()
	behavior_radius.min_value = 24
	behavior_radius.max_value = 512
	behavior_radius.step = 4
	behavior_panel.add_child(behavior_radius)
	_label(behavior_panel,"Thời gian nghỉ tối thiểu (giây)")
	behavior_rest_min = SpinBox.new()
	behavior_rest_min.min_value = 0.1
	behavior_rest_min.max_value = 30
	behavior_rest_min.step = 0.1
	behavior_panel.add_child(behavior_rest_min)
	_label(behavior_panel,"Thời gian nghỉ tối đa (giây)")
	behavior_rest_max = SpinBox.new()
	behavior_rest_max.min_value = 0.1
	behavior_rest_max.max_value = 60
	behavior_rest_max.step = 0.1
	behavior_panel.add_child(behavior_rest_max)
	_label(root_panel,"Vòng đời – chỉ chỉnh ở vật nuôi gốc (ngày game)")
	for field in [["mature_days","Tuổi trưởng thành"],["produce_days","Tuổi bắt đầu cung cấp sản phẩm"],["old_days","Tuổi bắt đầu già"],["lifespan_min","Tuổi thọ tối thiểu"],["lifespan_max","Tuổi thọ tối đa"],["hit_happiness_loss","Giảm vui vẻ khi bị đánh"]]:
		_label(root_panel,str(field[1]))
		var value := SpinBox.new()
		value.min_value = 0
		value.max_value = 100 if str(field[0]) == "hit_happiness_loss" else 100000
		value.step = 1
		root_panel.add_child(value)
		life_fields[str(field[0])] = value
	_label(root_panel,"Chăm sóc & sinh sản")
	_label(root_panel,"Thức ăn dùng khi người chơi nhấn E lúc vật nuôi đói")
	feed_item_choice = OptionButton.new()
	root_panel.add_child(feed_item_choice)
	_label(root_panel,"Mã loài (các cá thể cùng mã mới có thể sinh sản)")
	species_key_field = LineEdit.new()
	root_panel.add_child(species_key_field)
	breeding_enabled = _check(root_panel,"Cho phép sinh sản tự nhiên")
	_label(root_panel,"Tỷ lệ sinh sản mỗi ngày (%)")
	breeding_chance = SpinBox.new()
	breeding_chance.min_value = 0
	breeding_chance.max_value = 100
	root_panel.add_child(breeding_chance)
	_label(root_panel,"Độ vui vẻ tối thiểu để sinh sản")
	breeding_happiness = SpinBox.new()
	breeding_happiness.min_value = 0
	breeding_happiness.max_value = 100
	root_panel.add_child(breeding_happiness)
	_label(root_panel,"Scene con non được sinh ra")
	offspring_scene_field = LineEdit.new()
	offspring_scene_field.placeholder_text = "res://scn/Animals/..."
	root_panel.add_child(offspring_scene_field)
	_label(root_panel,"Thời gian mang thai / ấp trứng (ngày game)")
	incubation_days = SpinBox.new()
	incubation_days.min_value = 1
	incubation_days.max_value = 100
	root_panel.add_child(incubation_days)
	_label(root_panel,"Các mốc tuổi áp dụng cho cá thể mới.")
	_label(root_panel,"Growth Stages – ngoại hình theo tuổi (ngày game)")
	_label(root_panel,"Mốc 0 dùng scene gốc nếu không thêm dòng. Chọn scene Animal cho từng mốc, không trùng tuổi.")
	growth_rows = VBoxContainer.new()
	root_panel.add_child(growth_rows)
	var add_stage := Button.new()
	add_stage.text = "+ Thêm giai đoạn"
	root_panel.add_child(add_stage)
	add_stage.pressed.connect(func(): _add_growth(0, scene))
	_label(life_panel,"Cho ăn: nhấn E gần vật nuôi đang đói; thức ăn sẽ bị trừ từ túi đồ. Vuốt ve khi vật nuôi không đói.")
	_label(life_panel,"Animal Products – sản phẩm tự tạo được tích trữ; nhấn E để thu. Hiện runtime hỗ trợ Natural và Byproduct.")
	product_rows = VBoxContainer.new()
	life_panel.add_child(product_rows)
	var add_product := Button.new()
	add_product.text = "+ Thêm sản phẩm"
	life_panel.add_child(add_product)
	add_product.pressed.connect(func(): _add_product({}))
	_label(body,"Natural Behavior – hành vi ngẫu nhiên")
	var actions_row := HBoxContainer.new()
	body.add_child(actions_row)
	action_list = OptionButton.new()
	action_list.fit_to_longest_item = false
	action_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions_row.add_child(action_list)
	action_list.item_selected.connect(_select_action)
	var add_action := Button.new()
	add_action.text = "+ Thêm"
	actions_row.add_child(add_action)
	add_action.pressed.connect(_add_action)
	var remove_action := Button.new()
	remove_action.text = "Xóa"
	actions_row.add_child(remove_action)
	remove_action.pressed.connect(_remove_action)
	action_panel = VBoxContainer.new()
	body.add_child(action_panel)
	natural_enabled = _check(action_panel,"Bật hành vi tự nhiên (không tính là cho ăn)")
	_label(action_panel,"Animation hành vi / Chế độ phát")
	var animation_row := HBoxContainer.new()
	animation_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	animation_row.add_theme_constant_override("separation", 8)
	action_panel.add_child(animation_row)
	natural_anim = OptionButton.new()
	natural_anim.fit_to_longest_item = false
	natural_anim.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	natural_anim.custom_minimum_size = Vector2(140, 32)
	natural_anim.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	animation_row.add_child(natural_anim)
	natural_mode = OptionButton.new()
	for title in ["Phát toàn bộ một lần", "Lặp toàn bộ N lần", "Lặp đoạn frame N lần"]: natural_mode.add_item(title)
	natural_mode.fit_to_longest_item = false
	natural_mode.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	natural_mode.custom_minimum_size = Vector2(175, 32)
	natural_mode.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	animation_row.add_child(natural_mode)
	natural_directional = _check(action_panel, "Animation nhiều hướng (tự nhận _down/_up/_left/_right)")
	natural_direction = OptionButton.new()
	for direction in ["down", "up", "left", "right"]:
		natural_direction.add_item(direction)
	action_panel.add_child(natural_direction)
	natural_sync = _check(action_panel, "Dùng chung đoạn lặp cho các hướng")
	natural_sync.button_pressed = true
	natural_directional.toggled.connect(func(_v: bool): _natural_animation_changed())
	natural_direction.item_selected.connect(_natural_direction_changed)
	natural_sync.toggled.connect(func(_v: bool): natural_ranges.clear(); _refresh_natural_timeline())
	natural_range_panel = VBoxContainer.new()
	action_panel.add_child(natural_range_panel)
	_label(natural_range_panel,"Bấm frame đầu, rồi frame cuối để chọn đoạn lặp (viền xanh).")
	var timeline_scroll := ScrollContainer.new()
	timeline_scroll.custom_minimum_size.y = 122
	timeline_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	timeline_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	timeline_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	natural_range_panel.add_child(timeline_scroll)
	natural_timeline = HBoxContainer.new()
	timeline_scroll.add_child(natural_timeline)
	natural_timeline.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	natural_timeline.add_theme_constant_override("separation", 8)
	for key in ["first", "last"]:
		var hidden_spin := SpinBox.new()
		hidden_spin.max_value = 10000
		hidden_spin.hide()
		natural_range_panel.add_child(hidden_spin)
		natural_fields[key] = hidden_spin
	natural_repeat_row = _natural_pair(action_panel, "Số lần lặp", "repeat_min", "repeat_max", 1, 50)
	_natural_pair(action_panel, "Khoảng chờ giữa các lần thử (giây)", "wait_min", "wait_max", 1, 3600)
	var chance_row := VBoxContainer.new()
	action_panel.add_child(chance_row)
	_label(chance_row,"Cơ hội thực hiện mỗi lần thử (%)")
	var chance := SpinBox.new()
	chance.max_value = 100
	chance.custom_minimum_size = Vector2(100, 32)
	chance.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chance_row.add_child(chance)
	natural_fields["chance"] = chance
	natural_summary = Label.new()
	natural_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	action_panel.add_child(natural_summary)
	natural_anim.item_selected.connect(func(_index: int): _natural_animation_changed())
	natural_mode.item_selected.connect(func(_index: int): _refresh_natural_timeline())
	for key in ["repeat_min", "repeat_max"]:
		var field: SpinBox = natural_fields[key]
		field.value_changed.connect(func(_value: float): _update_natural_summary())
	var preview_box := Control.new()
	preview_box.custom_minimum_size = Vector2(0, 160)
	action_panel.add_child(preview_box)
	preview_sprite = AnimatedSprite2D.new()
	preview_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	preview_sprite.scale = Vector2(3,3)
	preview_box.add_child(preview_sprite)
	preview_box.resized.connect(func(): preview_sprite.position = preview_box.size / 2.0)
	var play := Button.new()
	play.text = "Preview animation thực tế"
	action_panel.add_child(play)
	play.pressed.connect(_preview_natural)
	save_button = Button.new()
	save_button.text = "Lưu Ecosystem"
	body.add_child(save_button)
	save_button.pressed.connect(_save)
	open_for("")

func open_for(path: String) -> void:
	if not is_instance_valid(save_button): return
	if path == scene and not path.is_empty(): return
	scene = path
	var valid := path.begins_with("res://scn/Animals/") and ResourceLoader.exists(path,"PackedScene")
	save_button.disabled = not valid
	status.text = path.get_file() if valid else "Chọn Animal đã lưu"
	var all := Eco.catalog()
	stage_owners = _owners_of(path, all)
	var cfg := Eco.for_scene(path,all)
	enabled.button_pressed = bool(cfg.enabled)
	kind.select(1 if str(cfg.kind) == "livestock" or not stage_owners.is_empty() else 0)
	kind.disabled = not stage_owners.is_empty()
	for i in range(4): seasons[i].button_pressed = i in cfg.seasons
	for i in range(3): weather[i].button_pressed = ["SUNNY","RAIN","SNOW"][i] in cfg.weather
	all_day.button_pressed = bool(cfg.all_day)
	start_hour.value = floori(float(cfg.start)/60.0)
	end_hour.value = floori(float(cfg.end)/60.0)
	var frames: SpriteFrames = Behavior.animation_frames(path) if valid else null
	preview_running = false
	preview_sprite.sprite_frames = frames
	action_entries = Eco.natural_actions(cfg)
	action_index = -1
	_rebuild_actions(0)
	for entry in product_entries: entry.row.queue_free()
	product_entries.clear()
	item_choices.clear()
	feed_item_choices.clear()
	_scan_items("res://scripts/Items")
	_refresh_feed_items(str(cfg.get("feed_item", "")))
	feed_item_choice.disabled = not stage_owners.is_empty()
	species_key_field.text = str(cfg.get("species_key", path.get_file().get_basename().to_lower()))
	species_key_field.editable = stage_owners.is_empty()
	breeding_enabled.button_pressed = bool(cfg.get("breeding_enabled", false))
	breeding_enabled.disabled = not stage_owners.is_empty()
	breeding_chance.value = int(cfg.get("breeding_chance", 10))
	breeding_chance.editable = stage_owners.is_empty()
	breeding_happiness.value = int(cfg.get("breeding_happiness", 70))
	breeding_happiness.editable = stage_owners.is_empty()
	offspring_scene_field.text = str(cfg.get("offspring_scene", ""))
	offspring_scene_field.editable = stage_owners.is_empty()
	incubation_days.value = int(cfg.get("incubation_days", 3))
	incubation_days.editable = stage_owners.is_empty()
	var behavior: Dictionary = cfg.get("behavior", {}) if cfg.get("behavior", {}) is Dictionary else {}
	behavior_walk.value = float(behavior.get("walk", 20.0))
	behavior_radius.value = float(behavior.get("radius", 64.0))
	behavior_rest_min.value = float(behavior.get("rest_min", 1.5))
	behavior_rest_max.value = maxf(behavior_rest_min.value, float(behavior.get("rest_max", 3.5)))
	var products: Variant = cfg.get("products", [])
	if products is Array:
		for product in products:
			if product is Dictionary: _add_product(product)
	for key in life_fields:
		var field: SpinBox = life_fields[key]
		field.value = int(cfg[key])
	for entry in growth_entries:
		entry.row.queue_free()
	growth_entries.clear()
	var stages: Variant = cfg.get("growth_stages", [])
	if stages is Array:
		for stage in stages:
			if stage is Dictionary: _add_growth(int(stage.get("day", 0)), str(stage.get("scene", path)))
	_update_kind()

func _add_growth(day: int, path: String) -> void:
	var row := VBoxContainer.new()
	growth_rows.add_child(row)
	var age := SpinBox.new()
	age.max_value = 100000
	age.value = day
	age.suffix = " ngày"
	row.add_child(age)
	var field := LineEdit.new()
	field.text = path
	field.placeholder_text = "res://scn/Animals/....tscn"
	row.add_child(field)
	var pick := Button.new()
	pick.text = "Chọn scene Animal..."
	row.add_child(pick)
	pick.pressed.connect(func():
		var dialog := FileDialog.new()
		dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		dialog.access = FileDialog.ACCESS_RESOURCES
		dialog.filters = PackedStringArray(["*.tscn ; Animal scene"])
		add_child(dialog)
		dialog.current_dir = "res://scn/Animals"
		dialog.file_selected.connect(func(selected: String):
			if is_instance_valid(field): field.text = selected
			dialog.queue_free())
		dialog.canceled.connect(dialog.queue_free)
		dialog.popup_centered_ratio(0.7))
	var remove := Button.new()
	remove.text = "Xóa giai đoạn"
	row.add_child(remove)
	var entry := {"row":row,"age":age,"scene":field}
	growth_entries.append(entry)
	remove.pressed.connect(func():
		growth_entries.erase(entry)
		row.queue_free())

func _fill_anim(choice: OptionButton, frames: SpriteFrames, saved: String) -> void:
	choice.clear()
	choice.add_item("Idle (mặc định)")
	choice.select(0)
	if frames == null: return
	for anim in frames.get_animation_names():
		if frames.get_frame_count(anim) > 0:
			choice.add_item(str(anim))
			if str(anim) == saved: choice.select(choice.item_count - 1)

func _store_action() -> void:
	if action_index >= 0 and action_index < action_entries.size():
		_store_direction_range()
		action_entries[action_index] = _natural_values()
		var name: String = str(action_entries[action_index].get("anim", ""))
		action_list.set_item_text(action_index, "%d. %s" % [action_index + 1, name if not name.is_empty() else "Hành vi mới"])

func _rebuild_actions(index: int) -> void:
	preview_running = false
	action_list.clear()
	for i in range(action_entries.size()):
		var name: String = str(action_entries[i].get("anim", ""))
		action_list.add_item("%d. %s" % [i + 1, name if not name.is_empty() else "Hành vi mới"])
	action_index = -1
	action_panel.visible = not action_entries.is_empty()
	if action_entries.is_empty():
		action_list.add_item("Chưa có hành vi – bấm + Thêm")
		action_list.disabled = true
		return
	action_list.disabled = false
	action_index = clampi(index, 0, action_entries.size() - 1)
	action_list.select(action_index)
	_load_action(action_entries[action_index])

func _select_action(index: int) -> void:
	if index < 0 or index >= action_entries.size(): return
	_store_action()
	_rebuild_actions(index)

func _add_action() -> void:
	_store_action()
	action_entries.append({"enabled":true})
	_rebuild_actions(action_entries.size() - 1)

func _remove_action() -> void:
	if action_index < 0: return
	var index := action_index
	action_entries.remove_at(index)
	_rebuild_actions(index)

func _load_action(natural: Dictionary) -> void:
	loading_action = true
	natural_enabled.button_pressed = bool(natural.get("enabled", false))
	_fill_anim(natural_anim, preview_sprite.sprite_frames, str(natural.get("anim", "")))
	natural_anim.set_item_text(0, "-- Chọn animation --")
	natural_mode.select(clampi(int(natural.get("mode", 2)),0,2))
	natural_directional.set_pressed_no_signal(bool(natural.get("directional", false)))
	natural_sync.set_pressed_no_signal(bool(natural.get("shared_range", true)))
	natural_face = "down"
	natural_direction.select(0)
	natural_ranges = natural.get("ranges", {}).duplicate(true)
	var defaults := {"first":1,"last":2,"repeat_min":3,"repeat_max":4,"wait_min":3,"wait_max":8,"chance":30}
	for key in natural_fields:
		var spin: SpinBox = natural_fields[key]
		spin.set_value_no_signal(int(natural.get(key, defaults[key])))
	natural_anchor = -1
	_load_direction_range()
	_refresh_natural_timeline()
	loading_action = false
	_update_natural_summary()

# A stage is identified by saved references, not by its file name.
func _owners_of(path: String, all: Dictionary) -> Array[String]:
	var owners: Array[String] = []
	if path.is_empty(): return owners
	for key in all:
		var base := str(key)
		if base.to_lower() == path.to_lower(): continue
		var cfg: Variant = all[key]
		if not cfg is Dictionary or str(cfg.get("kind", "wild")) != "livestock": continue
		var stages: Variant = cfg.get("growth_stages", [])
		if not stages is Array: continue
		for stage in stages:
			if stage is Dictionary and str(stage.get("scene", "")).to_lower() == path.to_lower():
				owners.append(base)
				break
	return owners

func _update_kind() -> void:
	var livestock := kind.selected == 1
	wild_panel.visible = not livestock
	livestock_note.visible = livestock
	life_panel.visible = livestock
	root_panel.visible = livestock and stage_owners.is_empty()
	if stage_owners.is_empty():
		role_note.text = "VẬT NUÔI GỐC: chỉnh tuổi thọ và Growth Stages ở đây. Sản phẩm và hành vi chỉ dành cho scene đang chọn. Lưu trước khi mở scene trưởng thành."
	else:
		role_note.text = "GIAI ĐOẠN PHÁT TRIỂN của: " + ", ".join(stage_owners) + "\nChỉ chỉnh sản phẩm và hành vi của scene này. Tuổi thọ và các mốc tuổi chỉnh tại vật nuôi gốc."
		if stage_owners.size() > 1: role_note.text += "\nLưu ý: scene được dùng bởi nhiều vật nuôi gốc."

func _save() -> void:
	if save_button.disabled: return
	_store_action()
	for natural in action_entries:
		if bool(natural.get("enabled", false)) and not _valid_natural(natural):
			status.text = "Natural Behavior: kiểm tra animation, frame, số lần lặp và thời gian chờ."
			return
	if kind.selected == 1:
		var livestock_cfg := {"kind":"livestock","enabled":false}
		var all := Eco.catalog()
		var owners := _owners_of(scene, all)
		if owners != stage_owners:
			status.text = "Liên kết Growth Stages đã đổi. Mở lại Animal Editor trước khi lưu."
			return
		var product_age_limit: int = 100000
		if not owners.is_empty():
			# Preserve existing hidden settings; stage editing must never reset lifecycle data.
			var saved: Variant = all.get(scene.to_lower(), {})
			if saved is Dictionary: livestock_cfg.merge(saved, true)
			livestock_cfg["kind"] = "livestock"
			livestock_cfg["enabled"] = false
			for owner in owners:
				var owner_cfg := Eco.for_scene(owner, all)
				product_age_limit = mini(product_age_limit, int(owner_cfg.lifespan_min))
		else:
			for key in life_fields:
				var field: SpinBox = life_fields[key]
				livestock_cfg[key] = int(field.value)
			if int(livestock_cfg.mature_days) < 1 or int(livestock_cfg.old_days) < maxi(int(livestock_cfg.mature_days), int(livestock_cfg.produce_days)) or int(livestock_cfg.lifespan_min) <= int(livestock_cfg.old_days) or int(livestock_cfg.lifespan_max) < int(livestock_cfg.lifespan_min):
				status.text = "Tuổi không hợp lệ: trưởng thành/sản xuất ≤ già < tuổi thọ min ≤ max."
				return
			var stages: Array[Dictionary] = []
			var seen: Dictionary = {}
			for entry in growth_entries:
				var day: int = int(entry.age.value)
				var path: String = str(entry.scene.text).strip_edges()
				if seen.has(day) or day >= int(livestock_cfg.lifespan_min) or not Eco.valid_animal_scene(path):
					status.text = "Growth Stages: tuổi trùng, vượt tuổi thọ hoặc scene không hợp lệ."
					return
				if path.to_lower() != scene.to_lower():
					var target_cfg := Eco.for_scene(path, all)
					var target_stages: Variant = target_cfg.get("growth_stages", [])
					if target_stages is Array:
						for target_stage in target_stages:
							if target_stage is Dictionary and str(target_stage.get("scene", "")).to_lower() != path.to_lower():
								status.text = "Scene đích đang có vòng đời riêng. Hãy bỏ liên kết Growth Stages của scene đích trước."
								return
				seen[day] = true
				stages.append({"day":day,"scene":path})
			stages.sort_custom(func(a: Dictionary,b: Dictionary): return int(a.day) < int(b.day))
			livestock_cfg["growth_stages"] = stages
			product_age_limit = int(livestock_cfg.lifespan_min)
			livestock_cfg["feed_item"] = str(feed_item_choice.get_selected_metadata())
			livestock_cfg["species_key"] = str(species_key_field.text).strip_edges().to_lower()
			livestock_cfg["breeding_enabled"] = breeding_enabled.button_pressed
			livestock_cfg["breeding_chance"] = int(breeding_chance.value)
			livestock_cfg["breeding_happiness"] = int(breeding_happiness.value)
			livestock_cfg["offspring_scene"] = str(offspring_scene_field.text).strip_edges()
			livestock_cfg["incubation_days"] = int(incubation_days.value)
			if livestock_cfg["species_key"].is_empty() or (breeding_enabled.button_pressed and not Eco.valid_animal_scene(str(livestock_cfg["offspring_scene"]))):
				status.text = "Chăm sóc/Sinh sản: mã loài hoặc scene con non không hợp lệ."
				return
		var behavior := {
			"walk":float(behavior_walk.value),
			"radius":float(behavior_radius.value),
			"rest_min":float(behavior_rest_min.value),
			"rest_max":float(behavior_rest_max.value)
		}
		if behavior.rest_max < behavior.rest_min:
			status.text = "Species Behavior: thời gian nghỉ tối đa phải lớn hơn tối thiểu."
			return
		livestock_cfg["behavior"] = behavior
		var products: Array[Dictionary] = []
		for entry in product_entries:
			var product := _product_value(entry)
			if str(product.item).is_empty() or (str(product.method) == "tool" and str(product.tool).is_empty()) or int(product.age) >= product_age_limit or (not str(product.after_scene).is_empty() and not Eco.valid_animal_scene(str(product.after_scene))):
				status.text = "Products: chọn item/dụng cụ và tuổi hợp lệ."
				return
			products.append(product)
		livestock_cfg["products"] = products
		livestock_cfg["natural_actions"] = action_entries.duplicate(true)
		status.text = "Đã lưu vật nuôi. Restart server/client." if Eco.save(scene,livestock_cfg) else "Không lưu được Ecosystem."
		return
	var selected_seasons: Array = []
	var selected_weather: Array = []
	for i in range(4):
		if seasons[i].button_pressed: selected_seasons.append(i)
	for i in range(3):
		if weather[i].button_pressed: selected_weather.append(["SUNNY","RAIN","SNOW"][i])
	if enabled.button_pressed and kind.selected == 0 and (selected_seasons.is_empty() or selected_weather.is_empty()):
		status.text = "Chọn ít nhất một mùa và một thời tiết."
		return
	var cfg := {"enabled":enabled.button_pressed,"kind":"livestock" if kind.selected == 1 else "wild","seasons":selected_seasons,"weather":selected_weather,"all_day":all_day.button_pressed,"start":int(start_hour.value)*60,"end":int(end_hour.value)*60}
	cfg["natural_actions"] = action_entries.duplicate(true)
	status.text = "Đã lưu. Restart server/client." if Eco.save(scene,cfg) else "Không lưu được Ecosystem."

func _natural_pair(parent: Node, title: String, low: String, high: String, minimum: int, maximum: int) -> VBoxContainer:
	var section := VBoxContainer.new()
	parent.add_child(section)
	_label(section,title)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	section.add_child(row)
	for key in [low,high]:
		if key == high:
			var separator := Label.new()
			separator.text = "đến"
			separator.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(separator)
		var spin := SpinBox.new()
		spin.min_value = minimum
		spin.max_value = maximum
		spin.custom_minimum_size = Vector2(100, 32)
		spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		spin.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(spin)
		natural_fields[key] = spin
	return section

func _natural_base_anim() -> String:
	return "" if natural_anim.selected <= 0 else natural_anim.get_item_text(natural_anim.selected)

func _natural_preview_anim() -> String:
	if natural_directional.button_pressed:
		return str(Eco.direction_pick(preview_sprite.sprite_frames, _natural_base_anim(), natural_face).anim)
	return _natural_base_anim()

func _store_direction_range() -> void:
	if natural_directional.button_pressed and not natural_sync.button_pressed:
		natural_ranges[natural_face] = {"first":int(natural_fields["first"].value), "last":int(natural_fields["last"].value)}

func _load_direction_range() -> void:
	if natural_directional.button_pressed and not natural_sync.button_pressed and natural_ranges.has(natural_face):
		var saved: Dictionary = natural_ranges[natural_face]
		natural_fields["first"].value = int(saved.get("first", 1))
		natural_fields["last"].value = int(saved.get("last", 2))

func _natural_direction_changed(index: int) -> void:
	_store_direction_range()
	natural_face = natural_direction.get_item_text(index)
	_load_direction_range()
	_refresh_natural_timeline()

func _natural_animation_changed() -> void:
	natural_anchor = -1
	natural_ranges.clear()
	_refresh_natural_timeline()

func _refresh_natural_timeline() -> void:
	if not is_instance_valid(preview_sprite) or not is_instance_valid(natural_timeline): return
	preview_running = false
	natural_anchor = -1
	for child in natural_timeline.get_children():
		natural_timeline.remove_child(child)
		child.queue_free()
	natural_frame_buttons.clear()
	natural_range_panel.visible = natural_mode.selected == 2
	natural_repeat_row.visible = natural_mode.selected != 0
	var frames: SpriteFrames = preview_sprite.sprite_frames
	natural_direction.visible = natural_directional.button_pressed
	natural_sync.visible = natural_directional.button_pressed
	var anim: String = _natural_preview_anim()
	preview_sprite.flip_h = natural_directional.button_pressed and bool(Eco.direction_pick(frames, _natural_base_anim(), natural_face).flip)
	if frames != null and frames.has_animation(anim):
		var count: int = frames.get_frame_count(anim)
		if count > 0:
			var first: SpinBox = natural_fields["first"]
			var last: SpinBox = natural_fields["last"]
			# Keep shared frame selection intact when another direction has fewer frames.
			if not natural_directional.button_pressed or not natural_sync.button_pressed:
				first.value = clampi(int(first.value),0,count-1)
				last.value = clampi(int(last.value),int(first.value),count-1)
			preview_sprite.animation = anim
			preview_sprite.pause()
			preview_sprite.set_frame_and_progress(0,0.0)
			for i in range(count):
				var button := Button.new()
				button.text = "Frame %d" % i
				button.icon = frames.get_frame_texture(anim,i)
				button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
				button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
				button.expand_icon = true
				button.custom_minimum_size = Vector2(100,100)
				button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				button.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
				button.pressed.connect(_select_natural_frame.bind(i))
				natural_timeline.add_child(button)
				natural_frame_buttons.append(button)
	if natural_frame_buttons.is_empty():
		var hint := Label.new()
		hint.text = "Chọn animation cụ thể ở ô Animation hành vi phía trên."
		natural_timeline.add_child(hint)
	_update_natural_summary()

func _select_natural_frame(index: int) -> void:
	preview_running = false
	if natural_anchor < 0:
		natural_anchor = index
		natural_fields["first"].value = index
		natural_fields["last"].value = index
	else:
		natural_fields["first"].value = mini(index,natural_anchor)
		natural_fields["last"].value = maxi(index,natural_anchor)
		natural_anchor = -1
	preview_sprite.set_frame_and_progress(index,0.0)
	_store_direction_range()
	_update_natural_summary()

func _update_natural_summary() -> void:
	if loading_action: return
	if not is_instance_valid(natural_summary) or not is_instance_valid(preview_sprite): return
	var cfg: Dictionary = _natural_values()
	for i in range(natural_frame_buttons.size()):
		var button: Button = natural_frame_buttons[i]
		var selected: bool = i >= int(cfg.first) and i <= int(cfg.last)
		var style := StyleBoxFlat.new()
		style.bg_color = Color("344b30") if selected else Color("242424")
		style.border_color = Color("83c76c") if selected else Color("555555")
		style.set_border_width_all(2)
		for state in ["normal","hover","pressed","focus"]:
			button.add_theme_stylebox_override(state,style)
	var frames: SpriteFrames = preview_sprite.sprite_frames
	var anim: String = _natural_preview_anim()
	if frames == null or not frames.has_animation(anim):
		natural_summary.text = "Chọn animation để xem frame."
		return
	var order: PackedInt32Array = Eco.sequence(frames,anim,int(cfg.mode),int(cfg.first),int(cfg.last),int(cfg.repeat_min))
	var parts := PackedStringArray()
	for i in range(mini(order.size(),32)): parts.append(str(order[i]))
	natural_summary.text = anim + " | Trình tự (số lần lặp tối thiểu): " + " → ".join(parts) + (" …" if order.size() > 32 else "")
	if natural_anchor >= 0: natural_summary.text += "\nChọn tiếp frame cuối của đoạn lặp."

func _natural_values() -> Dictionary:
	var result := {"enabled":natural_enabled.button_pressed,"anim":_natural_base_anim(),"mode":natural_mode.selected,"directional":natural_directional.button_pressed,"shared_range":natural_sync.button_pressed,"ranges":natural_ranges.duplicate(true)}
	for key in natural_fields:
		var spin: SpinBox = natural_fields[key]
		result[key] = int(spin.value)
	return result

func _valid_natural(cfg: Dictionary) -> bool:
	var frames := preview_sprite.sprite_frames
	var anim := str(cfg.anim)
	if frames == null or not frames.has_animation(anim): return false
	if int(cfg.wait_min) > int(cfg.wait_max) or int(cfg.repeat_min) > int(cfg.repeat_max): return false
	if bool(cfg.get("directional", false)):
		for direction in ["down", "up", "left", "right"]:
			var picked: Dictionary = Eco.direction_pick(frames, anim, direction)
			if str(picked.anim).is_empty(): return false
			var limits: Vector2i = Eco.direction_range(cfg, direction, frames.get_frame_count(str(picked.anim)))
			if limits.x > limits.y: return false
		return true
	return int(cfg.mode) != 2 or (int(cfg.first) <= int(cfg.last) and int(cfg.last) < frames.get_frame_count(anim))

func _preview_natural() -> void:
	var cfg := _natural_values()
	if not _valid_natural(cfg):
		status.text = "Preview: cấu hình animation/frame chưa hợp lệ."
		return
	var anim := _natural_preview_anim()
	var limits: Vector2i = Eco.direction_range(cfg, natural_face, preview_sprite.sprite_frames.get_frame_count(anim))
	preview_order = Eco.sequence(preview_sprite.sprite_frames, anim, int(cfg.mode), limits.x, limits.y, randi_range(int(cfg.repeat_min),int(cfg.repeat_max)))
	preview_sprite.animation = anim
	preview_sprite.pause()
	preview_age = 0.0
	preview_running = true
	status.text = "Preview: " + str(Array(preview_order))

func _process(delta: float) -> void:
	if not preview_running or not is_instance_valid(preview_sprite): return
	var anim := str(preview_sprite.animation)
	var frames := preview_sprite.sprite_frames
	if frames == null or not frames.has_animation(anim):
		preview_running = false
		return
	var frame := Eco.sequence_frame(frames, anim, preview_order, preview_age)
	if frame >= 0: preview_sprite.set_frame_and_progress(frame,0.0)
	preview_age += delta
	if preview_age >= Eco.sequence_duration(frames, anim, preview_order): preview_running = false

func _refresh_feed_items(saved: String) -> void:
	feed_item_choice.clear()
	feed_item_choice.add_item("-- Không chọn thức ăn --")
	feed_item_choice.set_item_metadata(0, "")
	feed_item_choice.select(0)
	var ids := feed_item_choices.keys()
	ids.sort()
	for id in ids:
		feed_item_choice.add_item("%s [%s]" % [str(feed_item_choices[id]), str(id)])
		feed_item_choice.set_item_metadata(feed_item_choice.item_count - 1, str(id))
		if str(id) == saved:
			feed_item_choice.select(feed_item_choice.item_count - 1)

func _scan_items(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null: return
	for folder in dir.get_directories(): _scan_items(path.path_join(folder))
	for file in dir.get_files():
		if not file.ends_with(".tres"): continue
		var item := ResourceLoader.load(path.path_join(file)) as ItemData
		if item != null and not item.id.is_empty():
			item_choices[item.id] = item.name
			if item.is_food(): feed_item_choices[item.id] = item.name

func _item_choice(parent: Node, title: String, saved: String) -> OptionButton:
	_label(parent,title)
	var choice := OptionButton.new()
	choice.add_item("-- Chọn item --")
	choice.set_item_metadata(0, "")
	var ids := item_choices.keys()
	ids.sort()
	for id in ids:
		choice.add_item("%s [%s]" % [str(item_choices[id]),str(id)])
		choice.set_item_metadata(choice.item_count-1,str(id))
		if str(id) == saved: choice.select(choice.item_count-1)
	if not saved.is_empty() and not item_choices.has(saved):
		choice.add_item("Thiếu item: " + saved)
		choice.set_item_metadata(choice.item_count-1, "")
		choice.select(choice.item_count-1)
	parent.add_child(choice)
	return choice

func _add_product(saved: Dictionary) -> void:
	var row := VBoxContainer.new()
	product_rows.add_child(row)
	var entry := {"row":row}
	entry.item = _item_choice(row,"Sản phẩm",str(saved.get("item", "")))
	var method := OptionButton.new()
	var methods := ["natural","tool","slaughter","byproduct"]
	for title in ["Tự sản xuất", "Thu hoạch bằng dụng cụ", "Giết mổ", "Sản phẩm phụ"]: method.add_item(title)
	method.select(maxi(0, methods.find(str(saved.get("method", "natural")))))
	row.add_child(method)
	entry.method = method
	for field in [["age","Tuổi bắt đầu (ngày)",0,100000,14],["cycle","Chu kỳ (ngày)",1,100000,1],["quantity","Số lượng",1,999,1]]:
		_label(row,str(field[1]))
		var spin := SpinBox.new()
		spin.min_value = int(field[2])
		spin.max_value = int(field[3])
		spin.value = int(saved.get(str(field[0]), field[4]))
		row.add_child(spin)
		entry[str(field[0])] = spin
	entry.tool = _item_choice(row,"Dụng cụ (chỉ dùng cho thu hoạch bằng tool)",str(saved.get("tool", "")))
	entry.fed = _check(row,"Yêu cầu đã được cho ăn (không áp dụng giết mổ)")
	entry.fed.button_pressed = bool(saved.get("requires_fed", true))
	var anim := OptionButton.new()
	_label(row,"Animation sản xuất")
	row.add_child(anim)
	_fill_anim(anim,preview_sprite.sprite_frames,str(saved.get("animation", "")))
	entry.anim = anim
	_label(row,"Scene sau thu hoạch (tùy chọn, ví dụ cừu đã cắt lông)")
	var after := LineEdit.new()
	after.text = str(saved.get("after_scene", ""))
	row.add_child(after)
	entry.after = after
	var remove := Button.new()
	remove.text = "Xóa sản phẩm"
	row.add_child(remove)
	product_entries.append(entry)
	remove.pressed.connect(func():
		product_entries.erase(entry)
		row.queue_free())
	row.add_child(HSeparator.new())

func _product_value(entry: Dictionary) -> Dictionary:
	var method: String = ["natural","tool","slaughter","byproduct"][entry.method.selected]
	return {"item":str(entry.item.get_selected_metadata()),"method":method,"age":int(entry.age.value),"cycle":0 if method == "slaughter" else int(entry.cycle.value),"quantity":int(entry.quantity.value),"tool":str(entry.tool.get_selected_metadata()) if method == "tool" else "","requires_fed":method != "slaughter" and entry.fed.button_pressed,"animation":"" if entry.anim.selected <= 0 else entry.anim.get_item_text(entry.anim.selected),"after_scene":str(entry.after.text).strip_edges()}
