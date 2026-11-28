extends Area2D

const PRELOAD_DISTANCE := 160.0
@export var target_map: String
@export var target_spawn: String


@onready var gate_shape := get_node_or_null("CollisionShape2D") as Node2D


func _ready() -> void:
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)


func _process(_delta):
	var player = SceneManager.player
	var center := gate_shape.global_position if gate_shape != null else global_position
	if is_instance_valid(player) and center.distance_squared_to(player.global_position) <= PRELOAD_DISTANCE * PRELOAD_DISTANCE:
		Client.prefetch_map(target_map)


func _on_body_entered(body: Node2D) -> void:
	if body != SceneManager.player or SceneManager.player_data == null:
		return
	if Client.changing_map or SceneManager.teleport_lock:
		return
	if target_map.is_empty() or target_spawn.is_empty():
		push_warning("Chưa cấu hình map hoặc điểm đến của cổng: %s" % name)
		return
	SceneManager.request_change_map(target_map, target_spawn)
