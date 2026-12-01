class_name AbstractColonySim
extends RefCounted
## Two-tier colony simulation (Pillar E):
## When the Leader explores > 160m from base or enters a floor_id = 1 interior,
## base colonists switch from frame-by-frame A* to an Abstracted Production Tick
## every 5.0s so FPS stays locked and base quotas/blueprints progress offscreen.

const RoleDirector = preload("res://src/colony/jobs/colony_role_director.gd")
const Leadership = preload("res://src/colony/pawn/colony_leadership.gd")

const ABSTRACT_DISTANCE_M := 160.0
const ABSTRACT_TICK_SEC := 5.0


static func is_base_abstracted(map: Node2D) -> bool:
	if map == null or map.sim == null or map.colonists.size() < 2:
		return false
	var ldr := Leadership.find_leader(map.colonists)
	if ldr == null or ldr.pos == null:
		return false
	if ldr.pos.floor_id == 1:
		return true
	var center := RoleDirector._get_base_center_tile(map.zones, map.colonists)
	var base_pos := WorldPosition.from_meters(map.sim.region_id, float(center.x) + 0.5, float(center.y) + 0.5, 0)
	return ldr.pos.distance_meters_to(base_pos) > ABSTRACT_DISTANCE_M


static func step_abstracted_colony(map: Node2D, dt: float) -> int:
	if map == null or map.sim == null:
		return 0
	var accum := float(map.get_meta("abstract_sim_accum", 0.0)) + dt
	if accum < ABSTRACT_TICK_SEC:
		map.set_meta("abstract_sim_accum", accum)
		return 0
	map.set_meta("abstract_sim_accum", 0.0)

	var base_tile := RoleDirector._get_base_center_tile(map.zones, map.colonists)
	var actions := 0
	for raw_p in map.colonists:
		var c := raw_p as ColonistPawn
		if c == null or c.is_leader or c.is_escort or c.downed or c.on_expedition or c.is_on_strike:
			continue
		match c.profession:
			"gatherer", "scout":
				map.sim.spawn_ground_item("wood", 2, base_tile, 0)
				map.sim.spawn_ground_item("scrap", 1, base_tile, 0)
				actions += 1
			"botanist_cook":
				map.sim.spawn_ground_item("meal", 1, base_tile, 0)
				actions += 1
			"engineer":
				if map.blueprints != null and not map.blueprints.blueprints.is_empty():
					for k_raw: Variant in map.blueprints.blueprints.keys():
						var bp := map.blueprints.blueprints[k_raw] as Dictionary
						if bool(bp.get("materials_ready", false)):
							bp["work_done"] = float(bp.get("work_done", 0.0)) + 2.0
							actions += 1
							break
			"medic":
				for inj: ColonistPawn in map.colonists:
					if inj != null and not inj.downed and inj.hp < inj.max_hp:
						inj.hp = mini(inj.max_hp, inj.hp + 3)
						actions += 1
						break
	return actions
