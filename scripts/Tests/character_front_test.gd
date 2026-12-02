extends Node2D
@onready var anim: AnimationPlayer = $Rig/AnimationPlayer
var status: Label
var repeat_action: CheckButton
func _ready() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var panel := VBoxContainer.new()
	panel.position = Vector2(8, 8)
	layer.add_child(panel)
	status = Label.new()
	panel.add_child(status)
	for clip in ["Idle", "Run", "UseHoe", "Pickup"]:
		var button := Button.new()
		button.text = clip
		button.pressed.connect(_play.bind(clip))
		panel.add_child(button)
	repeat_action = CheckButton.new()
	repeat_action.text = "Repeat action"
	panel.add_child(repeat_action)
	var slow := CheckButton.new()
	slow.text = "Slow motion"
	slow.toggled.connect(func(enabled: bool): anim.speed_scale = 0.5 if enabled else 1.0)
	panel.add_child(slow)
	anim.animation_finished.connect(_finished)
	_play("Idle")
func _finished(clip: StringName) -> void:
	_play(str(clip) if repeat_action.button_pressed else "Idle")
func _play(clip: String) -> void:
	anim.stop()
	anim.play(clip)
	anim.advance(0)
	status.text = clip
