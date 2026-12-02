extends Control

const LOGIN_PREFS := "user://login_preferences.cfg"

@onready var username_input: LineEdit = find_child("Username", true, false) as LineEdit
@onready var password_input: LineEdit = find_child("Password", true, false) as LineEdit
@onready var status_label: Label = find_child("Status", true, false) as Label
@onready var _login_button := find_child("LoginButton", true, false) as BaseButton
@onready var _register_button := find_child("RegisterButton", true, false) as BaseButton
@onready var _toggle_button := find_child("TogglePassword", true, false) as Button
@onready var _remember := find_child("Remember", true, false) as BaseButton
var _pending_request := ""


func _ready():
	Server.login_result.connect(_on_login_result)
	Server.register_result.connect(_on_register_result)
	_set_fallback("Logo", ["DefaultLogo", "LogoText"])
	_set_fallback("FrameArt", ["DefaultFrame", "DefaultPaper"])
	_set_fallback("TitleArt", ["DefaultTitle"])
	if username_input == null or password_input == null or status_label == null:
		push_warning("Login: cần các node Username, Password và Status.")
		return
	password_input.secret = true
	if _login_button != null and not _login_button.pressed.is_connected(_on_login_pressed):
		_login_button.pressed.connect(_on_login_pressed)
	if _register_button != null and not _register_button.pressed.is_connected(_on_register_pressed):
		_register_button.pressed.connect(_on_register_pressed)
	if _toggle_button != null:
		_toggle_button.pressed.connect(_toggle_password)
	if _remember != null:
		_remember.toggled.connect(_on_remember_toggled)
	username_input.text_submitted.connect(func(_value): password_input.grab_focus())
	password_input.text_submitted.connect(func(_value): _on_login_pressed())

	var prefs := ConfigFile.new()
	if _remember != null and prefs.load(LOGIN_PREFS) == OK:
		username_input.text = str(prefs.get_value("login", "username", ""))
		_remember.set_pressed_no_signal(not username_input.text.is_empty())
	UIManager.remove_game_ui()
	if not Server.login_notice.is_empty():
		status_label.text = Server.login_notice
		Server.login_notice = ""


func _set_fallback(art_name: String, fallback_names: Array):
	var art := find_child(art_name, true, false) as TextureRect
	for fallback_name in fallback_names:
		var fallback := find_child(fallback_name, true, false) as CanvasItem
		if fallback != null and (art == null or not fallback.is_ancestor_of(art)):
			fallback.visible = art == null or art.texture == null


func _on_login_pressed():
	_submit("login")


func _on_register_pressed():
	_submit("register")


func _submit(request: String):
	if not _pending_request.is_empty() or username_input == null or password_input == null or status_label == null:
		return
	var username := username_input.text.strip_edges()
	var password := password_input.text.strip_edges()
	if username.is_empty() or password.is_empty():
		status_label.text = "Nhập tên đăng nhập và mật khẩu."
		return

	_set_request(request)
	if request == "login":
		status_label.text = "Đang đăng nhập…"
		Server.request_login(username, password)
	else:
		status_label.text = "Đang đăng ký…"
		Server.request_register(username, password)


func _on_register_result(success, msg):
	if _pending_request != "register":
		return
	_set_request("")
	status_label.text = "Đăng ký thành công. Bạn có thể đăng nhập." if success else msg


func _on_login_result(success, msg, player_data):
	if _pending_request != "login":
		return
	if not success:
		_set_request("")
		status_label.text = msg
		return

	var username := username_input.text.strip_edges()
	if _remember != null and _remember.button_pressed:
		_save_username(username)

	if not player_data.character_created:
		var creator = load("res://scn/UI/CharacterCreator.tscn").instantiate()
		add_child(creator)
		creator.back_requested.connect(func():
			creator.queue_free()
			await Server.logout(false)
			_set_request("")
		)
		creator.create_requested.connect(func(character_name: String):
			Server.api("create_character", {"name": character_name}, func(result: Dictionary):
				if not result.get("ok", false):
					creator.show_error(str(result.get("msg", "Không thể tạo nhân vật.")))
					return
				creator.queue_free()
				_enter_game(player_data, username)
			)
		)
		return
	_enter_game(player_data, username)


func _enter_game(player_data, username: String):
	status_label.text = "Đang vào game…"
	SaveManager.current_user = username
	SaveManager.player = player_data
	Client.set_player_data(player_data)
	Server.player_data = player_data
	SceneManager.set_player_data(player_data)
	UIManager.setup_game_ui()

	var map_path: String = player_data.map
	var first_spawn: bool = player_data.is_newbie
	if map_path.is_empty() or not ResourceLoader.exists(map_path):
		first_spawn = true
		map_path = "res://scn/Maps/farm.tscn"
		player_data.map = map_path
		player_data.pos = Vector2.ZERO

	if not TimeManager.synced:
		Client.show_loading("Đang đồng bộ thời gian…")
		Client.prefetch_map(map_path)
		await TimeManager.time_synced

	Server.request_change_map(map_path, "Spawn" if first_spawn else "")


func _set_request(request: String):
	_pending_request = request
	var busy := not request.is_empty()
	if _login_button != null:
		_login_button.disabled = busy
	if _register_button != null:
		_register_button.disabled = busy
	username_input.editable = not busy
	password_input.editable = not busy


func _toggle_password():
	password_input.secret = not password_input.secret
	_toggle_button.text = "Hiện" if password_input.secret else "Ẩn"


func _on_remember_toggled(enabled: bool):
	if not enabled:
		_save_username("")


func _save_username(username: String):
	var prefs := ConfigFile.new()
	prefs.set_value("login", "username", username)
	prefs.save(LOGIN_PREFS)
