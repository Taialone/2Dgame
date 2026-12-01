class_name OsmOnDemandStreamer
extends RefCounted

const Coordinates = preload("res://src/world/core/uit_coordinates.gd")
const HouseGen = preload("res://src/world/gameplay/procedural_house_generator.gd")
const LAND_KIND := ChunkData.TileType

const BLOCK_CHUNKS := 8
const BLOCK_SIZE_M := BLOCK_CHUNKS * 64  # 512m x 512m per Overpass block
const MASS_STEP := 4
const CACHE_DIR := "user://osm_cache"
const OVERPASS_URL := "https://overpass-api.de/api/interpreter"
const MIN_REQUEST_INTERVAL_SEC := 1.25
const MAX_QUEUE_SIZE := 24
const OUTDOOR_AMENITIES := [
	"parking", "bicycle_parking", "motorcycle_parking", "marketplace",
	"playground", "pitch", "park", "garden", "grave_yard", "bench", "waste_basket",
]

var enabled := true
var _mutex := Mutex.new()
var _disk_mutex := Mutex.new()
var _block_data: Dictionary = {}      # Vector2i -> Dictionary {"elements": Array, "empty": bool}
var _queued_blocks: Array[Vector2i] = []
var _queued_set: Dictionary = {}      # Vector2i -> true
var _failed_blocks: Dictionary = {}   # Vector2i -> true

var _http: HTTPRequest = null
var _active_block := Vector2i(999999, 999999)
var _request_in_flight := false
var _last_request_msec := 0
var _completed_blocks: Array[Vector2i] = []


static func block_key_for_chunk(cx: int, cy: int) -> Vector2i:
	return Vector2i(floori(float(cx) / float(BLOCK_CHUNKS)), floori(float(cy) / float(BLOCK_CHUNKS)))


func clear_runtime_state() -> void:
	_mutex.lock()
	_block_data.clear()
	_queued_blocks.clear()
	_queued_set.clear()
	_failed_blocks.clear()
	_completed_blocks.clear()
	_mutex.unlock()


func get_cached_block_count() -> int:
	_mutex.lock()
	var n := _block_data.size()
	_mutex.unlock()
	return n


func get_queued_count() -> int:
	_mutex.lock()
	var n := _queued_blocks.size() + (1 if _request_in_flight else 0)
	_mutex.unlock()
	return n


func _cache_path(bkey: Vector2i) -> String:
	return "%s/%d_%d.json" % [CACHE_DIR, bkey.x, bkey.y]


func _load_block_from_disk(bkey: Vector2i) -> Dictionary:
	var path := _cache_path(bkey)
	if not FileAccess.file_exists(path):
		return {}
	var txt := FileAccess.get_file_as_string(path)
	if txt.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(txt)
	if parsed is Dictionary:
		return parsed as Dictionary
	return {}


func _save_block_to_disk(bkey: Vector2i, data: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(CACHE_DIR)
	var f := FileAccess.open(_cache_path(bkey), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data))


func get_chunk_if_ready(key: ChunkKey, _metadata: Dictionary) -> ChunkData:
	var bkey := block_key_for_chunk(key.cx, key.cy)
	var bdata: Dictionary = {}

	_mutex.lock()
	if _block_data.has(bkey):
		bdata = _block_data[bkey]
	_mutex.unlock()

	if bdata.is_empty():
		_disk_mutex.lock()
		_mutex.lock()
		if _block_data.has(bkey):
			bdata = _block_data[bkey]
		_mutex.unlock()
		if bdata.is_empty():
			var disk_data := _load_block_from_disk(bkey)
			if not disk_data.is_empty():
				_mutex.lock()
				_block_data[bkey] = disk_data
				_mutex.unlock()
				bdata = disk_data
		_disk_mutex.unlock()
		if bdata.is_empty():
			if enabled:
				_mutex.lock()
				if not _queued_set.has(bkey) and not _failed_blocks.has(bkey) and _queued_blocks.size() < MAX_QUEUE_SIZE:
					_queued_set[bkey] = true
					_queued_blocks.append(bkey)
				_mutex.unlock()
			return null

	var elems: Array = bdata.get("elements", [])
	if elems.is_empty():
		return null
	return rasterize_osm_chunk(key, elems)


func step_network(host_node: Node, camera_cx: int, camera_cy: int, metadata: Dictionary) -> Array[Vector2i]:
	var ready_out: Array[Vector2i] = []
	_mutex.lock()
	if not _completed_blocks.is_empty():
		ready_out = _completed_blocks.duplicate()
		_completed_blocks.clear()
	_mutex.unlock()

	if not enabled or host_node == null or _request_in_flight:
		return ready_out

	var now := Time.get_ticks_msec()
	if now - _last_request_msec < int(MIN_REQUEST_INTERVAL_SEC * 1000.0):
		return ready_out

	var cam_bkey := block_key_for_chunk(camera_cx, camera_cy)
	var next_bkey := Vector2i(999999, 999999)
	_mutex.lock()
	if not _queued_blocks.is_empty():
		var best_idx := 0
		var best_d2 := 1e18
		for i in _queued_blocks.size():
			var bk := _queued_blocks[i]
			var dx := float(bk.x - cam_bkey.x)
			var dy := float(bk.y - cam_bkey.y)
			var d2 := dx * dx + dy * dy
			if d2 < best_d2:
				best_d2 = d2
				best_idx = i
		next_bkey = _queued_blocks[best_idx]
		_queued_blocks.remove_at(best_idx)
		_queued_set.erase(next_bkey)
	_mutex.unlock()

	if next_bkey.x == 999999:
		return ready_out

	if _http == null or not is_instance_valid(_http):
		_http = HTTPRequest.new()
		_http.name = "OsmOverpassHttp"
		_http.timeout = 12.0
		host_node.add_child(_http)
		_http.request_completed.connect(_on_request_completed.bind(metadata))

	var min_x := float(next_bkey.x * BLOCK_SIZE_M)
	var min_y := float(next_bkey.y * BLOCK_SIZE_M)
	var max_x := min_x + float(BLOCK_SIZE_M)
	var max_y := min_y + float(BLOCK_SIZE_M)
	var sw := _world_m_to_latlon(min_x, min_y, metadata)
	var ne := _world_m_to_latlon(max_x, max_y, metadata)
	var s := minf(sw.x, ne.x)
	var n := maxf(sw.x, ne.x)
	var w := minf(sw.y, ne.y)
	var e := maxf(sw.y, ne.y)

	var query := "[out:json][timeout:10];(way[\"highway\"](%.6f,%.6f,%.6f,%.6f);way[\"building\"](%.6f,%.6f,%.6f,%.6f);way[\"amenity\"~\"hospital|clinic|pharmacy|doctors|fuel|car_repair|police|fire_station|school|university|college|library|restaurant|cafe\"](%.6f,%.6f,%.6f,%.6f);way[\"shop\"](%.6f,%.6f,%.6f,%.6f);way[\"waterway\"](%.6f,%.6f,%.6f,%.6f);way[\"natural\"~\"water|wood|tree_row\"](%.6f,%.6f,%.6f,%.6f);way[\"landuse\"~\"forest|grass|park\"](%.6f,%.6f,%.6f,%.6f);way[\"leisure\"~\"park|garden\"](%.6f,%.6f,%.6f,%.6f););out geom;" % [
		s, w, n, e,
		s, w, n, e,
		s, w, n, e,
		s, w, n, e,
		s, w, n, e,
		s, w, n, e,
		s, w, n, e,
		s, w, n, e,
	]
	_active_block = next_bkey
	_request_in_flight = true
	_last_request_msec = now
	var err := _http.request(
		OVERPASS_URL,
		["Content-Type: application/x-www-form-urlencoded", "User-Agent: OpenWorldSurvivalGodot/1.0"],
		HTTPClient.METHOD_POST,
		"data=" + query.uri_encode()
	)
	if err != OK:
		_request_in_flight = false
		_mutex.lock()
		_failed_blocks[next_bkey] = true
		_mutex.unlock()
	return ready_out


func _on_request_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray, metadata: Dictionary) -> void:
	var bkey := _active_block
	_request_in_flight = false
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		_mutex.lock()
		_failed_blocks[bkey] = true
		_mutex.unlock()
		return
	var text := body.get_string_from_utf8()
	var compact := parse_overpass_json(text, metadata)
	if compact.is_empty():
		compact = {"elements": [], "empty": true}
	_save_block_to_disk(bkey, compact)
	_mutex.lock()
	_block_data[bkey] = compact
	if not (compact.get("elements", []) as Array).is_empty():
		_completed_blocks.append(bkey)
	_mutex.unlock()


static func _world_m_to_latlon(mx: float, my: float, metadata: Dictionary) -> Vector2:
	var origin_lon := float(metadata.get("origin_lon", Coordinates.DEFAULT_ASIA_ORIGIN_LON))
	var merc_r := float(metadata.get("merc_r", Coordinates.DEFAULT_ASIA_MERC_R))
	var origin_my := float(metadata.get("origin_merc_y", Coordinates.DEFAULT_ASIA_ORIGIN_MERC_Y))
	var lon := origin_lon + rad_to_deg(mx / merc_r)
	var lat := rad_to_deg(2.0 * atan(exp(origin_my + my / merc_r)) - PI * 0.5)
	return Vector2(lat, lon)


static func classify_poi_role(tags: Dictionary) -> String:
	var amenity := String(tags.get("amenity", "")).to_lower()
	var building := String(tags.get("building", "")).to_lower()
	var shop := String(tags.get("shop", "")).to_lower()
	if amenity in ["hospital", "clinic", "pharmacy", "doctors"] or building in ["hospital", "clinic", "pharmacy", "doctors"]:
		return "medical"
	if shop != "" or amenity in ["marketplace", "supermarket", "restaurant", "cafe", "fast_food"] or building in ["retail", "supermarket", "commercial"]:
		return "market"
	if amenity in ["fuel", "gas_station", "car_repair", "garage"] or building in ["industrial", "warehouse", "garages", "garage", "service"]:
		return "industrial"
	if amenity in ["university", "college", "school", "library", "research_institute"] or building in ["university", "school", "college", "library"]:
		return "education"
	if amenity in ["police", "fire_station"] or building in ["military", "barracks", "government", "police"]:
		return "security"
	return "residential"


static func _is_closed_way(pts: Array) -> bool:
	if pts.size() < 4:
		return false
	var first := pts[0] as Array
	var last := pts[-1] as Array
	return absi(int(first[0]) - int(last[0])) <= 1 and absi(int(first[1]) - int(last[1])) <= 1


static func parse_overpass_json(json_text: String, metadata: Dictionary) -> Dictionary:
	var parsed: Variant = JSON.parse_string(json_text)
	if not (parsed is Dictionary):
		return {}
	var raw_elems: Array = (parsed as Dictionary).get("elements", [])
	var out_elems: Array = []
	for el_var: Variant in raw_elems:
		if not (el_var is Dictionary):
			continue
		var el := el_var as Dictionary
		if String(el.get("type", "")) != "way":
			continue
		var geom: Array = el.get("geometry", [])
		if geom.size() < 2:
			continue
		var tags: Dictionary = el.get("tags", {})
		var kind := ""
		var width_m := 3
		var is_tagged_building := tags.has("building")
		var amenity_val := String(tags.get("amenity", "")).to_lower()
		var is_poi_building := (not is_tagged_building) and (tags.has("shop") or (tags.has("amenity") and not (amenity_val in OUTDOOR_AMENITIES))) and geom.size() >= 4
		if is_tagged_building or is_poi_building:
			kind = "building"
		elif tags.has("highway"):
			kind = "road"
			var hw := String(tags.get("highway", ""))
			if hw in ["motorway", "trunk", "primary"]:
				width_m = 6
			elif hw in ["secondary", "tertiary"]:
				width_m = 4
			elif hw in ["footway", "path", "cycleway", "pedestrian"]:
				width_m = 2
			else:
				width_m = 3
		elif String(tags.get("natural", "")) == "water" or tags.has("waterway"):
			kind = "water"
			width_m = 6 if String(tags.get("waterway", "")) == "river" else 3
		elif String(tags.get("natural", "")) in ["wood", "tree_row"] or String(tags.get("landuse", "")) in ["forest", "grass", "park"] or String(tags.get("leisure", "")) in ["park", "garden"]:
			kind = "park"
		else:
			continue

		var pts: Array = []
		var min_px := 2147483647
		var min_py := 2147483647
		var max_px := -2147483648
		var max_py := -2147483648
		for gp_var: Variant in geom:
			if gp_var is Dictionary:
				var gp := gp_var as Dictionary
				var wpos: WorldPosition = Coordinates._project_wgs84_to_world(float(gp.get("lat", 0.0)), float(gp.get("lon", 0.0)), metadata)
				if wpos != null:
					var wx := roundi(float(wpos.east_mm) / 1000.0)
					var wy := roundi(float(wpos.north_mm) / 1000.0)
					pts.append([wx, wy])
					min_px = mini(min_px, wx)
					min_py = mini(min_py, wy)
					max_px = maxi(max_px, wx)
					max_py = maxi(max_py, wy)
		if pts.size() < 2:
			continue
		if kind == "building":
			if not is_tagged_building and (not _is_closed_way(pts) or (max_px - min_px) > 96 or (max_py - min_py) > 96):
				continue
			var has_levels := tags.has("building:levels")
			var levels_int := clampi(int(String(tags.get("building:levels", "1")).to_int()), 1, 5)
			out_elems.append({
				"id": int(el.get("id", 0)),
				"kind": kind,
				"w": width_m,
				"pts": pts,
				"btype": String(tags.get("building", "yes")),
				"name": String(tags.get("name", "")),
				"levels": levels_int,
				"has_levels": has_levels,
				"role": classify_poi_role(tags),
			})
		else:
			out_elems.append({
				"id": int(el.get("id", 0)),
				"kind": kind,
				"w": width_m,
				"pts": pts,
			})
	return {"elements": out_elems, "empty": out_elems.is_empty()}


static func rasterize_osm_chunk(key: ChunkKey, elements: Array) -> ChunkData:
	var chunk := ChunkData.new(key, LAND_KIND.GRASS)
	chunk.source_id = "osm:live:%d:%d" % [key.cx, key.cy]
	var x0 := key.cx * 64
	var y0 := key.cy * 64
	var chunk_rect := Rect2i(x0 - 8, y0 - 8, 80, 80)

	var parks: Array = []
	var waters: Array = []
	var roads: Array = []
	var buildings: Array = []
	for el_var: Variant in elements:
		if not (el_var is Dictionary):
			continue
		var el := el_var as Dictionary
		var pts: Array = el.get("pts", [])
		if pts.size() < 2 or not _pts_intersect_rect(pts, chunk_rect):
			continue
		match String(el.get("kind", "")):
			"park":
				parks.append(el)
			"water":
				waters.append(el)
			"road":
				roads.append(el)
			"building":
				buildings.append(el)

	# 1. Parks / woods
	for el: Dictionary in parks:
		var pts: Array = el["pts"]
		if pts.size() >= 3:
			_fill_polygon(chunk, x0, y0, pts, LAND_KIND.GRASS, true)

	# 2. Water / rivers
	for el: Dictionary in waters:
		var pts: Array = el["pts"]
		var closed: bool = pts.size() >= 4 and int(pts[0][0]) == int(pts[-1][0]) and int(pts[0][1]) == int(pts[-1][1])
		if closed:
			_fill_polygon(chunk, x0, y0, pts, LAND_KIND.WATER, false)
		else:
			_stroke_polyline(chunk, x0, y0, pts, int(el.get("w", 3)), LAND_KIND.WATER, false)

	# 3. Roads (auto bridge over water)
	for el: Dictionary in roads:
		_stroke_polyline(chunk, x0, y0, el["pts"] as Array, int(el.get("w", 3)), LAND_KIND.ROAD, true)

	# 4. Buildings (1m road buffer + grid-aligned building massing + road-facing doors)
	if not buildings.is_empty():
		var road_buffer := build_road_buffer_mask(chunk)
		for el: Dictionary in buildings:
			_rasterize_building(chunk, x0, y0, el, road_buffer)

	return chunk


static func _pts_intersect_rect(pts: Array, rect: Rect2i) -> bool:
	var min_x := 2147483647
	var min_y := 2147483647
	var max_x := -2147483648
	var max_y := -2147483648
	for p: Array in pts:
		var px := int(p[0])
		var py := int(p[1])
		min_x = mini(min_x, px)
		min_y = mini(min_y, py)
		max_x = maxi(max_x, px)
		max_y = maxi(max_y, py)
	return not (max_x < rect.position.x or min_x > rect.end.x or max_y < rect.position.y or min_y > rect.end.y)


static func _stroke_polyline(chunk: ChunkData, x0: int, y0: int, pts: Array, width_m: int, kind: int, bridge_water: bool) -> void:
	var rad := maxi(0, width_m / 2)
	for i in range(pts.size() - 1):
		var ax := int(pts[i][0]) - x0
		var ay := int(pts[i][1]) - y0
		var bx := int(pts[i + 1][0]) - x0
		var by := int(pts[i + 1][1]) - y0
		var steps := maxi(1, maxi(absi(bx - ax), absi(by - ay)))
		for s in range(steps + 1):
			var t := float(s) / float(steps)
			var cx := roundi(lerpf(float(ax), float(bx), t))
			var cy := roundi(lerpf(float(ay), float(by), t))
			for dy in range(-rad, rad + 1):
				for dx in range(-rad, rad + 1):
					var lx := cx + dx
					var ly := cy + dy
					if lx < 0 or lx >= 64 or ly < 0 or ly >= 64:
						continue
					var cur_t := chunk.get_tile(lx, ly)
					if bridge_water and (cur_t == LAND_KIND.WATER or cur_t == LAND_KIND.BRIDGE):
						chunk.set_tile(lx, ly, LAND_KIND.BRIDGE)
					else:
						chunk.set_tile(lx, ly, kind)


static func _fill_polygon(chunk: ChunkData, x0: int, y0: int, pts: Array, kind: int, scatter_trees: bool) -> void:
	var min_y := 64
	var max_y := -1
	var local_pts: Array[Vector2] = []
	for p: Array in pts:
		var lx := float(int(p[0]) - x0)
		var ly := float(int(p[1]) - y0)
		local_pts.append(Vector2(lx, ly))
		min_y = mini(min_y, floori(ly))
		max_y = maxi(max_y, ceili(ly))
	min_y = maxi(0, min_y)
	max_y = mini(63, max_y)
	for y in range(min_y, max_y + 1):
		var xs: Array[float] = []
		var fy := float(y) + 0.5
		for i in local_pts.size():
			var a := local_pts[i]
			var b := local_pts[(i + 1) % local_pts.size()]
			if (a.y <= fy and b.y > fy) or (b.y <= fy and a.y > fy):
				xs.append(a.x + (fy - a.y) * (b.x - a.x) / (b.y - a.y))
		xs.sort()
		var idx := 0
		while idx + 1 < xs.size():
			var sx0 := maxi(0, floori(xs[idx]))
			var sx1 := mini(63, ceili(xs[idx + 1]))
			for x in range(sx0, sx1 + 1):
				chunk.set_tile(x, y, kind)
				if scatter_trees and ((x * 73856093 ^ y * 19349663) & 15) == 0:
					chunk.add_entity({
						"kind": "tree",
						"id": "osm_tree:%d:%d:%d" % [x0 + x, y0 + y, chunk.key.floor_id],
						"tx": x0 + x,
						"ty": y0 + y,
						"floor_id": chunk.key.floor_id,
					})
			idx += 2


static func build_road_buffer_mask(chunk: ChunkData) -> PackedByteArray:
	var mask := PackedByteArray()
	mask.resize(64 * 64)
	for y in 64:
		for x in 64:
			var t := chunk.get_tile(x, y)
			if t == LAND_KIND.ROAD or t == LAND_KIND.BRIDGE or t == LAND_KIND.WATER:
				mask[y * 64 + x] = 1
				continue
			var near_road := false
			for dy in range(-1, 2):
				var ny := y + dy
				if ny < 0 or ny >= 64:
					continue
				for dx in range(-1, 2):
					var nx := x + dx
					if nx < 0 or nx >= 64:
						continue
					var nt := chunk.get_tile(nx, ny)
					if nt == LAND_KIND.ROAD or nt == LAND_KIND.BRIDGE:
						near_road = true
						break
				if near_road:
					break
			if near_road:
				mask[y * 64 + x] = 1
	return mask


static func _point_in_polygon(pt: Vector2, pts: Array[Vector2]) -> bool:
	var inside := false
	var n := pts.size()
	for i in n:
		var a := pts[i]
		var b := pts[(i + 1) % n]
		if (a.y > pt.y) != (b.y > pt.y):
			var ix := a.x + (pt.y - a.y) * (b.x - a.x) / (b.y - a.y)
			if pt.x < ix:
				inside = not inside
	return inside


static func _polygon_metrics(pts: Array[Vector2]) -> Dictionary:
	var n := pts.size()
	if n < 3:
		return {"area": 0.0, "centroid": Vector2.ZERO, "min": Vector2.ZERO, "max": Vector2.ZERO}
	var min_v := Vector2(INF, INF)
	var max_v := Vector2(-INF, -INF)
	var area2 := 0.0
	var cx_acc := 0.0
	var cy_acc := 0.0
	for i in n:
		var a := pts[i]
		var b := pts[(i + 1) % n]
		min_v.x = minf(min_v.x, a.x)
		min_v.y = minf(min_v.y, a.y)
		max_v.x = maxf(max_v.x, a.x)
		max_v.y = maxf(max_v.y, a.y)
		var cross := a.x * b.y - b.x * a.y
		area2 += cross
		cx_acc += (a.x + b.x) * cross
		cy_acc += (a.y + b.y) * cross
	var area := absf(area2) * 0.5
	var centroid := (min_v + max_v) * 0.5
	if absf(area2) > 1e-4:
		centroid = Vector2(cx_acc / (3.0 * area2), cy_acc / (3.0 * area2))
	return {"area": area, "centroid": centroid, "min": min_v, "max": max_v}


static func _mask_or_poly(mask: PackedByteArray, x: int, y: int, local_pts: Array[Vector2]) -> bool:
	if x >= 0 and x < 64 and y >= 0 and y < 64:
		return mask[y * 64 + x] == 1
	return _point_in_polygon(Vector2(float(x) + 0.5, float(y) + 0.5), local_pts)


static func _prune_thin_stubs(mask: PackedByteArray, local_pts: Array[Vector2]) -> PackedByteArray:
	var core := PackedByteArray()
	core.resize(66 * 66)
	for cy in range(-1, 65):
		for cx in range(-1, 65):
			var solid := true
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					if not _mask_or_poly(mask, cx + dx, cy + dy, local_pts):
						solid = false
						break
				if not solid:
					break
			if solid:
				core[(cy + 1) * 66 + (cx + 1)] = 1

	var cleaned := PackedByteArray()
	cleaned.resize(64 * 64)
	for y in 64:
		for x in 64:
			if mask[y * 64 + x] == 0:
				continue
			var has_core := false
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					if core[(y + dy + 1) * 66 + (x + dx + 1)] == 1:
						has_core = true
						break
				if has_core:
					break
			if has_core:
				cleaned[y * 64 + x] = 1
	return cleaned


static func _subdivide_large_building(
	chunk: ChunkData,
	min_bx: int,
	min_by: int,
	max_bx: int,
	max_by: int,
	x0: int,
	y0: int,
	b_id: String
) -> void:
	var span_x := max_bx - min_bx + 1
	var span_y := max_by - min_by + 1
	if span_x < 14 and span_y < 14:
		return
	var do_both := span_x >= 18 and span_y >= 18
	var split_vert := span_x >= span_y
	if split_vert or do_both:
		var mid_x := (min_bx + max_bx) >> 1
		var run_start := -1
		for y in range(min_by + 1, max_by + 1):
			var valid := (
				y < max_by
				and mid_x > 0 and mid_x < 63
				and chunk.get_tile(mid_x, y) == LAND_KIND.FLOOR
				and chunk.get_tile(mid_x - 1, y) == LAND_KIND.FLOOR
				and chunk.get_tile(mid_x + 1, y) == LAND_KIND.FLOOR
			)
			if valid:
				if run_start < 0:
					run_start = y
			elif run_start >= 0:
				var run_len := y - run_start
				if run_len >= 3:
					var door_y := run_start + (run_len >> 1)
					for py in range(run_start, y):
						chunk.set_tile(mid_x, py, LAND_KIND.DOOR_CLOSED if py == door_y else LAND_KIND.WALL)
					chunk.add_entity({
						"kind": "door",
						"entity_id": "%s/int_door_%d_%d" % [b_id, mid_x, door_y],
						"tile_x": x0 + mid_x,
						"tile_y": y0 + door_y,
						"default_open": false,
					})
				run_start = -1
	if (not split_vert) or do_both:
		var mid_y := (min_by + max_by) >> 1
		var run_start := -1
		for x in range(min_bx + 1, max_bx + 1):
			var valid := (
				x < max_bx
				and mid_y > 0 and mid_y < 63
				and chunk.get_tile(x, mid_y) == LAND_KIND.FLOOR
				and chunk.get_tile(x, mid_y - 1) == LAND_KIND.FLOOR
				and chunk.get_tile(x, mid_y + 1) == LAND_KIND.FLOOR
			)
			if valid:
				if run_start < 0:
					run_start = x
			elif run_start >= 0:
				var run_len := x - run_start
				if run_len >= 3:
					var door_x := run_start + (run_len >> 1)
					for px in range(run_start, x):
						chunk.set_tile(px, mid_y, LAND_KIND.DOOR_CLOSED if px == door_x else LAND_KIND.WALL)
					chunk.add_entity({
						"kind": "door",
						"entity_id": "%s/int_door_%d_%d" % [b_id, door_x, mid_y],
						"tile_x": x0 + door_x,
						"tile_y": y0 + mid_y,
						"default_open": false,
					})
				run_start = -1


static func _is_walkable_outside(tile_type: int) -> bool:
	return tile_type == LAND_KIND.GRASS or tile_type == LAND_KIND.ROAD or tile_type == LAND_KIND.BRIDGE


static func _place_road_facing_door(
	chunk: ChunkData,
	wall_tiles: Array[Vector2i],
	road_tiles: Array[Vector2i],
	x0: int,
	y0: int,
	b_id: String
) -> void:
	if wall_tiles.is_empty():
		return
	var straight_candidates: Array[Vector2i] = []
	var fallback_candidates: Array[Vector2i] = []
	for wt: Vector2i in wall_tiles:
		if wt.x <= 0 or wt.x >= 63 or wt.y <= 0 or wt.y >= 63:
			continue
		var t_l := chunk.get_tile(wt.x - 1, wt.y)
		var t_r := chunk.get_tile(wt.x + 1, wt.y)
		var t_u := chunk.get_tile(wt.x, wt.y - 1)
		var t_d := chunk.get_tile(wt.x, wt.y + 1)
		var horiz_straight := (
			t_l == LAND_KIND.WALL and t_r == LAND_KIND.WALL
			and ((t_u == LAND_KIND.FLOOR and _is_walkable_outside(t_d)) or (t_d == LAND_KIND.FLOOR and _is_walkable_outside(t_u)))
		)
		var vert_straight := (
			t_u == LAND_KIND.WALL and t_d == LAND_KIND.WALL
			and ((t_l == LAND_KIND.FLOOR and _is_walkable_outside(t_r)) or (t_r == LAND_KIND.FLOOR and _is_walkable_outside(t_l)))
		)
		if horiz_straight or vert_straight:
			straight_candidates.append(wt)
		elif (t_l == LAND_KIND.FLOOR or t_r == LAND_KIND.FLOOR or t_u == LAND_KIND.FLOOR or t_d == LAND_KIND.FLOOR) and (_is_walkable_outside(t_l) or _is_walkable_outside(t_r) or _is_walkable_outside(t_u) or _is_walkable_outside(t_d)):
			fallback_candidates.append(wt)

	var candidates := straight_candidates if not straight_candidates.is_empty() else fallback_candidates
	if candidates.is_empty():
		return

	var chosen := candidates[0]
	if not road_tiles.is_empty():
		var best_d2 := 2147483647
		for cand: Vector2i in candidates:
			for rt: Vector2i in road_tiles:
				var dx := cand.x - rt.x
				var dy := cand.y - rt.y
				var d2 := dx * dx + dy * dy
				if d2 < best_d2:
					best_d2 = d2
					chosen = cand
	else:
		for cand: Vector2i in candidates:
			if cand.y < chosen.y or (cand.y == chosen.y and cand.x < chosen.x):
				chosen = cand

	chunk.set_tile(chosen.x, chosen.y, LAND_KIND.DOOR_CLOSED)
	chunk.add_entity({
		"kind": "door",
		"entity_id": "%s/door" % b_id,
		"tile_x": x0 + chosen.x,
		"tile_y": y0 + chosen.y,
		"default_open": false,
	})


static func _decompose_mask_to_rects(
	mask: PackedByteArray,
	min_x: int,
	min_y: int,
	max_x: int,
	max_y: int,
	x0: int,
	y0: int
) -> Array[Rect2i]:
	var bw := max_x - min_x + 1
	var bh := max_y - min_y + 1
	var filled := 0
	for y in range(min_y, max_y + 1):
		for x in range(min_x, max_x + 1):
			if mask[y * 64 + x] != 0:
				filled += 1
	if filled >= int(float(bw * bh) * 0.86):
		return [Rect2i(x0 + min_x, y0 + min_y, bw, bh)]

	var work := mask.duplicate()
	var rects: Array[Rect2i] = []
	var heights := PackedInt32Array()
	heights.resize(64)
	for _iter in 12:
		heights.fill(0)
		var best_area := 0
		var best_rect := Rect2i()
		for y in range(min_y, max_y + 1):
			for x in range(min_x, max_x + 1):
				heights[x] = heights[x] + 1 if work[y * 64 + x] != 0 else 0
			for x in range(min_x, max_x + 1):
				var h := heights[x]
				if h <= 0:
					continue
				var min_h := h
				for rx in range(x, min_x - 1, -1):
					min_h = mini(min_h, heights[rx])
					if min_h <= 0:
						break
					var rw := x - rx + 1
					if rw >= 3 and min_h >= 3:
						var area := rw * min_h
						if area > best_area:
							best_area = area
							best_rect = Rect2i(rx, y - min_h + 1, rw, min_h)
		if best_area <= 0:
			break
		rects.append(Rect2i(x0 + best_rect.position.x, y0 + best_rect.position.y, best_rect.size.x, best_rect.size.y))
		for py in range(best_rect.position.y, best_rect.end.y):
			for px in range(best_rect.position.x, best_rect.end.x):
				work[py * 64 + px] = 0
	if rects.is_empty():
		rects.append(Rect2i(x0 + min_x, y0 + min_y, bw, bh))
	return rects


static func _classify_building_archetype(
	poi_role: String,
	btype: String,
	bw: int,
	bh: int,
	filled: int,
	h_seed: int
) -> String:
	if poi_role == "medical":
		return "clinic_vn"
	if poi_role == "industrial":
		return "workshop_vn"
	if poi_role in ["education", "security"]:
		return "townhouse_vn"
	if filled >= 220 or (bw >= 18 and bh >= 18):
		return "supermarket_vn"
	if poi_role == "market":
		return "minimart_vn"
	if btype in ["supermarket", "mall", "commercial", "retail"]:
		return "supermarket_vn" if filled >= 140 else "minimart_vn"
	if (bw <= 7 or bh <= 7) and (h_seed & 1) == 0:
		return "townhouse_vn"
	return "cottage_vn" if (h_seed % 3) != 0 else "townhouse_vn"


static func _parcelize_residential_block(
	chunk: ChunkData,
	x0: int,
	y0: int,
	local_pts: Array[Vector2],
	min_v: Vector2,
	max_v: Vector2,
	poly_area: float,
	b_id: String,
	buf: PackedByteArray,
	road_tiles: Array[Vector2i]
) -> bool:
	var h_base := absi(b_id.hash())
	# Occasionally place 1 compact neighborhood supermarket on huge blocks (>= 420 m^2)
	if poly_area >= 420.0 and (h_base % 10) == 0:
		var sm_w := clampi(roundi((max_v.x - min_v.x) * 0.55), 14, 18)
		var sm_h := clampi(roundi((max_v.y - min_v.y) * 0.55), 12, 16)
		var cx_m := roundi((min_v.x + max_v.x) * 0.5 - float(sm_w) * 0.5)
		var cy_m := roundi((min_v.y + max_v.y) * 0.5 - float(sm_h) * 0.5)
		if cx_m >= 1 and cy_m >= 1 and cx_m + sm_w <= 62 and cy_m + sm_h <= 62:
			var ok_sm := true
			for py in range(cy_m - 1, cy_m + sm_h + 1):
				for px in range(cx_m - 1, cx_m + sm_w + 1):
					if px < 0 or px >= 64 or py < 0 or py >= 64 or buf[py * 64 + px] != 0:
						ok_sm = false
						break
					var ct := chunk.get_tile(px, py)
					if ct != LAND_KIND.GRASS:
						ok_sm = false
						break
				if not ok_sm:
					break
			if ok_sm:
				var w_tiles: Array[Vector2i] = []
				for py in range(cy_m, cy_m + sm_h):
					for px in range(cx_m, cx_m + sm_w):
						var edge := (px == cx_m or px == cx_m + sm_w - 1 or py == cy_m or py == cy_m + sm_h - 1)
						chunk.set_tile(px, py, LAND_KIND.WALL if edge else LAND_KIND.FLOOR)
						if edge:
							w_tiles.append(Vector2i(px, py))
				_subdivide_large_building(chunk, cx_m, cy_m, cx_m + sm_w - 1, cy_m + sm_h - 1, x0, y0, b_id)
				_place_road_facing_door(chunk, w_tiles, road_tiles, x0, y0, b_id)
				chunk.add_entity({
					"kind": "building", "role": "building", "id": b_id, "entity_id": b_id,
					"name": "Neighborhood Supermarket", "poi_role": "market",
					"bounds": Rect2i(x0 + cx_m, y0 + cy_m, sm_w, sm_h),
					"meta": {"levels": 1, "inferred_levels": false, "poi_role": "market", "btype": "supermarket", "archetype": "supermarket_vn", "roof_rects": [Rect2i(x0 + cx_m, y0 + cy_m, sm_w, sm_h)]},
				})
				HouseGen._furnish_building_interior(chunk, x0, y0, Rect2i(cx_m, cy_m, sm_w, sm_h), "supermarket_vn", h_base, b_id, false)
				return true

	# Otherwise parcelize into compact 6..8m x 6..8m 1-2 story Vietnamese houses with 2m alleys
	var sx_start := maxi(1, floori(min_v.x))
	var sy_start := maxi(1, floori(min_v.y))
	var sx_end := mini(56, ceili(max_v.x) - 5)
	var sy_end := mini(56, ceili(max_v.y) - 5)
	var stamped := 0
	for ly0 in range(sy_start, sy_end + 1, 9):
		for lx0 in range(sx_start, sx_end + 1, 9):
			var lh := HouseGen._hash4(x0 + lx0, y0 + ly0, h_base, stamped)
			var lw := 6 + (lh % 3)
			var l_h := 6 + ((lh >> 3) % 3)
			if lx0 + lw >= 63 or ly0 + l_h >= 63:
				continue
			var center_ok := _point_in_polygon(Vector2(float(lx0) + float(lw) * 0.5, float(ly0) + float(l_h) * 0.5), local_pts)
			if not center_ok:
				continue
			var corner_hits := 0
			for cpt: Vector2 in [
				Vector2(float(lx0) + 0.5, float(ly0) + 0.5),
				Vector2(float(lx0 + lw) - 0.5, float(ly0) + 0.5),
				Vector2(float(lx0) + 0.5, float(ly0 + l_h) - 0.5),
				Vector2(float(lx0 + lw) - 0.5, float(ly0 + l_h) - 0.5),
			]:
				if _point_in_polygon(cpt, local_pts):
					corner_hits += 1
			if corner_hits < 3:
				continue
			var clear := true
			for py in range(ly0 - 1, ly0 + l_h + 1):
				for px in range(lx0 - 1, lx0 + lw + 1):
					if px < 0 or px >= 64 or py < 0 or py >= 64 or buf[py * 64 + px] != 0 or chunk.get_tile(px, py) != LAND_KIND.GRASS:
						clear = false
						break
				if not clear:
					break
			if not clear:
				continue

			var arch_roll := (lh >> 10) % 100
			var arch := "cottage_vn"
			var role := "residential"
			var lvs := 1
			if arch_roll < 45:
				arch = "cottage_vn"
			elif arch_roll < 75:
				arch = "townhouse_vn"
				lvs = 2
			elif arch_roll < 88:
				arch = "minimart_vn"
				role = "market"
			elif arch_roll < 94:
				arch = "clinic_vn"
				role = "medical"
			else:
				arch = "workshop_vn"
				role = "industrial"
			var sub_id := "%s_p%d" % [b_id, stamped]
			var w_tiles: Array[Vector2i] = []
			for py in range(ly0, ly0 + l_h):
				for px in range(lx0, lx0 + lw):
					var edge := (px == lx0 or px == lx0 + lw - 1 or py == ly0 or py == ly0 + l_h - 1)
					chunk.set_tile(px, py, LAND_KIND.WALL if edge else LAND_KIND.FLOOR)
					if edge:
						w_tiles.append(Vector2i(px, py))
			_place_road_facing_door(chunk, w_tiles, road_tiles, x0, y0, sub_id)
			chunk.add_entity({
				"kind": "building", "role": "building", "id": sub_id, "entity_id": sub_id,
				"name": "", "poi_role": role,
				"bounds": Rect2i(x0 + lx0, y0 + ly0, lw, l_h),
				"meta": {"levels": lvs, "inferred_levels": false, "poi_role": role, "btype": "house", "archetype": arch, "roof_rects": [Rect2i(x0 + lx0, y0 + ly0, lw, l_h)]},
			})
			HouseGen._furnish_building_interior(chunk, x0, y0, Rect2i(lx0, ly0, lw, l_h), arch, lh, sub_id, lw >= 7 and l_h >= 6)
			stamped += 1
	return stamped > 0


static func _is_building_tile_clear(chunk: ChunkData, x: int, y: int, road_buf: PackedByteArray) -> bool:
	if x < 0 or x >= 64 or y < 0 or y >= 64:
		return false
	if road_buf[y * 64 + x] != 0:
		return false
	if chunk.get_tile(x, y) != LAND_KIND.GRASS:
		return false
	for oy in range(-1, 2):
		var ny := y + oy
		if ny < 0 or ny >= 64:
			continue
		for ox in range(-1, 2):
			if ox == 0 and oy == 0:
				continue
			var nx := x + ox
			if nx < 0 or nx >= 64:
				continue
			var nt := chunk.get_tile(nx, ny)
			if nt == LAND_KIND.WALL or nt == LAND_KIND.FLOOR or nt == LAND_KIND.DOOR_CLOSED or nt == LAND_KIND.DOOR_OPEN:
				return false
	return true


static func rasterize_massed_building_local(
	chunk: ChunkData,
	x0: int,
	y0: int,
	local_pts: Array[Vector2],
	b_id: String,
	meta_info: Dictionary = {},
	road_buffer: PackedByteArray = PackedByteArray()
) -> void:
	if local_pts.size() < 3:
		return
	var metrics := _polygon_metrics(local_pts)
	var min_v: Vector2 = metrics["min"] as Vector2
	var max_v: Vector2 = metrics["max"] as Vector2
	if max_v.x < 0.0 or min_v.x >= 64.0 or max_v.y < 0.0 or min_v.y >= 64.0:
		return

	var buf := road_buffer if road_buffer.size() == 4096 else build_road_buffer_mask(chunk)
	var poly_area := float(metrics["area"])
	var centroid := metrics["centroid"] as Vector2
	var bw := max_v.x - min_v.x
	var bh := max_v.y - min_v.y
	var poi_role := String(meta_info.get("role", "residential"))
	var btype := String(meta_info.get("btype", "yes"))
	var bname := String(meta_info.get("name", ""))
	var is_explicit_large := (poi_role != "residential") or (btype in [
		"hospital", "clinic", "pharmacy", "supermarket", "mall", "retail", "commercial",
		"industrial", "warehouse", "school", "university", "college", "public", "civic", "government", "military"
	])

	var road_tiles: Array[Vector2i] = []
	for y in 64:
		for x in 64:
			var ct := chunk.get_tile(x, y)
			if ct == LAND_KIND.ROAD or ct == LAND_KIND.BRIDGE:
				road_tiles.append(Vector2i(x, y))

	if not is_explicit_large and poly_area >= 135.0 and (bw > 13.0 or bh > 13.0):
		if _parcelize_residential_block(chunk, x0, y0, local_pts, min_v, max_v, poly_area, b_id, buf, road_tiles):
			return

	var interior_mask := PackedByteArray()
	interior_mask.resize(64 * 64)

	if (not is_explicit_large) or poly_area < 150.0 or (bw <= 13.0 and bh <= 13.0):
		var aspect_w := maxf(1.0, bw)
		var aspect_h := maxf(1.0, bh)
		var max_w := maxi(5, roundi(bw)) if is_explicit_large else mini(9, maxi(5, roundi(bw)))
		var max_h := maxi(5, roundi(bh)) if is_explicit_large else mini(9, maxi(5, roundi(bh)))
		var rw := clampi(roundi(sqrt(maxf(25.0, poly_area) * aspect_w / aspect_h)), 5, max_w)
		var rh := clampi(roundi(sqrt(maxf(25.0, poly_area) * aspect_h / aspect_w)), 5, max_h)
		var rx0 := roundi(centroid.x - float(rw) * 0.5)
		var ry0 := roundi(centroid.y - float(rh) * 0.5)
		var sx0 := maxi(0, rx0)
		var sx1 := mini(63, rx0 + rw - 1)
		var sy0 := maxi(0, ry0)
		var sy1 := mini(63, ry0 + rh - 1)
		for y in range(sy0, sy1 + 1):
			for x in range(sx0, sx1 + 1):
				if _is_building_tile_clear(chunk, x, y, buf):
					interior_mask[y * 64 + x] = 1
	else:
		var cl_min_x := clampi(floori(min_v.x), 0, 63)
		var cl_max_x := clampi(ceili(max_v.x), 0, 63)
		var cl_min_y := clampi(floori(min_v.y), 0, 63)
		var cl_max_y := clampi(ceili(max_v.y), 0, 63)
		var start_wx := floori(float(x0 + cl_min_x) / float(MASS_STEP)) * MASS_STEP
		var end_wx := x0 + cl_max_x
		var start_wy := floori(float(y0 + cl_min_y) / float(MASS_STEP)) * MASS_STEP
		var end_wy := y0 + cl_max_y
		for wy in range(start_wy, end_wy + 1, MASS_STEP):
			var by := wy - y0
			for wx in range(start_wx, end_wx + 1, MASS_STEP):
				var bx := wx - x0
				var hits := 0
				for oy in [1.0, 3.0]:
					for ox in [1.0, 3.0]:
						if _point_in_polygon(Vector2(float(bx) + ox, float(by) + oy), local_pts):
							hits += 1
				var center_hit := _point_in_polygon(Vector2(float(bx) + 2.0, float(by) + 2.0), local_pts)
				if hits >= 2 or (center_hit and hits >= 1):
					for dy in MASS_STEP:
						var ly := by + dy
						if ly < 0 or ly >= 64:
							continue
						for dx in MASS_STEP:
							var lx := bx + dx
							if lx < 0 or lx >= 64:
								continue
							if _is_building_tile_clear(chunk, lx, ly, buf):
								interior_mask[ly * 64 + lx] = 1

	interior_mask = _prune_thin_stubs(interior_mask, local_pts)
	# Remove any isolated 1-tile stubs so stray wall pillars never spawn
	for y in 64:
		for x in 64:
			if interior_mask[y * 64 + x] == 0:
				continue
			var n_cnt := 0
			if x > 0 and interior_mask[y * 64 + x - 1] != 0: n_cnt += 1
			if x < 63 and interior_mask[y * 64 + x + 1] != 0: n_cnt += 1
			if y > 0 and interior_mask[(y - 1) * 64 + x] != 0: n_cnt += 1
			if y < 63 and interior_mask[(y + 1) * 64 + x] != 0: n_cnt += 1
			if n_cnt < 2:
				interior_mask[y * 64 + x] = 0

	var min_bx := 64
	var min_by := 64
	var max_bx := -1
	var max_by := -1
	var filled_count := 0
	for y in 64:
		for x in 64:
			if interior_mask[y * 64 + x] == 0:
				continue
			filled_count += 1
			min_bx = mini(min_bx, x)
			min_by = mini(min_by, y)
			max_bx = maxi(max_bx, x)
			max_by = maxi(max_by, y)

	if max_bx < min_bx or max_by < min_by:
		return
	var bw_i := max_bx - min_bx + 1
	var bh_i := max_by - min_by + 1
	if bw_i < 4 or bh_i < 4 or filled_count < 12:
		return

	var wall_tiles: Array[Vector2i] = []
	for y in range(min_by, max_by + 1):
		for x in range(min_bx, max_bx + 1):
			if interior_mask[y * 64 + x] == 0:
				continue
			var is_edge := (
				x == 0 or x == 63 or y == 0 or y == 63
				or interior_mask[y * 64 + x - 1] == 0
				or interior_mask[y * 64 + x + 1] == 0
				or interior_mask[(y - 1) * 64 + x] == 0
				or interior_mask[(y + 1) * 64 + x] == 0
			)
			if is_edge:
				chunk.set_tile(x, y, LAND_KIND.WALL)
				wall_tiles.append(Vector2i(x, y))
			else:
				chunk.set_tile(x, y, LAND_KIND.FLOOR)

	_subdivide_large_building(chunk, min_bx, min_by, max_bx, max_by, x0, y0, b_id)
	_place_road_facing_door(chunk, wall_tiles, road_tiles, x0, y0, b_id)
	var h_seed := absi(b_id.hash())
	var archetype := _classify_building_archetype(poi_role, btype, bw_i, bh_i, filled_count, h_seed)
	if archetype == "supermarket_vn":
		poi_role = "market"
	var has_levels := bool(meta_info.get("has_levels", false))
	var levels := clampi(int(meta_info.get("levels", 1)), 1, 5)
	if not has_levels:
		if archetype == "townhouse_vn":
			levels = 2
		elif archetype == "clinic_vn" and filled_count >= 80:
			levels = 2
		elif archetype == "supermarket_vn":
			levels = 1 if filled_count < 360 else 2
		else:
			levels = 1
	var roof_rects := _decompose_mask_to_rects(interior_mask, min_bx, min_by, max_bx, max_by, x0, y0)
	chunk.add_entity({
		"kind": "building",
		"role": "building",
		"id": b_id,
		"entity_id": b_id,
		"name": bname,
		"poi_role": poi_role,
		"bounds": Rect2i(x0 + min_bx, y0 + min_by, bw_i, bh_i),
		"meta": {
			"levels": levels,
			"inferred_levels": false,
			"poi_role": poi_role,
			"btype": btype,
			"archetype": archetype,
			"roof_rects": roof_rects,
		},
	})
	HouseGen._furnish_building_interior(chunk, x0, y0, Rect2i(min_bx, min_by, bw_i, bh_i), archetype, h_seed, b_id, false)


static func _rasterize_building(chunk: ChunkData, x0: int, y0: int, el: Dictionary, road_buffer: PackedByteArray) -> void:
	var pts: Array = el.get("pts", [])
	if pts.size() < 3:
		return
	var local_pts: Array[Vector2] = []
	local_pts.resize(pts.size())
	for i in pts.size():
		var p: Array = pts[i] as Array
		local_pts[i] = Vector2(float(int(p[0]) - x0), float(int(p[1]) - y0))
	var b_id := "osm:" + str(el.get("id", 0))
	rasterize_massed_building_local(chunk, x0, y0, local_pts, b_id, el, road_buffer)
