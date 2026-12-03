class_name WorldPortalManager
extends RefCounted
## Manages building entrance portals and isolated floor_id=1 interior rooms.

const BuildingAdapter = preload("res://src/colony/building/building_adapter.gd")


static func is_in_supermarket_interior(map: Node2D) -> bool:
	return not map.supermarket_interior.is_empty()


static func _ensure_supermarket_interior_chunk(map: Node2D, w: int, h: int, b_ent: Dictionary = {}, door_tile: Vector2i = Vector2i(-1, -1), exit_tile: Vector2i = Vector2i(-1, -1)) -> ChunkData:
	var rid := String(map.sim.region_id)
	var int_ck := ChunkKey.new(rid, 0, 0, 1)
	var cid := int_ck.to_id()
	var ch := ChunkData.new(int_ck, ChunkData.TileType.GRASS)
	for ty in range(0, h):
		for tx in range(0, w):
			var is_edge := (tx == 0 or tx == w - 1 or ty == 0 or ty == h - 1)
			ch.set_tile(tx, ty, ChunkData.TileType.WALL if is_edge else ChunkData.TileType.FLOOR)
	var d_tile := door_tile if door_tile.x >= 0 else Vector2i(w - 1, floori(float(h) * 0.5))
	var e_tile := exit_tile if exit_tile.x >= 0 else Vector2i(w - 2, d_tile.y)
	ch.set_tile(d_tile.x, d_tile.y, ChunkData.TileType.DOOR_OPEN)

	# Mirror any interior furniture / crates from the exterior building into floor_id = 1
	if not b_ent.is_empty() and b_ent.has("bounds"):
		var b_rect: Rect2i = b_ent["bounds"] as Rect2i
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
				if lpt == e_tile or seen_tiles.has(lpt):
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
	_populate_adapted_role_interior(map, ch, w, h, b_ent)
	return ch


static func _populate_adapted_role_interior(map: Node2D, ch: ChunkData, w: int, h: int, b_ent: Dictionary) -> void:
	if b_ent.is_empty() or map.sim == null or map.sim.streamer == null:
		return
	var eid := String(b_ent.get("entity_id", ""))
	if eid == "" or not map.sim.streamer.entity_deltas.has(eid):
		return
	var delta := map.sim.streamer.entity_deltas[eid] as Dictionary
	var role := String(delta.get("adapted_role", ""))
	if role == "":
		return
	var rid := String(map.sim.region_id)
	var exit_t := Vector2i(w - 2, floori(float(h) * 0.5))
	var spots: Array[Vector2i] = []
	for pt: Vector2i in [
		Vector2i(2, 2),
		Vector2i(mini(4, w - 2), 2),
		Vector2i(2, maxi(2, h - 3)),
		Vector2i(mini(4, w - 2), maxi(2, h - 3)),
	]:
		if pt == exit_t or pt.x < 1 or pt.x >= w - 1 or pt.y < 1 or pt.y >= h - 1:
			continue
		if ch.get_tile(pt.x, pt.y) != ChunkData.TileType.FLOOR:
			continue
		if not map.sim.streamer.get_placed_structure(rid, pt.x, pt.y, 1).is_empty():
			continue
		if not spots.has(pt):
			spots.append(pt)
	if spots.is_empty():
		return
	var kinds: Array[int] = []
	match role:
		"clinic", "shelter":
			kinds = [BlueprintManager.BuildableKind.BED, BlueprintManager.BuildableKind.BED, BlueprintManager.BuildableKind.STORAGE_CRATE]
		"workshop":
			kinds = [BlueprintManager.BuildableKind.WORKBENCH, BlueprintManager.BuildableKind.STORAGE_CRATE]
		"warehouse":
			kinds = [BlueprintManager.BuildableKind.STORAGE_CRATE, BlueprintManager.BuildableKind.STORAGE_CRATE]
	for i in mini(kinds.size(), spots.size()):
		BuildingAdapter._place_struct(map.sim, spots[i], 1, kinds[i])
		if role == "warehouse" and map.zones != null:
			map.zones.set_zone_tile(spots[i], ZoneManager.ZoneType.STOCKPILE, 1)


static func _supermarket_prop_items(prop_id: String) -> Array[String]:
	match prop_id:
		"sm_fridge":
			return ["food", "food", "water", "medkit"]
		"sm_shelf_food":
			return ["food", "food", "water"]
		"sm_shelf_supplies":
			return ["scrap", "cloth", "wood", "bandage"]
		"sm_crate_pallet":
			return ["wood", "scrap", "ammo"]
		"sm_checkout":
			return ["scrap", "food", "bandage"]
		_:
			return []


static func _build_supermarket_props(ch: ChunkData, w: int, h: int, exit_y: int, b_eid: String = "sm") -> Array[Dictionary]:
	var props: Array[Dictionary] = []
	var add_prop := func(px: int, py: int, sx: int, sy: int, prop_id: String, prop_scale: float = 1.0, flip: bool = false) -> void:
		if px <= 0 or px + sx - 1 >= w - 1 or py <= 0 or py + sy - 1 >= h - 1:
			return
		for dy in sy:
			for dx in sx:
				if px + dx >= w - 2 and absi((py + dy) - exit_y) <= 1:
					return
		var default_items := _supermarket_prop_items(prop_id)
		var eid := "%s_%s_%d_%d" % [b_eid, prop_id, px, py]
		for dy in sy:
			for dx in sx:
				ch.set_tile(px + dx, py + dy, ChunkData.TileType.CRATE)
				if not default_items.is_empty():
					ch.entities.append({
						"entity_id": eid,
						"kind": "furniture",
						"prop_id": prop_id,
						"lootable": true,
						"looted": false,
						"tile_x": px + dx,
						"tile_y": py + dy,
						"items": default_items.duplicate(),
						"default_items": default_items.duplicate(),
					})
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


static func _resolve_door_and_exit(b_bounds: Rect2i, entrance_tile: Vector2i, sz: Vector2i) -> Dictionary:
	var mid_x := clampi(entrance_tile.x - b_bounds.position.x, 1, maxi(1, sz.x - 2))
	var mid_y := clampi(entrance_tile.y - b_bounds.position.y, 1, maxi(1, sz.y - 2))
	if entrance_tile.x >= b_bounds.end.x:
		return {"door": Vector2i(sz.x - 1, mid_y), "exit": Vector2i(sz.x - 2, mid_y), "in_facing": Vector2(-1.0, 0.0), "out_facing": Vector2(1.0, 0.0)}
	if entrance_tile.x < b_bounds.position.x:
		return {"door": Vector2i(0, mid_y), "exit": Vector2i(1, mid_y), "in_facing": Vector2(1.0, 0.0), "out_facing": Vector2(-1.0, 0.0)}
	if entrance_tile.y >= b_bounds.end.y:
		return {"door": Vector2i(mid_x, sz.y - 1), "exit": Vector2i(mid_x, sz.y - 2), "in_facing": Vector2(0.0, -1.0), "out_facing": Vector2(0.0, 1.0)}
	if entrance_tile.y < b_bounds.position.y:
		return {"door": Vector2i(mid_x, 0), "exit": Vector2i(mid_x, 1), "in_facing": Vector2(0.0, 1.0), "out_facing": Vector2(0.0, -1.0)}
	var hy := floori(float(sz.y) * 0.5)
	return {"door": Vector2i(sz.x - 1, hy), "exit": Vector2i(sz.x - 2, hy), "in_facing": Vector2(-1.0, 0.0), "out_facing": Vector2(1.0, 0.0)}


static func try_toggle_supermarket_portal(map: Node2D, pawn_ref: ColonistPawn) -> bool:
	if pawn_ref == null or pawn_ref.downed or map.sim == null or map.sim.streamer == null:
		return false
	if is_in_supermarket_interior(map):
		var exit_t: Vector2i = map.supermarket_interior.get("exit_tile", Vector2i(12, 10)) as Vector2i
		if Vector2(pawn_ref.get_tile_coords()).distance_to(Vector2(exit_t)) <= 2.4:
			var ret_pos := map.supermarket_interior.get("return_pos") as WorldPosition
			var prev_zoom := float(map.supermarket_interior.get("prev_zoom", 1.0))
			var out_face: Vector2 = map.supermarket_interior.get("out_facing", Vector2(1.0, 0.0)) as Vector2
			map.supermarket_interior.clear()
			map.zoom_level = prev_zoom
			map.target_zoom_level = prev_zoom
			map._zoom_animating = false
			if ret_pos != null:
				pawn_ref.pos = ret_pos.duplicate_pos()
				pawn_ref.clear_navigation()
				pawn_ref.set_meta("facing_metric", out_face)
				pawn_ref.facing = FloatingOrigin.meters_to_iso(map._rotate_local(out_face)).normalized()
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
	var default_sz := Vector2i(maxi(b_bounds.size.x, 6), maxi(b_bounds.size.y, 6))
	var sz: Vector2i = meta.get("interior_size", default_sz) as Vector2i
	var vp_sz := map.get_viewport_rect().size if map.is_inside_tree() else Vector2(1280.0, 720.0)
	if vp_sz.x <= 1.0 or vp_sz.y <= 1.0:
		vp_sz = Vector2(1280.0, 720.0)
	var iso_w := float(sz.x + sz.y) * 32.0
	var iso_h := float(sz.x + sz.y) * 16.0 + 64.0
	var fit_zoom := minf((vp_sz.x * 0.68) / maxf(iso_w, 1.0), (vp_sz.y * 0.68) / maxf(iso_h, 1.0))
	var auto_zoom := clampf(fit_zoom, 0.90, 2.60)
	var int_zoom: float = float(meta.get("interior_zoom", auto_zoom))
	var arch := String(meta.get("archetype", "cottage_vn"))
	var b_seed := int(meta.get("style_seed", absi(b_bounds.position.x * 73856093 ^ b_bounds.position.y * 19349663)))
	var ent_tile: Vector2i = meta.get("entrance_tile", Vector2i(b_bounds.end.x, b_bounds.position.y + floori(float(b_bounds.size.y) * 0.5))) as Vector2i
	var portal_orient := _resolve_door_and_exit(b_bounds, ent_tile, sz)
	var door_tile: Vector2i = portal_orient["door"] as Vector2i
	var exit_tile: Vector2i = portal_orient["exit"] as Vector2i
	var in_face: Vector2 = portal_orient["in_facing"] as Vector2
	var out_face: Vector2 = portal_orient["out_facing"] as Vector2
	var int_ch := _ensure_supermarket_interior_chunk(map, sz.x, sz.y, b_ent, door_tile, exit_tile)
	var exit_y := floori(float(sz.y) * 0.5)
	var sm_props: Array[Dictionary] = []
	if arch == "supermarket_vn":
		sm_props = _build_supermarket_props(int_ch, sz.x, sz.y, exit_y, String(b_ent.get("entity_id", "sm")))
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
		"out_facing": out_face,
		"return_pos": pawn_ref.pos.duplicate_pos(),
		"floor_id": 1,
		"props": sm_props,
	}
	pawn_ref.pos = WorldPosition.from_meters(map.sim.region_id, float(exit_tile.x) + 0.5, float(exit_tile.y) + 0.5, 1)
	pawn_ref.clear_navigation()
	pawn_ref.set_meta("facing_metric", in_face)
	pawn_ref.facing = FloatingOrigin.meters_to_iso(map._rotate_local(in_face)).normalized()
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

