@tool
extends EditorPlugin

const Manager = preload("res://addons/hvm_shop_manager/manager.gd")
var panel: Control

func _enter_tree() -> void:
	panel = Manager.new()
	EditorInterface.get_editor_main_screen().add_child(panel)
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
	return "HVM Shops"

func _get_plugin_icon() -> Texture2D:
	return EditorInterface.get_base_control().get_theme_icon("ItemList", "EditorIcons")
