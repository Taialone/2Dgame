class_name ColonyExploration
extends RefCounted
## Manages Fog of War (Unexplored / Explored Shroud / Live Visible),
## 2-tier exploration (Scout Recon orders & Area Map items), and OSM/urban POI discovery.

const OsmStreamer = preload("res://src/world/streaming/osm_on_demand_streamer.gd")
const Navigation = preload("res://src/colony/pawn/colony_navigation.gd")

enum FogState {
	UNEXPLORED = 0,
	EXPLORED = 1,
	VISIBLE = 2,
}

const CELL_M: int = 4
const BASE_VISION_M: float = 16.0
const SCOUT_VISION_BONUS_M: float = 8.0
const BINOCULARS_VISION_BONUS_M: float = 8.0
const WATCHTOWER_VISION_M: float = 22.0
const VEHICLE_VISION_BONUS_M: float = 4.0
const AREA_MAP_RADIUS_M: float = 128.0

const POI_META: Dictionary = {
	"medical": {"label": "Hospital/Clinic", "tag": "HOSP", "color": Color("e87474")},
	"market": {"label": "Supermarket", "tag": "MKT", "color": Color("8bd48b")},
	"industrial": {"label": "Gas/Garage", "tag": "GAS", "color": Color("e6a952")},
	"education": {"label": "University/Lib", "tag": "UNI", "color": Color("63e0e8")},
	"security": {"label": "Police/Military", "tag": "POL", "color": Color("7d9cf5")},
	"residential": {"label": "Urban Bldg", "tag": "BLDG", "color": Color("c7dec5")},
}

var enabled: bool = true
var explored_cells: Dictionary = {} # Vector2i -> true
var visible_cells: Dictionary = {}  # Vector2i -> true
var discovered_pois: Dictionary = {} # building_id: String -> Dictionary
var fog_revision: int = 0
var _last_vis_sig: Array = []
var _last_poi_load_count: int = -1


func clear() -> void:
	explored_cells.clear()
	visible_cells.clear()
	discovered_pois.clear()
	fog_revision = 0
	_last_vis_sig.clear()
	_last_poi_load_count = -1


static func tile_to_cell(tile: Vector2i) -> Vector2i:
	return Vector2i(floori(float(tile.x) / float(CELL_M)), floori(float(tile.y) / float(CELL_M)))


static func cell_origin_tile(cell: Vector2i) -> Vector2i:
	return Vector2i(cell.x * CELL_M, cell.y * CELL_M)


static func cell_center_tile(cell: Vector2i) -> Vector2:
	return Vector2(float(cell.x * CELL_M) + float(CELL_M) * 0.5, float(cell.y * CELL_M) + float(CELL_M) * 0.5)


func get_tile_fog_state(tile: Vector2i) -> int:
	if not enabled:
		return FogState.VISIBLE
	var cell := tile_to_cell(tile)
	if visible_cells.has(cell):
		return FogState.VISIBLE
	if explored_cells.has(cell):
		return FogState.EXPLORED
	return FogState.UNEXPLORED


func is_tile_explored(tile: Vector2i) -> bool:
	return get_tile_fog_state(tile) != FogState.UNEXPLORED


func is_tile_visible(tile: Vector2i) -> bool:
	return get_tile_fog_state(tile) == FogState.VISIBLE


static func get_pawn_vision_radius_m(pawn: ColonistPawn) -> float:
	if pawn == null:
		return BASE_VISION_M
	var r: float = BASE_VISION_M
	if pawn.profession == "scout":
		r += SCOUT_VISION_BONUS_M
	if String(pawn.equipment.get("utility", "")) == "binoculars":
		r += BINOCULARS_VISION_BONUS_M
	if pawn.is_mounted():
		r += VEHICLE_VISION_BONUS_M
	return r


func reveal_circle(center_tile: Vector2i, radius_m: float, mark_visible: bool = false) -> int:
	var c_cell := tile_to_cell(center_tile)
	var cell_r: int = ceili(radius_m / float(CELL_M)) + 1
	var c_pos := Vector2(float(center_tile.x) + 0.5, float(center_tile.y) + 0.5)
	var thresh: float = radius_m + float(CELL_M) * 0.5
	var newly_explored := 0
	for dy in range(-cell_r, cell_r + 1):
		for dx in range(-cell_r, cell_r + 1):
			var cell := c_cell + Vector2i(dx, dy)
			if cell_center_tile(cell).distance_to(c_pos) <= thresh:
				if not explored_cells.has(cell):
					explored_cells[cell] = true
					newly_explored += 1
				if mark_visible:
					visible_cells[cell] = true
	if newly_explored > 0:
		fog_revision += 1
	return newly_explored


func refresh_visibility(sim: WorldSimulation, colonists: Array, floor_id: int = 0) -> int:
	if sim == null or sim.streamer == null:
		return 0
	var sig: Array = [enabled, floor_id, sim.streamer.load_count, sim.streamer.placed_structures.size()]
	for p_raw in colonists:
		var p: ColonistPawn = p_raw as ColonistPawn
		if p == null or p.hp <= 0 or p.on_expedition or p.pos == null or p.pos.floor_id != floor_id:
			continue
		sig.append(tile_to_cell(p.get_tile_coords()))
		sig.append(get_pawn_vision_radius_m(p))
	if not visible_cells.is_empty() and sig == _last_vis_sig:
		return 0
	_last_vis_sig = sig

	var prev_vis := visible_cells.duplicate()
	visible_cells.clear()
	var newly_explored := 0
	for p_raw in colonists:
		var p: ColonistPawn = p_raw as ColonistPawn
		if p == null or p.hp <= 0 or p.on_expedition or p.pos == null or p.pos.floor_id != floor_id:
			continue
		newly_explored += reveal_circle(p.get_tile_coords(), get_pawn_vision_radius_m(p), true)
	for st_raw in sim.streamer.placed_structures.values():
		var st := st_raw as Dictionary
		if String(st.get("id", "")) != "watchtower":
			continue
		if int(st.get("floor_id", 0)) != floor_id or int(st.get("hp", 1)) <= 0:
			continue
		var wt_tile := Vector2i(int(st.get("tile_x", 0)), int(st.get("tile_y", 0)))
		newly_explored += reveal_circle(wt_tile, WATCHTOWER_VISION_M, true)
	if newly_explored > 0 or _last_poi_load_count != sim.streamer.load_count:
		discover_pois_in_visible_chunks(sim, floor_id)
		_last_poi_load_count = sim.streamer.load_count
	var vis_changed := prev_vis.size() != visible_cells.size()
	if not vis_changed:
		for k in visible_cells.keys():
			if not prev_vis.has(k):
				vis_changed = true
				break
	if vis_changed and newly_explored == 0:
		fog_revision += 1
	return newly_explored


static func get_poi_label(poi_role: String) -> String:
	var rec: Dictionary = POI_META.get(poi_role, POI_META["residential"]) as Dictionary
	return String(rec.get("label", "Urban Bldg"))


static func get_poi_short_tag(poi_role: String) -> String:
	var rec: Dictionary = POI_META.get(poi_role, POI_META["residential"]) as Dictionary
	return String(rec.get("tag", "BLDG"))


static func get_poi_color(poi_role: String) -> Color:
	var rec: Dictionary = POI_META.get(poi_role, POI_META["residential"]) as Dictionary
	return rec.get("color", Color("c7dec5")) as Color


static func get_poi_loot_table(poi_role: String, seed_val: int = 0) -> Dictionary:
	match poi_role:
		"medical":
			return {"medkit": 3, "cloth": 3, "components": 1}
		"market":
			return {"food": 8, "meal": 3, "cloth": 2}
		"industrial":
			return {"fuel": 6, "scrap": 8, "components": 3}
		"education":
			return {"area_map": 1, "components": 2, "wood": 4}
		"security":
			return {"ammo": 14, "scrap": 4, "components": 2, "pistol": 1}
		_:
			var loot: Dictionary = {"wood": 4, "scrap": 3, "food": 2, "cloth": 2}
			if (absi(seed_val) % 4) == 0:
				loot["area_map"] = 1
			return loot


static func extract_building_bounds(ent: Dictionary) -> Rect2i:
	var b: Variant = ent.get("bounds")
	if b is Rect2i:
		return b as Rect2i
	if b is Rect2:
		var r := b as Rect2
		return Rect2i(floori(r.position.x), floori(r.position.y), maxi(1, ceili(r.size.x)), maxi(1, ceili(r.size.y)))
	if b is Array and (b as Array).size() == 4:
		var arr := b as Array
		var x0 := int(arr[0])
		var y0 := int(arr[1])
		var x1 := int(arr[2])
		var y1 := int(arr[3])
		return Rect2i(x0, y0, maxi(1, x1 - x0), maxi(1, y1 - y0))
	if ent.has("tile_x") and ent.has("tile_y"):
		return Rect2i(int(ent["tile_x"]), int(ent["tile_y"]), 4, 4)
	return Rect2i()


static func resolve_building_poi_role(ent: Dictionary) -> String:
	var role := String(ent.get("poi_role", ""))
	if role != "":
		return role
	var meta := ent.get("meta", {}) as Dictionary
	role = String(meta.get("poi_role", ""))
	if role != "":
		return role
	return OsmStreamer.classify_poi_role(meta)


func _register_building_entity(sim: WorldSimulation, ent: Dictionary, floor_id: int) -> Dictionary:
	var bid := String(ent.get("entity_id", ent.get("id", "")))
	if bid == "":
		return {}
	var bounds := extract_building_bounds(ent)
	if bounds.size.x <= 0 or bounds.size.y <= 0:
		return {}
	var c_tile := Vector2i(bounds.position.x + floori(float(bounds.size.x) * 0.5), bounds.position.y + floori(float(bounds.size.y) * 0.5))
	var poi_role := resolve_building_poi_role(ent)
	var bname := String(ent.get("name", ""))
	if bname == "":
		bname = get_poi_label(poi_role)
	var delta: Dictionary = sim.streamer.get_entity_delta("bldg:" + bid)
	var looted := bool(delta.get("looted", false))
	var rec := {
		"building_id": bid,
		"name": bname,
		"poi_role": poi_role,
		"tile": c_tile,
		"bounds": bounds,
		"floor_id": floor_id,
		"looted": looted,
	}
	discovered_pois[bid] = rec
	return rec


func discover_pois_in_visible_chunks(sim: WorldSimulation, floor_id: int = 0) -> int:
	if sim == null or sim.streamer == null:
		return 0
	var added := 0
	for chunk_var: Variant in sim.streamer.loaded_chunks.values():
		var chunk := chunk_var as ChunkData
		if chunk == null or chunk.key == null or chunk.key.floor_id != floor_id:
			continue
		for ent: Dictionary in chunk.entities:
			var kind_or_role := String(ent.get("kind", ent.get("role", "")))
			if kind_or_role != "building":
				continue
			var bid := String(ent.get("entity_id", ent.get("id", "")))
			if bid == "":
				continue
			if discovered_pois.has(bid):
				var delta := sim.streamer.get_entity_delta("bldg:" + bid)
				if not delta.is_empty():
					(discovered_pois[bid] as Dictionary)["looted"] = bool(delta.get("looted", false))
				continue
			var bounds := extract_building_bounds(ent)
			if bounds.size.x <= 0:
				continue
			var c_tile := Vector2i(bounds.position.x + floori(float(bounds.size.x) * 0.5), bounds.position.y + floori(float(bounds.size.y) * 0.5))
			var any_explored := (
				is_tile_explored(c_tile)
				or is_tile_explored(bounds.position)
				or is_tile_explored(bounds.end - Vector2i.ONE)
			)
			if not any_explored:
				continue
			var rec := _register_building_entity(sim, ent, floor_id)
			if not rec.is_empty():
				added += 1
	return added


func discover_pois_in_radius(sim: WorldSimulation, center_tile: Vector2i, radius_m: float, floor_id: int = 0) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	if sim == null or sim.streamer == null:
		return found
	var c_vec := Vector2(center_tile)
	var seen_ids: Dictionary = {}
	for chunk_var: Variant in sim.streamer.loaded_chunks.values():
		var chunk := chunk_var as ChunkData
		if chunk == null or chunk.key == null or chunk.key.floor_id != floor_id:
			continue
		for ent: Dictionary in chunk.entities:
			var kind_or_role := String(ent.get("kind", ent.get("role", "")))
			if kind_or_role != "building":
				continue
			var bid := String(ent.get("entity_id", ent.get("id", "")))
			if bid == "" or seen_ids.has(bid):
				continue
			var bounds := extract_building_bounds(ent)
			if bounds.size.x <= 0:
				continue
			var c_tile := Vector2i(bounds.position.x + floori(float(bounds.size.x) * 0.5), bounds.position.y + floori(float(bounds.size.y) * 0.5))
			if Vector2(c_tile).distance_to(c_vec) <= radius_m + 12.0:
				seen_ids[bid] = true
				var rec := _register_building_entity(sim, ent, floor_id)
				if not rec.is_empty():
					found.append(rec)
	return found


func mark_poi_looted(building_id: String) -> void:
	if discovered_pois.has(building_id):
		var rec := discovered_pois[building_id] as Dictionary
		rec["looted"] = true


func get_unlooted_pois() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for rec_var: Variant in discovered_pois.values():
		var rec := rec_var as Dictionary
		if not bool(rec.get("looted", false)):
			out.append(rec)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a.get("building_id", "")) < String(b.get("building_id", ""))
	)
	return out


static func pick_best_scout(colonists: Array) -> ColonistPawn:
	var best_bino: ColonistPawn = null
	var fallback: ColonistPawn = null
	for p_raw in colonists:
		var p: ColonistPawn = p_raw as ColonistPawn
		if p == null or p.downed or p.on_expedition or p.is_prisoner:
			continue
		if p.profession == "scout":
			return p
		if best_bino == null and String(p.equipment.get("utility", "")) == "binoculars":
			best_bino = p
		if fallback == null:
			fallback = p
	return best_bino if best_bino != null else fallback


static func _pick_recon_waypoint(sim: WorldSimulation, start_tile: Vector2i, target_tile: Vector2i, floor_id: int) -> Dictionary:
	var direct_dist := Vector2(start_tile).distance_to(Vector2(target_tile))
	if direct_dist <= 48.0:
		var direct := Navigation.find_path(sim, start_tile, target_tile, floor_id)
		if not direct.is_empty():
			return {"waypoint": target_tile, "path": direct}
	var dir := Vector2(target_tile - start_tile)
	if dir.length_squared() <= 0.0001:
		return {}
	dir = dir.normalized()
	var steps: Array[float] = [minf(direct_dist, 24.0), 18.0, 12.0, 8.0, 4.0]
	for d_m: float in steps:
		if d_m < 1.5:
			continue
		var base_t := start_tile + Vector2i(roundi(dir.x * d_m), roundi(dir.y * d_m))
		for r in range(0, 5):
			for oy in range(-r, r + 1):
				for ox in range(-r, r + 1):
					if r > 0 and absi(ox) != r and absi(oy) != r:
						continue
					var cand := base_t + Vector2i(ox, oy)
					if not sim.is_tile_walkable(cand.x, cand.y, floor_id):
						continue
					var p := Navigation.find_path(sim, start_tile, cand, floor_id)
					if not p.is_empty():
						return {"waypoint": cand, "path": p}
	return {}


static func dispatch_scout_recon(map: Node2D, scout: ColonistPawn, target_tile: Vector2i) -> Dictionary:
	if map == null or map.sim == null or scout == null or scout.downed or scout.on_expedition:
		return {"ok": false, "event_msg": "No available scout to dispatch."}
	var start_tile := scout.get_tile_coords()
	var wp_res := _pick_recon_waypoint(map.sim, start_tile, target_tile, scout.pos.floor_id)
	if wp_res.is_empty():
		scout.remove_meta("recon_target_tile")
		return {"ok": false, "event_msg": "Scout cannot find an open route toward %s." % str(target_tile)}
	if map.scheduler != null and scout.current_job_id != "":
		var old_t: JobTicket = map.scheduler.get_ticket(scout.current_job_id)
		if old_t != null:
			old_t.release_reservation()
		scout.current_job_id = ""
	scout.active_need_goal = ""
	scout.pending_interact_entity = {}
	scout.pending_mount_vehicle = {}
	scout.set_meta("recon_target_tile", target_tile)
	var path: Array[Vector2i] = wp_res["path"] as Array[Vector2i]
	var waypoint: Vector2i = wp_res["waypoint"] as Vector2i
	scout.clear_navigation()
	scout.nav_path_tiles = path.slice(Navigation.steering_index(map.sim, scout.pos, path))
	scout.target_world_pos = WorldPosition.new(map.sim.region_id, waypoint.x * 1000 + 500, waypoint.y * 1000 + 500, scout.pos.floor_id)
	scout.state = ColonistPawn.State.MOVING
	if map.has_method("_refresh_window"):
		map.call("_refresh_window")
	return {
		"ok": true,
		"pawn": scout,
		"waypoint": waypoint,
		"event_msg": "%s (Recon) scouting toward %s" % [scout.display_name, str(target_tile)],
	}


static func step_scout_recon_continuation(map: Node2D, c_pawn: ColonistPawn) -> void:
	if map == null or map.sim == null or c_pawn == null or not c_pawn.has_meta("recon_target_tile"):
		return
	if c_pawn.downed or c_pawn.on_expedition or not c_pawn.nav_path_tiles.is_empty():
		return
	var target_tile: Vector2i = c_pawn.get_meta("recon_target_tile", c_pawn.get_tile_coords()) as Vector2i
	var cur_tile := c_pawn.get_tile_coords()
	if Vector2(cur_tile).distance_to(Vector2(target_tile)) <= 4.0:
		c_pawn.remove_meta("recon_target_tile")
		map.last_event_msg = "%s finished scouting %s!" % [c_pawn.display_name, str(target_tile)]
		return
	var wp_res := _pick_recon_waypoint(map.sim, cur_tile, target_tile, c_pawn.pos.floor_id)
	if wp_res.is_empty():
		c_pawn.remove_meta("recon_target_tile")
		return
	var path: Array[Vector2i] = wp_res["path"] as Array[Vector2i]
	var waypoint: Vector2i = wp_res["waypoint"] as Vector2i
	c_pawn.nav_path_tiles = path.slice(Navigation.steering_index(map.sim, c_pawn.pos, path))
	c_pawn.target_world_pos = WorldPosition.new(map.sim.region_id, waypoint.x * 1000 + 500, waypoint.y * 1000 + 500, c_pawn.pos.floor_id)
	c_pawn.state = ColonistPawn.State.MOVING
	if map.has_method("_refresh_window"):
		map.call("_refresh_window")


func use_area_map(sim: WorldSimulation, center_tile: Vector2i, radius_m: float = AREA_MAP_RADIUS_M, floor_id: int = 0) -> Dictionary:
	if sim == null or sim.streamer == null:
		return {"ok": false, "event_msg": "Simulation unavailable."}
	var consumed_map := sim.consume_colony_item("area_map", 1) >= 1
	if not consumed_map:
		for p_raw in sim.active_colonists:
			if p_raw == null:
				continue
			if String(p_raw.get("carrying_item_id")) == "area_map" and int(p_raw.get("carrying_count")) >= 1:
				var next_cnt := int(p_raw.get("carrying_count")) - 1
				p_raw.set("carrying_count", next_cnt)
				if next_cnt <= 0:
					p_raw.set("carrying_item_id", "")
				consumed_map = true
				break
			if p_raw.has_method("get_inventory_count") and int(p_raw.call("get_inventory_count", "area_map")) >= 1:
				p_raw.call("remove_inventory_item", "area_map", 1)
				consumed_map = true
				break
	if not consumed_map:
		return {"ok": false, "event_msg": "No Area Map available in stockpile or carried."}
	var n_cells := reveal_circle(center_tile, radius_m, false)
	var found := discover_pois_in_radius(sim, center_tile, radius_m, floor_id)
	fog_revision += 1
	return {
		"ok": true,
		"cells_revealed": n_cells,
		"pois_found": found.size(),
		"pois": found,
		"event_msg": "Area Map revealed %.0fm radius (%d POIs marked)!" % [radius_m, found.size()],
	}


func to_dict() -> Dictionary:
	var cells_arr: Array = []
	for cell_var: Variant in explored_cells.keys():
		var c := cell_var as Vector2i
		cells_arr.append([c.x, c.y])
	var pois_arr: Array = []
	for rec_var: Variant in discovered_pois.values():
		var rec := rec_var as Dictionary
		var t: Vector2i = rec.get("tile", Vector2i.ZERO) as Vector2i
		var b: Rect2i = rec.get("bounds", Rect2i()) as Rect2i
		pois_arr.append({
			"building_id": String(rec.get("building_id", "")),
			"name": String(rec.get("name", "")),
			"poi_role": String(rec.get("poi_role", "residential")),
			"tile_x": t.x,
			"tile_y": t.y,
			"bx": b.position.x,
			"by": b.position.y,
			"bw": b.size.x,
			"bh": b.size.y,
			"floor_id": int(rec.get("floor_id", 0)),
			"looted": bool(rec.get("looted", false)),
		})
	return {
		"enabled": enabled,
		"explored_cells": cells_arr,
		"discovered_pois": pois_arr,
	}


func from_dict(data: Dictionary) -> void:
	clear()
	enabled = bool(data.get("enabled", true))
	for pair_var: Variant in data.get("explored_cells", []):
		if pair_var is Array and (pair_var as Array).size() >= 2:
			var arr := pair_var as Array
			explored_cells[Vector2i(int(arr[0]), int(arr[1]))] = true
	for poi_var: Variant in data.get("discovered_pois", []):
		if not (poi_var is Dictionary):
			continue
		var d := poi_var as Dictionary
		var bid := String(d.get("building_id", ""))
		if bid == "":
			continue
		discovered_pois[bid] = {
			"building_id": bid,
			"name": String(d.get("name", "")),
			"poi_role": String(d.get("poi_role", "residential")),
			"tile": Vector2i(int(d.get("tile_x", 0)), int(d.get("tile_y", 0))),
			"bounds": Rect2i(int(d.get("bx", 0)), int(d.get("by", 0)), int(d.get("bw", 1)), int(d.get("bh", 1))),
			"floor_id": int(d.get("floor_id", 0)),
			"looted": bool(d.get("looted", false)),
		}
	fog_revision += 1
