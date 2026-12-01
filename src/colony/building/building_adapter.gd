class_name BuildingAdapter
extends RefCounted
## Adapts existing OSM / procedural urban buildings into functional colony rooms
## (Warehouse, Shelter, Clinic, Workshop) without rebuilding from scratch.

const ROLES: Dictionary = {
	"warehouse": {
		"label": "Warehouse",
		"badge": "WAREHOUSE",
		"cost": {"wood": 10},
		"color": Color("63e084"),
	},
	"shelter": {
		"label": "Shelter",
		"badge": "SHELTER",
		"cost": {"wood": 12},
		"color": Color("f5d27a"),
	},
	"clinic": {
		"label": "Clinic",
		"badge": "CLINIC",
		"cost": {"wood": 10, "scrap": 4},
		"color": Color("63e0e8"),
	},
	"workshop": {
		"label": "Workshop",
		"badge": "WORKSHOP",
		"cost": {"wood": 12, "scrap": 6},
		"color": Color("e6a952"),
	},
}


static func find_building_at_tile(sim: WorldSimulation, tile: Vector2i, floor_id: int = 0) -> Dictionary:
	if sim == null or sim.streamer == null:
		return {}
	var direct := sim.get_building_at(WorldPosition.from_meters(sim.region_id, float(tile.x) + 0.5, float(tile.y) + 0.5, floor_id))
	if not direct.is_empty():
		return direct
	# Support solid-exterior portal buildings (WALL footprint on floor_id=0) and isometric roof-click tolerance (+1 tile)
	var fallback: Dictionary = {}
	for ch_raw: Variant in sim.streamer.loaded_chunks.values():
		var ch := ch_raw as ChunkData
		if ch == null or ch.key.floor_id != floor_id:
			continue
		for ent: Dictionary in ch.entities:
			var kind_or_role := String(ent.get("kind", ent.get("role", "")))
			if kind_or_role != "building":
				continue
			var rect := _building_bounds_rect(ent)
			if rect.size.x <= 0 or rect.size.y <= 0:
				continue
			if rect.has_point(tile):
				return ent
			if fallback.is_empty() and rect.grow(1).has_point(tile):
				fallback = ent
	return fallback


static func _building_bounds_rect(building: Dictionary) -> Rect2i:
	var b: Variant = building.get("bounds")
	if b is Rect2i:
		return b as Rect2i
	if b is Rect2:
		return Rect2i(b as Rect2)
	if b is Array and (b as Array).size() == 4:
		var a := b as Array
		return Rect2i(int(a[0]), int(a[1]), int(a[2]) - int(a[0]), int(a[3]) - int(a[1]))
	return Rect2i()


static func _consume_from_stockpile_or_bags(
	sim: WorldSimulation,
	zones: ZoneManager,
	colonists: Array,
	cost: Dictionary
) -> Dictionary:
	var ledger_sp: Dictionary = sim.get_colony_resource_ledger(zones).get("stockpile", {}) as Dictionary
	for k_raw in cost.keys():
		var k := String(k_raw)
		var need := int(cost[k_raw])
		var have := int(ledger_sp.get(k, 0))
		for p_raw in colonists:
			var cp := p_raw as ColonistPawn
			if cp != null:
				have += cp.get_inventory_count(k)
		if have < need:
			return {"ok": false, "reason": "Missing %d %s (have %d)" % [need, k, have]}

	for k_raw in cost.keys():
		var k := String(k_raw)
		var rem := int(cost[k_raw])
		if rem <= 0:
			continue
		var took_sp := sim.consume_colony_item(k, rem, zones)
		rem -= took_sp
		if rem > 0:
			for p_raw in colonists:
				if rem <= 0:
					break
				var cp := p_raw as ColonistPawn
				if cp != null:
					rem -= cp.remove_inventory_item(k, rem)
	return {"ok": true}


static func _place_struct(sim: WorldSimulation, tile: Vector2i, floor_id: int, kind: int) -> void:
	var spec: Dictionary = BlueprintManager.CATALOG.get(kind, {}) as Dictionary
	if spec.is_empty():
		return
	var max_hp := int(spec.get("hp", 100))
	var st := {
		"id": String(spec["id"]),
		"kind": kind,
		"label": String(spec["label"]),
		"blocks_movement": bool(spec.get("blocks_movement", false)),
		"blocks_zombies": bool(spec.get("blocks_zombies", false)),
		"encloses_room": bool(spec.get("encloses_room", false)),
		"cost": (spec.get("cost", {}) as Dictionary).duplicate(),
		"hp": max_hp,
		"max_hp": max_hp,
		"range_bonus_m": float(spec.get("range_bonus_m", 0.0)),
		"vision_bonus_m": float(spec.get("vision_bonus_m", 0.0)),
	}
	sim.streamer.set_placed_structure(sim.region_id, tile.x, tile.y, floor_id, st)
	if kind == BlueprintManager.BuildableKind.STORAGE_CRATE:
		sim.streamer.set_tile_override(sim.region_id, tile.x, tile.y, floor_id, ChunkData.TileType.CRATE)


static func adapt_building(map: Node2D, building: Dictionary, role: String, floor_id: int = 0) -> Dictionary:
	if map == null or map.sim == null or building.is_empty() or not ROLES.has(role):
		return {"ok": false, "reason": "No valid building or role"}
	var eid := String(building.get("entity_id", ""))
	if eid == "":
		return {"ok": false, "reason": "Building has no entity_id"}
	var rect := _building_bounds_rect(building)
	if rect.size.x <= 0 or rect.size.y <= 0:
		return {"ok": false, "reason": "Invalid building bounds"}

	var spec: Dictionary = ROLES[role] as Dictionary
	var pay := _consume_from_stockpile_or_bags(map.sim, map.zones, map.colonists, spec["cost"] as Dictionary)
	if not bool(pay.get("ok", false)):
		return pay

	var interior: Array[Vector2i] = []
	for ty in range(rect.position.y, rect.end.y):
		for tx in range(rect.position.x, rect.end.x):
			var t := Vector2i(tx, ty)
			if map.zones.get_zone_at(t, floor_id) == ZoneManager.ZoneType.NONE:
				map.zones.set_zone_tile(t, ZoneManager.ZoneType.HOME, floor_id)
			var tt: int = map.sim.streamer.get_tile_at(map.sim.region_id, tx, ty, floor_id)
			if (tt == ChunkData.TileType.FLOOR or tt == ChunkData.TileType.GRASS) and map.sim.streamer.get_placed_structure(map.sim.region_id, tx, ty, floor_id).is_empty():
				interior.append(t)

	var portal_tile := Vector2i(2147483647, 2147483647)
	var b_meta: Dictionary = building.get("meta", {}) as Dictionary
	if b_meta.has("entrance_tile"):
		var et_raw := b_meta["entrance_tile"] as Vector2i
		if et_raw.x > -900000:
			portal_tile = et_raw
	if portal_tile.x == 2147483647:
		portal_tile = Vector2i(rect.end.x, rect.position.y + floori(float(rect.size.y) * 0.5))

	if role == "warehouse":
		if not interior.is_empty():
			for i in mini(6, interior.size()):
				map.zones.set_zone_tile(interior[i], ZoneManager.ZoneType.STOCKPILE, floor_id)
			_place_struct(map.sim, interior[0], floor_id, BlueprintManager.BuildableKind.STORAGE_CRATE)
		else:
			# Solid-exterior 2-layer building: expose Warehouse depot at entrance_tile so NPCs haul/withdraw at the door
			var depot_spots: Array[Vector2i] = []
			for cand: Vector2i in [portal_tile, portal_tile + Vector2i(0, 1), portal_tile + Vector2i(0, -1), portal_tile + Vector2i(1, 0)]:
				var ct: int = map.sim.streamer.get_tile_at(map.sim.region_id, cand.x, cand.y, floor_id)
				if ct == ChunkData.TileType.GRASS or ct == ChunkData.TileType.ROAD or ct == ChunkData.TileType.FLOOR:
					depot_spots.append(cand)
			if depot_spots.is_empty():
				depot_spots.append(portal_tile)
			for ds: Vector2i in depot_spots:
				map.zones.set_zone_tile(ds, ZoneManager.ZoneType.STOCKPILE, floor_id)
	elif role == "shelter" or role == "clinic":
		for i in mini(2, interior.size()):
			_place_struct(map.sim, interior[i], floor_id, BlueprintManager.BuildableKind.BED)
	elif role == "workshop":
		if not interior.is_empty():
			_place_struct(map.sim, interior[0], floor_id, BlueprintManager.BuildableKind.WORKBENCH)
		if interior.size() >= 2:
			_place_struct(map.sim, interior[1], floor_id, BlueprintManager.BuildableKind.STORAGE_CRATE)

	map.sim.streamer.set_entity_delta(eid, {
		"adapted_role": role,
		"adapted_label": String(spec["label"]),
		"adapted_badge": String(spec["badge"]),
	})
	map._invalidate_terrain_cache()
	map._refresh_window()
	return {"ok": true, "role": role, "label": String(spec["label"]), "entity_id": eid}
