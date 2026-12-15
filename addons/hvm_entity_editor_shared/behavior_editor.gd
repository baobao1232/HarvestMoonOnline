@tool
extends VBoxContainer
const Behavior = preload("res://scripts/Animals/behavior_config.gd")
const Emotions = preload("res://scripts/Emotion/library.gd")
var scene: String = ""
var fields: Dictionary = {}
var heading: Label
var status: Label
var body: VBoxContainer
func _label(parent: Node, text: String) -> Label:
	var l := Label.new()
	l.text = text
	parent.add_child(l)
	return l
func _button(parent: Node, text: String, action: Callable) -> void:
	var b := Button.new()
	b.text = text
	parent.add_child(b)
	b.pressed.connect(action)
func _ready() -> void:
	var bar := HBoxContainer.new()
	add_child(bar)
	heading = _label(bar, "Behavior")
	_button(bar,"Lưu Behavior",_save)
	_button(bar,"Tải lại / cập nhật emotion",func(): open_for(scene))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(scroll)
	body = VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(body)
	status = _label(self, "Chọn động vật")
func _option(grid: GridContainer, key: String, label_text: String, values: Array, current: String) -> void:
	_label(grid,label_text)
	var o := OptionButton.new()
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(o)
	for v in values:
		o.add_item(str(v[1]))
		o.set_item_metadata(o.item_count-1,str(v[0]))
		if str(v[0]) == current: o.select(o.item_count-1)
	fields[key] = o
func _number(grid: GridContainer, key: String, label_text: String, value: float, low: float, high: float, step: float) -> void:
	_label(grid,label_text)
	var s := SpinBox.new()
	s.min_value = low
	s.max_value = high
	s.step = step
	s.value = value
	grid.add_child(s)
	fields[key] = s
func _grid(title: String) -> GridContainer:
	_label(body,title)
	var grid := GridContainer.new()
	grid.columns = 2
	body.add_child(grid)
	return grid
func open_for(path: String) -> void:
	scene = path
	if body == null: return
	for child in body.get_children():
		body.remove_child(child)
		child.queue_free()
	fields.clear()
	heading.text = "Behavior – " + path.get_file().get_basename()
	if not path.begins_with("res://scn/Animals/"):
		status.text = "Chọn scene động vật. Pet riêng chưa dùng framework này."
		return
	var d := Behavior.for_scene(path,Behavior.catalog())
	var g := _grid("TÍNH CÁCH")
	_option(g,"personality","Tính cách",[["inherit","Theo cấu hình spawn"],["calm","Hiền lành"],["shy","Nhút nhát"],["defensive","Phòng vệ"],["aggressive","Hung dữ"],["friendly","Thân thiện"]],str(d.personality))
	g = _grid("BIỂU CẢM")
	var options: Array = [["","Không dùng"]]
	var catalog := Emotions.catalog()
	for id in catalog: options.append([str(id),str(catalog[id].get("name",id)) + " (" + str(id) + ")"])
	for e in [["alert","Phát hiện"],["fear","Hoảng sợ"],["angry","Tức giận"],["lost","Mất mục tiêu"]]:
		var values := options.duplicate()
		if not str(d[e[0]]).is_empty() and not catalog.has(d[e[0]]): values.append([str(d[e[0]]),str(d[e[0]])+" (thiếu asset)"])
		_option(g,str(e[0]),str(e[1]),values,str(d[e[0]]))
	g = _grid("ANIMATION PHẢN ỨNG")
	var animations: Array = [["", "Không dùng"]]
	var frames := Behavior.animation_frames(path)
	if frames != null:
		for anim in frames.get_animation_names():
			if Behavior.animation_duration(frames,str(anim)) > 0.0:
				animations.append([str(anim),str(anim)])
	for spec in [["threat_animation","Animation đe dọa (phát 1 lần)"],["bite_animation","Animation cắn (chưa trừ HP)"]]:
		var choices: Array = animations.duplicate()
		var selected: String = str(d[spec[0]])
		if not selected.is_empty() and (frames == null or not frames.has_animation(selected)):
			choices.append([selected,selected + " (thiếu animation)"])
		_option(g,str(spec[0]),str(spec[1]),choices,selected)
	_number(g,"bite_cooldown","Nghỉ giữa hai lần cắn (s)",float(d.bite_cooldown),0.1,10,0.1)
	_label(body,"Không chọn đe dọa = đuổi ngay. Thời lượng lấy từ SpriteFrames, không lặp.")
	g = _grid("STRESS & PHẢN ỨNG")
	for spec in [["stress_gain","Stress tăng/giây",0,100,0.5],["stress_decay","Stress giảm/giây",0,100,0.5],["fear_at","Ngưỡng sợ",0,100,1],["anger_at","Ngưỡng giận",0,100,1],["chase_range","Bán kính truy đuổi",1,512,1],["duration","Thời lượng icon",0.1,30,0.1],["cooldown","Cooldown icon",0,30,0.1]]:
		_number(g,str(spec[0]),str(spec[1]),float(d[spec[0]]),float(spec[2]),float(spec[3]),float(spec[4]))
	_number(g,"stress_memory","Giữ stress sau khi mất dấu (s)",float(d.stress_memory),0,30,0.5)
	_number(g,"pursuit_factor","Hệ số vùng ghi nhớ truy đuổi",float(d.pursuit_factor),1,3,0.1)
	g = _grid("DI CHUYỂN & QUAY VỀ")
	_number(g,"attack_distance","Khoảng cách dừng truy đuổi (px)",float(d.attack_distance),8,64,1)
	_number(g,"chase_timeout","Thời gian đuổi tối đa (s)",float(d.chase_timeout),1,60,0.5)
	_number(g,"calm_time","Thời gian bình tĩnh (s)",float(d.calm_time),0,60,0.5)
	for spec in [["avoid_obstacles","Tránh vật cản tĩnh"],["return_home","Quay về điểm spawn sau truy đuổi"]]:
		var check := CheckBox.new()
		check.text = str(spec[1])
		check.button_pressed = bool(d[spec[0]])
		body.add_child(check)
		fields[spec[0]] = check
	var react := CheckBox.new()
	react.text = "Cho phép quay lại truy đuổi (chưa gây sát thương)"
	react.button_pressed = bool(d.react)
	body.add_child(react)
	fields["react"] = react
	status.text = "Lưu rồi restart server/client. Cấu hình áp dụng cho mọi spawn của loài này."
func _save() -> void:
	if fields.is_empty(): return
	var d := Behavior.for_scene(scene, Behavior.catalog())
	for key in fields:
		var field: Control = fields[key]
		if field is OptionButton: d[key] = str(field.get_selected_metadata())
		elif field is SpinBox: d[key] = field.value
		elif field is CheckBox: d[key] = field.button_pressed
	if float(d.fear_at) > float(d.anger_at):
		status.text = "Ngưỡng sợ không được lớn hơn ngưỡng giận."
		return
	status.text = "Đã lưu Behavior. Restart server/client." if Behavior.save(scene,d) else "Lỗi lưu Behavior."
