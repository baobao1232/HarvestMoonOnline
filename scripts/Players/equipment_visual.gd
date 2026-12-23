extends RefCounted
## Attaches modular GLB equipment to the player's rendered 3D skeleton.
## The legacy AnimatedSprite2D remains only as the gameplay/network animation controller.

const MODEL_PATH := NodePath("PixelCharacterViewport/PixelWorld/CharacterPivot/Character")

const SLOT_BONES := {
	"helmet": &"Head",
	"armor": &"Chest",
	"pants": &"Hip",
	"gloves": &"L_Wrist",
	"boots": &"L_Ankle",
}

# Backward-compatible alias for older player scripts still referencing LAYER_NODES.
const LAYER_NODES := SLOT_BONES
const SLOT_TYPES := {
	"helmet": ItemData.EquipSlot.HELMET,
	"armor": ItemData.EquipSlot.ARMOR,
	"pants": ItemData.EquipSlot.PANTS,
	"gloves": ItemData.EquipSlot.GLOVES,
	"boots": ItemData.EquipSlot.BOOTS,
}

static func apply(character: Node, gear: Dictionary) -> void:
	if not is_instance_valid(character):
		return

	var model := character.get_node_or_null(MODEL_PATH) as Node3D
	if model == null:
		push_warning("EquipmentVisual: không tìm thấy GLB Character trên nhân vật.")
		return

	var skeleton := _find_skeleton(model)
	if skeleton == null:
		push_warning("EquipmentVisual: GLB Character không có Skeleton3D.")
		return

	for slot: String in SLOT_BONES:
		_remove_slot_attachment(skeleton, slot)

		var item_id := String(gear.get(slot, ""))
		if item_id.is_empty():
			continue

		var item: ItemData = ItemDb.items.get(item_id) as ItemData
		if item == null or item.equip_model == null:
			continue

		var bone_name: StringName = item.equip_bone
		if bone_name.is_empty():
			bone_name = SLOT_BONES[slot]
		if skeleton.find_bone(bone_name) < 0:
			push_warning("EquipmentVisual: bone '%s' không tồn tại cho item '%s'." % [bone_name, item_id])
			continue

		var instance := item.equip_model.instantiate()
		if not instance is Node3D:
			push_warning("EquipmentVisual: GLB của '%s' phải có root Node3D." % item_id)
			instance.free()
			continue

		var attachment := BoneAttachment3D.new()
		attachment.name = "Equipment_%s" % slot
		attachment.bone_name = bone_name
		attachment.position = item.equip_position
		attachment.rotation_degrees = item.equip_rotation_degrees
		attachment.scale = item.equip_scale
		skeleton.add_child(attachment)
		attachment.add_child(instance)


static func _remove_slot_attachment(skeleton: Skeleton3D, slot: String) -> void:
	var attachment := skeleton.get_node_or_null("Equipment_%s" % slot)
	if attachment != null:
		skeleton.remove_child(attachment)
		attachment.free()


static func _find_skeleton(root: Node) -> Skeleton3D:
	if root is Skeleton3D:
		return root as Skeleton3D
	for child in root.get_children():
		var found := _find_skeleton(child)
		if found != null:
			return found
	return null
