extends Node2D
const Library = preload("res://scripts/Emotion/library.gd")
var sprite: Sprite2D
var config: Dictionary = {}
var textures: Array[Texture2D] = []
var age := 0.0
var cooldowns: Dictionary = {}
var active := false
var priority := 0
func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	z_index = 20
	sprite = Sprite2D.new()
	add_child(sprite)
	sprite.hide()
	set_process(false)
static func show_emotion(actor: Node2D, id: String, elapsed: float = 0.0, authoritative: bool = false, duration_override: float = -1.0) -> bool:
	if not is_instance_valid(actor) or not actor.is_inside_tree():
		return false
	var anchor := actor.get_node_or_null("IconAnchor") as Node2D
	if anchor == null:
		anchor = actor
	var player = anchor.get_node_or_null("HVMEmotionPlayer")
	if player == null:
		player = load("res://scripts/Emotion/player.gd").new()
		player.name = "HVMEmotionPlayer"
		anchor.add_child(player)
	return player.play_emotion(id, elapsed, authoritative, duration_override)
func play_emotion(id: String, elapsed: float = 0.0, authoritative: bool = false, duration_override: float = -1.0) -> bool:
	var d: Dictionary = Library.catalog().get(id, {}).duplicate(true)
	if not d.is_empty() and duration_override > 0.0: d["duration"] = duration_override
	if d.is_empty() or elapsed >= float(d.get("duration", 2)):
		return false
	var now := Time.get_ticks_msec() / 1000.0
	if not authoritative and (now < float(cooldowns.get(id, 0)) or (active and int(d.get("priority", 0)) < priority)):
		return false
	var images := Library.frames(d)
	if images.is_empty():
		return false
	config = d
	textures = images
	age = maxf(0, elapsed)
	priority = int(d.get("priority", 0))
	cooldowns[id] = now + maxf(0, float(d.get("cooldown", 0)))
	position = Vector2(float(d.get("x", 0)), float(d.get("y", -15)))
	var size := maxf(0.01, float(d.get("scale", 1)))
	sprite.scale = Vector2.ONE * size
	active = true
	sprite.show()
	set_process(true)
	_process(0.0)
	return true
func _process(delta: float) -> void:
	age += delta
	if age >= float(config.get("duration", 2)):
		stop()
		return
	sprite.texture = textures[Library.frame_index(config, age, textures.size())]
func stop() -> void:
	active = false
	if is_instance_valid(sprite):
		sprite.hide()
	set_process(false)
static func clear_emotion(actor: Node2D) -> void:
	var anchor := actor.get_node_or_null("IconAnchor") as Node2D
	if anchor == null:
		anchor = actor
	var player = anchor.get_node_or_null("HVMEmotionPlayer")
	if player != null:
		player.stop()
		player.cooldowns.clear()
