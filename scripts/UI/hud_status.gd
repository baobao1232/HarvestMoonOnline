extends Control

const PORTRAIT_LAYERS := ["AnimatedSprite2D", "layer_giay", "layer_quan", "layer_ao", "layer_gangtay", "layer_non"]
const PORTRAIT_ANIMATION := &"idle_down"

const SEASONS := ["Xuân", "Hạ", "Thu", "Đông"]
const WEATHER_NAMES := {"SUNNY": "Trời nắng", "RAIN": "Trời mưa", "SNOW": "Có tuyết"}

@export var sunny_art: Texture2D
@export var rain_art: Texture2D
@export var snow_art: Texture2D

@onready var player_panel := $PlayerPanel
@onready var calendar := $CalendarPanel
var _last_stats := []
var _portrait_sources: Array[Texture2D] = []
var _custom_portrait := false
var _portrait: TextureRect
var _player_name: Label


func _ready():
	_portrait = player_panel.find_child("Portrait", true, false) as TextureRect
	_player_name = player_panel.find_child("PlayerName", true, false) as Label
	_custom_portrait = _portrait != null and _portrait.texture != null
	if _portrait == null or _player_name == null:
		push_warning("HUD: cần TextureRect Portrait và Label PlayerName bên trong PlayerPanel.")
	for panel in [player_panel, calendar]:
		var custom_frame: bool = panel.get_node("Frame").texture != null
		panel.get_node("DefaultFrame").visible = not custom_frame
		panel.get_node("DefaultPaper").visible = not custom_frame
	player_panel.get_node("DefaultNameplate").visible = player_panel.get_node("Nameplate").texture == null
	for key in ["Health", "Energy"]:
		player_panel.get_node(key + "Symbol").visible = player_panel.get_node(key + "Icon").texture == null
	for key in ["Clock", "Weather", "Day", "Season", "Year"]:
		calendar.get_node(key + "Paper").visible = calendar.get_node(key + "Art").texture == null
	TimeManager.time_changed.connect(_on_time_changed)
	TimeManager.day_changed.connect(_on_day_changed)
	WeatherManager.weather_changed.connect(_on_weather_changed)
	_refresh_calendar()
	_on_weather_changed(WeatherManager.current_weather)


func _process(_delta):
	if is_instance_valid(_portrait) and not _custom_portrait:
		_refresh_portrait()
	var data = SaveManager.player
	if not is_instance_valid(data):
		return
	var current := [data.name, data.hp, data.max_hp, data.energy, data.max_energy]
	if current != _last_stats:
		_last_stats = current
		if is_instance_valid(_player_name):
			_player_name.text = data.name
		_set_stat("Health", data.hp, data.max_hp)
		_set_stat("Energy", data.energy, data.max_energy)


func _refresh_portrait():
	var character = SceneManager.player
	var portrait := _portrait
	if not is_instance_valid(character):
		_portrait_sources.clear()
		portrait.texture = null
		return

	var frames: Array[Texture2D] = []
	for path in PORTRAIT_LAYERS:
		var sprite := character.get_node_or_null(path) as AnimatedSprite2D
		if sprite != null and sprite.sprite_frames != null and sprite.sprite_frames.has_animation(PORTRAIT_ANIMATION):
			if sprite.sprite_frames.get_frame_count(PORTRAIT_ANIMATION) > 0:
				frames.append(sprite.sprite_frames.get_frame_texture(PORTRAIT_ANIMATION, 0))
	if frames == _portrait_sources:
		return
	_portrait_sources = frames
	if frames.is_empty() or frames[0] == null:
		portrait.texture = null
		return

	var base := frames[0].get_image()
	if base == null or base.is_empty():
		return
	base = base.duplicate()
	base.convert(Image.FORMAT_RGBA8)
	var body := base.get_used_rect()
	if not body.has_area():
		portrait.texture = null
		return
	for i in range(1, frames.size()):
		if frames[i] == null:
			continue
		var layer := frames[i].get_image()
		if layer == null or layer.is_empty() or layer.get_size() != base.get_size():
			continue
		layer = layer.duplicate()
		layer.convert(Image.FORMAT_RGBA8)
		base.blend_rect(layer, Rect2i(Vector2i.ZERO, layer.get_size()), Vector2i.ZERO)

	# Keep the head and upper chest, including any hat above the base sprite.
	var chest_y := body.position.y + maxi(1, roundi(body.size.y * 0.64))
	var upper := base.get_region(Rect2i(0, 0, base.get_width(), chest_y))
	var visible_rect := upper.get_used_rect()
	portrait.texture = ImageTexture.create_from_image(upper.get_region(visible_rect)) if visible_rect.has_area() else null


func _set_stat(key: String, amount: Variant, maximum: Variant):
	var bar := player_panel.get_node(key + "Bar") as ProgressBar
	var art := player_panel.get_node(key + "Art") as TextureProgressBar
	var has_max := maximum != null and float(maximum) > 0.0
	var active := art.texture_progress != null
	art.visible = active
	bar.visible = not active
	var meter: Range = art if active else bar
	meter.max_value = maximum if has_max else 1.0
	meter.value = amount if amount != null and has_max else 0.0
	player_panel.get_node(key + "Value").text = "—" if amount == null else (
		"%d / %d" % [amount, maximum] if has_max else str(amount)
	)


func _on_time_changed(_hour, _minute):
	_refresh_calendar()


func _on_day_changed(_day, _season, _year):
	_refresh_calendar()


func _refresh_calendar():
	calendar.get_node("Clock").text = "%02d:%02d" % [TimeManager.hour, TimeManager.minute]
	calendar.get_node("Day").text = "Ngày %d" % TimeManager.day
	calendar.get_node("Season").text = "Mùa %s" % SEASONS[clampi(TimeManager.season, 0, 3)]
	calendar.get_node("Year").text = "Năm %d" % TimeManager.year


func _on_weather_changed(weather: String):
	var textures := {"SUNNY": sunny_art, "RAIN": rain_art, "SNOW": snow_art}
	var illustration := calendar.get_node("WeatherArt") as TextureRect
	var custom: Texture2D = textures.get(weather)
	if custom != null:
		illustration.texture = custom
	else:
		illustration.texture = (calendar.get_node("WeatherDefault") as TextureRect).texture
	calendar.get_node("WeatherPaper").visible = illustration.texture == null
	var text := calendar.get_node("Weather") as Label
	text.visible = illustration.texture == null
	text.text = WEATHER_NAMES.get(weather, "Thời tiết")
