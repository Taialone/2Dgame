class_name WorldSimulation
extends RefCounted
## Headless-capable world simulation: metric movement, tile/chunk collision,
## chunk streaming, floating origin, entity interaction, and save/load state.

const WALK_SPEED_MPS := 1.0
const SPRINT_SPEED_MPS := 4.0
const PLAYER_RADIUS_MM := 250
const MAX_STEP_MM := 250

var region_id: String = "asia_uit_sample"
var player_pos: WorldPosition
var floating_origin: FloatingOrigin
var streamer: ChunkStreamer
var player_inventory: Array[String] = []
var active_colonists: Array = []
var zones_ref: ZoneManager = null
var total_walked_mm: int = 0
var nav_revision: int = 0
var _next_item_seq: int = 1
var _accum_east_mm: float = 0.0
var _accum_north_mm: float = 0.0


func _init(
	p_region: String = "asia_uit_sample",
	p_load_radius: int = ChunkStreamer.PREFETCH_RADIUS,
	p_reader: RefCounted = null,
	p_start_pos: WorldPosition = null,
	p_async: bool = false,
	p_auto_gen_houses: bool = false
) -> void:
	region_id = p_region
	player_pos = p_start_pos.duplicate_pos() if p_start_pos != null else WorldPosition.from_meters(region_id, -4.0, 0.0, 0)
	var start_ck := player_pos.to_chunk_key()
	floating_origin = FloatingOrigin.new(start_ck.origin_east_mm(), start_ck.origin_north_mm())
	if p_async:
		var async_s := AsyncChunkStreamer.new(p_reader, p_load_radius)
		async_s.auto_gen_houses = p_auto_gen_houses
		streamer = async_s
		async_s.request_window_async(start_ck)
		async_s.wait_for_all_pending()
	else:
		streamer = ChunkStreamer.new(p_reader, p_load_radius)
		streamer.update_center(start_ck)


func move_player(dir_metric: Vector2, delta: float, speed_mps: float = WALK_SPEED_MPS) -> void:
	if dir_metric.length_squared() <= 0.000001 or delta <= 0.0:
		return
	var norm_dir := dir_metric.normalized()
	_accum_east_mm += norm_dir.x * speed_mps * delta * float(WorldPosition.TILE_MM)
	_accum_north_mm += norm_dir.y * speed_mps * delta * float(WorldPosition.TILE_MM)

	var dx_mm := int(_accum_east_mm)
	var dy_mm := int(_accum_north_mm)
	_accum_east_mm -= float(dx_mm)
	_accum_north_mm -= float(dy_mm)

	if dx_mm == 0 and dy_mm == 0:
		return

	var start_e := player_pos.east_mm
	var start_n := player_pos.north_mm

	_move_axis(dx_mm, true)
	_move_axis(dy_mm, false)

	var moved_e := player_pos.east_mm - start_e
	var moved_n := player_pos.north_mm - start_n
	if moved_e != 0 or moved_n != 0:
		total_walked_mm += roundi(sqrt(float(moved_e * moved_e + moved_n * moved_n)))
		if streamer is AsyncChunkStreamer:
			(streamer as AsyncChunkStreamer).request_window_async(player_pos.to_chunk_key(), norm_dir)
		else:
			streamer.update_center(player_pos.to_chunk_key())
		floating_origin.update_for_camera(player_pos)


func _move_axis(delta_mm: int, is_east: bool) -> void:
	var remaining := delta_mm
	while remaining != 0:
		var step := clampi(remaining, -MAX_STEP_MM, MAX_STEP_MM)
		remaining -= step
		var cand_east := player_pos.east_mm + (step if is_east else 0)
		var cand_north := player_pos.north_mm + (0 if is_east else step)
		if _can_stand_at(cand_east, cand_north, player_pos.floor_id):
			player_pos.east_mm = cand_east
			player_pos.north_mm = cand_north
		else:
			# Snap flush to blocking tile edge if possible, then stop axis movement.
			_snap_to_edge(step, is_east)
			break


func _snap_to_edge(step: int, is_east: bool) -> void:
	var sign_step := 1 if step > 0 else -1
	var steps := absi(step)
	for _i in steps:
		var cand_east := player_pos.east_mm + (sign_step if is_east else 0)
		var cand_north := player_pos.north_mm + (0 if is_east else sign_step)
		if _can_stand_at(cand_east, cand_north, player_pos.floor_id):
			player_pos.east_mm = cand_east
			player_pos.north_mm = cand_north
		else:
			break


func is_tile_walkable(tx: int, ty: int, floor_id: int = 0) -> bool:
	return _can_stand_at(tx * 1000 + 500, ty * 1000 + 500, floor_id)


func _can_stand_at(east_mm: int, north_mm: int, floor_id: int) -> bool:
	var min_e := east_mm - PLAYER_RADIUS_MM
	var max_e := east_mm + PLAYER_RADIUS_MM - 1
	var min_n := north_mm - PLAYER_RADIUS_MM
	var max_n := north_mm + PLAYER_RADIUS_MM - 1

	var min_tx := int(WorldPosition.floor_divmod(min_e, WorldPosition.TILE_MM)["q"])
	var max_tx := int(WorldPosition.floor_divmod(max_e, WorldPosition.TILE_MM)["q"])
	var min_ty := int(WorldPosition.floor_divmod(min_n, WorldPosition.TILE_MM)["q"])
	var max_ty := int(WorldPosition.floor_divmod(max_n, WorldPosition.TILE_MM)["q"])

	for ty in range(min_ty, max_ty + 1):
		for tx in range(min_tx, max_tx + 1):
			var tile := streamer.get_tile_at(region_id, tx, ty, floor_id)
			if tile == -1 or ChunkData.is_blocking_tile(tile) or is_structure_blocking_tile(region_id, tx, ty, floor_id):
				return false
	return true


func is_structure_blocking_tile(p_region: String, tx: int, ty: int, floor_id: int = 0) -> bool:
	var st := streamer.get_placed_structure(p_region, tx, ty, floor_id)
	return bool(st.get("blocks_movement", false))


func get_nearest_interactable(max_dist_m: float = 1.8) -> Dictionary:
	var candidates := streamer.find_entities_near(player_pos, max_dist_m)
	var best: Dictionary = {}
	var best_dist := INF
	for c in candidates:
		var kind := String(c.get("kind", ""))
		if kind != "door" and kind != "crate":
			continue
		var d := float(c.get("distance_m", INF))
		if d < best_dist:
			best_dist = d
			best = c
	return best


func interact_nearby() -> Dictionary:
	var target := get_nearest_interactable(1.8)
	if target.is_empty():
		return {"ok": false, "reason": "none_nearby"}

	var eid := String(target["entity_id"])
	var kind := String(target["kind"])

	if kind == "door":
		var currently_open := bool(target.get("open", target.get("default_open", false)))
		var next_open := not currently_open
		# Prevent closing door on top of player.
		if not next_open:
			var tx := int(target["tile_x"])
			var ty := int(target["tile_y"])
			var p_tile := player_pos.to_tile_coords()
			if p_tile.x == tx and p_tile.y == ty:
				return {"ok": false, "reason": "player_in_doorway"}
		streamer.set_entity_delta(eid, {"open": next_open})
		return {"ok": true, "kind": "door", "entity_id": eid, "open": next_open}

	if kind == "crate":
		var already_looted := bool(target.get("looted", false))
		if already_looted:
			return {"ok": false, "kind": "crate", "entity_id": eid, "reason": "already_empty"}
		var items: Array = target.get("items", []) if (target.has("items") and not (target.get("items", []) as Array).is_empty()) else target.get("default_items", [])
		var taken: Array[String] = []
		for item in items:
			var s := String(item)
			player_inventory.append(s)
			taken.append(s)
		streamer.set_entity_delta(eid, {"looted": true, "items": []})
		return {"ok": true, "kind": "crate", "entity_id": eid, "items_taken": taken}

	return {"ok": false, "reason": "unsupported_kind"}


func reload_chunks_from_disk_fixture() -> void:
	streamer.force_unload_all()
	if streamer is AsyncChunkStreamer:
		var async_s := streamer as AsyncChunkStreamer
		async_s.invalidate_generation()
		async_s.request_window_async(player_pos.to_chunk_key())
		async_s.wait_for_all_pending()
	else:
		streamer.update_center(player_pos.to_chunk_key())


func get_building_at(pos: WorldPosition) -> Dictionary:
	var tc := pos.to_tile_coords()
	var t := streamer.get_tile_at(pos.region_id, tc.x, tc.y, pos.floor_id)
	if t != ChunkData.TileType.FLOOR and t != ChunkData.TileType.DOOR_OPEN:
		return {}
	var ck := pos.to_chunk_key()
	var chunk := streamer.get_chunk(ck.region_id, ck.cx, ck.cy, ck.floor_id)
	if chunk == null:
		return {}
	var px := float(pos.east_mm) / float(WorldPosition.TILE_MM)
	var py := float(pos.north_mm) / float(WorldPosition.TILE_MM)
	for ent in chunk.entities:
		var kind_or_role := String(ent.get("kind", ent.get("role", "")))
		if kind_or_role != "building":
			continue
		if _point_matches_entity_bounds(px, py, ent):
			return ent
	return {}


func inspect_tile(tx: int, ty: int, floor_id: int = 0) -> Dictionary:
	var cx_split := WorldPosition.floor_divmod(tx, ChunkData.SIZE)
	var cy_split := WorldPosition.floor_divmod(ty, ChunkData.SIZE)
	var cx: int = cx_split["q"]
	var cy: int = cy_split["q"]
	var chunk := streamer.get_chunk(region_id, cx, cy, floor_id)
	if chunk == null:
		return {
			"loaded": false,
			"tile_x": tx,
			"tile_y": ty,
			"chunk_key": "%s:%d:%d:%d" % [region_id, cx, cy, floor_id],
			"tile": -1,
			"tile_name": "UNLOADED",
			"source_id": "",
			"entities": [],
		}
	var tile := chunk.get_tile(int(cx_split["r"]), int(cy_split["r"]))
	var hits: Array[Dictionary] = []
	var cx_m := float(tx) + 0.5
	var cy_m := float(ty) + 0.5
	for ent in chunk.entities:
		if ent.has("tile_x") and ent.has("tile_y"):
			if int(ent["tile_x"]) == tx and int(ent["tile_y"]) == ty:
				hits.append(ent)
		elif _point_matches_entity_bounds(cx_m, cy_m, ent):
			hits.append(ent)
	return {
		"loaded": true,
		"tile_x": tx,
		"tile_y": ty,
		"floor_id": floor_id,
		"chunk_key": chunk.key.to_id(),
		"source_id": chunk.source_id,
		"tile": tile,
		"tile_name": ChunkData.tile_name(tile),
		"entities": hits,
	}


func _point_matches_entity_bounds(px: float, py: float, ent: Dictionary) -> bool:
	var b = ent.get("bounds")
	if b is Rect2i:
		var r := b as Rect2i
		return px >= float(r.position.x) and px <= float(r.position.x + r.size.x) and py >= float(r.position.y) and py <= float(r.position.y + r.size.y)
	if b is Array and (b as Array).size() == 4:
		var arr := b as Array
		return px >= float(arr[0]) and px <= float(arr[2]) and py >= float(arr[1]) and py <= float(arr[3])
	return false


func spawn_ground_item(item_type: String, count: int, tile: Vector2i, floor_id: int = 0) -> Dictionary:
	if count <= 0:
		return {}
	for existing in streamer.ground_items.values():
		var item := existing as Dictionary
		if String(item.get("item_type", "")) == item_type and int(item.get("tile_x", -999999)) == tile.x and int(item.get("tile_y", -999999)) == tile.y and int(item.get("floor_id", 0)) == floor_id:
			item["count"] = int(item["count"]) + count
			return item
	var iid := "item_%05d" % _next_item_seq
	_next_item_seq += 1
	var wpos := WorldPosition.from_meters(region_id, float(tile.x) + 0.5, float(tile.y) + 0.5, floor_id)
	var record := {
		"item_id": iid,
		"item_type": item_type,
		"count": count,
		"region_id": region_id,
		"tile_x": tile.x,
		"tile_y": tile.y,
		"floor_id": floor_id,
		"pos": wpos,
	}
	streamer.ground_items[iid] = record
	return record


func consume_ground_item(item_id: String, amount: int) -> int:
	if amount <= 0 or not streamer.ground_items.has(item_id):
		return 0
	var item := streamer.ground_items[item_id] as Dictionary
	var avail := int(item.get("count", 0))
	var taken := mini(avail, amount)
	var remain := avail - taken
	if remain <= 0:
		streamer.ground_items.erase(item_id)
	else:
		item["count"] = remain
	return taken


func move_ground_item(item_id: String, dest_tile: Vector2i, floor_id: int = 0) -> Dictionary:
	if not streamer.ground_items.has(item_id):
		return {}
	var item := streamer.ground_items[item_id] as Dictionary
	var item_type := String(item.get("item_type", ""))
	var count := int(item.get("count", 0))
	streamer.ground_items.erase(item_id)
	return spawn_ground_item(item_type, count, dest_tile, floor_id)


func get_ground_items_at_tile(tile: Vector2i, floor_id: int = 0) -> Array[Dictionary]:
	var hits: Array[Dictionary] = []
	for item in streamer.ground_items.values():
		var d := item as Dictionary
		if int(d.get("tile_x", -999999)) == tile.x and int(d.get("tile_y", -999999)) == tile.y and int(d.get("floor_id", 0)) == floor_id:
			hits.append(d)
	return hits


func spawn_modern_loot(loot: Dictionary, tile: Vector2i, floor_id: int = 0) -> Dictionary:
	var spawned: Dictionary = {}
	for k_raw in loot.keys():
		var k: String = String(k_raw)
		var amt: int = int(loot[k_raw])
		if k != "" and amt > 0:
			spawn_ground_item(k, amt, tile, floor_id)
			spawned[k] = int(spawned.get(k, 0)) + amt
	return spawned


func is_item_in_stockpile(item: Dictionary, zones: ZoneManager = null) -> bool:
	var z: ZoneManager = zones if zones != null else zones_ref
	if z == null or streamer == null or item.is_empty():
		return false
	var tile := Vector2i(int(item.get("tile_x", 0)), int(item.get("tile_y", 0)))
	var fid := int(item.get("floor_id", 0))
	if z.get_zone_at(tile, fid) == ZoneManager.ZoneType.STOCKPILE:
		return true
	var st := streamer.get_placed_structure(region_id, tile.x, tile.y, fid)
	return String(st.get("id", "")) == "storage_crate"


func is_pos_near_stockpile(wpos: WorldPosition, max_dist_m: float = 24.0, zones: ZoneManager = null) -> bool:
	var z: ZoneManager = zones if zones != null else zones_ref
	if wpos == null or z == null or streamer == null:
		return false
	for tile: Vector2i in z.get_tiles_of_type(ZoneManager.ZoneType.STOCKPILE, wpos.floor_id):
		var spos := WorldPosition.from_meters(region_id, float(tile.x) + 0.5, float(tile.y) + 0.5, wpos.floor_id)
		if wpos.distance_meters_to(spos) <= max_dist_m:
			return true
	for st_raw: Variant in streamer.placed_structures.values():
		var st := st_raw as Dictionary
		if int(st.get("floor_id", 0)) != wpos.floor_id or String(st.get("id", "")) != "storage_crate":
			continue
		var cpos := WorldPosition.from_meters(region_id, float(int(st.get("tile_x", 0))) + 0.5, float(int(st.get("tile_y", 0))) + 0.5, wpos.floor_id)
		if wpos.distance_meters_to(cpos) <= max_dist_m:
			return true
	return false


func consume_colony_item(item_type: String, amount: int, zones: ZoneManager = null) -> int:
	if amount <= 0 or item_type == "" or streamer == null:
		return 0
	var remaining := amount
	var total_taken := 0
	for iid: String in streamer.ground_items.keys().duplicate():
		if remaining <= 0:
			break
		var item := streamer.ground_items.get(iid, {}) as Dictionary
		if String(item.get("item_type", "")) != item_type:
			continue
		if not is_item_in_stockpile(item, zones):
			continue
		var took := consume_ground_item(iid, remaining)
		total_taken += took
		remaining -= took
	return total_taken


func get_colony_resource_ledger(zones: ZoneManager = null) -> Dictionary:
	var z: ZoneManager = zones if zones != null else zones_ref
	var stockpile := {
		"wood": 0, "scrap": 0, "components": 0, "fuel": 0, "ammo": 0,
		"medkit": 0, "cloth": 0, "food": 0, "meal": 0, "area_map": 0,
	}
	var total := {
		"wood": 0, "scrap": 0, "components": 0, "fuel": 0, "ammo": 0,
		"medkit": 0, "cloth": 0, "food": 0, "meal": 0, "area_map": 0,
	}
	for item in streamer.ground_items.values():
		var d := item as Dictionary
		var t := String(d.get("item_type", ""))
		var c := int(d.get("count", 0))
		total[t] = int(total.get(t, 0)) + c
		if is_item_in_stockpile(d, z):
			stockpile[t] = int(stockpile.get(t, 0)) + c
	for p_raw in active_colonists:
		if p_raw != null:
			var itype: String = String(p_raw.get("carrying_item_id"))
			var icount: int = int(p_raw.get("carrying_count"))
			if itype != "" and icount > 0:
				total[itype] = int(total.get(itype, 0)) + icount
			var inv_v: Variant = p_raw.get("inventory")
			if inv_v is Dictionary:
				var inv_d := inv_v as Dictionary
				for ik in inv_d.keys():
					var ik_s := String(ik)
					var iv := int(inv_d[ik])
					if ik_s != "" and iv > 0:
						total[ik_s] = int(total.get(ik_s, 0)) + iv
	var cap_info: Dictionary = z.get_stockpile_capacity(self, 0) if z != null else {"used": 0, "capacity": 0, "free": 0}
	return {
		"stockpile": stockpile,
		"total": total,
		"used": cap_info.get("used", 0),
		"capacity": cap_info.get("capacity", 0),
		"free": cap_info.get("free", 0),
	}


func save_state_dict(zones_mgr: ZoneManager = null) -> Dictionary:
	var serialized_items: Dictionary = {}
	for iid in streamer.ground_items.keys():
		var item := (streamer.ground_items[iid] as Dictionary).duplicate(true)
		if item.get("pos") is WorldPosition:
			item["pos"] = (item["pos"] as WorldPosition).to_dict()
		serialized_items[iid] = item
	return {
		"version": 2,
		"player_pos": player_pos.to_dict(),
		"entity_deltas": streamer.entity_deltas.duplicate(true),
		"tile_overrides": streamer.tile_overrides.duplicate(true),
		"cleared_trees": streamer.cleared_trees.duplicate(true),
		"built_doors": streamer.built_doors.duplicate(true),
		"placed_structures": streamer.placed_structures.duplicate(true),
		"dynamic_survivors": streamer.dynamic_survivors.duplicate(true),
		"ground_items": serialized_items,
		"next_item_seq": _next_item_seq,
		"player_inventory": player_inventory.duplicate(),
		"total_walked_mm": total_walked_mm,
		"zones": zones_mgr.to_dict() if zones_mgr != null else {},
	}


func load_state_dict(data: Dictionary, zones_mgr: ZoneManager = null, defer_reload: bool = false) -> void:
	player_pos = WorldPosition.from_dict(data.get("player_pos", {}))
	region_id = player_pos.region_id
	streamer.entity_deltas = Dictionary(data.get("entity_deltas", {})).duplicate(true)
	streamer.tile_overrides.clear()
	var raw_to := Dictionary(data.get("tile_overrides", {}))
	for cid_raw in raw_to.keys():
		var bucket_in := raw_to[cid_raw] as Dictionary
		var bucket_out: Dictionary = {}
		if bucket_in != null:
			for lk in bucket_in.keys():
				bucket_out[int(lk)] = int(bucket_in[lk])
		streamer.tile_overrides[String(cid_raw)] = bucket_out
	streamer.cleared_trees.clear()
	var raw_ct := Dictionary(data.get("cleared_trees", {}))
	for cid_raw in raw_ct.keys():
		var bucket_in := raw_ct[cid_raw] as Dictionary
		var bucket_out: Dictionary = {}
		if bucket_in != null:
			for lk in bucket_in.keys():
				bucket_out[int(lk)] = bool(bucket_in[lk])
		streamer.cleared_trees[String(cid_raw)] = bucket_out
	streamer.built_doors = Dictionary(data.get("built_doors", {})).duplicate(true)
	streamer.dynamic_survivors = Dictionary(data.get("dynamic_survivors", {})).duplicate(true)
	streamer.placed_structures.clear()
	streamer.chunk_structures.clear()
	var loaded_structs := Dictionary(data.get("placed_structures", {}))
	for tkey in loaded_structs.keys():
		var st := (loaded_structs[tkey] as Dictionary).duplicate(true)
		streamer.set_placed_structure(
			String(st.get("region_id", region_id)),
			int(st.get("tile_x", 0)),
			int(st.get("tile_y", 0)),
			int(st.get("floor_id", 0)),
			st
		)
	streamer.ground_items.clear()
	var loaded_items := Dictionary(data.get("ground_items", {}))
	for iid in loaded_items.keys():
		var item := (loaded_items[iid] as Dictionary).duplicate(true)
		if item.get("pos") is Dictionary:
			item["pos"] = WorldPosition.from_dict(item["pos"] as Dictionary)
		streamer.ground_items[iid] = item
	_next_item_seq = int(data.get("next_item_seq", 1))
	player_inventory.clear()
	for item in data.get("player_inventory", []):
		player_inventory.append(String(item))
	total_walked_mm = int(data.get("total_walked_mm", 0))
	if zones_mgr != null and data.has("zones") and data["zones"] is Dictionary and not (data["zones"] as Dictionary).is_empty():
		zones_mgr.from_dict(data["zones"] as Dictionary)
	var ck := player_pos.to_chunk_key()
	floating_origin = FloatingOrigin.new(ck.origin_east_mm(), ck.origin_north_mm())
	if defer_reload:
		streamer.force_unload_all()
		if streamer is AsyncChunkStreamer:
			(streamer as AsyncChunkStreamer).invalidate_generation()
	else:
		reload_chunks_from_disk_fixture()
