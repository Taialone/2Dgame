class_name ColonyCombatResolver
extends RefCounted
## Handles Mốc 7 colony combat resolution:
## - Colonist ranged/melee attacks with Line-of-Sight (LOS)
## - Sandbag cover damage mitigation
## - Zombie obstacle breaching (doors, player walls, structures)
## - Spike trap triggering and durability loss.

const ZOMBIE_RADIUS_MM := 220


static func can_stand_at(sim: WorldSimulation, east_mm: int, north_mm: int, floor_id: int) -> bool:
	var min_tx := int(WorldPosition.floor_divmod(east_mm - ZOMBIE_RADIUS_MM, WorldPosition.TILE_MM)["q"])
	var max_tx := int(WorldPosition.floor_divmod(east_mm + ZOMBIE_RADIUS_MM - 1, WorldPosition.TILE_MM)["q"])
	var min_ty := int(WorldPosition.floor_divmod(north_mm - ZOMBIE_RADIUS_MM, WorldPosition.TILE_MM)["q"])
	var max_ty := int(WorldPosition.floor_divmod(north_mm + ZOMBIE_RADIUS_MM - 1, WorldPosition.TILE_MM)["q"])
	for ty in range(min_ty, max_ty + 1):
		for tx in range(min_tx, max_tx + 1):
			var t := sim.streamer.get_tile_at(sim.region_id, tx, ty, floor_id)
			if t == -1 or ChunkData.is_blocking_tile(t):
				return false
	return true


static func has_sandbag_cover(sim: WorldSimulation, tile: Vector2i, floor_id: int) -> bool:
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var st := sim.streamer.get_placed_structure(sim.region_id, tile.x + dx, tile.y + dy, floor_id)
			if String(st.get("id", "")) == "sandbag":
				return true
	return false


static func has_line_of_sight(sim: WorldSimulation, a: WorldPosition, b: WorldPosition) -> bool:
	var dist := a.distance_meters_to(b)
	var steps := maxi(2, ceili(dist * 2.0))
	for s in range(1, steps):
		var t := float(s) / float(steps)
		var emm := roundi(lerpf(float(a.east_mm), float(b.east_mm), t))
		var nmm := roundi(lerpf(float(a.north_mm), float(b.north_mm), t))
		var tile := WorldPosition.new(sim.region_id, emm, nmm, a.floor_id).to_tile_coords()
		var tt := sim.streamer.get_tile_at(sim.region_id, tile.x, tile.y, a.floor_id)
		if tt == ChunkData.TileType.WALL or tt == ChunkData.TileType.DOOR_CLOSED:
			return false
	return true


static func colonist_attack_nearest(
	sim: WorldSimulation,
	zombies: Array[Dictionary],
	killed_ids: Dictionary,
	pawn: ColonistPawn,
	target_zombie: Dictionary = {},
	max_range_m: float = 7.5
) -> Dictionary:
	if sim == null or pawn == null or pawn.downed or pawn.on_expedition or pawn.attack_cooldown_sec > 0.0:
		return {"hit": false}

	var best_idx := -1
	var best_dist := max_range_m + 0.01
	var target_zid := String(target_zombie.get("id", "")) if not target_zombie.is_empty() else ""

	for i in zombies.size():
		var cand_z := zombies[i]
		var cand_zpos := cand_z["pos"] as WorldPosition
		if cand_zpos.floor_id != pawn.pos.floor_id:
			continue
		var d := pawn.pos.distance_meters_to(cand_zpos)
		if d > max_range_m:
			continue
		if target_zid != "" and String(cand_z["id"]) == target_zid:
			best_idx = i
			best_dist = d
			break
		if d < best_dist and has_line_of_sight(sim, pawn.pos, cand_zpos):
			best_dist = d
			best_idx = i

	if best_idx < 0:
		return {"hit": false}

	var z := zombies[best_idx]
	var zpos := z["pos"] as WorldPosition
	if best_dist > 1.8 and not has_line_of_sight(sim, pawn.pos, zpos):
		return {"hit": false}

	var is_melee := best_dist <= 1.8
	var dx := float(zpos.east_mm - pawn.pos.east_mm)
	var dy := float(zpos.north_mm - pawn.pos.north_mm)
	if dx != 0.0 or dy != 0.0:
		pawn.facing = Vector2(dx, dy).normalized()
	pawn.attack_cooldown_sec = 0.65 if is_melee else 0.85

	var dmg := 1 + (1 if int(pawn.skills.get("shooting" if not is_melee else "melee", 5)) >= 8 else 0)
	z["hp"] = int(z["hp"]) - dmg
	z["state"] = "chase"
	if is_melee and best_dist > 0.05:
		var push_e := roundi(pawn.facing.x * 900.0)
		var push_n := roundi(pawn.facing.y * 900.0)
		if can_stand_at(sim, zpos.east_mm + push_e, zpos.north_mm, zpos.floor_id):
			zpos.east_mm += push_e
		if can_stand_at(sim, zpos.east_mm, zpos.north_mm + push_n, zpos.floor_id):
			zpos.north_mm += push_n

	var defeated := int(z["hp"]) <= 0
	var to_pos := zpos.duplicate_pos()
	if defeated:
		killed_ids[String(z["id"])] = true
		zombies.remove_at(best_idx)
	return {
		"hit": true,
		"defeated": defeated,
		"melee": is_melee,
		"from": pawn.pos.duplicate_pos(),
		"to": to_pos,
	}


static func try_breach_obstacle(
	sim: WorldSimulation,
	obstacle_hp: Dictionary,
	tile: Vector2i,
	floor_id: int,
	z: Dictionary,
	room_detector: EnclosedRoomDetector,
	physics_root: Node2D,
	chunk_bodies: Dictionary
) -> Dictionary:
	var st := sim.streamer.get_placed_structure(sim.region_id, tile.x, tile.y, floor_id)
	var tt := sim.streamer.get_tile_at(sim.region_id, tile.x, tile.y, floor_id)
	var is_door := tt == ChunkData.TileType.DOOR_CLOSED
	var is_wall_override := false
	var cid := WorldPosition.from_meters(sim.region_id, float(tile.x) + 0.5, float(tile.y) + 0.5, floor_id).to_chunk_key().to_id()
	var local_idx := ((tile.y & 63) << 6) | (tile.x & 63)
	if tt == ChunkData.TileType.WALL and (sim.streamer.tile_overrides.get(cid, {}) as Dictionary).has(local_idx):
		is_wall_override = true
	var is_blocking_struct := not st.is_empty() and bool(st.get("blocks_movement", false))
	if not is_door and not is_wall_override and not is_blocking_struct:
		return {"hit": false}

	z["hit_cd"] = 1.15
	var dmg := 20
	if not st.is_empty():
		var cur_hp := int(st.get("hp", 100)) - dmg
		st["hp"] = cur_hp
		if cur_hp <= 0:
			var label := String(st.get("label", st.get("id", "Structure")))
			sim.streamer.remove_placed_structure(sim.region_id, tile.x, tile.y, floor_id)
			sim.streamer.remove_built_door(sim.region_id, tile.x, tile.y, floor_id)
			sim.streamer.set_tile_override(sim.region_id, tile.x, tile.y, floor_id, ChunkData.TileType.GRASS)
			var ck := WorldPosition.from_meters(sim.region_id, float(tile.x) + 0.5, float(tile.y) + 0.5, floor_id).to_chunk_key()
			ChunkColliderBuilder.rebuild_chunk_collider_and_nav(sim, ck, physics_root, chunk_bodies)
			if room_detector != null:
				room_detector.recompute_rooms_around(sim, tile, floor_id)
			return {"hit": true, "destroyed": true, "msg": "Zombie destroyed %s at %s!" % [label, tile]}
		return {"hit": true, "destroyed": false}

	var okey := "%s:%d:%d:%d" % [sim.region_id, tile.x, tile.y, floor_id]
	var ohp := int(obstacle_hp.get(okey, 80)) - dmg
	obstacle_hp[okey] = ohp
	if ohp <= 0:
		obstacle_hp.erase(okey)
		sim.streamer.remove_built_door(sim.region_id, tile.x, tile.y, floor_id)
		sim.streamer.set_tile_override(sim.region_id, tile.x, tile.y, floor_id, ChunkData.TileType.GRASS)
		var ck := WorldPosition.from_meters(sim.region_id, float(tile.x) + 0.5, float(tile.y) + 0.5, floor_id).to_chunk_key()
		ChunkColliderBuilder.rebuild_chunk_collider_and_nav(sim, ck, physics_root, chunk_bodies)
		if room_detector != null:
			room_detector.recompute_rooms_around(sim, tile, floor_id)
		return {"hit": true, "destroyed": true, "msg": "Zombie breached %s at %s!" % ["Door" if is_door else "Wall", tile]}
	return {"hit": true, "destroyed": false}


static func check_spike_trap(
	sim: WorldSimulation,
	z: Dictionary,
	physics_root: Node2D,
	chunk_bodies: Dictionary
) -> Dictionary:
	if float(z.get("trap_cd", 0.0)) > 0.0:
		return {"triggered": false}
	var zpos := z["pos"] as WorldPosition
	var ztile := zpos.to_tile_coords()
	var st := sim.streamer.get_placed_structure(sim.region_id, ztile.x, ztile.y, zpos.floor_id)
	if String(st.get("id", "")) != "spike_trap":
		return {"triggered": false}
	z["trap_cd"] = 0.75
	z["hp"] = int(z["hp"]) - 2
	var thp := int(st.get("hp", 70)) - 35
	st["hp"] = thp
	var world_changed := false
	if thp <= 0:
		sim.streamer.remove_placed_structure(sim.region_id, ztile.x, ztile.y, zpos.floor_id)
		var ck := zpos.to_chunk_key()
		ChunkColliderBuilder.rebuild_chunk_collider_and_nav(sim, ck, physics_root, chunk_bodies)
		world_changed = true
	return {
		"triggered": true,
		"world_changed": world_changed,
		"msg": "Spike Trap struck Zombie at %s!" % ztile,
	}
