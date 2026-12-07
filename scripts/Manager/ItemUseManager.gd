extends Node
class_name ItemUseManager


# ===============================
# MAIN USE
# (tham số thứ 3 giữ lại cho hud.gd gọi, không dùng nữa)
# ===============================
static func use_item(player, item, _slot = null):

	Dbg.p("USE_ITEM | item:", item.id if item != null else "null",
		"| is_tool:", item.is_tool() if item != null else false,
		"| tool_type:", item.tool_type if item != null else -1)

	if player == null or item == null:
		return

	# ===== TOOL =====
	if item.is_tool():

		# đang vung dở thì bỏ qua, tránh spam gửi API khi bấm liên tục
		if player.is_showing_item:
			return

		var pos = get_front_position(player)
		var t: int = int(item.tool_type)

		# ----- CUỐC -----
		if t == ItemData.ToolType.HOE:
			var ok = can_farm_at(player, pos)
			var existed = FarmManager.get_tile(pos)
			if not ok or existed != null:
				return

			player.play_use_anim(item)

			# chỉ giữ farm khi animation thật sự đang chạy
			if player.is_showing_item:
				Server.hold_farm = true
				player.use_finished.connect(func(_id): Server.release_farm(), CONNECT_ONE_SHOT)

			Server.api("till", {"x": pos.x, "y": pos.y})

		# ----- BÌNH TƯỚI -----
		elif t == ItemData.ToolType.WATERING_CAN:
			if is_pond_target(player, pos):
				player.play_use_anim(item)
				Server.api("refill_water", {"x": pos.x, "y": pos.y}, func(r):
					if r.get("ok", false) and is_instance_valid(UIManager.hud):
						UIManager.hud.show_farm_notice("Đã lấy đầy nước")
				)
				return
			var tile = FarmManager.get_tile(pos)
			if tile == null or tile.is_watered:
				return
			if tile.has_seed and tile.crop_data != null \
			and tile.growth_stage >= tile.crop_data.crop_textures.size() - 2:
				return

			player.play_use_anim(item)
			Server.api("water", {"x": pos.x, "y": pos.y})

		# ----- LIỀM -----
		elif t == ItemData.ToolType.SICKLE:
			var tile = FarmManager.get_tile(pos)

			# luôn vung liềm
			player.play_use_anim(item)

			# chỉ gọi server khi trước mặt có cây
			if tile == null or not tile.has_seed:
				return

			Server.api("harvest", {"x": pos.x, "y": pos.y}, func(r):
				if r.get("ok", false) and r.has("drop_id"):
					var it = ItemDb.items.get(r.get("item", ""), null)
					if it != null:
						Server.emit_signal("drop_spawned", {
							"item": it,
							"amount": int(r["amount"]),
							"pos": Vector2(r["x"], r["y"]),
							"id": int(r["drop_id"]),
							"map": str(r.get("drop_map", "")),
							"auto": true
						})
			)

		# ----- RÌU / CUỐC CHIM / BÚA -----
		elif t == ItemData.ToolType.AXE \
		or t == ItemData.ToolType.PICKAXE \
		or t == ItemData.ToolType.HAMMER:
			player.play_use_anim(item)

		return

	# ===== SEED =====
	if item.is_seed():

		var targets = plant_targets(player)
		if targets.is_empty():
			return

		Server.api("plant", {"seed": item.id, "tiles": targets}, func(r):
			if r.get("ok", false) and is_instance_valid(player):
				player.play_raihat_anim()
		)
		return

	# ===== FOOD =====
	if item.is_food():
		Server.api("eat", {"item": item.id})

# ===============================
# FRONT POSITION
# ===============================
static func get_front_position(player):

	var tile_size = 16
	var foot = player.ray.global_position

	var base = Vector2(
		floor(foot.x / tile_size) * tile_size,
		floor(foot.y / tile_size) * tile_size
	)

	var dir = Vector2.ZERO

	match player.last_dir:
		"up": dir = Vector2(0, -1)
		"down": dir = Vector2(0, 1)
		"left": dir = Vector2(-1, 0)
		"right": dir = Vector2(1, 0)

	return base + dir * tile_size


# ===============================
# PLANT TARGETS: ô đất 3x3 quanh player chưa có cây
# (server kiểm tra lại, trừ 1 túi hạt cho vùng 3x3)
# ===============================
static func plant_targets(player) -> Array:

	var tile_size = 16
	var base = Vector2(
		floor(player.global_position.x / tile_size) * tile_size,
		floor(player.global_position.y / tile_size) * tile_size
	)

	var list := []

	for ox in [-1, 0, 1]:
		for oy in [-1, 0, 1]:
			var pos = base + Vector2(ox, oy) * tile_size
			var dat = FarmManager.get_tile(pos)
			if dat != null and not dat.has_seed:
				list.append({"x": pos.x, "y": pos.y})

	return list


# ===============================
# FARM CHECK (chặn sớm, server vẫn kiểm tra lại)
# ===============================
static func can_farm_at(player, pos):

	# chỉ cuốc được ở map farm
	var scene = player.get_tree().current_scene
	if scene == null or scene.scene_file_path != "res://scn/Maps/farm.tscn":
		return false

	# vùng BaiDat: x 269 → 964, y 171 → 580
	var area := Rect2(269, 171, 695, 409)
	return area.has_point(pos + Vector2(8, 8))


static func is_pond_target(player, pos: Vector2) -> bool:
	var scene = player.get_tree().current_scene
	if scene == null or scene.scene_file_path != "res://scn/Maps/farm.tscn":
		return false
	var pond = scene.get_node_or_null("Collision/AoNuoc/CollisionPolygon2D")
	if pond == null:
		return false
	return Geometry2D.is_point_in_polygon(pond.to_local(pos + Vector2(8, 8)), pond.polygon) and not Geometry2D.is_point_in_polygon(pond.to_local(player.global_position), pond.polygon)
