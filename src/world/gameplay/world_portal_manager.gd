class_name WorldPortalManager
extends RefCounted
## Manages building entrance portals and isolated floor_id=1 interior rooms.


static func is_in_supermarket_interior(map: Node2D) -> bool:
	return not map.supermarket_interior.is_empty()


static func _ensure_supermarket_interior_chunk(map: Node2D, w: int, h: int, b_ent: Dictionary = {}) -> ChunkData:
	var rid := String(map.sim.region_id)
	var int_ck := ChunkKey.new(rid, 0, 0, 1)
	var cid := int_ck.to_id()
	var ch := ChunkData.new(int_ck, ChunkData.TileType.WALL)
	for ty in range(1, h - 1):
		for tx in range(1, w - 1):
			ch.set_tile(tx, ty, ChunkData.TileType.FLOOR)
	var exit_y := floori(float(h) * 0.5)
	ch.set_tile(w - 1, exit_y, ChunkData.TileType.DOOR_OPEN)

	# Mirror any interior furniture / crates from the exterior building into floor_id = 1
	if not b_ent.is_empty() and b_ent.has("bounds"):
		var b_rect: Rect2i = b_ent["bounds"] as Rect2i
		var exit_t := Vector2i(w - 2, exit_y)
		var seen_tiles: Dictionary = {}
		for ext_ch_raw: Variant in map.sim.streamer.loaded_chunks.values():
			var ext_ch := ext_ch_raw as ChunkData
			if ext_ch == null or ext_ch.key.floor_id != 0:
				continue
			for ent: Dictionary in ext_ch.entities:
				var k := String(ent.get("kind", ""))
				if k != "furniture" and k != "crate":
					continue
				var etx := int(ent.get("tile_x", -999999))
				var ety := int(ent.get("tile_y", -999999))
				if not b_rect.has_point(Vector2i(etx, ety)):
					continue
				var lx := clampi(etx - b_rect.position.x, 1, w - 2)
				var ly := clampi(ety - b_rect.position.y, 1, h - 2)
				var lpt := Vector2i(lx, ly)
				if lpt == exit_t or seen_tiles.has(lpt):
					continue
				seen_tiles[lpt] = true
				var copy_ent := ent.duplicate(true)
				copy_ent["tile_x"] = lx
				copy_ent["tile_y"] = ly
				copy_ent["floor_id"] = 1
				ch.add_entity(copy_ent)
				if k == "crate":
					ch.set_tile(lx, ly, ChunkData.TileType.CRATE)

	map.sim.streamer.loaded_chunks[cid] = ch
	return ch


static func _build_supermarket_props(ch: ChunkData, w: int, h: int, exit_y: int) -> Array[Dictionary]:
	var props: Array[Dictionary] = []
	var add_prop := func(px: int, py: int, sx: int, sy: int, prop_id: String, prop_scale: float = 1.0, flip: bool = false) -> void:
		if px <= 0 or px + sx - 1 >= w - 1 or py <= 0 or py + sy - 1 >= h - 1:
			return
		for dy in sy:
			for dx in sx:
				if px + dx >= w - 2 and absi((py + dy) - exit_y) <= 1:
					return
		for dy in sy:
			for dx in sx:
				ch.set_tile(px + dx, py + dy, ChunkData.TileType.CRATE)
		props.append({
			"tile": Vector2i(px, py),
			"center_m": Vector2(float(px) + float(sx) * 0.5, float(py) + float(sy) * 0.5),
			"foot_drop": float(sx + sy) * 8.0,
			"scale": prop_scale,
			"prop_id": prop_id,
			"flip": flip,
		})

	if w >= 14 and h >= 18:
		for cy in [exit_y - 4, exit_y - 3, exit_y + 3, exit_y + 4]:
			add_prop.call(w - 3, cy, 1, 1, "sm_cart", 1.0, false)
		for cy in [exit_y - 6, exit_y + 6]:
			add_prop.call(w - 5, cy, 2, 1, "sm_checkout", 1.0, false)

	var shelf_x1 := 4
	var shelf_x2 := 9
	for sx in [shelf_x1, shelf_x2]:
		add_prop.call(sx, exit_y - 8, 4, 1, "sm_shelf_food", 1.05, false)
		add_prop.call(sx, exit_y - 4, 4, 1, "sm_shelf_food", 1.05, false)
		add_prop.call(sx, exit_y + 4, 4, 1, "sm_shelf_supplies", 1.05, false)
		add_prop.call(sx, exit_y + 8, 4, 1, "sm_shelf_supplies", 1.05, false)

	for fx in [6, 11]:
		if fx + 1 < w - 1:
			add_prop.call(fx, 1, 2, 1, "sm_fridge", 1.0, true)
			add_prop.call(fx, h - 2, 2, 1, "sm_fridge", 1.0, true)

	for py in [4, 9, 18, 23]:
		if py + 1 < h - 1:
			add_prop.call(1, py, 2, 2, "sm_crate_pallet", 2.0, (py % 2) == 0)

	return props


static func _find_nearby_supermarket_entrance(map: Node2D, pawn_ref: ColonistPawn) -> Dictionary:
	if pawn_ref == null or map.sim == null or map.sim.streamer == null:
		return {}
	var pt := pawn_ref.get_tile_coords()
	var best_ent: Dictionary = {}
	var best_d := 2.4
	for ch_raw: Variant in map.sim.streamer.loaded_chunks.values():
		var ch := ch_raw as ChunkData
		if ch == null or ch.key.floor_id != 0:
			continue
		for ent: Dictionary in ch.entities:
			if String(ent.get("role", ent.get("kind", ""))) != "building":
				continue
			var meta: Dictionary = ent.get("meta", {}) as Dictionary
			if not meta.has("entrance_tile"):
				continue
			var et := meta["entrance_tile"] as Vector2i
			if et.x < -900000:
				continue
			var d := Vector2(pt).distance_to(Vector2(et))
			if d <= best_d:
				best_d = d
				best_ent = ent
	return best_ent


static func try_toggle_supermarket_portal(map: Node2D, pawn_ref: ColonistPawn) -> bool:
	if pawn_ref == null or pawn_ref.downed or map.sim == null or map.sim.streamer == null:
		return false
	if is_in_supermarket_interior(map):
		var exit_t: Vector2i = map.supermarket_interior.get("exit_tile", Vector2i(12, 10)) as Vector2i
		if Vector2(pawn_ref.get_tile_coords()).distance_to(Vector2(exit_t)) <= 2.4:
			var ret_pos := map.supermarket_interior.get("return_pos") as WorldPosition
			var prev_zoom := float(map.supermarket_interior.get("prev_zoom", 1.0))
			map.supermarket_interior.clear()
			map.zoom_level = prev_zoom
			map.target_zoom_level = prev_zoom
			map._zoom_animating = false
			if ret_pos != null:
				pawn_ref.pos = ret_pos.duplicate_pos()
				pawn_ref.clear_navigation()
				pawn_ref.set_meta("facing_metric", Vector2(1.0, 0.0))
				pawn_ref.facing = FloatingOrigin.meters_to_iso(map._rotate_local(Vector2(1.0, 0.0))).normalized()
				if pawn_ref == map.pawn:
					map.facing_dir = pawn_ref.facing
				map.sim.player_pos = ret_pos.duplicate_pos()
				map.camera_focus_world_pos = ret_pos.duplicate_pos()
			map._sm_interior_mesh = null
			map._sm_interior_sig.clear()
			map.last_event_msg = "Exited Supermarket"
			map._refresh_window()
			map.queue_redraw()
			return true
		return false

	var b_ent := _find_nearby_supermarket_entrance(map, pawn_ref)
	if b_ent.is_empty():
		return false
	var meta: Dictionary = b_ent.get("meta", {}) as Dictionary
	var b_bounds: Rect2i = b_ent.get("bounds", Rect2i(0, 0, 8, 8)) as Rect2i
	var default_sz := Vector2i(clampi(b_bounds.size.x, 6, 24), clampi(b_bounds.size.y, 6, 28))
	var sz: Vector2i = meta.get("interior_size", default_sz) as Vector2i
	var auto_zoom := clampf(14.0 / float(maxi(sz.x, sz.y)), 0.90, 1.45)
	var int_zoom: float = float(meta.get("interior_zoom", auto_zoom))
	var arch := String(meta.get("archetype", "cottage_vn"))
	var b_seed := int(meta.get("style_seed", absi(b_bounds.position.x * 73856093 ^ b_bounds.position.y * 19349663)))
	var int_ch := _ensure_supermarket_interior_chunk(map, sz.x, sz.y, b_ent)
	var exit_y := floori(float(sz.y) * 0.5)
	var sm_props: Array[Dictionary] = _build_supermarket_props(int_ch, sz.x, sz.y, exit_y) if arch == "supermarket_vn" else []
	var exit_tile := Vector2i(sz.x - 2, exit_y)
	var door_tile := Vector2i(sz.x - 1, exit_y)
	var center_pos := WorldPosition.from_meters(map.sim.region_id, float(sz.x) * 0.5, float(sz.y) * 0.5, 1)
	map.supermarket_interior = {
		"entity_id": String(b_ent.get("entity_id", "")),
		"archetype": arch,
		"style_seed": b_seed,
		"size": sz,
		"zoom": int_zoom,
		"prev_zoom": map.zoom_level,
		"center_pos": center_pos,
		"exit_tile": exit_tile,
		"door_tile": door_tile,
		"return_pos": pawn_ref.pos.duplicate_pos(),
		"floor_id": 1,
		"props": sm_props,
	}
	pawn_ref.pos = WorldPosition.from_meters(map.sim.region_id, float(exit_tile.x) + 0.5, float(exit_tile.y) + 0.5, 1)
	pawn_ref.clear_navigation()
	pawn_ref.set_meta("facing_metric", Vector2(-1.0, 0.0))
	pawn_ref.facing = FloatingOrigin.meters_to_iso(map._rotate_local(Vector2(-1.0, 0.0))).normalized()
	if pawn_ref == map.pawn:
		map.facing_dir = pawn_ref.facing
	map.sim.player_pos = pawn_ref.pos.duplicate_pos()
	if arch == "supermarket_vn" and map.zombie_mgr != null:
		map.zombie_mgr.ensure_market_boss(map.sim, String(b_ent.get("entity_id", "")), sz)
	map.camera_focus_world_pos = center_pos.duplicate_pos()
	map.zoom_level = int_zoom
	map.target_zoom_level = int_zoom
	map._zoom_animating = false
	map._sm_interior_mesh = null
	map._sm_interior_sig.clear()
	var b_label := "Supermarket" if arch == "supermarket_vn" else "Building"
	map.last_event_msg = "Entered %s (%dx%dm) · Press [E] at exit door to leave" % [b_label, sz.x, sz.y]
	map.queue_redraw()
	return true

