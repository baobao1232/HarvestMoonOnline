extends RefCounted

const LAYER_NODES := {
	"helmet": "layer_non",
	"armor":  "layer_ao",
	"pants":  "layer_quan",
	"gloves": "layer_gangtay",
	"boots":  "layer_giay",
}


const SLOT_BONES := LAYER_NODES # Compatibility for the current equipment-loading call sites.

const SLOT_TYPES := {
	"helmet": ItemData.EquipSlot.HELMET,
	"armor": ItemData.EquipSlot.ARMOR,
	"pants": ItemData.EquipSlot.PANTS,
	"gloves": ItemData.EquipSlot.GLOVES,
	"boots": ItemData.EquipSlot.BOOTS,
}


static func apply(character: Node, gear: Dictionary):
	var sprite := character.get_node("AnimatedSprite2D") as AnimatedSprite2D
	for key in LAYER_NODES:
		var layer = character.get_node_or_null(LAYER_NODES[key])
		if layer == null or not layer.has_method("set_sheets"):
			continue
		var item: ItemData = ItemDb.items.get(gear.get(key, ""))
		var sheets := item.get_layer_sheets() if item != null and item.has_layer() else {}
		layer.set_sheets(_build_sheet_map(sprite.sprite_frames, sheets))


static func _build_sheet_map(frames: SpriteFrames, by_name: Dictionary) -> Dictionary:
	var map := {}
	if by_name.is_empty() or frames == null:
		return map

	for an in frames.get_animation_names():
		for i in frames.get_frame_count(an):

			var tex = frames.get_frame_texture(an, i)
			var base = tex.atlas if tex is AtlasTexture else tex   # showitem dùng cả ảnh

			if base == null or map.has(base):
				continue

			var n: String = base.resource_path.get_file().get_basename()
			if by_name.has(n):
				map[base] = by_name[n]

	return map
