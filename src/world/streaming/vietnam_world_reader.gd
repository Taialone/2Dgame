extends RefCounted
## Global 1:1 landmass & on-demand OSM streamer:
## - Streams Natural Earth exact 64m coastal boundaries worldwide (global_land.bin / asia_land.bin).
## - Streams real-world OpenStreetMap streets, buildings, water & parks on-demand with local cache.
## - Preserves optional offline Vietnam OSM vectors when present, and procedural 1:1 fallback everywhere.

const Coordinates = preload("res://src/world/core/uit_coordinates.gd")
const OsmStreamer = preload("res://src/world/streaming/osm_on_demand_streamer.gd")

const INDEX := "res://data/packs/vietnam_vectors.idx"
const VECTORS := "res://data/packs/vietnam_vectors.bin"
const GLOBAL_LAND_BIN := "res://data/packs/global_land.bin"
const GLOBAL_META_JSON := "res://data/packs/global_metadata.json"
const ASIA_LAND_BIN := "res://data/packs/asia_land.bin"
const ASIA_META_JSON := "res://data/packs/asia_metadata.json"
const LAND_KIND := ChunkData.TileType
const ASIA_BLOCK_CHUNKS := 256
const SUB_BLOCK_CHUNKS := 16

var metadata: Dictionary = {}
var national_index: PackedByteArray
var extent: Rect2i
var osm_live := OsmStreamer.new()
var _active_land_bin: String = ""

var _bx_min: int = 0
var _by_min: int = 0
var _grid_w: int = 0
var _grid_h: int = 0
var _macro_country: PackedByteArray
var _macro_mask: PackedByteArray
var _playable_cells: PackedByteArray
var _playable_count: int = 0
var _coast_index: PackedByteArray
var _coast_count: int = 0

var _country_iso_by_id: Dictionary = {}
var _country_id_by_iso: Dictionary = {}
var _playable_by_country: Dictionary = {}
var _country_biome_by_id: Dictionary = {}
var _vn_country_id: int = -1
var _city_hubs_m: Array[Dictionary] = []

var _blocks: Dictionary = {}
var _blocks_mutex := Mutex.new()
var _vectors_load_mutex := Mutex.new()
var _coast_cache: Dictionary = {}
var _coast_mutex := Mutex.new()
var _coast_load_mutex := Mutex.new()


func _init() -> void:
	metadata["region_id"] = "vietnam"
	var meta_path := GLOBAL_META_JSON if FileAccess.file_exists(GLOBAL_META_JSON) else ASIA_META_JSON
	var meta_text := FileAccess.get_file_as_string(meta_path)
	if meta_text != "":
		var world_meta: Variant = JSON.parse_string(meta_text)
		if world_meta is Dictionary:
			for k: Variant in (world_meta as Dictionary).keys():
				metadata[k] = world_meta[k]

	for c_var: Variant in metadata.get("countries", []):
		if c_var is Dictionary:
			var c_dict := c_var as Dictionary
			var cid := int(c_dict.get("id", 0))
			var iso := String(c_dict.get("iso", ""))
			_country_iso_by_id[cid] = iso
			if iso != "":
				_country_id_by_iso[iso] = cid
			_country_biome_by_id[cid] = String(c_dict.get("biome", "temperate"))
			if iso == "VNM":
				_vn_country_id = cid

	for city_var: Variant in metadata.get("cities", []):
		if city_var is Array and (city_var as Array).size() >= 5:
			var arr := city_var as Array
			var wpos := Coordinates._project_wgs84_to_world(float(arr[0]), float(arr[1]), metadata)
			if wpos != null:
				_city_hubs_m.append({
					"x_m": float(wpos.east_mm) / 1000.0,
					"y_m": float(wpos.north_mm) / 1000.0,
					"name": String(arr[2]),
					"iso": String(arr[3]),
					"tier": int(arr[4]),
				})

	if FileAccess.file_exists(INDEX):
		national_index = FileAccess.get_file_as_bytes(INDEX)
	_active_land_bin = GLOBAL_LAND_BIN if FileAccess.file_exists(GLOBAL_LAND_BIN) else ASIA_LAND_BIN
	_load_asia_land_bin()


func close() -> void:
	pass


func _load_asia_land_bin() -> void:
	var f := FileAccess.open(_active_land_bin, FileAccess.READ)
	if f == null:
		push_error("Missing " + _active_land_bin)
		return
	var header := f.get_buffer(44)
	if header.size() < 44:
		push_error("Invalid header in " + ASIA_LAND_BIN)
		return
	_bx_min = header.decode_s32(8)
	_by_min = header.decode_s32(12)
	_grid_w = header.decode_s32(16)
	_grid_h = header.decode_s32(20)
	_coast_count = header.decode_u32(24)
	_playable_count = header.decode_u32(28)
	var len_country := header.decode_u32(32)
	var len_mask := header.decode_u32(36)
	var len_play := header.decode_u32(40)

	var raw_count := _grid_w * _grid_h
	_macro_country = f.get_buffer(len_country).decompress(raw_count, FileAccess.COMPRESSION_DEFLATE)
	_macro_mask = f.get_buffer(len_mask).decompress(raw_count, FileAccess.COMPRESSION_DEFLATE)
	_playable_cells = f.get_buffer(len_play).decompress(_playable_count * 4, FileAccess.COMPRESSION_DEFLATE)
	_coast_index = f.get_buffer(_coast_count * 20)
	extent = Rect2i(_bx_min * 16384, _by_min * 16384, _grid_w * 16384, _grid_h * 16384)
	_playable_by_country.clear()
	if not _macro_country.is_empty():
		for i in _playable_count:
			var p := i * 4
			var gx := _playable_cells.decode_s16(p)
			var gy := _playable_cells.decode_s16(p + 2)
			if gx >= 0 and gy >= 0 and gx < _grid_w and gy < _grid_h:
				var mcid := _macro_country[gy * _grid_w + gx]
				if not _playable_by_country.has(mcid):
					_playable_by_country[mcid] = []
				(_playable_by_country[mcid] as Array).append(Vector2i(_bx_min + gx, _by_min + gy))


func get_country_id_at_chunk(cx: int, cy: int) -> int:
	var gx := (cx >> 8) - _bx_min
	var gy := (cy >> 8) - _by_min
	if gx < 0 or gy < 0 or gx >= _grid_w or gy >= _grid_h or _macro_country.is_empty():
		return 0
	return _macro_country[gy * _grid_w + gx]


func get_country_iso_at_chunk(cx: int, cy: int) -> String:
	return String(_country_iso_by_id.get(get_country_id_at_chunk(cx, cy), ""))


func is_land_chunk(cx: int, cy: int) -> bool:
	var bx := cx >> 8
	var by := cy >> 8
	var gx := bx - _bx_min
	var gy := by - _by_min
	if gx < 0 or gy < 0 or gx >= _grid_w or gy >= _grid_h or _macro_mask.is_empty():
		return false
	var m := _macro_mask[gy * _grid_w + gx]
	if m == 0:
		return false
	if m == 1:
		return true
	var mask := _get_coast_mask(bx, by)
	if mask.is_empty():
		return false
	return (mask[(cy & 255) * 32 + ((cx & 255) >> 3)] & (128 >> (cx & 7))) != 0


func _get_coast_mask(bx: int, by: int) -> PackedByteArray:
	var key := Vector2i(bx, by)
	_coast_mutex.lock()
	if _coast_cache.has(key):
		var hit: PackedByteArray = _coast_cache[key]
		_coast_mutex.unlock()
		return hit
	_coast_mutex.unlock()

	_coast_load_mutex.lock()
	_coast_mutex.lock()
	if _coast_cache.has(key):
		var hit2: PackedByteArray = _coast_cache[key]
		_coast_mutex.unlock()
		_coast_load_mutex.unlock()
		return hit2
	_coast_mutex.unlock()

	var loaded := _read_coast_mask_from_bin(bx, by)
	_coast_mutex.lock()
	if _coast_cache.size() >= 128:
		_coast_cache.erase(_coast_cache.keys()[0])
	_coast_cache[key] = loaded
	_coast_mutex.unlock()
	_coast_load_mutex.unlock()
	return loaded


func _read_coast_mask_from_bin(bx: int, by: int) -> PackedByteArray:
	var left := 0
	var right := _coast_count
	while left < right:
		var mid := (left + right) >> 1
		var p := mid * 20
		var ix := _coast_index.decode_s32(p)
		var iy := _coast_index.decode_s32(p + 4)
		if ix < bx or (ix == bx and iy < by):
			left = mid + 1
		elif ix != bx or iy != by:
			right = mid
		else:
			var off := _coast_index.decode_u64(p + 8)
			var clen := _coast_index.decode_u32(p + 16)
			var f := FileAccess.open(_active_land_bin, FileAccess.READ)
			if f == null:
				return PackedByteArray()
			f.seek(off)
			return f.get_buffer(clen).decompress(8192, FileAccess.COMPRESSION_DEFLATE)
	return PackedByteArray()


func spawn_in_major_city(rng: RandomNumberGenerator, decorate: bool, country_iso: String = "VNM") -> WorldPosition:
	var preferred_names := ["ho chi minh", "ha noi", "hanoi", "da nang", "hai phong", "can tho"]
	var major_hubs: Array[Dictionary] = []
	var fallback_hubs: Array[Dictionary] = []
	for hub: Dictionary in _city_hubs_m:
		if country_iso != "" and String(hub.get("iso", "")) != country_iso:
			continue
		fallback_hubs.append(hub)
		var lname := String(hub.get("name", "")).to_lower()
		for p_kw: String in preferred_names:
			if lname.contains(p_kw):
				major_hubs.append(hub)
				break
	var candidates := major_hubs if not major_hubs.is_empty() else fallback_hubs
	if not candidates.is_empty():
		var start_idx := rng.randi_range(0, candidates.size() - 1)
		for ci in candidates.size():
			var hub: Dictionary = candidates[(start_idx + ci) % candidates.size()]
			var base_cx := floori(float(hub["x_m"])) >> 6
			var base_cy := floori(float(hub["y_m"])) >> 6
			for off: Vector2i in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var cx := base_cx + off.x
				var cy := base_cy + off.y
				if not is_land_chunk(cx, cy):
					continue
				var hchunk := read_chunk(ChunkKey.new("vietnam", cx, cy, 0))
				if decorate:
					ProceduralHouseGenerator.decorate_chunk(hchunk)
				for ry in range(8, 56, 2):
					for rx in range(8, 56, 2):
						var ht := hchunk.get_tile(rx, ry)
						if ht in [LAND_KIND.ROAD, LAND_KIND.GRASS, LAND_KIND.BRIDGE]:
							return WorldPosition.new("vietnam", (cx * 64 + rx) * 1000 + 500, (cy * 64 + ry) * 1000 + 500, 0)
	return random_spawn(rng, decorate, country_iso)


func random_spawn(rng: RandomNumberGenerator, decorate: bool, country_iso: String = "") -> WorldPosition:
	if _playable_count <= 0:
		return WorldPosition.new("vietnam", 1005500, 1275500, 0)
	var target_cid: int = int(_country_id_by_iso.get(country_iso, -1)) if country_iso != "" else -1
	var pool: Array = _playable_by_country.get(target_cid, []) as Array if target_cid > 0 else []
	var max_attempts := 320 if target_cid > 0 else 160
	for _attempt in max_attempts:
		var bx := 0
		var by := 0
		if not pool.is_empty():
			var cell := pool[rng.randi_range(0, pool.size() - 1)] as Vector2i
			bx = cell.x
			by = cell.y
		else:
			var idx := rng.randi_range(0, _playable_count - 1)
			var p := idx * 4
			bx = _bx_min + _playable_cells.decode_s16(p)
			by = _by_min + _playable_cells.decode_s16(p + 2)
		var cx := (bx << 8) + rng.randi_range(0, 255)
		var cy := (by << 8) + rng.randi_range(0, 255)
		if target_cid > 0 and get_country_id_at_chunk(cx, cy) != target_cid:
			continue
		if not is_land_chunk(cx, cy) or not is_land_chunk(cx + 1, cy) or not is_land_chunk(cx - 1, cy) or not is_land_chunk(cx, cy + 1) or not is_land_chunk(cx, cy - 1):
			continue
		var lx := rng.randi_range(4, 59)
		var ly := rng.randi_range(4, 59)
		var chunk := read_chunk(ChunkKey.new("vietnam", cx, cy, 0))
		if decorate:
			ProceduralHouseGenerator.decorate_chunk(chunk)
		var t := chunk.get_tile(lx, ly)
		if t in [LAND_KIND.GRASS, LAND_KIND.ROAD, LAND_KIND.BRIDGE]:
			return WorldPosition.new("vietnam", (cx * 64 + lx) * 1000 + 500, (cy * 64 + ly) * 1000 + 500, 0)
	if country_iso != "":
		for hub: Dictionary in _city_hubs_m:
			if String(hub.get("iso", "")) == country_iso:
				var hx := floori(float(hub["x_m"]))
				var hy := floori(float(hub["y_m"]))
				var hchunk := read_chunk(ChunkKey.new("vietnam", hx >> 6, hy >> 6, 0))
				for ry in range(4, 60):
					for rx in range(4, 60):
						var ht := hchunk.get_tile(rx, ry)
						if ht in [LAND_KIND.GRASS, LAND_KIND.ROAD, LAND_KIND.BRIDGE]:
							return WorldPosition.new("vietnam", ((hx >> 6) * 64 + rx) * 1000 + 500, ((hy >> 6) * 64 + ry) * 1000 + 500, 0)
	return WorldPosition.new("vietnam", 1005500, 1275500, 0)


func read_chunk(key: ChunkKey) -> ChunkData:
	if not is_land_chunk(key.cx, key.cy):
		var outside := ChunkData.new(key, LAND_KIND.WATER)
		outside.source_id = "global:outside"
		return outside

	var live_chunk := osm_live.get_chunk_if_ready(key, metadata)
	if live_chunk != null:
		return live_chunk

	var cid := get_country_id_at_chunk(key.cx, key.cy)
	if cid == _vn_country_id and _vn_country_id > 0 and not national_index.is_empty():
		return _read_vietnam_osm_chunk(key)
	return _generate_asia_proc_chunk(key, cid)


func _asia_m_to_utm48_rel(ax: float, ay: float) -> Vector2:
	var origin_lon := float(metadata.get("origin_lon", Coordinates.DEFAULT_ASIA_ORIGIN_LON))
	var merc_r := float(metadata.get("merc_r", Coordinates.DEFAULT_ASIA_MERC_R))
	var origin_my := float(metadata.get("origin_merc_y", Coordinates.DEFAULT_ASIA_ORIGIN_MERC_Y))
	var lon := origin_lon + rad_to_deg(ax / merc_r)
	var lat := rad_to_deg(2.0 * atan(exp(origin_my + ay / merc_r)) - PI * 0.5)
	return Coordinates.wgs84_to_utm48_rel(
		lat, lon,
		float(metadata.get("utm48_origin_easting", 695424.0)),
		float(metadata.get("utm48_origin_northing", 1201152.0))
	)


func _read_vietnam_osm_chunk(key: ChunkKey) -> ChunkData:
	var chunk := ChunkData.new(key)
	chunk.source_id = "vn:osm:%d:%d" % [key.cx, key.cy]
	var x0 := float(key.cx * 64)
	var y0 := float(key.cy * 64)
	var ua := _asia_m_to_utm48_rel(x0, y0)
	var ub := _asia_m_to_utm48_rel(x0 + 64.0, y0)
	var uc := _asia_m_to_utm48_rel(x0, y0 + 64.0)
	var ud := ub + uc - ua
	var d1 := ub - ua
	var d2 := uc - ua
	var det := d1.x * d2.y - d1.y * d2.x
	if absf(det) < 1e-6:
		return chunk
	var inv_det := 1.0 / det

	var ux_min := minf(minf(ua.x, ub.x), minf(uc.x, ud.x)) - 2.0
	var ux_max := maxf(maxf(ua.x, ub.x), maxf(uc.x, ud.x)) + 2.0
	var uy_min := minf(minf(ua.y, ub.y), minf(uc.y, ud.y)) - 2.0
	var uy_max := maxf(maxf(ua.y, ub.y), maxf(uc.y, ud.y)) + 2.0

	var bx0 := floori(ux_min / 1024.0)
	var bx1 := floori(ux_max / 1024.0)
	var by0 := floori(uy_min / 1024.0)
	var by1 := floori(uy_max / 1024.0)

	var draw_layers := [[], [], [], [], []]
	for uby in range(by0, by1 + 1):
		for ubx in range(bx0, bx1 + 1):
			var block := _get_vectors(Vector2i(ubx, uby))
			if block.is_empty():
				continue
			var lookup: Dictionary = block.get("chunks", {})
			var data: PackedByteArray = block["data"]
			var sx0 := maxi(0, (floori(ux_min) >> 6) - ubx * 16)
			var sx1 := mini(15, (floori(ux_max) >> 6) - ubx * 16)
			var sy0 := maxi(0, (floori(uy_min) >> 6) - uby * 16)
			var sy1 := mini(15, (floori(uy_max) >> 6) - uby * 16)
			var seen: Dictionary = {}
			for ucy in range(sy0, sy1 + 1):
				for ucx in range(sx0, sx1 + 1):
					var local := ucy * 16 + ucx
					if not lookup.has(local):
						continue
					for offset: int in lookup[local]:
						if seen.has(offset):
							continue
						seen[offset] = true
						var l_idx := 2
						match data[offset]:
							5: l_idx = 0
							2: l_idx = 1
							1: l_idx = 2
							4: l_idx = 3
							3: l_idx = 4
						draw_layers[l_idx].append({"data": data, "offset": offset})

	var asia_origin := Vector2i(key.cx * 64, key.cy * 64)
	var road_buffer := PackedByteArray()
	for l_idx in draw_layers.size():
		if l_idx == 3 and not (draw_layers[3] as Array).is_empty():
			road_buffer = OsmStreamer.build_road_buffer_mask(chunk)
		for item: Dictionary in draw_layers[l_idx]:
			_rasterize_affine(chunk, asia_origin, item["data"] as PackedByteArray, int(item["offset"]), ua, d1, d2, inv_det, road_buffer)
	return chunk


func _generate_asia_proc_chunk(key: ChunkKey, cid: int) -> ChunkData:
	var iso := String(_country_iso_by_id.get(cid, "ASIA"))
	var _biome := String(_country_biome_by_id.get(cid, "temperate"))
	var cx := key.cx
	var cy := key.cy
	var mx := float(cx * 64 + 32)
	var my := float(cy * 64 + 32)

	var density := "wild"
	for hub: Dictionary in _city_hubs_m:
		var dx := mx - float(hub["x_m"])
		var dy := my - float(hub["y_m"])
		var d2 := dx * dx + dy * dy
		var tier := int(hub["tier"])
		var urban_r := 20000.0 if tier == 1 else 11000.0
		var town_r := 38000.0 if tier == 1 else 22000.0
		if d2 <= urban_r * urban_r:
			density = "urban"
			break
		elif d2 <= town_r * town_r:
			density = "town"

	if density == "wild":
		# Deterministic regional towns across Asia
		var rx := cx >> 3
		var ry := cy >> 3
		var rh := ((rx * 374761393 + ry * 668265263 + cid * 1442695041) & 0x7FFFFFFF)
		if (rh % 100) < 9:
			density = "town"

	var chunk := ChunkData.new(key)
	chunk.source_id = "asia:proc:%s:%s:%d:%d" % [iso, density, cx, cy]

	if density == "urban":
		if posmod(cx, 2) == 0:
			for ly in ChunkData.SIZE:
				for lx in range(28, 36):
					chunk.set_tile(lx, ly, LAND_KIND.ROAD)
		if posmod(cy, 2) == 0:
			for ly in range(28, 36):
				for lx in ChunkData.SIZE:
					chunk.set_tile(lx, ly, LAND_KIND.ROAD)
	elif density == "town":
		if posmod(cx, 3) == 0:
			for ly in ChunkData.SIZE:
				for lx in range(29, 35):
					chunk.set_tile(lx, ly, LAND_KIND.ROAD)
		if posmod(cy, 3) == 0:
			for ly in range(29, 35):
				for lx in ChunkData.SIZE:
					chunk.set_tile(lx, ly, LAND_KIND.ROAD)
	else:
		# Trans-Asian highway network & biome trees
		if posmod(cx, 20) == 0:
			for ly in ChunkData.SIZE:
				for lx in range(29, 35):
					chunk.set_tile(lx, ly, LAND_KIND.ROAD)
		if posmod(cy, 20) == 0:
			for ly in range(29, 35):
				for lx in ChunkData.SIZE:
					chunk.set_tile(lx, ly, LAND_KIND.ROAD)

	return chunk


func _get_vectors(cell: Vector2i) -> Dictionary:
	_blocks_mutex.lock()
	if _blocks.has(cell):
		var hit: Dictionary = _blocks[cell]
		_blocks_mutex.unlock()
		return hit
	_blocks_mutex.unlock()

	_vectors_load_mutex.lock()
	_blocks_mutex.lock()
	if _blocks.has(cell):
		var hit2: Dictionary = _blocks[cell]
		_blocks_mutex.unlock()
		_vectors_load_mutex.unlock()
		return hit2
	_blocks_mutex.unlock()

	var block := _load_vectors(cell)
	_blocks_mutex.lock()
	if _blocks.size() >= 32:
		_blocks.erase(_blocks.keys()[0])
	_blocks[cell] = block
	_blocks_mutex.unlock()
	_vectors_load_mutex.unlock()
	return block


func _load_vectors(cell: Vector2i) -> Dictionary:
	var left := 0
	@warning_ignore("integer_division")
	var right := national_index.size() / 24
	while left < right:
		var mid := (left + right) >> 1
		var p := mid * 24
		var x := national_index.decode_s32(p)
		var y := national_index.decode_s32(p + 4)
		if x < cell.x or (x == cell.x and y < cell.y):
			left = mid + 1
		elif x != cell.x or y != cell.y:
			right = mid
		else:
			var file := FileAccess.open(VECTORS, FileAccess.READ)
			if file == null:
				return {}
			file.seek(national_index.decode_u64(p + 8))
			var raw := file.get_buffer(national_index.decode_u32(p + 16)).decompress(national_index.decode_u32(p + 20), FileAccess.COMPRESSION_DEFLATE)
			var chunks := {}
			var layers := [[], [], [], [], []]
			var offset := 0
			while offset < raw.size():
				match raw[offset]:
					5: layers[0].append(offset)
					2: layers[1].append(offset)
					1: layers[2].append(offset)
					4: layers[3].append(offset)
					3: layers[4].append(offset)
				offset += 32 + raw.decode_u32(offset + 4) * 8
			var offsets: Array = []
			for layer: Array in layers:
				offsets.append_array(layer)
			for feature_offset: int in offsets:
				offset = feature_offset
				var xmin := maxi(0, (raw.decode_s32(offset + 16) >> 6) - cell.x * 16)
				var ymin := maxi(0, (raw.decode_s32(offset + 20) >> 6) - cell.y * 16)
				var xmax := mini(15, (raw.decode_s32(offset + 24) >> 6) - cell.x * 16)
				var ymax := mini(15, (raw.decode_s32(offset + 28) >> 6) - cell.y * 16)
				for cy in range(ymin, ymax + 1):
					for cx in range(xmin, xmax + 1):
						var id := cy * 16 + cx
						if not chunks.has(id):
							chunks[id] = []
						chunks[id].append(offset)
			return {"data": raw, "chunks": chunks}
	return {}


func _utm_pt_to_local(ux: float, uy: float, ua: Vector2, d1: Vector2, d2: Vector2, inv_det: float) -> Vector2:
	var vx := ux - ua.x
	var vy := uy - ua.y
	return Vector2(
		64.0 * (vx * d2.y - vy * d2.x) * inv_det,
		64.0 * (d1.x * vy - d1.y * vx) * inv_det
	)


func _rasterize_affine(
	chunk: ChunkData,
	asia_origin: Vector2i,
	raw: PackedByteArray,
	offset: int,
	ua: Vector2,
	d1: Vector2,
	d2: Vector2,
	inv_det: float,
	road_buffer: PackedByteArray = PackedByteArray()
) -> void:
	var kind := raw[offset]
	var radius := maxf(0.72, raw[offset + 1] * 0.5)
	if kind == 1 or kind == 3:
		radius = maxf(2.2, float(raw[offset + 1]) * 0.85)
	var n := raw.decode_u32(offset + 4)
	var coords := PackedVector2Array()
	coords.resize(n)
	for i in n:
		var p := offset + 32 + i * 8
		coords[i] = _utm_pt_to_local(float(raw.decode_s32(p)), float(raw.decode_s32(p + 4)), ua, d1, d2, inv_det)
	if kind == 5:
		_fill_polygon(chunk, coords, LAND_KIND.WATER)
		return
	if kind == 4:
		var local_pts: Array[Vector2] = []
		local_pts.resize(coords.size())
		for i in coords.size():
			local_pts[i] = coords[i]
		var eid := "way/%d" % raw.decode_s64(offset + 8)
		OsmStreamer.rasterize_massed_building_local(chunk, asia_origin.x, asia_origin.y, local_pts, eid, {}, road_buffer)
		return
	var tile := LAND_KIND.BRIDGE if kind == 3 else (LAND_KIND.WATER if kind == 2 else LAND_KIND.ROAD)
	for i in range(1, n):
		_stroke(chunk, coords[i - 1], coords[i], radius, tile)


func _stroke(chunk: ChunkData, a: Vector2, b: Vector2, radius: float, tile: int) -> void:
	var low := Vector2i((a.min(b) - Vector2.ONE * radius).floor()).max(Vector2i.ZERO)
	var high := Vector2i((a.max(b) + Vector2.ONE * radius).ceil()).min(Vector2i(64, 64))
	var edge := b - a
	var length2 := edge.length_squared()
	if length2 == 0:
		return
	for y in range(low.y, high.y):
		for x in range(low.x, high.x):
			var v := Vector2(x + 0.5, y + 0.5) - a
			var d := v - edge * clampf(v.dot(edge) / length2, 0, 1)
			if d.length_squared() <= radius * radius:
				if chunk.tiles[y * 64 + x] != LAND_KIND.BRIDGE or tile == LAND_KIND.BRIDGE:
					chunk.tiles[y * 64 + x] = tile


func _fill_polygon(chunk: ChunkData, points: PackedVector2Array, tile: int) -> void:
	for y in 64:
		var line := y + 0.5
		var intersections := PackedFloat32Array()
		for i in range(1, points.size()):
			var a := points[i - 1]
			var b := points[i]
			if (a.y > line) != (b.y > line):
				intersections.append(a.x + (line - a.y) * (b.x - a.x) / (b.y - a.y))
		intersections.sort()
		for j in range(1, intersections.size(), 2):
			for x in range(maxi(0, ceili(intersections[j - 1] - 0.5)), mini(64, ceili(intersections[j] - 0.5))):
				if chunk.tiles[y * 64 + x] != LAND_KIND.BRIDGE:
					chunk.tiles[y * 64 + x] = tile
