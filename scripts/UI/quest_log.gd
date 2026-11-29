extends Control

const FILTERS := ["Active", "Available", "Completed", "Main", "Side", "Repeat"]
const FILTER_NAMES := ["Đang làm", "Có thể nhận", "Đã hoàn thành", "Nhiệm vụ chính", "Nhiệm vụ phụ", "Nhiệm vụ lặp"]
const FILTER_IDS := ["active", "available", "completed", "main", "side", "repeat"]
const DETAIL_NODES := ["DefaultDetailTitle", "DetailTitleArt", "QuestTitle", "PortraitFrame", "PortraitBackground", "Portrait", "Giver", "Description", "ObjectivesFrame", "ObjectivesArt", "ObjectivesTitle", "ObjectivesScroll", "RewardsFrame", "RewardsArt", "RewardsTitle", "RewardsScroll", "Track"]

@onready var board := $Board
@onready var quest_rows := $Board/QuestScroll/QuestRows
var _entries: Array[Dictionary] = []
var _visible_entries: Array[Dictionary] = []
var _filter := 0
var _selected := 0
var _in_list := false
var _last_direction := Vector2.ZERO
var _tracked_id := ""


func _ready():
	for key in ["Board", "Title", "Filter", "List", "Detail", "DetailTitle"]:
		board.get_node("Default" + key).visible = board.get_node(key + "Art").texture == null
	$Board/DefaultPaper.visible = $Board/BoardArt.texture == null
	for i in FILTERS.size():
		board.get_node(FILTERS[i]).pressed.connect(_select_filter.bind(i))
	$Board/Close.pressed.connect(UIManager.close)
	$Board/Track.pressed.connect(_toggle_tracking)
	refresh()


func refresh():
	_entries.clear()
	var player = SaveManager.player
	if is_instance_valid(player):
		var journal = player.quests.get("journal", {})
		if journal is Dictionary:
			for id in journal:
				if journal[id] is Dictionary:
					var entry: Dictionary = journal[id].duplicate()
					entry["id"] = str(id)
					_entries.append(entry)
		_tracked_id = str(player.quests.get("tracked_quest", ""))
	_select_filter(_filter)


func _matches(entry: Dictionary, index: int) -> bool:
	return entry.get("status", "active") == FILTER_IDS[index] if index < 3 else entry.get("type", "main") == FILTER_IDS[index]


func _select_filter(index: int):
	_filter = index
	_visible_entries.clear()
	for entry in _entries:
		if _matches(entry, index):
			_visible_entries.append(entry)
	for i in FILTERS.size():
		var tab := board.get_node(FILTERS[i]) as Button
		tab.set_pressed_no_signal(i == index)
		var count := 0
		for entry in _entries:
			count += int(_matches(entry, i))
		tab.text = "%s (%d)" % [FILTER_NAMES[i], count]
	_clear_rows(quest_rows)
	for i in _visible_entries.size():
		var row := Button.new()
		row.toggle_mode = true
		row.custom_minimum_size.y = 52
		row.clip_text = true
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var entry: Dictionary = _visible_entries[i]
		row.text = "%s\n%s" % [entry.get("title", entry.id), _type_name(entry.get("type", "main"))]
		row.add_theme_stylebox_override("normal", $Board/DefaultTitle.get_theme_stylebox("panel"))
		row.add_theme_stylebox_override("pressed", $Board/Active.get_theme_stylebox("normal"))
		row.add_theme_color_override("font_color", Color("#45250e"))
		row.pressed.connect(_select_entry.bind(i))
		quest_rows.add_child(row)
	$Board/EmptyList.visible = _visible_entries.is_empty()
	_select_entry(0)


func _type_name(kind: String) -> String:
	var index := FILTER_IDS.find(kind)
	return FILTER_NAMES[index] if index >= 3 else FILTER_NAMES[3]


func _select_entry(index: int):
	_selected = index
	var has_entry := not _visible_entries.is_empty()
	for key in DETAIL_NODES:
		board.get_node(key).visible = has_entry
	$Board/DefaultDetailTitle.visible = has_entry and $Board/DetailTitleArt.texture == null
	var objectives := $Board/ObjectivesScroll/Rows
	var rewards := $Board/RewardsScroll/Rows
	_clear_rows(objectives)
	_clear_rows(rewards)
	if not has_entry:
		return
	for i in quest_rows.get_child_count():
		(quest_rows.get_child(i) as Button).set_pressed_no_signal(i == index)
	var entry: Dictionary = _visible_entries[index]
	$Board/QuestTitle.text = str(entry.get("title", entry.id))
	$Board/Giver.text = str(entry.get("giver", ""))
	$Board/Description.text = str(entry.get("description", ""))
	var portrait_path: String = str(entry.get("portrait", ""))
	$Board/Portrait.texture = load(portrait_path) as Texture2D if not portrait_path.is_empty() and ResourceLoader.exists(portrait_path, "Texture2D") else null
	for objective in entry.get("objectives", []):
		if objective is Dictionary:
			var current := int(objective.get("current", 0))
			var target := maxi(int(objective.get("target", 1)), 1)
			_add_line(objectives, "%s  %s (%d/%d)" % ["✓" if current >= target else "□", objective.get("label", ""), current, target])
	for reward in entry.get("rewards", []):
		_add_line(rewards, str(reward))
	$Board/Track.visible = entry.get("status", "active") == "active"
	$Board/Track.text = "Bỏ theo dõi" if _tracked_id == entry.id else "Theo dõi"


func _toggle_tracking():
	if _visible_entries.is_empty() or not $Board/Track.visible:
		return
	var player = SaveManager.player
	if not is_instance_valid(player):
		return
	var id: String = _visible_entries[_selected].id
	_tracked_id = "" if _tracked_id == id else id
	player.quests["tracked_quest"] = _tracked_id
	$Board/Track.text = "Bỏ theo dõi" if _tracked_id == id else "Theo dõi"


func _clear_rows(container: Control):
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()


func _add_line(container: Control, value: String):
	var row := Label.new()
	row.text = value
	row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_theme_color_override("font_color", Color("#45250e"))
	container.add_child(row)


func _process(_delta):
	if UIManager.input_mode != "quests":
		return
	if Input.is_action_just_pressed("interactx") or Input.is_action_just_pressed("ui_cancel"):
		UIManager.close()
		return
	var dpad = get_tree().get_first_node_in_group("dpad")
	var direction: Vector2 = dpad.direction if is_instance_valid(dpad) else Vector2.ZERO
	if direction != Vector2.ZERO and _last_direction == Vector2.ZERO:
		if absf(direction.x) > absf(direction.y):
			_in_list = direction.x > 0 and not _visible_entries.is_empty()
		elif _in_list and not _visible_entries.is_empty():
			_select_entry(clampi(_selected + signi(int(direction.y)), 0, _visible_entries.size() - 1))
			$Board/QuestScroll.ensure_control_visible(quest_rows.get_child(_selected))
		else:
			_select_filter(clampi(_filter + signi(int(direction.y)), 0, FILTERS.size() - 1))
	_last_direction = direction
	if Input.is_action_just_pressed("interact"):
		if _in_list:
			_toggle_tracking()
		else:
			_in_list = not _visible_entries.is_empty()
