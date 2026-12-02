extends RefCounted
## Shared item tag factory. Visuals live in scn/UI/ItemTags.
const RARITY_SCENES := [
	preload("res://scn/UI/ItemTags/Normal.tscn"),
	preload("res://scn/UI/ItemTags/Uncommon.tscn"),
	preload("res://scn/UI/ItemTags/Rare.tscn"),
	preload("res://scn/UI/ItemTags/Epic.tscn"),
	preload("res://scn/UI/ItemTags/Legendary.tscn"),
]
const SEASON_SCENES := [
	preload("res://scn/UI/ItemTags/Spring.tscn"),
	preload("res://scn/UI/ItemTags/Summer.tscn"),
	preload("res://scn/UI/ItemTags/Autumn.tscn"),
	preload("res://scn/UI/ItemTags/Winter.tscn"),
]
const ALL_SEASONS := preload("res://scn/UI/ItemTags/AllSeasons.tscn")
const MULTI_SEASON := preload("res://scn/UI/ItemTags/MultiSeason.tscn")
const NO_SEASON := preload("res://scn/UI/ItemTags/NoSeason.tscn")

static func _append(container: Container, scene: PackedScene, caption: String = "") -> void:
	var tag := scene.instantiate() as Control
	container.add_child(tag)
	if not caption.is_empty():
		var label := tag.get_node("TagName") as Label
		label.text = caption

static func refresh(container: Container, item: ItemData) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()
	if item == null:
		return
	var rarity := clampi(int(item.rarity), 0, RARITY_SCENES.size() - 1)
	_append(container, RARITY_SCENES[rarity])
	if item.type != ItemData.ItemType.SEED:
		return
	var names := ["Xuân", "Hè", "Thu", "Đông"]
	var seasons: Array[String] = []
	var indices: Array[int] = []
	for i in range(4):
		if i in item.seasons:
			seasons.append(names[i])
			indices.append(i)
	match seasons.size():
		0:
			_append(container, NO_SEASON)
		1:
			_append(container, SEASON_SCENES[indices[0]])
		4:
			_append(container, ALL_SEASONS)
		_:
			_append(container, MULTI_SEASON, "Mùa " + "/".join(seasons))
