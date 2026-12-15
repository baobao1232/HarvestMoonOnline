@tool
extends EditorInspectorPlugin

const BASIC := ["id", "name", "icon", "description", "type"]
const TRADE := ["max_stack", "price", "rarity", "tags"]
const FOOD := ["energy_restore", "hp_restore", "effects"]
const TOOL := ["tool_type", "use_anim", "tool_frames", "grip", "icon_angle"]
const CROP := ["crop_textures"]
const EQUIP := ["equip_slot", "atk", "def", "max_hp", "max_mp", "effects", "layer_idle", "layer_run", "layer_raihat", "layer_showitem", "layer_use_hoe", "layer_use_sickle", "layer_use_swing", "layer_use_water"]
var target: Object
var section: String = "basic"

func _can_handle(object: Object) -> bool:
	return is_instance_valid(target) and object == target

func _parse_property(_object: Object, _type: Variant.Type, property_name: String, _hint_type: PropertyHint, _hint_string: String, _usage_flags: int, _wide: bool) -> bool:
	var allowed: Array = []
	match section:
		"basic": allowed = BASIC
		"trade": allowed = TRADE
		"food": allowed = FOOD
		"tool": allowed = TOOL
		"crop": allowed = CROP
		"equip": allowed = EQUIP
	return not allowed.has(property_name)
