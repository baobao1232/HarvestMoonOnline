extends Node

const FARM_PATH := "res://scn/Maps/farm.tscn"
const DAT_SCENE := preload("res://scn/Farms/DatTrongCay.tscn")

var tiles = {}   # Vector2 -> node DatTrongCay
var tile_size := 16
var farm_parent: Node = null
var active := false   # true khi đang ở map farm
var _label_tile: Node2D
var _label_cell = null


func _ready():
	set_process(false)
	if TimeManager:
		TimeManager.day_changed.connect(on_new_day)
		TimeManager.time_synced.connect(_on_time_synced)


func _process(_delta):
	var player = SceneManager.player
	if not is_instance_valid(player) or not is_instance_valid(farm_parent):
		_label_cell = null
		_select_label_tile(null)
		return

	var cell: Vector2 = snap(player.global_position - Vector2(8, 8))
	if cell != _label_cell:
		_label_cell = cell
		_select_label_tile(get_tile(cell))


func _select_label_tile(tile: Node2D):
	if is_instance_valid(_label_tile):
		_label_tile.set_growth_label_active(false)
	_label_tile = tile
	if is_instance_valid(tile):
		tile.set_growth_label_active(true)


# qua ngày: hỏi server, server tính cây lớn rồi trả farm mới về
func on_new_day(_day, _season, _year):
	if Server.player_data != null and Server.player_data.character_created:
		Server.api("sync")


func _on_time_synced():
	if active and Server.player_data != null and int(Server.player_data.farm.get("day", -1)) != TimeManager.total_days:
		Server.api("sync")


func save_farm():
	pass   # server giữ farm, client không lưu nữa


func clear_tiles():
	_select_label_tile(null)
	_label_cell = null
	set_process(false)
	tiles.clear()
	active = false


func load_farm(data: Dictionary, parent: Node):
	clear_tiles()
	farm_parent = parent
	active = true
	sync_farm(data)
	set_process(true)
	Server.api("sync")


func _tile_position(data: Dictionary) -> Vector2:
	return snap(Vector2(float(data.x), float(data.y)))


func _upsert_tile(pos: Vector2, data: Dictionary) -> bool:
	var tile = get_tile(pos)
	var added: bool = tile == null
	if added:
		tile = DAT_SCENE.instantiate()
		tile.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		farm_parent.add_child(tile)
		tile.global_position = pos + Vector2(8, 8)
		tiles[pos] = tile
	tile.apply_data(data)
	if added and pos == _label_cell:
		_select_label_tile(tile)
	return added


func _erase_tile(pos: Vector2) -> bool:
	var tile = get_tile(pos)
	tiles.erase(pos)
	if tile == null:
		return false
	if tile == _label_tile:
		_select_label_tile(null)
	tile.queue_free()
	return true


func sync_farm(data: Dictionary):
	if not active or not is_instance_valid(farm_parent):
		return

	var want := {}
	for tile in data.get("tiles", []):
		want[_tile_position(tile)] = tile

	for pos in tiles.keys():
		if not want.has(pos):
			_erase_tile(pos)

	for pos in want:
		_upsert_tile(pos, want[pos])

	for pos in tiles:
		tiles[pos].update_visual()


func sync_delta(delta: Dictionary):
	if not active or not is_instance_valid(farm_parent):
		return

	var changed_edges: Array[Vector2] = []
	for entry in delta["removed"]:
		var pos := _tile_position(entry)
		if _erase_tile(pos):
			changed_edges.append(pos)

	for entry in delta["tiles"]:
		var pos := _tile_position(entry)
		if _upsert_tile(pos, entry):
			changed_edges.append(pos)

	for pos in changed_edges:
		update_neighbors(pos)


func merge_delta(farm: Dictionary, delta: Dictionary) -> Dictionary:
	var by_position := {}
	for entry in farm.get("tiles", []):
		by_position[_tile_position(entry)] = entry
	for entry in delta["removed"]:
		by_position.erase(_tile_position(entry))
	for entry in delta["tiles"]:
		by_position[_tile_position(entry)] = entry
	var merged := farm.duplicate(true)
	merged["day"] = delta["day"]
	merged["tiles"] = by_position.values()
	if delta.has("tools"):
		merged["tools"] = delta["tools"]
	return merged


func add_tile(pos: Vector2, tile):
	pos = snap(pos)
	tiles[pos] = tile
	if pos == _label_cell:
		_select_label_tile(tile)
	update_neighbors(pos)


func remove_tile(pos: Vector2):
	pos = snap(pos)
	if pos == _label_cell:
		_select_label_tile(null)
	tiles.erase(pos)
	update_neighbors(pos)


func get_tile(pos: Vector2):
	var key = snap(pos)
	var t = tiles.get(key, null)
	if t != null and not is_instance_valid(t):
		tiles.erase(key)
		return null
	return t


func snap(pos: Vector2):
	return Vector2(
		floor(pos.x / tile_size) * tile_size,
		floor(pos.y / tile_size) * tile_size
	)


# autotile: cập nhật ô xung quanh và chính nó
func update_neighbors(pos: Vector2):

	var dirs = [
		Vector2(0, -tile_size), Vector2(0, tile_size),
		Vector2(-tile_size, 0), Vector2(tile_size, 0), Vector2.ZERO
	]

	for d in dirs:
		var t = get_tile(pos + d)
		if t != null and t.has_method("update_visual"):
			t.update_visual()
