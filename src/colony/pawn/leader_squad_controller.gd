class_name LeaderSquadController
extends RefCounted
## Manages the Leader's "Follow Me" escort squad:
## - Toggles escort status (`is_escort`) on non-leader colonists
## - Syncs escort `floor_id` when the Leader enters/exits 2-layer buildings
## - Keeps escorts following within 4.5m of the Leader
## - Auto-engages zombies within 8.0m on the same floor.

const Navigation = preload("res://src/colony/pawn/colony_navigation.gd")
const Leadership = preload("res://src/colony/pawn/colony_leadership.gd")

const FOLLOW_RADIUS_M := 4.5
const ENGAGE_RADIUS_M := 8.0

enum EscortStance {
	FOLLOW = 0,
	HOLD = 1,
	ENGAGE = 2,
}

const STANCE_LABELS: Array[String] = ["Follow", "Hold", "Engage"]


static func cycle_escort_stance(map: Node2D) -> int:
	if map == null or not ("escort_stance" in map):
		return 0
	map.escort_stance = (int(map.escort_stance) + 1) % 3
	map.last_event_msg = "Escort Command [Q]: %s" % STANCE_LABELS[int(map.escort_stance)]
	map.queue_redraw()
	return int(map.escort_stance)


static func toggle_escort(colonist: ColonistPawn, leader: ColonistPawn, scheduler: ColonyJobScheduler = null) -> bool:
	if colonist == null or colonist == leader or colonist.is_leader:
		return false
	colonist.is_escort = not colonist.is_escort
	if colonist.is_escort:
		colonist.is_drafted = false
		colonist.attack_target = {}
		colonist.set_meta("workplace_building_id", "")
		colonist.set_meta("working_indoors", false)
		if scheduler != null and colonist.current_job_id != "":
			var jt: JobTicket = scheduler.get_ticket(colonist.current_job_id)
			if jt != null:
				jt.release_reservation()
			colonist.current_job_id = ""
		colonist.clear_navigation()
		colonist.state = ColonistPawn.State.IDLE
	else:
		colonist.clear_navigation()
		colonist.state = ColonistPawn.State.IDLE
	return colonist.is_escort


static func get_escorts(colonists: Array) -> Array[ColonistPawn]:
	var out: Array[ColonistPawn] = []
	for raw_p in colonists:
		var c := raw_p as ColonistPawn
		if c != null and c.is_escort and not c.downed and not c.is_prisoner and not c.on_expedition:
			out.append(c)
	return out


static func _find_follow_tile(sim: WorldSimulation, leader_tile: Vector2i, floor_id: int, idx_offset: int) -> Vector2i:
	var offsets: Array[Vector2i] = [
		Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1),
		Vector2i(2, 0), Vector2i(-2, 0), Vector2i(0, 2), Vector2i(0, -2),
	]
	var n := offsets.size()
	for k in n:
		var cand := leader_tile + offsets[(k + idx_offset) % n]
		if Navigation._is_tile_navigable(sim, cand, floor_id):
			return cand
	return leader_tile


static func step_escorts(map: Node2D, _dt: float) -> void:
	if map == null or map.sim == null:
		return
	var leader: ColonistPawn = null
	if map.commander_mode and map.has_method("get_direct_controlled_pawn"):
		leader = map.get_direct_controlled_pawn()
	if leader == null:
		leader = Leadership.find_leader(map.colonists)
	if leader == null or leader.downed:
		return

	var l_tile := leader.get_tile_coords()
	var escorts := get_escorts(map.colonists)
	var stance := int(map.escort_stance) if ("escort_stance" in map) else EscortStance.FOLLOW
	var follow_r := 6.5 if stance == EscortStance.ENGAGE else FOLLOW_RADIUS_M
	var engage_r := 12.0 if stance == EscortStance.ENGAGE else ENGAGE_RADIUS_M

	for idx in escorts.size():
		var c := escorts[idx]
		if c == leader or c.is_on_strike or c.is_drafted:
			continue

		# 1. Sync floor_id when Leader enters/exits 2-layer buildings (unless Holding)
		if stance != EscortStance.HOLD and c.pos.floor_id != leader.pos.floor_id:
			var target_tile := _find_follow_tile(map.sim, l_tile, leader.pos.floor_id, idx)
			c.pos = WorldPosition.from_meters(
				map.sim.region_id,
				float(target_tile.x) + 0.5,
				float(target_tile.y) + 0.5,
				leader.pos.floor_id
			)
			c.clear_navigation()
			c.target_world_pos = null
			c.state = ColonistPawn.State.IDLE

		# 2. Auto-engage nearby zombies on same floor
		if map.zombie_mgr != null and not map.zombie_mgr.zombies.is_empty():
			var atk: Dictionary = map.zombie_mgr.colonist_attack_nearest(map.sim, c, {}, engage_r)
			if bool(atk.get("hit", false)):
				c.state = ColonistPawn.State.FIGHTING
				if float(atk.get("noise_m", 0.0)) > 0.0:
					map.zombie_mgr.alert_noise(c.pos, float(atk["noise_m"]))
				if "combat_tracers" in map:
					map.combat_tracers.append({"from": atk["from"], "to": atk["to"], "ttl": 0.16, "melee": bool(atk.get("melee", false))})
				if bool(atk.get("defeated", false)):
					Leadership.add_renown(map.colonists, 1)
				continue

		if stance == EscortStance.HOLD:
			continue

		# 3. Follow Leader within radius
		if c.pos.distance_meters_to(leader.pos) > follow_r:
			if c.nav_path_tiles.is_empty() or c.nav_path_tiles.back().distance_to(Vector2(l_tile)) > 3.5:
				var dest := _find_follow_tile(map.sim, l_tile, leader.pos.floor_id, idx)
				var path := Navigation.find_path(map.sim, c.get_tile_coords(), dest, leader.pos.floor_id)
				if not path.is_empty():
					c.nav_path_tiles = path
					c.target_world_pos = WorldPosition.from_meters(map.sim.region_id, float(dest.x) + 0.5, float(dest.y) + 0.5, leader.pos.floor_id)
					c.state = ColonistPawn.State.MOVING
