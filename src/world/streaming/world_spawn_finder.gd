class_name WorldSpawnFinder
extends RefCounted
## Handles world-mode initialization, starter colony supply drops,
## chunk StaticBody2D collider synchronization, and visible survivor queries.

const WorldSimScript = preload("res://src/world/gameplay/world_simulation.gd")
const VietnamReader = preload("res://src/world/streaming/vietnam_world_reader.gd")
const Coordinates = preload("res://src/world/core/uit_coordinates.gd")


static func create_world_simulation(national_mode: bool, initial_pos: WorldPosition, auto_gen_houses: bool) -> Dictionary:
	if national_mode:
		var reader := VietnamReader.new()
		var spawn: WorldPosition = initial_pos if initial_pos != null else reader.spawn_in_major_city(RandomNumberGenerator.new(), auto_gen_houses, "VNM")
		var sim := WorldSimScript.new("vietnam", ChunkStreamer.SIM_RADIUS, reader, spawn, true, auto_gen_houses)
		var msg := "Vietnam · Spawn %s · Natural Earth + VN OSM" % str(spawn.to_tile_coords())
		return {"sim": sim, "msg": msg}
	var sim_fix := WorldSimScript.new(
		"asia_uit_sample",
		ChunkStreamer.VISIBLE_RADIUS,
		ChunkFixtureReader.new(),
		WorldPosition.from_meters("asia_uit_sample", -4.0, 0.0, 0),
		true,
		auto_gen_houses
	)
	return {
		"sim": sim_fix,
		"msg": "M1 Fixture Map 128x128m (Auto-Gen Houses + Zombies + Colliders + Cutaway)",
	}


static func spawn_starter_colony_supplies(sim: WorldSimulation, pawn: ColonistPawn) -> void:
	var base := pawn.get_tile_coords()
	var drops := [
		["wood", 25, Vector2i(1, 0)],
		["scrap", 15, Vector2i(-1, 0)],
		["food", 6, Vector2i(0, 1)],
	]
	for d in drops:
		var offset := d[2] as Vector2i
		var candidate := base + offset
		var t := sim.streamer.get_tile_at(sim.region_id, candidate.x, candidate.y, pawn.pos.floor_id)
		if t < 0 or ChunkData.is_blocking_tile(t):
			candidate = base
		sim.spawn_ground_item(String(d[0]), int(d[1]), candidate, pawn.pos.floor_id)


static func collect_visible_unrescued_survivors(sim: WorldSimulation) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	if sim == null or sim.streamer == null:
		return results
	var seen: Dictionary = {}
	for chunk: ChunkData in sim.streamer.loaded_chunks.values():
		for ent in chunk.entities:
			if String(ent.get("kind", "")) != "survivor":
				continue
			var eid := String(ent.get("entity_id", ""))
			if eid == "" or seen.has(eid):
				continue
			seen[eid] = true
			if bool(sim.streamer.get_entity_delta(eid).get("rescued", false)) or bool(ent.get("rescued", false)):
				continue
			results.append(ent)
	return results


static func sync_physics_bodies_for_loaded_chunks(sim: WorldSimulation, physics_root: Node2D, chunk_bodies: Dictionary) -> void:
	if sim == null or not (sim.streamer is AsyncChunkStreamer):
		return
	var async_s := sim.streamer as AsyncChunkStreamer
	for cid in chunk_bodies.keys():
		if not async_s.loaded_chunks.has(cid):
			var b: Node = chunk_bodies[cid]
			if is_instance_valid(b):
				b.queue_free()
			chunk_bodies.erase(cid)
	for cid in async_s.loaded_chunks.keys():
		if not chunk_bodies.has(cid) and async_s.chunk_colliders.has(cid):
			var chunk := async_s.loaded_chunks[cid] as ChunkData
			var body := ChunkColliderBuilder.create_chunk_static_body(
				chunk,
				async_s.chunk_colliders[cid],
				sim.floating_origin.origin_east_mm,
				sim.floating_origin.origin_north_mm
			)
			physics_root.add_child(body)
			chunk_bodies[cid] = body


static func reposition_physics_bodies_after_origin_shift(sim: WorldSimulation, chunk_bodies: Dictionary) -> void:
	if sim == null or not (sim.streamer is AsyncChunkStreamer):
		return
	for cid in chunk_bodies.keys():
		var body := chunk_bodies[cid] as StaticBody2D
		var chunk := sim.streamer.loaded_chunks.get(cid, null) as ChunkData
		if is_instance_valid(body) and chunk != null:
			var base_e := float(chunk.key.origin_east_mm() - sim.floating_origin.origin_east_mm) / 1000.0
			var base_n := float(chunk.key.origin_north_mm() - sim.floating_origin.origin_north_mm) / 1000.0
			body.position = Vector2(base_e * ChunkColliderBuilder.PHYSICS_SCALE, base_n * ChunkColliderBuilder.PHYSICS_SCALE)


static func update_door_physics_shape(sim: WorldSimulation, chunk_bodies: Dictionary, entity_id: String, is_open: bool) -> void:
	var nearby := sim.streamer.find_entities_near(sim.player_pos, 3.0)
	for ent in nearby:
		if String(ent.get("entity_id", "")) == entity_id and ent.has("tile_x"):
			var tx := int(ent["tile_x"])
			var ty := int(ent["tile_y"])
			var cx_s := WorldPosition.floor_divmod(tx, ChunkData.SIZE)
			var cy_s := WorldPosition.floor_divmod(ty, ChunkData.SIZE)
			var key := ChunkKey.new(sim.region_id, int(cx_s["q"]), int(cy_s["q"]), sim.player_pos.floor_id)
			var body := chunk_bodies.get(key.to_id(), null) as StaticBody2D
			if is_instance_valid(body):
				var node := body.get_node_or_null("Door_%d_%d" % [int(cx_s["r"]), int(cy_s["r"])]) as CollisionShape2D
				if node != null:
					node.disabled = is_open


static func find_walkable_tile_near(sim: WorldSimulation, center: Vector2i, floor_id: int, used: Dictionary, max_r: int = 24) -> Dictionary:
	for r in range(0, max_r + 1):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var cand := center + Vector2i(dx, dy)
				if not used.has(cand) and sim._can_stand_at(cand.x * 1000 + 500, cand.y * 1000 + 500, floor_id):
					return {"found": true, "tile": cand}
	return {"found": false}


static func is_near_vietnam_land(reader: VietnamReader, cx: int, cy: int) -> bool:
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if reader.is_land_chunk(cx + dx, cy + dy):
				return true
	return false


static func submit_admin(map: Node2D) -> void:
	map.admin_request += 1
	if not map.use_national_map or not (map.sim.streamer.reader is VietnamReader):
		map.admin_feedback.text = "Switch to the Asia map [M] to use GPS Teleport."
		return
	var reader := map.sim.streamer.reader as VietnamReader
	var parsed: Dictionary = Coordinates.parse_google_maps(map.admin_input.text, reader.metadata)
	if not bool(parsed.get("ok", false)):
		map.admin_feedback.text = String(parsed.get("error", "Check coordinates and Asia bounds."))
		return
	var dest := parsed["pos"] as WorldPosition
	var ck := dest.to_chunk_key()
	if not is_near_vietnam_land(reader, ck.cx, ck.cy):
		map.admin_feedback.text = "Coordinates are outside Asia land bounds."
		return
	map._focus_camera(dest)
	var prov: String = Coordinates.get_province_name(dest, reader.metadata)
	if map.admin_pawn.button_pressed:
		await complete_colonist_teleport(map, int(map.admin_request), dest, float(parsed["lat"]), float(parsed["lon"]), prov)
		return
	map.last_event_msg = "Camera: %s (%.6f, %.6f)" % [prov, float(parsed["lat"]), float(parsed["lon"])]
	map.admin_dialog.hide()
	map.queue_redraw()


static func complete_colonist_teleport(map: Node2D, request: int, dest: WorldPosition, lat: float, lon: float, prov: String) -> void:
	var stream := map.sim.streamer as AsyncChunkStreamer
	var chunk_id := dest.to_chunk_key().to_id()
	if not stream.loaded_chunks.has(chunk_id):
		map.admin_feedback.text = "Loading %s…" % (prov if prov != "" else "destination")
		while not stream.loaded_chunks.has(chunk_id):
			await map.get_tree().process_frame
			if request != int(map.admin_request):
				return
	var targets: Array[ColonistPawn] = map._get_selected_colonists()
	if targets.is_empty() and map.pawn != null:
		targets.append(map.pawn)
	var used: Dictionary = {}
	var moved := 0
	var primary: WorldPosition = null
	for c_pawn: ColonistPawn in targets:
		if c_pawn == null:
			continue
		var snap := find_walkable_tile_near(map.sim, dest.to_tile_coords(), dest.floor_id, used)
		if not bool(snap.get("found", false)):
			continue
		var st := snap["tile"] as Vector2i
		used[st] = true
		var old_job: JobTicket = map.scheduler.get_ticket(c_pawn.current_job_id)
		if old_job != null:
			old_job.release_reservation()
		c_pawn.current_job_id = ""
		c_pawn.active_need_goal = ""
		c_pawn.clear_navigation()
		c_pawn.state = ColonistPawn.State.IDLE
		c_pawn.pos = WorldPosition.new(map.sim.region_id, st.x * 1000 + 500, st.y * 1000 + 500, dest.floor_id)
		if primary == null:
			primary = c_pawn.pos
		moved += 1
	if moved == 0:
		map.admin_feedback.text = "Camera arrived at %s, no walkable tile within 24 m." % prov
		return
	map.attack_target = {}
	map.sim.player_pos = map.pawn.pos if map.pawn != null else primary
	map.safe_spawn_pos = map.sim.player_pos.duplicate_pos()
	if primary != null and primary.distance_meters_to(dest) > 1.5:
		map._focus_camera(primary)
	else:
		map._refresh_window()
	map.zombie_mgr.sync_with_loaded_chunks(map.sim, map.safe_spawn_pos)
	map._sync_all_indoor_buildings()
	map.last_event_msg = "Teleported %d colonist(s) -> %s (%.6f, %.6f)" % [moved, prov, lat, lon]
	map.admin_dialog.hide()
	map.queue_redraw()
