extends Control

const FILTERS := ["All", "NPC", "Friends", "Following"]
const DETAIL := ["PortraitFrame", "PortraitBackground", "Portrait", "DefaultName", "NameArt", "PersonName", "Relationship", "HeartMeter", "BioFrame", "BioArt", "BioScroll", "EventsFrame", "EventsArt", "EventsTitle", "EventsScroll"]

@onready var board := $Board
@onready var people := $Board/PeopleScroll/People
var opened_from_menu := false
var _entries: Array[Dictionary] = []
var _filter := 0
var _index := 0
var _selected_key := ""
var _in_list := false
var _last_direction := Vector2.ZERO


func _ready():
	for key in ["Board", "Title", "Filter", "List", "Detail"]:
		board.get_node("Default" + key).visible = board.get_node(key + "Art").texture == null
	$Board/DefaultPaper.visible = $Board/BoardArt.texture == null
	for i in FILTERS.size():
		board.get_node(FILTERS[i]).pressed.connect(_select_filter.bind(i))
	$Board/Close.pressed.connect(_back)
	NpcManager.data_ready.connect(refresh)
	Net.remote_joined.connect(func(_id, _state): refresh.call_deferred())
	Net.remote_left.connect(func(_id): refresh.call_deferred())
	Net.room_view_cleared.connect(func(): refresh.call_deferred())
	_select_filter(0)


func _select_filter(index: int):
	_filter = index
	_selected_key = ""
	for i in FILTERS.size():
		board.get_node(FILTERS[i]).set_pressed_no_signal(i == index)
	$Board/PeopleScroll.scroll_vertical = 0
	refresh()


func refresh():
	_entries.clear()
	if _filter <= 1:
		for id in NpcManager.NPC_IDS:
			var data := NpcManager.get_data(id)
			var display := data.npc_name if data != null and not data.npc_name.is_empty() else str(id)
			_entries.append({"key": "npc:" + id, "name": display, "data": data, "kind": "npc"})
	if _filter == 0:
		for id in Client.remote_data:
			var remote: Dictionary = Client.remote_data[id]
			_entries.append({"key": "peer:%s" % id, "name": str(remote.get("name", "")), "kind": "nearby"})

	_clear_rows(people)
	_index = 0
	for i in _entries.size():
		var entry: Dictionary = _entries[i]
		if entry.key == _selected_key:
			_index = i
		var button := Button.new()
		button.toggle_mode = true
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size = Vector2(0, 58)
		button.clip_text = true
		var subtitle := "Đang ở cùng map"
		var data: NPCData = entry.get("data")
		if entry.kind == "npc":
			subtitle = "NPC · %d tim" % data.get_hearts() if data != null else "NPC"
			button.icon = _npc_portrait(data)
			button.add_theme_constant_override("icon_max_width", 40)
			button.expand_icon = true
		button.text = "%s\n%s" % [entry.name, subtitle]
		button.add_theme_color_override("font_color", Color("#45250e"))
		button.add_theme_color_override("font_pressed_color", Color("#45250e"))
		button.add_theme_stylebox_override("normal", $Board/DefaultName.get_theme_stylebox("panel"))
		button.add_theme_stylebox_override("pressed", $Board/All.get_theme_stylebox("normal"))
		button.pressed.connect(_select_entry.bind(i))
		people.add_child(button)
	$Board/EmptyList.visible = _entries.is_empty()
	$Board/EmptyList.text = "Chưa có bạn bè." if _filter == 2 else "Chưa theo dõi ai."
	_select_entry(_index)


func _npc_portrait(data: NPCData) -> Texture2D:
	if data == null:
		return null
	for face in ["normal", "neutral", "default"] + data.portrait_paths.keys():
		var texture := data.get_portrait(str(face))
		if texture != null:
			return texture
	return null


func _select_entry(index: int):
	_index = index
	var exists := not _entries.is_empty()
	for key in DETAIL:
		board.get_node(key).visible = exists
	var bio := $Board/BioScroll/Rows
	var events := $Board/EventsScroll/Rows
	_clear_rows(bio)
	_clear_rows(events)
	if not exists:
		return

	$Board/DefaultName.visible = $Board/NameArt.texture == null
	for i in people.get_child_count():
		people.get_child(i).set_pressed_no_signal(i == index)
	var entry: Dictionary = _entries[index]
	_selected_key = entry.key
	$Board/PersonName.text = entry.name
	var data: NPCData = entry.get("data")
	$Board/Portrait.texture = _npc_portrait(data)
	$Board/HeartMeter.visible = data != null
	for key in ["EventsFrame", "EventsArt", "EventsTitle", "EventsScroll"]:
		board.get_node(key).visible = entry.kind == "npc"
	if data == null:
		$Board/Relationship.text = "NPC" if entry.kind == "npc" else "Người chơi · Cùng map"
		if entry.kind == "npc":
			_add_line(bio, "Chưa tải được hồ sơ NPC.")
		return

	var heart_count := data.get_hearts()
	$Board/Relationship.text = "Độ thân thiết: %d / %d tim" % [heart_count, NPCData.MAX_HEARTS]
	$Board/HeartMeter.max_value = maxi(1, NPCData.MAX_HEARTS * data.points_per_heart)
	$Board/HeartMeter.value = data.get_points()

	var birthday: Dictionary = data.profile.get("birthday", {})
	if birthday.has("day"):
		var seasons := {"spring": "Xuân", "summer": "Hạ", "fall": "Thu", "autumn": "Thu", "winter": "Đông"}
		var season: String = str(birthday.get("season", ""))
		_add_line(bio, "Sinh nhật: Ngày %d · %s" % [birthday.day, seasons.get(season.to_lower(), season)])
	var gifts: Dictionary = data.gifts.get("lists", {})
	for group in [["Sở thích", "special_loved", "loved", "liked"], ["Không thích", "disliked", "hated"]]:
		var names := PackedStringArray()
		for i in range(1, group.size()):
			for item_id in gifts.get(group[i], []):
				var item: ItemData = ItemDb.items.get(str(item_id))
				if item != null and not names.has(item.name):
					names.append(item.name)
		if not names.is_empty():
			_add_line(bio, "%s: %s" % [group[0], ", ".join(names)])
	var description: String = str(data.profile.get("description", data.profile.get("bio", "")))
	if not description.is_empty():
		_add_line(bio, description)
	if bio.get_child_count() == 0:
		_add_line(bio, "Chưa có thông tin giới thiệu.")
	for event in data.heart_events:
		if event is Dictionary:
			var id: String = str(event.get("id", ""))
			if data.has_seen(id):
				_add_line(events, "✓ " + str(event.get("title", event.get("name", "Sự kiện đã xem"))))
	if events.get_child_count() == 0:
		_add_line(events, "Chưa xem sự kiện quan hệ.")


func _clear_rows(container: Control):
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()


func _add_line(container: Control, value: String):
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 17)
	label.add_theme_color_override("font_color", Color("#45250e"))
	container.add_child(label)


func _back():
	if opened_from_menu:
		UIManager.open(load("res://scn/UI/MenuSystem.tscn"), null, "menu")
	else:
		UIManager.open(load("res://scn/UI/PlayerProfile.tscn"), null, "profile")


func _process(_delta):
	if UIManager.input_mode != "relationships":
		return
	if Input.is_action_just_pressed("interactx") or Input.is_action_just_pressed("ui_cancel"):
		_back()
		return
	var dpad = get_tree().get_first_node_in_group("dpad")
	var direction: Vector2 = dpad.direction if is_instance_valid(dpad) else Vector2.ZERO
	if direction != Vector2.ZERO and _last_direction == Vector2.ZERO:
		if absf(direction.x) > absf(direction.y):
			_in_list = direction.x > 0 and not _entries.is_empty()
		elif _in_list and not _entries.is_empty():
			_select_entry(clampi(_index + signi(int(direction.y)), 0, _entries.size() - 1))
			$Board/PeopleScroll.ensure_control_visible(people.get_child(_index))
		else:
			_select_filter(clampi(_filter + signi(int(direction.y)), 0, FILTERS.size() - 1))
	_last_direction = direction
	if Input.is_action_just_pressed("interact"):
		_in_list = not _entries.is_empty()
