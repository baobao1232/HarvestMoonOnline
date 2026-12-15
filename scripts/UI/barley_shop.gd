extends "res://scripts/UI/lilla_shop.gd"



func _shopkeeper() -> String:
	return "Barley"


func _shop_title() -> String:
	return "Cửa Hàng Gia Súc"


func _catalog_entries() -> Array:
	return super._catalog_entries()


func _portrait_texture() -> Texture2D:
	return _sprite_cutout(preload("res://Assest/Npc/Barley.png"), Rect2i(0, 0, 66, 72))
