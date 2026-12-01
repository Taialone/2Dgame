class_name WorkplaceManager
extends RefCounted
## Manages 0/2 interior workplace slots inside adapted buildings (floor_id = 1):
## - Assigns non-leader workers to adapted clinic/workshop/warehouse/shelter buildings
## - When a worker reaches the entrance, transitions them inside (working_building_id)
## - Shows interior workers on floor_id = 1 when the Leader enters via [E]
## - Produces passive role output (workshop craft/scrap, clinic healing, warehouse sort).

const Navigation = preload("res://src/colony/pawn/colony_navigation.gd")
const BuildingAdapter = preload("res://src/colony/building/building_adapter.gd")

const MAX_WORKERS_PER_BUILDING := 2
const WORK_OUTPUT_INTERVAL_SEC := 8.0

var building_workers: Dictionary = {} # entity_id -> Array[String]
var _output_accum: float = 0.0


func clear() -> void:
	building_workers.clear()
	_output_accum = 0.0


func get_workers_for_building(eid: String) -> Array:
	return (building_workers.get(eid, []) as Array).duplicate()


func get_assigned_building_id(pawn: ColonistPawn) -> String:
	if pawn == null:
		return ""
	return String(pawn.get_meta("workplace_building_id", ""))


func unassign_worker(pawn: ColonistPawn) -> void:
	if pawn == null:
		return
	var prev := get_assigned_building_id(pawn)
	if prev != "" and building_workers.has(prev):
		var arr := building_workers[prev] as Array
		arr.erase(pawn.pawn_id)
	pawn.set_meta("workplace_building_id", "")
	pawn.set_meta("working_indoors", false)
	if pawn.pos != null and pawn.pos.floor_id == 1:
		pawn.pos.floor_id = 0


func assign_worker(eid: String, pawn: ColonistPawn, building_role: String = "") -> Dictionary:
	if eid == "" or pawn == null or pawn.is_leader:
		return {"ok": false, "msg": "Cannot assign"}
	unassign_worker(pawn)
	var arr: Array = building_workers.get(eid, []) as Array
	if arr.size() >= MAX_WORKERS_PER_BUILDING:
		return {"ok": false, "msg": "Workplace full (%d/%d)" % [arr.size(), MAX_WORKERS_PER_BUILDING]}
	arr.append(pawn.pawn_id)
	building_workers[eid] = arr
	pawn.is_escort = false
	pawn.is_drafted = false
	pawn.attack_target = {}
	pawn.clear_navigation()
	pawn.set_meta("workplace_building_id", eid)
	pawn.set_meta("workplace_role", building_role)
	return {"ok": true, "slots": arr.size(), "msg": "%s assigned to %s (%d/%d)" % [pawn.display_name, building_role.capitalize(), arr.size(), MAX_WORKERS_PER_BUILDING]}


static func find_adapted_buildings(sim: WorldSimulation) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if sim == null or sim.streamer == null:
		return out
	var seen: Dictionary = {}
	for ch_raw: Variant in sim.streamer.loaded_chunks.values():
		var ch := ch_raw as ChunkData
		if ch == null or ch.key.floor_id != 0:
			continue
		for ent: Dictionary in ch.entities:
			var eid := String(ent.get("entity_id", ""))
			if eid == "" or seen.has(eid):
				continue
			var delta := sim.streamer.entity_deltas.get(eid, {}) as Dictionary
			if String(delta.get("adapted_role", "")) != "":
				seen[eid] = true
				out.append(ent)
	return out


func assign_to_nearest_adapted(sim: WorldSimulation, pawn: ColonistPawn) -> Dictionary:
	if pawn == null:
		return {"ok": false, "msg": "No pawn"}
	var cur := get_assigned_building_id(pawn)
	if cur != "":
		unassign_worker(pawn)
		return {"ok": true, "unassigned": true, "msg": "%s unassigned from workplace" % pawn.display_name}
	var bldgs := find_adapted_buildings(sim)
	for b_ent: Dictionary in bldgs:
		var eid := String(b_ent.get("entity_id", ""))
		var arr := building_workers.get(eid, []) as Array
		if arr.size() < MAX_WORKERS_PER_BUILDING:
			var role := String((sim.streamer.entity_deltas.get(eid, {}) as Dictionary).get("adapted_role", "warehouse"))
			return assign_worker(eid, pawn, role)
	return {"ok": false, "msg": "No Adapted Building with free slots (Claim / Adapt one first)"}


func step_workplaces(map: Node2D, dt: float) -> void:
	if map == null or map.sim == null:
		return
	var active_int_eid := String(map.supermarket_interior.get("entity_id", "")) if ("supermarket_interior" in map) else ""
	_output_accum += dt
	var emit_tick := _output_accum >= WORK_OUTPUT_INTERVAL_SEC
	if emit_tick:
		_output_accum = 0.0

	for raw_p in map.colonists:
		var c := raw_p as ColonistPawn
		if c == null or c.is_leader or c.is_escort or c.is_drafted or c.player_controlled or c.downed or c.on_expedition:
			continue
		var eid := get_assigned_building_id(c)
		if eid == "":
			continue
		var b_ent := _find_entity_by_id(map.sim, eid)
		if b_ent.is_empty():
			continue
		var role := String((map.sim.streamer.entity_deltas.get(eid, {}) as Dictionary).get("adapted_role", "workshop"))
		var rect := BuildingAdapter._building_bounds_rect(b_ent)
		var center_tile := Vector2i(rect.position.x + rect.size.x / 2, rect.position.y + rect.size.y / 2)
		var meta: Dictionary = b_ent.get("meta", {}) as Dictionary
		var ent_tile: Vector2i = meta.get("entrance_tile", center_tile) as Vector2i
		if ent_tile.x < -900000:
			ent_tile = center_tile

		if active_int_eid == eid:
			# Place inside floor_id = 1 when Leader is inside this adapted building
			if c.pos.floor_id != 1:
				c.pos = WorldPosition.from_meters(map.sim.region_id, 3.5, 3.5, 1)
				c.clear_navigation()
			c.state = ColonistPawn.State.WORKING
			c.set_meta("working_indoors", true)
		else:
			if c.pos.floor_id == 1:
				c.pos = WorldPosition.from_meters(map.sim.region_id, float(ent_tile.x) + 0.5, float(ent_tile.y) + 0.5, 0)
			if c.current_job_id == "" and c.active_need_goal == "":
				var dist := Vector2(c.get_tile_coords()).distance_to(Vector2(ent_tile))
				if dist > 2.5:
					if c.nav_path_tiles.is_empty():
						var path := Navigation.find_path(map.sim, c.get_tile_coords(), ent_tile, 0)
						if not path.is_empty():
							c.nav_path_tiles = path
							c.state = ColonistPawn.State.MOVING
				else:
					c.state = ColonistPawn.State.WORKING
					c.set_meta("working_indoors", true)

		if emit_tick and bool(c.get_meta("working_indoors", false)):
			if role == "clinic":
				for inj: ColonistPawn in map.colonists:
					if inj != null and not inj.downed and inj.hp < inj.max_hp:
						inj.hp = mini(inj.max_hp, inj.hp + 2)
			elif role == "workshop":
				map.sim.spawn_ground_item("scrap", 1, ent_tile, 0)
			elif role == "shelter":
				c.rest = minf(100.0, c.rest + 5.0)
				c.morale = minf(100.0, c.morale + 3.0)


static func _find_entity_by_id(sim: WorldSimulation, eid: String) -> Dictionary:
	for ch_raw: Variant in sim.streamer.loaded_chunks.values():
		var ch := ch_raw as ChunkData
		if ch == null or ch.key.floor_id != 0:
			continue
		for ent: Dictionary in ch.entities:
			if String(ent.get("entity_id", "")) == eid:
				return ent
	return {}


func to_dict() -> Dictionary:
	return {"building_workers": building_workers.duplicate(true)}


func from_dict(data: Dictionary) -> void:
	building_workers = (data.get("building_workers", {}) as Dictionary).duplicate(true)
