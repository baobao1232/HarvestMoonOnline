extends Node2D
@onready var anim: AnimationPlayer = $Rig/AnimationPlayer
@onready var rig: Node2D = $Rig
var status: Label
func _ready() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var panel := VBoxContainer.new()
	panel.position = Vector2(8, 8)
	layer.add_child(panel)
	status = Label.new()
	panel.add_child(status)
	for clip in ["Idle", "Walk", "Run", "Wave", "Jump", "UseHoe"]:
		var button := Button.new()
		button.text = clip
		button.pressed.connect(_play.bind(clip))
		panel.add_child(button)
	var mirror := Button.new()
	mirror.text = "Mirror"
	mirror.pressed.connect(func(): rig.scale.x *= -1)
	panel.add_child(mirror)
	anim.animation_finished.connect(func(_clip: StringName): _play("Idle"))
	_play("Idle")
func _play(clip: String) -> void:
	anim.stop()
	anim.play(clip)
	status.text = clip
