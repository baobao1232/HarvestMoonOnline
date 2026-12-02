extends Control

const TABS := ["Overview", "Fields", "Animals", "Pets"]
const SEASONS := ["Xuân", "Hạ", "Thu", "Đông"]
const WEATHER := {"SUNNY": "Nắng", "RAIN": "Mưa", "SNOW": "Tuyết"}

@onready var board := $Board
@onready var rows := $Board/DetailScroll/Rows
var _tab := 0
var _last_direction := Vector2.ZERO


func _ready():
	for key in ["Board", "Tabs", "Summary", "Detail", "Title"]:
		board.get_node("Default" + key).visible = board.get_node(key + "Art").texture == null
	for i in TABS.size() - 1:
		board.get_node(TABS[i]).pressed.connect(_select_tab.bind(i))
	board.get_node("Pets").pressed.connect(_open_pets)
	$Board/Close.pressed.connect(UIManager.close)
	TimeManager.day_changed.connect(func(_day, _season, _year): refresh())
	WeatherManager.weather_changed.connect(func(_weather): refresh())
	_select_tab(0)


func _open_pets():
	UIManager.open(load("res://scn/UI/PetManagement.tscn"), null, "pets")


func _select_tab(index: int):
	_tab = index
	for i in TABS.size():
		board.get_node(TABS[i]).set_pressed_no_signal(i == index)
	$Board/DetailScroll.scroll_vertical = 0
	if TABS[_tab] != "Pets":
		refresh()


func refresh():
	var player = SaveManager.player
	var farm: Dictionary = player.farm if is_instance_valid(player) else {}
	var tiles: Array = farm.get("tiles", [])
	var watered := 0
	var planted := 0
	var ready := 0
	var counts := {}
	var tiles_total := 0
	for tile in tiles:
		if not tile is Dictionary:
			continue
		tiles_total += 1
		watered += int(bool(tile.get("watered", false)))
		var seed: String = str(tile.get("seed", ""))
		if seed.is_empty():
			continue
		planted += 1
		var crop: ItemData = ItemDb.items.get(seed)
		var harvestable := crop != null and crop.crop_textures.size() >= 2 and int(tile.get("stage", 0)) == crop.crop_textures.size() - 2
		ready += int(harvestable)
		var counts_for_crop: Dictionary = counts.get(seed, {"name": crop.name if crop != null else seed, "total": 0, "ready": 0})
		counts_for_crop.total += 1
		counts_for_crop.ready += int(harvestable)
		counts[seed] = counts_for_crop

	$Board/Date.text = "Ngày %d · %s · Năm %d · %s" % [
		TimeManager.day, SEASONS[clampi(TimeManager.season, 0, 3)], TimeManager.year,
		WEATHER.get(WeatherManager.current_weather, "—")
	]
	$Board/Tiles.text = str(tiles_total)
	$Board/Planted.text = str(planted)
	$Board/Watered.text = str(watered)
	$Board/Ready.text = str(ready)
	var animals = farm.get("animals")
	$Board/Livestock.text = str(animals.size()) if animals is Array else "—"
	var points = farm.get("points")
	$Board/Points.text = str(points) if points is int or points is float else "—"

	for child in rows.get_children():
		rows.remove_child(child)
		child.queue_free()
	match _tab:
		0:
			$Board/DetailTitle.text = "Tài nguyên"
			if is_instance_valid(player):
				_add_line("Tiền: %d G" % player.gold)
				_add_line("Năng lượng: %d / %d" % [player.energy, player.max_energy])
			_add_line("Đất trống: %d ô" % (tiles_total - planted))
			_add_line("Đất chưa tưới: %d ô" % (tiles_total - watered))
		1:
			$Board/DetailTitle.text = "Tình trạng ruộng"
			if counts.is_empty():
				_add_line("Chưa gieo cây nào.")
			for crop in counts.values():
				_add_line("%s · %d ô\nThu hoạch được: %d ô" % [crop.name, crop.total, crop.ready])
		2:
			$Board/DetailTitle.text = "Vật nuôi"
			if not animals is Array:
				_add_line("Chưa có dữ liệu vật nuôi.")
			elif animals.is_empty():
				_add_line("Chuồng chưa có vật nuôi.")
			else:
				var species := {}
				for animal in animals:
					var kind := str(animal.get("species", "Vật nuôi")) if animal is Dictionary else str(animal)
					species[kind] = int(species.get(kind, 0)) + 1
				for kind in species:
					_add_line("%s: %d con" % [kind, species[kind]])


func _add_line(value: String):
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 18)
	label.add_theme_color_override("font_color", Color("#45250e"))
	rows.add_child(label)


func _process(_delta):
	if UIManager.input_mode != "farm_overview":
		return
	if Input.is_action_just_pressed("interactx") or Input.is_action_just_pressed("ui_cancel"):
		UIManager.close()
		return
	if TABS[_tab] == "Pets" and Input.is_action_just_pressed("interact"):
		_open_pets()
		return
	var dpad = get_tree().get_first_node_in_group("dpad")
	var direction: Vector2 = dpad.direction if is_instance_valid(dpad) else Vector2.ZERO
	if direction != Vector2.ZERO and _last_direction == Vector2.ZERO:
		var axis := direction.y if direction.y != 0 else direction.x
		_select_tab(posmod(_tab + signi(int(axis)), TABS.size()))
	_last_direction = direction
