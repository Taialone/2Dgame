class_name OsmOnDemandStreamer
extends RefCounted

const Coordinates := preload("res://src/world/core/uit_coordinates.gd")
const LAND_KIND := ChunkData.TileType

const BLOCK_CHUNKS := 8
const BLOCK_SIZE_M := BLOCK_CHUNKS * 64  # 512m x 512m per Overpass block
const CACHE_DIR := "user://osm_cache"
const OVERPASS_URL := "https://overpass-api.de/api/interpreter"
const MIN_REQUEST_INTERVAL_SEC := 1.25
const MAX_QUEUE_SIZE := 24

var enabled := true
var _mutex := Mutex.new()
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
		var disk_data := _load_block_from_disk(bkey)
		if not disk_data.is_empty():
			_mutex.lock()
			_block_data[bkey] = disk_data
			_mutex.unlock()
			bdata = disk_data
		elif enabled:
			_mutex.lock()
			if not _queued_set.has(bkey) and not _failed_blocks.has(bkey) and _queued_blocks.size() < MAX_QUEUE_SIZE:
				_queued_set[bkey] = true
				_queued_blocks.append(bkey)
			_mutex.unlock()
			return null
		else:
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

	var query := "[out:json][timeout:10];(way[\"highway\"](%.6f,%.6f,%.6f,%.6f);way[\"building\"](%.6f,%.6f,%.6f,%.6f);way[\"waterway\"](%.6f,%.6f,%.6f,%.6f);way[\"natural\"~\"water|wood|tree_row\"](%.6f,%.6f,%.6f,%.6f);way[\"landuse\"~\"forest|grass|park\"](%.6f,%.6f,%.6f,%.6f);way[\"leisure\"~\"park|garden\"](%.6f,%.6f,%.6f,%.6f););out geom;" % [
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
		if tags.has("building"):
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
		for gp_var: Variant in geom:
			if gp_var is Dictionary:
				var gp := gp_var as Dictionary
				var wpos := Coordinates._project_wgs84_to_world(float(gp.get("lat", 0.0)), float(gp.get("lon", 0.0)), metadata)
				if wpos != null:
					pts.append([roundi(float(wpos.east_mm) / 1000.0), roundi(float(wpos.north_mm) / 1000.0)])
		if pts.size() >= 2:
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

	# 4. Buildings (perimeter walls, interior floor, door)
	for el: Dictionary in buildings:
		_rasterize_building(chunk, x0, y0, el["pts"] as Array, "osm:" + str(el.get("id", 0)))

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


static func _rasterize_building(chunk: ChunkData, x0: int, y0: int, pts: Array, b_id: String) -> void:
	if pts.size() < 3:
		return
	var local_pts: Array[Vector2] = []
	var min_y := 64
	var max_y := -1
	for p: Array in pts:
		var lx := float(int(p[0]) - x0)
		var ly := float(int(p[1]) - y0)
		local_pts.append(Vector2(lx, ly))
		min_y = mini(min_y, floori(ly))
		max_y = maxi(max_y, ceili(ly))
	min_y = maxi(0, min_y)
	max_y = mini(63, max_y)

	var interior_mask := PackedByteArray()
	interior_mask.resize(64 * 64)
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
				interior_mask[y * 64 + x] = 1
			idx += 2

	var door_placed := false
	var min_bx := 64
	var min_by := 64
	var max_bx := -1
	var max_by := -1
	for y in range(min_y, max_y + 1):
		for x in range(64):
			if interior_mask[y * 64 + x] == 0:
				continue
			min_bx = mini(min_bx, x)
			min_by = mini(min_by, y)
			max_bx = maxi(max_bx, x)
			max_by = maxi(max_by, y)
			var is_edge := (x == 0 or x == 63 or y == 0 or y == 63)
			if not is_edge:
				if interior_mask[y * 64 + (x - 1)] == 0 or interior_mask[y * 64 + (x + 1)] == 0 or interior_mask[(y - 1) * 64 + x] == 0 or interior_mask[(y + 1) * 64 + x] == 0:
					is_edge = true
			if is_edge:
				if not door_placed and y == min_y and x > 0 and x < 63 and interior_mask[y * 64 + (x - 1)] == 1 and interior_mask[y * 64 + (x + 1)] == 1:
					chunk.set_tile(x, y, LAND_KIND.DOOR_CLOSED)
					door_placed = true
				else:
					chunk.set_tile(x, y, LAND_KIND.WALL)
			else:
				chunk.set_tile(x, y, LAND_KIND.FLOOR)
	if max_bx >= min_bx and max_by >= min_by:
		chunk.add_entity({
			"kind": "building",
			"id": b_id,
			"bounds": Rect2i(x0 + min_bx, y0 + min_by, max_bx - min_bx + 1, max_by - min_by + 1),
		})
