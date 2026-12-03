class_name WorldZombieManager
extends RefCounted
## Lightweight deterministic zombie spawner, wander/chase AI, and raid waves.
## Combat, LOS, sandbag cover, trap triggers, and breaching are handled by ColonyCombatResolver.

const CombatResolver = preload("res://src/colony/combat/colony_combat_resolver.gd")

const ZOMBIE_RADIUS_MM := 220
const WANDER_SPEED_MPS := 0.95
const CHASE_SPEED_MPS := 1.85
const AGGRO_OUTDOOR_M := 15.0
const AGGRO_INDOOR_M := 7.0
const ATTACK_RANGE_M := 0.95
const MARKET_BOSS_ENABLED := false
const SHOVE_RANGE_M := 2.2
const ZOMBIE_MAX_HP := 3

var zombies: Array[Dictionary] = []
var spawned_chunks: Dictionary = {} # cid -> true
var killed_ids: Dictionary = {}     # zid -> true
var obstacle_hp: Dictionary = {}    # "region:x:y:floor" -> int (doors / wall overrides)
var player_hp: int = 100
var hit_flash_timer: float = 0.0
var _next_raid_seq: int = 1


static func _hash3(a: int, b: int, c: int) -> int:
	var h := (a * 374761393 + b * 668265263 + c * 1442695041) & 0x7FFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7FFFFFFF
	return h ^ (h >> 16)


func reset() -> void:
	zombies.clear()
	spawned_chunks.clear()
	killed_ids.clear()
	obstacle_hp.clear()
	player_hp = 100
	hit_flash_timer = 0.0
	_next_raid_seq = 1


func sync_with_loaded_chunks(sim: WorldSimulation, safe_spawn_pos: WorldPosition) -> void:
	var loaded := sim.streamer.loaded_chunks

	for i in range(zombies.size() - 1, -1, -1):
		if bool(zombies[i].get("is_boss", false)):
			continue
		var cid := String(zombies[i]["chunk_id"])
		if not loaded.has(cid):
			zombies.remove_at(i)
	for cid in spawned_chunks.keys():
		if not loaded.has(cid):
			spawned_chunks.erase(cid)

	var p_ck := sim.player_pos.to_chunk_key()
	for cid in loaded.keys():
		if spawned_chunks.has(cid):
			continue
		var chunk := loaded[cid] as ChunkData
		if chunk == null or chunk.key.floor_id != 0 or chunk.key.chebyshev_distance(p_ck) > 2:
			continue
		spawned_chunks[cid] = true
		_spawn_for_chunk(sim, chunk, safe_spawn_pos)


func _spawn_for_chunk(sim: WorldSimulation, chunk: ChunkData, safe_spawn_pos: WorldPosition) -> void:
	if chunk.key.floor_id != 0:
		return
	var base_tx := chunk.key.cx * ChunkData.SIZE
	var base_ty := chunk.key.cy * ChunkData.SIZE
	var h := _hash3(chunk.key.cx, chunk.key.cy, 913)
	var target_count := 2 if chunk.key.chebyshev_distance(safe_spawn_pos.to_chunk_key()) <= 1 else 1
	var spawned := 0

	for attempt in 14:
		if spawned >= target_count:
			break
		var ah := _hash3(chunk.key.cx, chunk.key.cy, attempt * 37 + 11)
		var lx := 4 + (ah % (ChunkData.SIZE - 8))
		var ly := 4 + ((ah >> 7) % (ChunkData.SIZE - 8))
		var t := chunk.get_tile(lx, ly)
		if t != ChunkData.TileType.ROAD and t != ChunkData.TileType.GRASS:
			continue
		var wx_m := float(base_tx + lx) + 0.5
		var wy_m := float(base_ty + ly) + 0.5
		var zpos := WorldPosition.from_meters(sim.region_id, wx_m, wy_m, chunk.key.floor_id)
		if zpos.distance_meters_to(safe_spawn_pos) < 8.5:
			continue
		if not _can_stand_at(sim, zpos.east_mm, zpos.north_mm, zpos.floor_id):
			continue
		var zid := "z:%d:%d:%d" % [chunk.key.cx, chunk.key.cy, attempt]
		if killed_ids.has(zid):
			continue
		var ang := float((h + attempt * 53) % 628) * 0.01
		zombies.append({
			"id": zid,
			"chunk_id": chunk.key.to_id(),
			"pos": zpos,
			"variant": (ah >> 3) % 3,
			"hp": ZOMBIE_MAX_HP,
			"facing": Vector2(cos(ang), sin(ang)),
			"state": "wander",
			"wander_dir": Vector2(cos(ang), sin(ang)),
			"wander_timer": 1.2 + float(ah % 20) * 0.1,
			"hit_cd": 0.0,
		})
		spawned += 1


func update(sim: WorldSimulation, delta: float, player_indoors: bool) -> bool:
	var any_moved := false
	if hit_flash_timer > 0.0:
		hit_flash_timer = maxf(0.0, hit_flash_timer - delta)
		any_moved = true

	var aggro_range := AGGRO_INDOOR_M if player_indoors else AGGRO_OUTDOOR_M
	var p_pos := sim.player_pos

	for i in zombies.size():
		var z := zombies[i]
		if bool(z.get("is_boss", false)) and not MARKET_BOSS_ENABLED:
			z["state"] = "wander"
			continue
		var zpos := z["pos"] as WorldPosition
		var hc := float(z["hit_cd"])
		if hc > 0.0:
			z["hit_cd"] = maxf(0.0, hc - delta)
		var atk_t := float(z.get("attack_anim_timer", 0.0))
		if atk_t > 0.0:
			z["attack_anim_timer"] = maxf(0.0, atk_t - delta)

		var dx_m := float(p_pos.east_mm - zpos.east_mm) / float(WorldPosition.TILE_MM)
		var dy_m := float(p_pos.north_mm - zpos.north_mm) / float(WorldPosition.TILE_MM)
		var dist := sqrt(dx_m * dx_m + dy_m * dy_m)
		if dist > 48.0:
			continue

		var move_dir := Vector2.ZERO
		var speed := WANDER_SPEED_MPS

		if dist <= aggro_range:
			z["state"] = "chase"
			if dist > 0.05:
				move_dir = Vector2(dx_m / dist, dy_m / dist)
				z["facing"] = move_dir
			speed = CHASE_SPEED_MPS
			if dist <= ATTACK_RANGE_M and float(z["hit_cd"]) <= 0.0:
				z["hit_cd"] = 1.1
				z["attack_anim_timer"] = 0.56
				var dmg_mult := int(z.get("damage_mult", 1))
				player_hp = maxi(0, player_hp - 12 * dmg_mult)
				hit_flash_timer = 0.25
				if player_hp == 0:
					player_hp = 100
		else:
			z["state"] = "wander"
			var wt := float(z["wander_timer"]) - delta
			if wt <= 0.0:
				var seed_h := _hash3(zpos.east_mm >> 8, zpos.north_mm >> 8, int(wt * 100.0) + i)
				var ang := float(seed_h % 628) * 0.01
				z["wander_dir"] = Vector2(cos(ang), sin(ang))
				z["wander_timer"] = 1.8 + float(seed_h % 25) * 0.1
			else:
				z["wander_timer"] = wt
			move_dir = z["wander_dir"] as Vector2
			z["facing"] = move_dir

		if move_dir.length_squared() > 0.001 and dist > 0.72:
			var step_mm_e := roundi(move_dir.x * speed * delta * float(WorldPosition.TILE_MM))
			var step_mm_n := roundi(move_dir.y * speed * delta * float(WorldPosition.TILE_MM))
			if step_mm_e != 0 and _can_stand_at(sim, zpos.east_mm + step_mm_e, zpos.north_mm, zpos.floor_id):
				zpos.east_mm += step_mm_e
				any_moved = true
			if step_mm_n != 0 and _can_stand_at(sim, zpos.east_mm, zpos.north_mm + step_mm_n, zpos.floor_id):
				zpos.north_mm += step_mm_n
				any_moved = true

	return any_moved


func alert_noise(noise_pos: WorldPosition, radius_m: float) -> int:
	if noise_pos == null or radius_m <= 0.0:
		return 0
	var alerted := 0
	for z: Dictionary in zombies:
		var zpos := z.get("pos") as WorldPosition
		if zpos == null or zpos.floor_id != noise_pos.floor_id:
			continue
		if zpos.distance_meters_to(noise_pos) <= radius_m:
			z["state"] = "chase"
			z["noise_pos"] = noise_pos.duplicate_pos()
			z["noise_timer"] = 10.0
			alerted += 1
	return alerted


func update_colony(
	sim: WorldSimulation,
	delta: float,
	colonists: Array,
	room_detector: EnclosedRoomDetector = null,
	physics_root: Node2D = null,
	chunk_bodies: Dictionary = {}
) -> Dictionary:
	var any_moved := false
	var world_changed := false
	var events: Array[String] = []
	if hit_flash_timer > 0.0:
		hit_flash_timer = maxf(0.0, hit_flash_timer - delta)
		any_moved = true

	var living: Array[ColonistPawn] = []
	for item in colonists:
		if item is ColonistPawn:
			var cp := item as ColonistPawn
			if not cp.downed and not cp.on_expedition and cp.hp > 0:
				living.append(cp)

	if not colonists.is_empty() and colonists[0] is ColonistPawn:
		player_hp = (colonists[0] as ColonistPawn).hp

	if living.is_empty():
		return {"moved": any_moved, "world_changed": false, "events": events}

	for i in range(zombies.size() - 1, -1, -1):
		var z := zombies[i]
		if bool(z.get("is_boss", false)) and not MARKET_BOSS_ENABLED:
			z["state"] = "wander"
			continue
		var zpos := z["pos"] as WorldPosition
		var hc := float(z.get("hit_cd", 0.0))
		if hc > 0.0:
			z["hit_cd"] = maxf(0.0, hc - delta)
		var atk_t := float(z.get("attack_anim_timer", 0.0))
		if atk_t > 0.0:
			z["attack_anim_timer"] = maxf(0.0, atk_t - delta)
			any_moved = true
		var tc := float(z.get("trap_cd", 0.0))
		if tc > 0.0:
			z["trap_cd"] = maxf(0.0, tc - delta)
		var nt := float(z.get("noise_timer", 0.0))
		if nt > 0.0:
			nt = maxf(0.0, nt - delta)
			z["noise_timer"] = nt
			if nt <= 0.0:
				z.erase("noise_pos")

		var target_pawn: ColonistPawn = null
		var best_dist := 999999.0
		for cp in living:
			if cp.pos.floor_id != zpos.floor_id:
				continue
			var d := zpos.distance_meters_to(cp.pos)
			if d < best_dist:
				best_dist = d
				target_pawn = cp

		var is_raider := bool(z.get("is_raider", false))
		var dx_m := 0.0
		var dy_m := 0.0
		var dist := 999999.0
		var aggro_range := -1.0
		var target_tile := Vector2i.ZERO
		if target_pawn != null:
			dx_m = float(target_pawn.pos.east_mm - zpos.east_mm) / float(WorldPosition.TILE_MM)
			dy_m = float(target_pawn.pos.north_mm - zpos.north_mm) / float(WorldPosition.TILE_MM)
			dist = sqrt(dx_m * dx_m + dy_m * dy_m)
			if not is_raider and dist > 48.0 and float(z.get("noise_timer", 0.0)) <= 0.0:
				continue
			target_tile = target_pawn.get_tile_coords()
			var target_indoors := (room_detector != null and room_detector.has_roof_at(target_tile)) or not sim.get_building_at(target_pawn.pos).is_empty()
			aggro_range = 96.0 if is_raider else (AGGRO_INDOOR_M if target_indoors else AGGRO_OUTDOOR_M)
		elif not is_raider and float(z.get("noise_timer", 0.0)) <= 0.0:
			continue

		var move_dir := Vector2.ZERO
		var speed := WANDER_SPEED_MPS
		if target_pawn != null and dist <= aggro_range:
			z["state"] = "chase"
			if dist > 0.05:
				move_dir = Vector2(dx_m / dist, dy_m / dist)
				z["facing"] = move_dir
			speed = CHASE_SPEED_MPS
			var on_tower := not CombatResolver.get_watchtower_at(sim, target_tile, target_pawn.pos.floor_id).is_empty()
			if on_tower and dist <= 1.65 and float(z["hit_cd"]) <= 0.0:
				var tower_breach := CombatResolver.try_breach_obstacle(sim, obstacle_hp, target_tile, target_pawn.pos.floor_id, z, room_detector, physics_root, chunk_bodies)
				if bool(tower_breach.get("hit", false)):
					any_moved = true
				if bool(tower_breach.get("destroyed", false)):
					world_changed = true
					events.append(String(tower_breach.get("msg", "")))
			elif not on_tower and dist <= ATTACK_RANGE_M and float(z["hit_cd"]) <= 0.0:
				z["hit_cd"] = 1.1
				z["attack_anim_timer"] = 0.56
				var dmg_mult := int(z.get("damage_mult", 1))
				var dmg := (8 if CombatResolver.has_sandbag_cover(sim, target_tile, target_pawn.pos.floor_id) else 12) * dmg_mult
				target_pawn.take_damage(dmg)
				player_hp = (colonists[0] as ColonistPawn).hp
				hit_flash_timer = 0.25
				if target_pawn.downed:
					var zlabel := String(z.get("display_name", "a zombie"))
					events.append("%s was downed by %s!" % [target_pawn.display_name, zlabel])
		elif float(z.get("noise_timer", 0.0)) > 0.0 and z.has("noise_pos"):
			var npos := z["noise_pos"] as WorldPosition
			var ndx := float(npos.east_mm - zpos.east_mm) / float(WorldPosition.TILE_MM)
			var ndy := float(npos.north_mm - zpos.north_mm) / float(WorldPosition.TILE_MM)
			var ndist := sqrt(ndx * ndx + ndy * ndy)
			if ndist > 0.5:
				z["state"] = "chase"
				move_dir = Vector2(ndx / ndist, ndy / ndist)
				z["facing"] = move_dir
				speed = CHASE_SPEED_MPS
			else:
				z["noise_timer"] = 0.0
				z.erase("noise_pos")
		else:
			z["state"] = "wander"
			var wt := float(z.get("wander_timer", 1.0)) - delta
			if wt <= 0.0:
				var seed_h := _hash3(zpos.east_mm >> 8, zpos.north_mm >> 8, int(wt * 100.0) + i)
				var ang := float(seed_h % 628) * 0.01
				z["wander_dir"] = Vector2(cos(ang), sin(ang))
				z["wander_timer"] = 1.8 + float(seed_h % 25) * 0.1
			else:
				z["wander_timer"] = wt
			move_dir = z["wander_dir"] as Vector2
			z["facing"] = move_dir

		if move_dir.length_squared() > 0.001 and dist > 0.72:
			var step_mm_e := roundi(move_dir.x * speed * delta * float(WorldPosition.TILE_MM))
			var step_mm_n := roundi(move_dir.y * speed * delta * float(WorldPosition.TILE_MM))
			var moved_x := false
			var moved_y := false
			if step_mm_e != 0 and _can_stand_at(sim, zpos.east_mm + step_mm_e, zpos.north_mm, zpos.floor_id):
				zpos.east_mm += step_mm_e
				any_moved = true
				moved_x = true
			if step_mm_n != 0 and _can_stand_at(sim, zpos.east_mm, zpos.north_mm + step_mm_n, zpos.floor_id):
				zpos.north_mm += step_mm_n
				any_moved = true
				moved_y = true

			if z["state"] == "chase" and (not moved_x or not moved_y) and float(z["hit_cd"]) <= 0.0:
				var probe_e := zpos.east_mm + roundi(move_dir.x * 650.0)
				var probe_n := zpos.north_mm + roundi(move_dir.y * 650.0)
				var probe_tile := WorldPosition.new(sim.region_id, probe_e, probe_n, zpos.floor_id).to_tile_coords()
				var breach := CombatResolver.try_breach_obstacle(sim, obstacle_hp, probe_tile, zpos.floor_id, z, room_detector, physics_root, chunk_bodies)
				if bool(breach.get("hit", false)):
					any_moved = true
				if bool(breach.get("destroyed", false)):
					world_changed = true
					events.append(String(breach.get("msg", "")))

		var trap_res := CombatResolver.check_spike_trap(sim, z, physics_root, chunk_bodies)
		if bool(trap_res.get("triggered", false)):
			world_changed = world_changed or bool(trap_res.get("world_changed", false))
			if String(trap_res.get("msg", "")) != "":
				events.append(String(trap_res["msg"]))
			if int(z["hp"]) <= 0:
				killed_ids[String(z["id"])] = true
				zombies.remove_at(i)

	if not living.is_empty() and colonists[0] is ColonistPawn:
		player_hp = (colonists[0] as ColonistPawn).hp

	return {"moved": any_moved, "world_changed": world_changed, "events": events}


func shove_nearby(sim: WorldSimulation, target_id: String = "") -> Dictionary:
	var p_pos := sim.player_pos
	var hit_count := 0
	var defeated := 0
	for i in range(zombies.size() - 1, -1, -1):
		var z := zombies[i]
		if bool(z.get("is_boss", false)) and not MARKET_BOSS_ENABLED:
			z["state"] = "wander"
			continue
		if target_id != "" and z["id"] != target_id:
			continue
		var zpos := z["pos"] as WorldPosition
		var dx_m := float(zpos.east_mm - p_pos.east_mm) / float(WorldPosition.TILE_MM)
		var dy_m := float(zpos.north_mm - p_pos.north_mm) / float(WorldPosition.TILE_MM)
		var dist := sqrt(dx_m * dx_m + dy_m * dy_m)
		if dist > SHOVE_RANGE_M:
			continue
		hit_count += 1
		var push_dir := Vector2(dx_m, dy_m).normalized() if dist > 0.05 else Vector2(1.0, 0.0)
		var push_e := roundi(push_dir.x * 1600.0)
		var push_n := roundi(push_dir.y * 1600.0)
		if _can_stand_at(sim, zpos.east_mm + push_e, zpos.north_mm, zpos.floor_id):
			zpos.east_mm += push_e
		if _can_stand_at(sim, zpos.east_mm, zpos.north_mm + push_n, zpos.floor_id):
			zpos.north_mm += push_n
		z["hp"] = int(z["hp"]) - 1
		z["hit_cd"] = 0.8
		if int(z["hp"]) <= 0:
			killed_ids[String(z["id"])] = true
			zombies.remove_at(i)
			defeated += 1
	return {"hits": hit_count, "defeated": defeated}


func spawn_wave_near_player(sim: WorldSimulation, count: int = 4) -> int:
	if sim == null or sim.player_pos == null or sim.player_pos.floor_id != 0:
		return 0
	var p_tile := sim.player_pos.to_tile_coords()
	var added := 0
	for a in range(count * 8):
		if added >= count:
			break
		var h := _hash3(p_tile.x + a * 3, p_tile.y - a * 5, zombies.size() + 77)
		var ox := (h % 19) - 9
		var oy := ((h >> 5) % 19) - 9
		if absi(ox) + absi(oy) < 5:
			continue
		var wx := p_tile.x + ox
		var wy := p_tile.y + oy
		var east_mm := wx * WorldPosition.TILE_MM + 500
		var north_mm := wy * WorldPosition.TILE_MM + 500
		if not _can_stand_at(sim, east_mm, north_mm, sim.player_pos.floor_id):
			continue
		var ck := WorldPosition.new(sim.region_id, east_mm, north_mm, sim.player_pos.floor_id).to_chunk_key()
		zombies.append({
			"id": "z_manual_%d_%d" % [Time.get_ticks_msec(), a],
			"chunk_id": ck.to_id(),
			"pos": WorldPosition.new(sim.region_id, east_mm, north_mm, sim.player_pos.floor_id),
			"variant": a % 3,
			"hp": ZOMBIE_MAX_HP,
			"facing": Vector2(-float(ox), -float(oy)).normalized(),
			"state": "chase",
			"wander_dir": Vector2(1.0, 0.0),
			"wander_timer": 1.5,
			"hit_cd": 0.0,
		})
		added += 1
	return added


func spawn_raid_wave(sim: WorldSimulation, target_pos: WorldPosition, count: int = 4) -> int:
	if sim == null or target_pos == null or target_pos.floor_id != 0:
		return 0
	var p_tile := target_pos.to_tile_coords()
	var added := 0
	var ring_min := 12
	var ring_max := 22
	for attempt in range(count * 16):
		if added >= count:
			break
		if attempt > count * 10:
			ring_min = 6
			ring_max = 14
		var h := _hash3(p_tile.x + attempt * 7, p_tile.y - attempt * 11, _next_raid_seq * 97 + zombies.size())
		var ang := float(h % 628) * 0.01
		var rad := float(ring_min + ((h >> 6) % maxi(1, ring_max - ring_min + 1)))
		var wx := p_tile.x + roundi(cos(ang) * rad)
		var wy := p_tile.y + roundi(sin(ang) * rad)
		var east_mm := wx * WorldPosition.TILE_MM + 500
		var north_mm := wy * WorldPosition.TILE_MM + 500
		if not _can_stand_at(sim, east_mm, north_mm, target_pos.floor_id):
			continue
		var ck := WorldPosition.new(sim.region_id, east_mm, north_mm, target_pos.floor_id).to_chunk_key()
		if not sim.streamer.loaded_chunks.has(ck.to_id()):
			continue
		zombies.append({
			"id": "z_raid_%d_%d" % [_next_raid_seq, added],
			"chunk_id": ck.to_id(),
			"pos": WorldPosition.new(sim.region_id, east_mm, north_mm, target_pos.floor_id),
			"variant": attempt % 3,
			"hp": ZOMBIE_MAX_HP,
			"facing": Vector2(float(p_tile.x - wx), float(p_tile.y - wy)).normalized(),
			"state": "chase",
			"is_raider": true,
			"wander_dir": Vector2(1.0, 0.0),
			"wander_timer": 1.5,
			"hit_cd": 0.0,
			"trap_cd": 0.0,
		})
		added += 1
	_next_raid_seq += 1
	return added


func colonist_attack_nearest(
	sim: WorldSimulation,
	pawn: ColonistPawn,
	target_zombie: Dictionary = {},
	max_range_m: float = 7.5
) -> Dictionary:
	return CombatResolver.colonist_attack_nearest(sim, zombies, killed_ids, pawn, target_zombie, max_range_m)


static func _has_sandbag_cover(sim: WorldSimulation, tile: Vector2i, floor_id: int) -> bool:
	return CombatResolver.has_sandbag_cover(sim, tile, floor_id)


static func _has_line_of_sight(sim: WorldSimulation, a: WorldPosition, b: WorldPosition) -> bool:
	return CombatResolver.has_line_of_sight(sim, a, b)


func ensure_market_boss(sim: WorldSimulation, market_entity_id: String, sz: Vector2i) -> Dictionary:
	if not MARKET_BOSS_ENABLED:
		return {}
	if sim == null or sim.streamer == null or market_entity_id == "":
		return {}
	var boss_id := "market_boss:" + market_entity_id
	if killed_ids.has(boss_id) or bool(sim.streamer.get_entity_delta(boss_id).get("killed", false)):
		return {}
	for z: Dictionary in zombies:
		if String(z.get("id", "")) == boss_id:
			return z
	var bx := float(floori(float(sz.x) * 0.45)) + 0.5
	var by := float(floori(float(sz.y) * 0.5)) + 0.5
	var bpos := WorldPosition.from_meters(sim.region_id, bx, by, 1)
	if not _can_stand_at(sim, bpos.east_mm, bpos.north_mm, 1):
		bpos = WorldPosition.from_meters(sim.region_id, float(maxi(2, sz.x - 4)) + 0.5, by, 1)
	var boss_hp := ZOMBIE_MAX_HP * 8
	var boss := {
		"id": boss_id,
		"boss_id": market_entity_id,
		"is_boss": true,
		"display_name": "Cashier #0",
		"chunk_id": ChunkKey.new(sim.region_id, 0, 0, 1).to_id(),
		"pos": bpos,
		"variant": 0,
		"hp": boss_hp,
		"max_hp": boss_hp,
		"damage_mult": 8,
		"no_knockback": true,
		"facing": Vector2(1.0, 0.0),
		"state": "wander",
		"wander_dir": Vector2(1.0, 0.0),
		"wander_timer": 1.5,
		"hit_cd": 0.0,
	}
	zombies.append(boss)
	return boss


func _can_stand_at(sim: WorldSimulation, east_mm: int, north_mm: int, floor_id: int) -> bool:
	return CombatResolver.can_stand_at(sim, east_mm, north_mm, floor_id)


func to_dict() -> Dictionary:
	var z_arr: Array[Dictionary] = []
	for z: Dictionary in zombies:
		var zp := z.get("pos") as WorldPosition
		var fac := z.get("facing", Vector2.RIGHT) as Vector2
		var wdir := z.get("wander_dir", Vector2.RIGHT) as Vector2
		z_arr.append({
			"id": String(z.get("id", "")),
			"chunk_id": String(z.get("chunk_id", "")),
			"pos": zp.to_dict() if zp != null else {},
			"variant": int(z.get("variant", 0)),
			"hp": int(z.get("hp", ZOMBIE_MAX_HP)),
			"facing_x": fac.x,
			"facing_y": fac.y,
			"state": String(z.get("state", "wander")),
			"is_raider": bool(z.get("is_raider", false)),
			"wander_dir_x": wdir.x,
			"wander_dir_y": wdir.y,
			"wander_timer": float(z.get("wander_timer", 1.0)),
			"hit_cd": float(z.get("hit_cd", 0.0)),
			"trap_cd": float(z.get("trap_cd", 0.0)),
		})
	return {
		"zombies": z_arr,
		"spawned_chunks": spawned_chunks.duplicate(true),
		"killed_ids": killed_ids.duplicate(true),
		"obstacle_hp": obstacle_hp.duplicate(true),
		"player_hp": player_hp,
		"next_raid_seq": _next_raid_seq,
	}


func from_dict(data: Dictionary) -> void:
	reset()
	spawned_chunks = Dictionary(data.get("spawned_chunks", {})).duplicate(true)
	killed_ids = Dictionary(data.get("killed_ids", {})).duplicate(true)
	var ohp: Dictionary = Dictionary(data.get("obstacle_hp", {}))
	for k in ohp.keys():
		obstacle_hp[String(k)] = int(ohp[k])
	player_hp = int(data.get("player_hp", 100))
	_next_raid_seq = maxi(1, int(data.get("next_raid_seq", 1)))
	for raw_z in data.get("zombies", []):
		if not (raw_z is Dictionary):
			continue
		var d := raw_z as Dictionary
		zombies.append({
			"id": String(d.get("id", "")),
			"chunk_id": String(d.get("chunk_id", "")),
			"pos": WorldPosition.from_dict(d.get("pos", {}) as Dictionary),
			"variant": int(d.get("variant", 0)),
			"hp": int(d.get("hp", ZOMBIE_MAX_HP)),
			"facing": Vector2(float(d.get("facing_x", 1.0)), float(d.get("facing_y", 0.0))),
			"state": String(d.get("state", "wander")),
			"is_raider": bool(d.get("is_raider", false)),
			"wander_dir": Vector2(float(d.get("wander_dir_x", 1.0)), float(d.get("wander_dir_y", 0.0))),
			"wander_timer": float(d.get("wander_timer", 1.0)),
			"hit_cd": float(d.get("hit_cd", 0.0)),
			"trap_cd": float(d.get("trap_cd", 0.0)),
		})
