class_name WorldPortalManager
extends RefCounted
## Manages building entrance portals and isolated floor_id=1 interior rooms.

const BuildingAdapter = preload("res://src/colony/building/building_adapter.gd")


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
	_ensure_supermarket_interior_chunk(map, sz.x, sz.y, b_ent)
	var exit_y := floori(float(sz.y) * 0.5)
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
	}
	pawn_ref.pos = WorldPosition.from_meters(map.sim.region_id, float(exit_tile.x) + 0.5, float(exit_tile.y) + 0.5, 1)
	pawn_ref.clear_navigation()
	pawn_ref.set_meta("facing_metric", Vector2(-1.0, 0.0))
	pawn_ref.facing = FloatingOrigin.meters_to_iso(map._rotate_local(Vector2(-1.0, 0.0))).normalized()
	if pawn_ref == map.pawn:
		map.facing_dir = pawn_ref.facing
	map.sim.player_pos = pawn_ref.pos.duplicate_pos()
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

