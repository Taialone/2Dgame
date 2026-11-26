class_name ColonyTactics
extends RefCounted
## AoE-style RTS squad control groups, combat stances, formations, and tactical orders.

const Navigation = preload("res://src/colony/pawn/colony_navigation.gd")
const Leadership = preload("res://src/colony/pawn/colony_leadership.gd")

enum Formation {
	LINE = 0,
	COLUMN = 1,
	ESCORT_LEADER = 2,
}

const FORMATION_LABELS: Array[String] = ["Line", "Column", "Escort"]
const STANCE_LABELS: Array[String] = ["Aggressive", "Defensive", "Stand Ground"]


static func assign_control_group(map: Node2D, slot: int) -> int:
	if map == null or slot < 1 or slot > 5:
		return 0
	var ids: Array[String] = []
	for p: ColonistPawn in map._get_selected_colonists():
		if p != null and p.hp > 0:
			ids.append(p.pawn_id)
	if ids.is_empty():
		map.last_event_msg = "Select colonist(s) first to assign Group %d" % slot
		return 0
	map.control_groups[slot] = ids
	map.last_event_msg = "Control Group %d assigned (%d colonist%s)" % [slot, ids.size(), "" if ids.size() == 1 else "s"]
	return ids.size()


static func select_control_group(map: Node2D, slot: int) -> bool:
	if map == null or slot < 1 or slot > 5:
		return false
	var raw_ids: Array = map.control_groups.get(slot, []) as Array
	if raw_ids.is_empty():
		return false
	var matched: Array[ColonistPawn] = []
	for c_p: ColonistPawn in map.colonists:
		if c_p != null and c_p.hp > 0 and not c_p.on_expedition and raw_ids.has(c_p.pawn_id):
			matched.append(c_p)
	if matched.is_empty():
		return false
	for c_p: ColonistPawn in map.colonists:
		if c_p != null:
			c_p.is_selected = false
	for m: ColonistPawn in matched:
		m.is_selected = true
	map.pawn = matched[0]
	var now_ms: int = Time.get_ticks_msec()
	if slot == int(map.last_group_tap_slot) and (now_ms - int(map.last_group_tap_ms)) <= 450:
		map._focus_camera(matched[0].pos)
	map.last_group_tap_slot = slot
	map.last_group_tap_ms = now_ms
	map.last_event_msg = "Selected Control Group %d (%d)" % [slot, matched.size()]
	return true


static func _cardinal_forward(facing_dir: Vector2) -> Vector2i:
	if facing_dir.length_squared() < 0.0001:
		return Vector2i(1, 0)
	if absf(facing_dir.x) >= absf(facing_dir.y):
		return Vector2i(1 if facing_dir.x >= 0.0 else -1, 0)
	return Vector2i(0, 1 if facing_dir.y >= 0.0 else -1)


static func _formation_offsets(formation: int, fwd: Vector2i) -> Array[Vector2i]:
	var right := Vector2i(-fwd.y, fwd.x)
	var offs: Array[Vector2i] = []
	match formation:
		Formation.COLUMN:
			for row in range(0, 10):
				offs.append(-fwd * row)
			for row in range(0, 6):
				offs.append(-fwd * row + right)
				offs.append(-fwd * row - right)
		Formation.ESCORT_LEADER:
			offs.append(Vector2i.ZERO)
			for ring in range(1, 5):
				for dy in range(-ring, ring + 1):
					for dx in range(-ring, ring + 1):
						if maxi(absi(dx), absi(dy)) == ring:
							offs.append(Vector2i(dx, dy))
		_:
			for row in range(0, 4):
				offs.append(-fwd * row)
				for lat in range(1, 6):
					offs.append(-fwd * row + right * lat)
					offs.append(-fwd * row - right * lat)
	return offs


static func compute_formation_tiles(
	sim: WorldSimulation,
	pawns: Array[ColonistPawn],
	target_tile: Vector2i,
	formation: int,
	facing_dir: Vector2 = Vector2(1, 0)
) -> Dictionary:
	var result: Dictionary = {}
	if sim == null or pawns.is_empty():
		return result
	var fwd := _cardinal_forward(facing_dir)
	var offs := _formation_offsets(formation, fwd)
	var ordered: Array[ColonistPawn] = []
	if formation == Formation.ESCORT_LEADER:
		for p in pawns:
			if p != null and p.is_leader:
				ordered.append(p)
		for p in pawns:
			if p != null and not p.is_leader:
				ordered.append(p)
	else:
		for p in pawns:
			if p != null:
				ordered.append(p)

	var used: Dictionary = {}
	var target_walkable := sim.is_tile_walkable(target_tile.x, target_tile.y, ordered[0].pos.floor_id)
	for p in ordered:
		var floor_id := p.pos.floor_id
		var p_start := p.get_tile_coords()
		var chosen := Vector2i(2147483647, 2147483647)
		for off: Vector2i in offs:
			var cand := target_tile + off
			if used.has(cand) or not sim.is_tile_walkable(cand.x, cand.y, floor_id):
				continue
			if cand != target_tile and target_walkable and Navigation.find_path(sim, target_tile, cand, floor_id).is_empty():
				continue
			if cand != p_start and Navigation.find_path(sim, p_start, cand, floor_id).is_empty():
				continue
			chosen = cand
			break
		if chosen.x == 2147483647:
			for radius in range(0, 6):
				for dy in range(-radius, radius + 1):
					for dx in range(-radius, radius + 1):
						if maxi(absi(dx), absi(dy)) != radius:
							continue
						var cand := target_tile + Vector2i(dx, dy)
						if used.has(cand) or not sim.is_tile_walkable(cand.x, cand.y, floor_id):
							continue
						if cand != p_start and Navigation.find_path(sim, p_start, cand, floor_id).is_empty():
							continue
						chosen = cand
						break
					if chosen.x != 2147483647:
						break
				if chosen.x != 2147483647:
					break
		if chosen.x == 2147483647:
			chosen = p_start
		used[chosen] = true
		result[p.pawn_id] = chosen
	return result


static func _issue_pawn_path(map: Node2D, p: ColonistPawn, dest: Vector2i) -> bool:
	var start := p.get_tile_coords()
	if start == dest:
		p.clear_navigation()
		p.target_world_pos = null
		p.state = ColonistPawn.State.IDLE
		return true
	var path := Navigation.find_path(map.sim, start, dest, p.pos.floor_id)
	if path.is_empty():
		return false
	p.clear_navigation()
	p.nav_path_tiles = path.slice(Navigation.steering_index(map.sim, p.pos, path))
	p.target_world_pos = WorldPosition.new(map.sim.region_id, dest.x * 1000 + 500, dest.y * 1000 + 500, p.pos.floor_id)
	p.state = ColonistPawn.State.MOVING
	return true


static func order_hold_position(map: Node2D, pawns: Array[ColonistPawn]) -> int:
	if map == null or pawns.is_empty():
		return 0
	var count := 0
	for p in pawns:
		if p == null or p.downed:
			continue
		var job: JobTicket = map.scheduler.get_ticket(p.current_job_id)
		if job != null:
			job.release_reservation()
		p.set_drafted(true)
		p.combat_stance = ColonistPawn.CombatStance.STAND_GROUND
		p.tactical_order = ColonistPawn.TacticalOrder.HOLD_POSITION
		p.order_anchor_tile = p.get_tile_coords()
		p.clear_navigation()
		p.attack_target = {}
		count += 1
	if count > 0:
		map.last_event_msg = "Hold Position (%d) · Stand Ground" % count
		map._refresh_window()
	return count


static func order_attack_move(map: Node2D, pawns: Array[ColonistPawn], target_tile: Vector2i) -> int:
	if map == null or map.sim == null or pawns.is_empty():
		return 0
	var dest_map := compute_formation_tiles(map.sim, pawns, target_tile, int(map.active_formation), map.facing_dir)
	var count := 0
	for p in pawns:
		if p == null or p.downed:
			continue
		var job: JobTicket = map.scheduler.get_ticket(p.current_job_id)
		if job != null:
			job.release_reservation()
		p.set_drafted(true)
		p.tactical_order = ColonistPawn.TacticalOrder.ATTACK_MOVE
		var dest: Vector2i = dest_map.get(p.pawn_id, target_tile) as Vector2i
		p.order_anchor_tile = dest
		p.attack_target = {}
		if _issue_pawn_path(map, p, dest):
			count += 1
	if count > 0:
		map.last_event_msg = "Attack-Move ordered (%d) -> %s" % [count, str(target_tile)]
		map._refresh_window()
	return count


static func order_patrol(map: Node2D, pawns: Array[ColonistPawn], target_tile: Vector2i) -> int:
	if map == null or map.sim == null or pawns.is_empty():
		return 0
	var dest_map := compute_formation_tiles(map.sim, pawns, target_tile, int(map.active_formation), map.facing_dir)
	var count := 0
	for p in pawns:
		if p == null or p.downed:
			continue
		var job: JobTicket = map.scheduler.get_ticket(p.current_job_id)
		if job != null:
			job.release_reservation()
		p.set_drafted(true)
		p.tactical_order = ColonistPawn.TacticalOrder.PATROL
		p.patrol_point_a = p.get_tile_coords()
		p.patrol_point_b = dest_map.get(p.pawn_id, target_tile) as Vector2i
		p.patrol_heading_b = true
		p.attack_target = {}
		if _issue_pawn_path(map, p, p.patrol_point_b):
			count += 1
	if count > 0:
		map.last_event_msg = "Patrol ordered (%d) <-> %s" % [count, str(target_tile)]
		map._refresh_window()
	return count


static func cycle_stance(map: Node2D, pawns: Array[ColonistPawn]) -> int:
	if pawns.is_empty():
		return -1
	var next_s: int = (pawns[0].combat_stance + 1) % 3
	for p in pawns:
		if p != null:
			p.combat_stance = next_s
	if map != null:
		map.last_event_msg = "Combat Stance: %s" % STANCE_LABELS[next_s]
	return next_s
