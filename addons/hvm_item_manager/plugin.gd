@tool
extends EditorPlugin

const Manager = preload("res://addons/hvm_item_manager/manager.gd")
var panel: Control
var property_filter: EditorInspectorPlugin
const Filter = preload("res://addons/hvm_item_manager/property_filter.gd")

func _enter_tree() -> void:
	property_filter = Filter.new()
	add_inspector_plugin(property_filter)
	panel = Manager.new()
	panel.set("property_filter", property_filter)
	EditorInterface.get_editor_main_screen().add_child(panel)
	panel.hide()

func _exit_tree() -> void:
	if is_instance_valid(panel):
		panel.queue_free()
	panel = null
	if is_instance_valid(property_filter):
		remove_inspector_plugin(property_filter)
	property_filter = null

func _has_main_screen() -> bool:
	return true

func _make_visible(visible: bool) -> void:
	if is_instance_valid(panel):
		panel.visible = visible

func _get_plugin_name() -> String:
	return "HVM Items"

func _get_plugin_icon() -> Texture2D:
	return EditorInterface.get_base_control().get_theme_icon("ItemList", "EditorIcons")
