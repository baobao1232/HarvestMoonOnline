extends Control

const EQUIP_SCENE := preload("res://scn/UI/InventoryUI.tscn")
const TABS := ["Info", "Skills", "Relations"]
const MAP_NAMES := {
	"farm": "Nông trại", "forest": "Rừng", "town1": "Thị trấn 1",
	"town2": "Thị trấn 2", "town3": "Thị trấn 3", "beach": "Bãi biển",
	"MotherHill": "Đồi Mẹ", "ThoMoc_Int": "Nhà thợ mộc",
	"NhaThoRen": "Nhà thợ rèn", "Supermarket": "Siêu thị",
}

@onready var board := $Board
@onready var overview := $Board/Overview
var _focus_index := 0
var _previous_direction := Vector2.ZERO


func _ready():
	for i in TABS.size():
		board.get_node(TABS[i]).pressed.connect(_select_tab.bind(i))
	board.get_node("Close").pressed.connect(UIManager.close)
	overview.get_node("Equipment").pressed.connect(_open_equipment)
	if board.get_node("Background").texture != null:
		board.get_node("DefaultFrame").hide()
		board.get_node("DefaultPaper").hide()
	for key in ["Gear", "Farm"]:
		if overview.get_node(key + "FrameImage").texture != null:
			overview.get_node(key + "Panel").hide()
	refresh()
	_select_tab(0)


func refresh():
	var data = SceneManager.player_data
	if data == null:
		data = SaveManager.player
	if data == null:
		return
	overview.get_node("PlayerName").text = data.name
	overview.get_node("Level").text = str(data.level)
	overview.get_node("Gold").text = "%d G" % data.gold
	var map_key: String = data.map.get_file().get_basename()
	overview.get_node("Map").text = MAP_NAMES.get(map_key, map_key if not map_key.is_empty() else "—")
	_set_meter("Energy", data.energy, data.max_energy)
	_set_meter("Experience", data.exp, data.exp_max)
	overview.get_node("HealthValue").text = "—" if data.hp == null else (
		str(data.hp) if data.max_hp == null else "%d / %d" % [data.hp, data.max_hp]
	)
	overview.get_node("LuckValue").text = "—" if data.luck == null else str(data.luck)

	for key in EquipData.KEYS:
		var item := EquipData.get_item(key)
		var icon := overview.get_node(key) as TextureRect
		icon.texture = item.icon if item != null else null
		icon.tooltip_text = item.name if item != null else ""

	if is_instance_valid(SceneManager.player):
		var sprite := SceneManager.player.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
		if sprite != null and sprite.sprite_frames != null and sprite.sprite_frames.has_animation("idle_down"):
			var frame := sprite.sprite_frames.get_frame_texture("idle_down", 0)
			if frame is AtlasTexture and frame.region.size == Vector2(64, 64):
				var cropped := frame.duplicate() as AtlasTexture
				cropped.region = Rect2(frame.region.position + Vector2(15, 8), Vector2(34, 42))
				frame = cropped
			overview.get_node("Portrait").texture = frame


func _set_meter(key: String, amount: int, maximum: int):
	var bar := overview.get_node(key) as ProgressBar
	bar.max_value = maxi(1, maximum)
	bar.value = amount
	overview.get_node(key + "Value").text = "%d / %d" % [amount, maximum]


func _select_tab(index: int):
	if index == 2:
		UIManager.open(preload("res://scn/UI/RelationshipUI.tscn"), null, "relationships")
		return
	overview.visible = index == 0
	var message := board.get_node("EmptyPage") as Label
	message.visible = index != 0
	message.text = "Chưa có dữ liệu kỹ năng" if index == 1 else "Chưa có dữ liệu quan hệ"
	for i in TABS.size():
		(board.get_node(TABS[i]) as Button).set_pressed_no_signal(i == index)
	_focus_index = index
	_set_focus(index)


func _set_focus(index: int):
	_focus_index = index
	var buttons := _buttons()
	buttons[index].grab_focus()


func _buttons() -> Array[Button]:
	var buttons: Array[Button] = []
	for name in TABS:
		buttons.append(board.get_node(name))
	if overview.visible:
		buttons.append(overview.get_node("Equipment"))
	buttons.append(board.get_node("Close"))
	return buttons


func _unhandled_input(event: InputEvent):
	if UIManager.input_mode != "profile":
		return
	if event.is_action_pressed("interactx") or event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		UIManager.close()


func _process(_delta):
	if UIManager.input_mode != "profile":
		return
	var dpad = get_tree().get_first_node_in_group("dpad")
	var direction: Vector2 = dpad.direction if dpad != null else Vector2.ZERO
	if direction != Vector2.ZERO and _previous_direction == Vector2.ZERO:
		var step := -1 if direction.x < 0 or direction.y < 0 else 1
		_set_focus(posmod(_focus_index + step, _buttons().size()))
	_previous_direction = direction
	if Input.is_action_just_pressed("interactx"):
		UIManager.close()
	elif Input.is_action_just_pressed("interact"):
		var buttons := _buttons()
		var index := buttons.find(get_viewport().gui_get_focus_owner())
		buttons[index if index >= 0 else _focus_index].pressed.emit()


func _open_equipment():
	UIManager.open(EQUIP_SCENE, null, "inventory")
