extends Node

# =========================
# SIGNAL
# =========================
signal position_save_finished
signal logout_finished
signal login_result(success, msg, player_data)
signal register_result(success, msg)

signal player_joined(id, data)
signal player_moved(id, pos)
signal player_left(id)

signal map_changed(path, spawn)
signal drop_spawned(data)
# =========================
# CONFIG
# =========================
# PC: 127.0.0.1 | Emulator: 10.0.2.2 | Điện thoại thật: IP LAN máy chạy XAMPP
const API_URL := "http://127.0.0.1/hvm/api"
const SAVE_INTERVAL := 5.0

# =========================
# DATA
# =========================
var players = {}
var player_data = null
var current_id = ""
var token := ""
var is_admin := false

var _last_save := 0.0
var _saving := false
var _dirty_again := false
var _save_timer: SceneTreeTimer
var _logging_out := false
var _api_queue: Array = []
var _api_busy := false
var hold_farm := false
var pending_farm = null
var _pending_farm_deltas: Array[Dictionary] = []
var _farm_revision := ""

const RECONNECT_DELAYS := [1.0, 2.0, 4.0, 8.0]
var _reconnect_attempt := 0
var _reconnect_generation := 0
var _connection_notice: CanvasLayer
var _connection_label: Label
var _connection_button: Button


func _ready():
	if not Net.is_server:
		get_tree().auto_accept_quit = false
		Net.connection_lost.connect(_schedule_reconnect)
		Net.connection_ready.connect(_on_connection_ready)
# =========================
# HTTP
# =========================
func _post(endpoint: String, body: Dictionary, cb: Callable):
	var req := HTTPRequest.new()
	req.timeout = 10.0
	add_child(req)

	req.request_completed.connect(func(result, code, headers, bytes):
		req.queue_free()
		if result != HTTPRequest.RESULT_SUCCESS:
			cb.call({"ok": false, "msg": "Không kết nối được server"})
			return
		var json = JSON.parse_string(bytes.get_string_from_utf8())
		if typeof(json) != TYPE_DICTIONARY:
			cb.call({"ok": false, "msg": "Không kết nối được server"})
			return
		cb.call(json)
	)

	var err = req.request(
		API_URL + "/" + endpoint,
		["Content-Type: application/json"],
		HTTPClient.METHOD_POST,
		JSON.stringify(body)
	)

	if err != OK:
		req.queue_free()
		cb.call({"ok": false, "msg": "Request lỗi: %d" % err})


# =========================
# REGISTER / LOGIN
# =========================
func request_register(username, password):
	_post("register.php", {"username": username, "password": password}, func(r):
		register_result.emit(r.get("ok", false), r.get("msg", ""))
	)


func request_login(username, password):
	_post("login.php", {"username": username, "password": password}, func(r):
		if not r.get("ok", false):
			login_result.emit(false, r.get("msg", "Lỗi"), null)
			return

		var data = PlayerData.new()
		data.from_dict(r["data"])
		token = r.get("token", "")
		is_admin = bool(r.get("is_admin", false))
		_last_save = -SAVE_INTERVAL
		current_id = username
		player_data = data
		_reset_farm_sync()
		players[current_id] = {"pos": data.pos, "map": data.map}

		login_result.emit(true, "Login success", data)
	)


func connect_multiplayer():
	_reconnect_attempt = 0
	_reconnect_generation += 1
	_show_connection_notice("Đang kết nối multiplayer…")
	_request_multiplayer_ticket(_reconnect_generation)


func _request_multiplayer_ticket(generation: int):
	if token.is_empty() or player_data == null or _logging_out or _quitting:
		return
	_post("enet_ticket.php", {"token": token}, func(r):
		if generation != _reconnect_generation or _logging_out or _quitting:
			return
		if r.get("code") == "session_expired":
			_show_connection_notice("Phiên đăng nhập đã hết hạn.", "Đăng nhập lại", return_to_login)
			return
		if not r.get("ok", false) or not Net.join(Net.server_ip, player_data.name, r.get("ticket", "")):
			_schedule_reconnect()
	)


func _schedule_reconnect():
	if token.is_empty() or player_data == null or _logging_out or _quitting:
		return
	_reconnect_generation += 1
	if _reconnect_attempt >= RECONNECT_DELAYS.size():
		_show_connection_notice("Chưa kết nối được multiplayer.", "Thử lại", connect_multiplayer)
		return

	var delay: float = RECONNECT_DELAYS[_reconnect_attempt]
	_reconnect_attempt += 1
	var generation := _reconnect_generation
	_show_connection_notice("Mất kết nối multiplayer · Đang kết nối lại (%d/%d)…" % [_reconnect_attempt, RECONNECT_DELAYS.size()])
	get_tree().create_timer(delay).timeout.connect(func():
		if generation == _reconnect_generation:
			_request_multiplayer_ticket(generation)
	)


func _on_connection_ready():
	_reconnect_attempt = 0
	_reconnect_generation += 1
	if is_instance_valid(_connection_notice):
		_connection_notice.hide()


func _show_connection_notice(message: String, action := "", callback := Callable()):
	if not is_instance_valid(_connection_notice):
		_connection_notice = CanvasLayer.new()
		_connection_notice.layer = 20
		add_child(_connection_notice)
		var center := CenterContainer.new()
		_connection_notice.add_child(center)
		center.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
		center.offset_top = 12
		center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var panel := PanelContainer.new()
		center.add_child(panel)
		var row := HBoxContainer.new()
		panel.add_child(row)
		_connection_label = Label.new()
		row.add_child(_connection_label)
		_connection_button = Button.new()
		row.add_child(_connection_button)

	_connection_notice.show()
	_connection_label.text = message
	for connection in _connection_button.pressed.get_connections():
		_connection_button.pressed.disconnect(connection.callable)
	_connection_button.visible = not action.is_empty()
	_connection_button.text = action
	if callback.is_valid():
		_connection_button.pressed.connect(callback)


func return_to_login():
	if _logging_out or _quitting:
		return
	await logout()
	Net.leave()
	SaveManager.player = null
	SaveManager.current_user = ""
	InventoryManager.current_player = null
	InventoryManager.slots = []
	SceneManager.player_data = null
	UIManager.reset_all()

	for node_name in ["Hud", "DayNight"]:
		var node := get_tree().root.get_node_or_null(node_name)
		if node != null:
			node.queue_free()
	get_tree().change_scene_to_file("res://scn/Login.tscn")


func logout():
	if _quitting:
		return
	if _logging_out:
		await logout_finished
		return

	_logging_out = true
	_on_connection_ready()
	_api_queue.clear()
	await _flush_position_save()
	token = ""
	is_admin = false
	current_id = ""
	player_data = null
	_reset_farm_sync()
	players.clear()
	_logging_out = false
	logout_finished.emit()


func _save_remote(force := false):
	if player_data == null or token == "" or _logging_out or _quitting:
		return

	if _saving:
		_dirty_again = true
		return

	var now := Time.get_ticks_msec() / 1000.0
	if not force and now - _last_save < SAVE_INTERVAL:
		if _save_timer == null:
			var timer := get_tree().create_timer(SAVE_INTERVAL - (now - _last_save) + 0.1)
			_save_timer = timer
			timer.timeout.connect(func():
				if _save_timer == timer:
					_save_timer = null
					_save_remote(true)
			)
		return

	_send_position_save()


func _send_position_save():
	_save_timer = null
	_last_save = Time.get_ticks_msec() / 1000.0
	_saving = true
	_post("save.php", {
		"token": token,
		"data": {
			"map": player_data.map,
			"spawn": player_data.spawn,
			"pos_x": player_data.pos.x,
			"pos_y": player_data.pos.y
		}
	}, func(r):
		_saving = false
		if not r.get("ok", false):
			push_warning("Lưu vị trí thất bại: %s" % r.get("msg", ""))
		if _dirty_again:
			_dirty_again = false
			_save_remote()
		position_save_finished.emit()
	)


func _flush_position_save():
	_save_timer = null
	_dirty_again = false
	if player_data == null or token == "":
		return

	var p = SceneManager.player
	if not Client.changing_map and is_instance_valid(p):
		player_data.pos = p.global_position.round()

	while _saving:
		await position_save_finished

	_send_position_save()
	if _saving:
		await position_save_finished


func request_drop_item(slot: int, amount: int):

	api("drop", {"slot": slot, "amount": amount}, func(r):
		if not r.get("ok", false):
			return

		var item = ItemDb.items.get(r.get("item", ""), null)
		if item == null:
			return

		emit_signal("drop_spawned", {
			"item": item,
			"amount": int(r["amount"]),
			"pos": Vector2(r["x"], r["y"]),
			"id": int(r["drop_id"])
		})
	)

func request_save_position(pos: Vector2, map_path: String, force := false):

	if player_data == null:
		return

	player_data.pos = pos
	player_data.map = map_path

	_save_remote(force)

# =========================
# MOVE
# =========================
func request_move(pos: Vector2):

	if current_id == "":
		return

	if not players.has(current_id):
		return

	players[current_id].pos = pos
	emit_signal("player_moved", current_id, pos)


# =========================
# MAP
# =========================
func request_change_map(path, spawn):

	if current_id == "":
		return

	if player_data == null:
		return

	var final_spawn := ""

	if spawn != "":
		final_spawn = spawn
	elif player_data.map == "":
		final_spawn = "spawn"

	if _logging_out or _quitting or Client.changing_map:
		return
	emit_signal("map_changed", path, final_spawn)


# =========================
# EXIT
# =========================
var _quitting := false


func _notification(what):
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_on_player_exit()


func _on_player_exit():

	if _quitting:
		return
	_quitting = true

	if _logging_out:
		await logout_finished
	else:
		_api_queue.clear()
		await _flush_position_save()
	get_tree().quit()


func api(action: String, params := {}, cb := Callable()):

	if token == "" or player_data == null or _logging_out or _quitting:
		Dbg.p("⛔ API BỊ CHẶN:", action, "| token:", token != "", "| pd:", player_data != null)
		return

	var body := params.duplicate()
	body["token"] = token
	body["action"] = action

	var p = SceneManager.player
	if p != null and is_instance_valid(p):
		body["px"] = p.global_position.x
		body["py"] = p.global_position.y

	Dbg.p("📤 GỬI:", action, params)
	_api_queue.append({"body": body, "cb": cb, "action": action})
	_api_next()


func _api_next():

	if _api_busy or _api_queue.is_empty():
		return

	_api_busy = true
	var job = _api_queue.pop_front()
	job.body["farm_revision"] = _farm_revision

	_post("action.php", job.body, func(r):
		_api_busy = false
		if job.body.token != token or _logging_out or _quitting:
			_api_next()
			return

		if r.get("ok", false):
			Dbg.p("✅", job.action)
			_apply_state(r)
		else:
			_farm_revision = ""
			Dbg.p("❌", job.action, ":", r.get("msg", ""))

		if job.cb.is_valid():
			job.cb.call(r)

		_api_next()
	)

func _apply_state(r: Dictionary):

	if player_data == null:
		return

	if r.has("gold"):
		player_data.gold = int(r.gold)
	if r.get("equipped") is Dictionary:
		player_data.quests["equip"] = r["equipped"]
		if is_instance_valid(SceneManager.player):
			SceneManager.player.apply_equipment()
	var inventory = r.get("inventory")
	var hotbar = r.get("hotbar")
	player_data.apply_server_slots(inventory, hotbar)
	if inventory is Array:
		InventoryManager.slots = player_data.inventory

	if r.has("farm"):
		player_data.farm = r["farm"]
		_farm_revision = r.get("farm_revision", "")
		_pending_farm_deltas.clear()
		if hold_farm:
			pending_farm = r["farm"]          # đợi animation xong
		else:
			FarmManager.sync_farm(r["farm"])
	elif r.has("farm_delta"):
		var delta: Dictionary = r["farm_delta"]
		player_data.farm = FarmManager.merge_delta(player_data.farm, delta)
		_farm_revision = r.get("farm_revision", "")
		if hold_farm:
			_pending_farm_deltas.append(delta)
		else:
			FarmManager.sync_delta(delta)

	var hud = UIManager.hud
	if hotbar is Array and is_instance_valid(hud):
		hud.refresh_hotbar()

	var ui = UIManager.current_ui
	if (inventory is Array or hotbar is Array) and is_instance_valid(ui) and ui.has_method("refresh"):
		ui.refresh()

func release_farm():
	hold_farm = false
	if pending_farm != null:
		FarmManager.sync_farm(pending_farm)
		pending_farm = null
	for delta in _pending_farm_deltas:
		FarmManager.sync_delta(delta)
	_pending_farm_deltas.clear()


func _reset_farm_sync():
	_farm_revision = ""
	hold_farm = false
	pending_farm = null
	_pending_farm_deltas.clear()
