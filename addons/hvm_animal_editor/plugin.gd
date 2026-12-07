@tool
extends EditorPlugin

const Manager = preload("res://addons/hvm_entity_editor_shared/manager.gd")
var panel: Control

func _enter_tree() -> void:
	panel = Manager.new()
	panel.call("configure", false, get_undo_redo())
	var main_screen := EditorInterface.get_editor_main_screen()
	main_screen.add_child(panel)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if not main_screen is Container:
		panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.hide()

func _exit_tree() -> void:
	if is_instance_valid(panel):
		panel.queue_free()
	panel = null

func _has_main_screen() -> bool:
	return true

func _make_visible(visible: bool) -> void:
	if is_instance_valid(panel):
		panel.visible = visible

func _get_plugin_name() -> String:
	return "HVM Animals"

func _get_plugin_icon() -> Texture2D:
	return EditorInterface.get_base_control().get_theme_icon("AnimatedSprite2D", "EditorIcons")
