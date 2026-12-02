extends Node2D

@export var energy_loss_color := Color("ffdb65")
@export var gain_color := Color("a5e86b")
@export var health_loss_color := Color("ff6666")
@export var money_color := Color("ffdb65")
@export var exp_color := Color("82caff")
@export var neutral_color := Color.WHITE

@onready var label: Label = $Rise/Label
@onready var animation: AnimationPlayer = $AnimationPlayer

func play_text(message: String, kind: String = "neutral") -> void:
	label.text = message
	var tint: Color = neutral_color
	match kind:
		"energy_loss": tint = energy_loss_color
		"gain": tint = gain_color
		"health_loss": tint = health_loss_color
		"money": tint = money_color
		"exp": tint = exp_color
	label.add_theme_color_override("font_color", tint)
	animation.animation_finished.connect(_on_animation_finished, CONNECT_ONE_SHOT)
	animation.play("float_up")

func _on_animation_finished(_name: StringName) -> void:
	queue_free()
