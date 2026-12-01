class_name ZoneManager
extends RefCounted
## Quản lý các vùng quét trên mặt đất (RimWorld-style Zones - Mốc 4 & Mốc 5):
## - STOCKPILE: Bãi tập kết vật phẩm (Gỗ, Sắt vụn, Thức ăn, Vũ khí) để Pawn khuân vác (Haul) về.
## - GROWING: Vùng đất trồng trọt lương thực (theo dõi 3 giai đoạn cây lớn).
## - HOME: Vùng căn cứ dùng để dọn dẹp/sửa chữa tự động và ghim chunk (Colony Anchor Pinning)
##   trong AsyncChunkStreamer khi camera lia đi xa.

enum ZoneType {
	NONE = 0,
	STOCKPILE = 1,
	GROWING = 2,
	HOME = 3,
	FORESTRY = 4,
}

const TILE_CAPACITY := 25
const CRATE_CAPACITY := 50

## Lưu vùng theo khóa "%s:%d:%d:%d" -> ZoneType
var tile_zones: Dictionary = {}
var tile_crops: Dictionary = {} # key -> {"tile": Vector2i, "floor_id": int, "planted": bool, "growth": float}
var stockpile_filters: Dictionary = {}
var reserved_stockpile_incoming: Dictionary = {}
var region_id: String = "asia_uit_sample"


func _init(p_region_id: String = "asia_uit_sample") -> void:
	region_id = p_region_id


static func make_tile_key(p_region: String, tile: Vector2i, floor_id: int = 0) -> String:
	return "%s:%d:%d:%d" % [p_region, tile.x, tile.y, floor_id]


func clear() -> void:
	tile_zones.clear()
	tile_crops.clear()
	stockpile_filters.clear()
	reserved_stockpile_incoming.clear()


func set_stockpile_filter(tile: Vector2i, allowed_types: Array, floor_id: int = 0) -> void:
	var key: String = make_tile_key(region_id, tile, floor_id)
	if allowed_types.is_empty():
		stockpile_filters.erase(key)
		return
	var map_f: Dictionary = {}
	for t_raw in allowed_types:
		map_f[String(t_raw)] = true
	stockpile_filters[key] = map_f


func set_stockpile_filter_rect(min_tile: Vector2i, max_tile: Vector2i, allowed_types: Array, floor_id: int = 0) -> void:
	var x0: int = mini(min_tile.x, max_tile.x)
	var x1: int = maxi(min_tile.x, max_tile.x)
	var y0: int = mini(min_tile.y, max_tile.y)
	var y1: int = maxi(min_tile.y, max_tile.y)
	for ty in range(y0, y1 + 1):
		for tx in range(x0, x1 + 1):
			set_stockpile_filter(Vector2i(tx, ty), allowed_types, floor_id)


func is_item_allowed_at_stockpile(tile: Vector2i, item_type: String, floor_id: int = 0) -> bool:
	var key: String = make_tile_key(region_id, tile, floor_id)
	if not stockpile_filters.has(key):
		return true
	var f: Dictionary = stockpile_filters[key] as Dictionary
	return f.is_empty() or bool(f.get(item_type, false))


func set_zone_tile(tile: Vector2i, zone_type: int, floor_id: int = 0) -> void:
	var key := make_tile_key(region_id, tile, floor_id)
	if zone_type == ZoneType.NONE:
		tile_zones.erase(key)
		tile_crops.erase(key)
	else:
		tile_zones[key] = {
			"tile": tile,
			"floor_id": floor_id,
			"zone_type": zone_type,
		}
		if zone_type != ZoneType.GROWING:
			tile_crops.erase(key)


func step_crops(dt: float) -> void:
	for key in tile_crops.keys():
		var crop := tile_crops[key] as Dictionary
		if bool(crop.get("planted", false)) and float(crop.get("growth", 0.0)) < 1.0:
			crop["growth"] = minf(1.0, float(crop["growth"]) + dt * 0.04)


func paint_rect(min_tile: Vector2i, max_tile: Vector2i, zone_type: int, floor_id: int = 0) -> int:
	var x0 := mini(min_tile.x, max_tile.x)
	var x1 := maxi(min_tile.x, max_tile.x)
	var y0 := mini(min_tile.y, max_tile.y)
	var y1 := maxi(min_tile.y, max_tile.y)
	var count := 0
	for ty in range(y0, y1 + 1):
		for tx in range(x0, x1 + 1):
			set_zone_tile(Vector2i(tx, ty), zone_type, floor_id)
			count += 1
	return count


func get_zone_at(tile: Vector2i, floor_id: int = 0) -> int:
	var entry := tile_zones.get(make_tile_key(region_id, tile, floor_id), {}) as Dictionary
	return int(entry.get("zone_type", ZoneType.NONE))


func get_tiles_of_type(zone_type: int, floor_id: int = 0) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for key in tile_zones.keys():
		var entry := tile_zones[key] as Dictionary
		if int(entry.get("zone_type", ZoneType.NONE)) == zone_type and int(entry.get("floor_id", 0)) == floor_id:
			result.append(entry["tile"] as Vector2i)
	return result


func _group_ground_items_by_tile(sim: WorldSimulation, floor_id: int = 0) -> Dictionary:
	var grouped: Dictionary = {}
	if sim == null or sim.streamer == null:
		return grouped
	for item_raw: Variant in sim.streamer.ground_items.values():
		var d := item_raw as Dictionary
		if int(d.get("floor_id", 0)) != floor_id:
			continue
		var t := Vector2i(int(d.get("tile_x", -999999)), int(d.get("tile_y", -999999)))
		if not grouped.has(t):
			grouped[t] = []
		(grouped[t] as Array).append(d)
	return grouped


func _get_tile_capacity_info_with_items(tile: Vector2i, sim: WorldSimulation, items_at_tile: Array, floor_id: int = 0) -> Dictionary:
	var key := make_tile_key(region_id, tile, floor_id)
	var is_stock := get_zone_at(tile, floor_id) == ZoneType.STOCKPILE
	var is_crate := false
	if sim != null and sim.streamer != null:
		var st := sim.streamer.get_placed_structure(region_id, tile.x, tile.y, floor_id)
		if String(st.get("id", "")) == "storage_crate":
			is_crate = true
	var cap := 0
	if is_crate:
		cap = CRATE_CAPACITY
	elif is_stock:
		cap = TILE_CAPACITY
	var used := 0
	var by_type: Dictionary = {}
	if sim != null and cap > 0:
		for it in items_at_tile:
			var it_dict := it as Dictionary
			var t := String(it_dict.get("item_type", ""))
			var c := int(it_dict.get("count", 0))
			used += c
			by_type[t] = int(by_type.get(t, 0)) + c
	var incoming := int(reserved_stockpile_incoming.get(key, 0))
	var free_space := maxi(0, cap - used - incoming)
	return {
		"capacity": cap,
		"used": used,
		"incoming": incoming,
		"free": free_space,
		"by_type": by_type,
		"is_stockpile": is_stock,
		"is_crate": is_crate
	}


func get_tile_capacity_info(tile: Vector2i, sim: WorldSimulation, floor_id: int = 0) -> Dictionary:
	var items_at_tile: Array = sim.get_ground_items_at_tile(tile, floor_id) if sim != null else []
	return _get_tile_capacity_info_with_items(tile, sim, items_at_tile, floor_id)


func get_tile_capacity_free(tile: Vector2i, sim: WorldSimulation, floor_id: int = 0) -> int:
	return int(get_tile_capacity_info(tile, sim, floor_id).get("free", 0))


func reserve_stockpile_space(tile: Vector2i, count: int, floor_id: int = 0) -> void:
	if count <= 0:
		return
	var key := make_tile_key(region_id, tile, floor_id)
	reserved_stockpile_incoming[key] = int(reserved_stockpile_incoming.get(key, 0)) + count


func release_stockpile_reservation(tile: Vector2i, count: int, floor_id: int = 0) -> void:
	if count <= 0:
		return
	var key := make_tile_key(region_id, tile, floor_id)
	var cur := int(reserved_stockpile_incoming.get(key, 0))
	var next_val := maxi(0, cur - count)
	if next_val == 0:
		reserved_stockpile_incoming.erase(key)
	else:
		reserved_stockpile_incoming[key] = next_val


func get_stockpile_capacity(sim: WorldSimulation, floor_id: int = 0) -> Dictionary:
	var total_cap := 0
	var total_used := 0
	var total_free := 0
	var by_type: Dictionary = {}
	var tile_count := 0
	var crate_count := 0
	var checked_tiles: Dictionary = {}
	var grouped_items := _group_ground_items_by_tile(sim, floor_id)

	for key in tile_zones.keys():
		var entry := tile_zones[key] as Dictionary
		if int(entry.get("zone_type", ZoneType.NONE)) == ZoneType.STOCKPILE and int(entry.get("floor_id", 0)) == floor_id:
			var t := entry["tile"] as Vector2i
			checked_tiles[t] = true
			var info := _get_tile_capacity_info_with_items(t, sim, grouped_items.get(t, []) as Array, floor_id)
			total_cap += int(info["capacity"])
			total_used += int(info["used"])
			total_free += int(info["free"])
			tile_count += 1
			var t_items: Dictionary = info["by_type"] as Dictionary
			for it_k in t_items.keys():
				by_type[it_k] = int(by_type.get(it_k, 0)) + int(t_items[it_k])

	if sim != null and sim.streamer != null:
		for st in sim.streamer.placed_structures.values():
			var st_dict := st as Dictionary
			if String(st_dict.get("id", "")) == "storage_crate" and int(st_dict.get("floor_id", 0)) == floor_id:
				var ct := Vector2i(int(st_dict["tile_x"]), int(st_dict["tile_y"]))
				if not checked_tiles.has(ct):
					checked_tiles[ct] = true
					var cinfo := _get_tile_capacity_info_with_items(ct, sim, grouped_items.get(ct, []) as Array, floor_id)
					total_cap += int(cinfo["capacity"])
					total_used += int(cinfo["used"])
					total_free += int(cinfo["free"])
					crate_count += 1
					var c_items: Dictionary = cinfo["by_type"] as Dictionary
					for cit_k in c_items.keys():
						by_type[cit_k] = int(by_type.get(cit_k, 0)) + int(c_items[cit_k])

	return {
		"capacity": total_cap,
		"used": total_used,
		"free": total_free,
		"by_type": by_type,
		"tile_count": tile_count,
		"crate_count": crate_count
	}


func find_nearest_stockpile_tile(
	origin_tile: Vector2i,
	sim: WorldSimulation,
	item_type: String = "",
	floor_id: int = 0
) -> Vector2i:
	var best_match := Vector2i(2147483647, 2147483647)
	var best_match_dist := 999999999
	var best_empty := Vector2i(2147483647, 2147483647)
	var best_empty_dist := 999999999
	var best_any := Vector2i(2147483647, 2147483647)
	var best_any_dist := 999999999

	var candidate_tiles: Array[Vector2i] = []
	var candidate_set: Dictionary = {}
	for key in tile_zones.keys():
		var entry := tile_zones[key] as Dictionary
		if int(entry.get("zone_type", ZoneType.NONE)) == ZoneType.STOCKPILE and int(entry.get("floor_id", 0)) == floor_id:
			var zt := entry["tile"] as Vector2i
			if sim != null and (absi(zt.x - origin_tile.x) > 256 or absi(zt.y - origin_tile.y) > 256):
				continue
			candidate_set[zt] = true
			candidate_tiles.append(zt)

	if sim != null and sim.streamer != null:
		for st in sim.streamer.placed_structures.values():
			var st_dict := st as Dictionary
			if String(st_dict.get("id", "")) == "storage_crate" and int(st_dict.get("floor_id", 0)) == floor_id:
				var ct := Vector2i(int(st_dict["tile_x"]), int(st_dict["tile_y"]))
				if absi(ct.x - origin_tile.x) > 256 or absi(ct.y - origin_tile.y) > 256:
					continue
				if not candidate_set.has(ct):
					candidate_set[ct] = true
					candidate_tiles.append(ct)

	var grouped_items := _group_ground_items_by_tile(sim, floor_id) if sim != null else {}

	for tile in candidate_tiles:
		if item_type != "" and not is_item_allowed_at_stockpile(tile, item_type, floor_id):
			continue
		var items_here: Array = grouped_items.get(tile, []) as Array
		var free_sp := int(_get_tile_capacity_info_with_items(tile, sim, items_here, floor_id).get("free", 0))
		if free_sp <= 0:
			continue
		if sim != null:
			var t := sim.streamer.get_tile_at(sim.region_id, tile.x, tile.y, floor_id)
			var st_here := sim.streamer.get_placed_structure(sim.region_id, tile.x, tile.y, floor_id)
			var is_crate := String(st_here.get("id", "")) == "storage_crate"
			if not is_crate and (t < 0 or ChunkData.is_blocking_tile(t) or sim.is_structure_blocking_tile(sim.region_id, tile.x, tile.y, floor_id)):
				continue
			var dist := absi(tile.x - origin_tile.x) + absi(tile.y - origin_tile.y)
			if dist < best_any_dist:
				best_any_dist = dist
				best_any = tile
			if items_here.is_empty():
				if dist < best_empty_dist:
					best_empty_dist = dist
					best_empty = tile
			elif item_type != "":
				for it in items_here:
					if String((it as Dictionary).get("item_type", "")) == item_type:
						if dist < best_match_dist:
							best_match_dist = dist
							best_match = tile
						break
		else:
			var dist := absi(tile.x - origin_tile.x) + absi(tile.y - origin_tile.y)
			if dist < best_any_dist:
				best_any_dist = dist
				best_any = tile
			if dist < best_empty_dist:
				best_empty_dist = dist
				best_empty = tile

	if best_match_dist < 999999999:
		return best_match
	if best_empty_dist < 999999999:
		return best_empty
	return best_any


func to_dict() -> Dictionary:
	var zones_data: Dictionary = {}
	for k in tile_zones.keys():
		var entry: Dictionary = tile_zones[k]
		var t: Vector2i = entry["tile"]
		zones_data[k] = {
			"x": t.x,
			"y": t.y,
			"floor_id": int(entry["floor_id"]),
			"zone_type": int(entry["zone_type"])
		}
	var crops_data: Dictionary = {}
	for k in tile_crops.keys():
		var c: Dictionary = tile_crops[k]
		var ct: Vector2i = c["tile"]
		crops_data[k] = {
			"x": ct.x,
			"y": ct.y,
			"floor_id": int(c["floor_id"]),
			"planted": bool(c.get("planted", false)),
			"growth": float(c.get("growth", 0.0))
		}
	return {
		"region_id": region_id,
		"tile_zones": zones_data,
		"tile_crops": crops_data,
		"stockpile_filters": stockpile_filters.duplicate(true),
		"reserved_stockpile_incoming": reserved_stockpile_incoming.duplicate(true),
	}


func from_dict(data: Dictionary) -> void:
	clear()
	region_id = String(data.get("region_id", region_id))
	var zd: Dictionary = Dictionary(data.get("tile_zones", {}))
	for k in zd.keys():
		var z: Dictionary = zd[k]
		tile_zones[k] = {
			"tile": Vector2i(int(z["x"]), int(z["y"])),
			"floor_id": int(z["floor_id"]),
			"zone_type": int(z["zone_type"])
		}
	var cd: Dictionary = Dictionary(data.get("tile_crops", {}))
	for k in cd.keys():
		var c: Dictionary = cd[k]
		tile_crops[k] = {
			"tile": Vector2i(int(c["x"]), int(c["y"])),
			"floor_id": int(c["floor_id"]),
			"planted": bool(c["planted"]),
			"growth": float(c["growth"])
		}
	stockpile_filters = Dictionary(data.get("stockpile_filters", {})).duplicate(true)
	var rsv: Dictionary = Dictionary(data.get("reserved_stockpile_incoming", {}))
	for rk in rsv.keys():
		reserved_stockpile_incoming[String(rk)] = int(rsv[rk])


## Trả về danh sách ChunkKey thuộc Home Zone / Stockpile / Growing để AsyncChunkStreamer
## luôn giữ nạp (Colony Anchor Pinning) ngay cả khi Camera RTS lia đi xa.
func get_anchored_chunk_keys() -> Array[ChunkKey]:
	var seen: Dictionary = {}
	var result: Array[ChunkKey] = []
	for key in tile_zones.keys():
		var entry := tile_zones[key] as Dictionary
		var tile := entry["tile"] as Vector2i
		var floor_id := int(entry["floor_id"])
		var cx := int(WorldPosition.floor_divmod(tile.x, WorldPosition.CHUNK_TILES)["q"])
		var cy := int(WorldPosition.floor_divmod(tile.y, WorldPosition.CHUNK_TILES)["q"])
		var ck := ChunkKey.new(region_id, cx, cy, floor_id)
		var cid := ck.to_id()
		if not seen.has(cid):
			seen[cid] = true
			result.append(ck)
	return result
