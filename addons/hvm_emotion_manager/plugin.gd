@tool
extends EditorPlugin
const EmotionPanel = preload("res://addons/hvm_emotion_manager/manager.gd")
var panel: Control
func _enter_tree() -> void:
	panel = EmotionPanel.new()
	EditorInterface.get_editor_main_screen().add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.hide()
func _exit_tree() -> void:
	if is_instance_valid(panel):
		panel.queue_free()
func _has_main_screen() -> bool:
	return true
func _make_visible(value: bool) -> void:
	if is_instance_valid(panel):
		panel.visible = value
func _get_plugin_name() -> String:
	return "HVM Emotions"
func _get_plugin_icon() -> Texture2D:
	return EditorInterface.get_base_control().get_theme_icon("AnimatedSprite2D", "EditorIcons")
