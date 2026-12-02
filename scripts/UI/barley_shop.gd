extends "res://scripts/UI/lilla_shop.gd"

const LIVESTOCK := [
	{"name": "Bò sữa", "price": 8000, "description": "Sản phẩm: sữa.\nChuồng: Chuồng bò.",
		"sheet": preload("res://Assest/Npc/Cow.png"), "region": Rect2i(0, 0, 16, 32)},
	{"name": "Cừu", "price": 6000, "description": "Sản phẩm: len cừu.\nChuồng: Chuồng gia súc.",
		"sheet": preload("res://Assest/Npc/Sheep.png"), "region": Rect2i(0, 33, 33, 32)},
]


func _shopkeeper() -> String:
	return "Barley"


func _shop_title() -> String:
	return "Cửa Hàng Gia Súc"


func _catalog_entries() -> Array:
	return LIVESTOCK


func _portrait_texture() -> Texture2D:
	return _sprite_cutout(preload("res://Assest/Npc/Barley.png"), Rect2i(0, 0, 66, 72))
