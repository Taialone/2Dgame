extends SceneTree

const JobRunner := preload("res://src/colony/jobs/colony_job_runner.gd")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var packed := load("res://scenes/world_m3_map.tscn") as PackedScene
	var scene := packed.instantiate() as Node2D
	root.add_child(scene)
	await process_frame
	scene._load_world_mode(false)
	await process_frame

	var origin: Vector2i = scene.pawn.get_tile_coords()
	var patch := origin + Vector2i(2, -1)
	for dy in range(-12, 14):
		for dx in range(-12, 14):
			var base := origin + Vector2i(dx, dy)
			var ok := true
			for py in range(-1, 7):
				for px in range(-1, 7):
					var c := base + Vector2i(px, py)
					if scene.sim.streamer.get_tile_at(scene.sim.region_id, c.x, c.y, 0) != ChunkData.TileType.GRASS or JobRunner.has_tree_at(scene.sim, c, 0):
						ok = false
						break
				if not ok:
					break
			if ok:
				patch = base
				break

	# Zones: Home, Stockpile, and Growing Zone with planted crops across growth stages
	scene.zones.paint_rect(patch - Vector2i(1, 1), patch + Vector2i(6, 5), ZoneManager.ZoneType.HOME, 0)
	scene.zones.paint_rect(patch + Vector2i(0, 4), patch + Vector2i(2, 4), ZoneManager.ZoneType.STOCKPILE, 0)
	scene.zones.paint_rect(patch + Vector2i(0, 5), patch + Vector2i(2, 5), ZoneManager.ZoneType.GROWING, 0)
	for gx in 3:
		var gt := patch + Vector2i(gx, 5)
		var gkey := ZoneManager.make_tile_key(scene.sim.region_id, gt, 0)
		scene.zones.tile_crops[gkey] = {"tile": gt, "floor_id": 0, "planted": true, "growth": 0.25 + float(gx) * 0.45}

	scene.sim.spawn_ground_item("wood", 42, patch + Vector2i(0, 4), 0)
	scene.sim.spawn_ground_item("scrap", 24, patch + Vector2i(1, 4), 0)
	scene.sim.spawn_ground_item("food", 14, patch + Vector2i(2, 4), 0)

	# Enclosed bedroom + Bed + Lamp + Perimeter Sandbags + Spike Traps
	for wt: Vector2i in [
		patch + Vector2i(0, 0), patch + Vector2i(1, 0), patch + Vector2i(2, 0),
		patch + Vector2i(0, 1),                         patch + Vector2i(2, 1),
		patch + Vector2i(0, 2),                         patch + Vector2i(2, 2),
	]:
		var bp: Dictionary = scene.blueprints.place_blueprint(scene.sim.region_id, wt, BlueprintManager.BuildableKind.WOOD_WALL, 0)
		scene.blueprints.complete_blueprint(bp, scene.sim)
	var fl_bp: Dictionary = scene.blueprints.place_blueprint(scene.sim.region_id, patch + Vector2i(1, 1), BlueprintManager.BuildableKind.WOOD_FLOOR, 0)
	scene.blueprints.complete_blueprint(fl_bp, scene.sim)
	var bed_bp: Dictionary = scene.blueprints.place_blueprint(scene.sim.region_id, patch + Vector2i(1, 1), BlueprintManager.BuildableKind.BED, 0)
	scene.blueprints.complete_blueprint(bed_bp, scene.sim)
	var door_bp: Dictionary = scene.blueprints.place_blueprint(scene.sim.region_id, patch + Vector2i(1, 2), BlueprintManager.BuildableKind.WOOD_DOOR, 0)
	scene.blueprints.complete_blueprint(door_bp, scene.sim)

	# Lamps + Sandbag defense line + Spike Traps
	for lt: Vector2i in [patch + Vector2i(3, 1), patch + Vector2i(4, 3)]:
		var l_bp: Dictionary = scene.blueprints.place_blueprint(scene.sim.region_id, lt, BlueprintManager.BuildableKind.LAMP, 0)
		scene.blueprints.complete_blueprint(l_bp, scene.sim)
	for st: Vector2i in [patch + Vector2i(4, 1), patch + Vector2i(4, 2)]:
		var s_bp: Dictionary = scene.blueprints.place_blueprint(scene.sim.region_id, st, BlueprintManager.BuildableKind.SANDBAG, 0)
		scene.blueprints.complete_blueprint(s_bp, scene.sim)
	for tt: Vector2i in [patch + Vector2i(5, 1), patch + Vector2i(5, 2), patch + Vector2i(5, 3)]:
		var t_bp: Dictionary = scene.blueprints.place_blueprint(scene.sim.region_id, tt, BlueprintManager.BuildableKind.SPIKE_TRAP, 0)
		scene.blueprints.complete_blueprint(t_bp, scene.sim)

	var ck: ChunkKey = scene.pawn.pos.to_chunk_key()
	ChunkColliderBuilder.rebuild_chunk_collider_and_nav(scene.sim, ck, scene.physics_root, scene.chunk_bodies)
	scene.room_detector.recompute_rooms_around(scene.sim, patch + Vector2i(1, 1), 0)

	# Colonists: Alex drafted at Sandbag defense, Mai sleeping in Bed, Hung guarding south
	scene.pawn.pos = WorldPosition.from_meters(scene.sim.region_id, float(patch.x + 3) + 0.5, float(patch.y + 2) + 0.5, 0)
	scene.pawn.hp = 88
	scene.pawn.hunger = 76.0
	scene.pawn.rest = 68.0
	scene.pawn.morale = 82.0
	scene.pawn.set_drafted(true)
	scene.pawn.is_selected = true

	var c2: ColonistPawn = scene.recruit_survivor({"display_name": "Mai", "role_title": "Builder", "palette_variant": 1, "entity_id": "m7_prev_c2"}, patch + Vector2i(1, 1))
	c2.state = ColonistPawn.State.SLEEPING
	c2.rest = 48.0
	var c3: ColonistPawn = scene.recruit_survivor({"display_name": "Hung", "role_title": "Scout", "palette_variant": 2, "entity_id": "m7_prev_c3"}, patch + Vector2i(3, 3))
	c3.set_drafted(true)

	# Switch into Night cycle, trigger Raid wave & add visible combat tracer toward incoming zombie
	scene.storyteller.elapsed_day_sec = ApocalypseStoryteller.SECONDS_PER_DAY * 0.72
	scene.storyteller.calculate_colony_wealth(scene.colonists.size(), scene.sim.streamer.placed_structures.size(), scene.sim.get_colony_resource_ledger(scene.zones).get("total", {}))
	var raider_pos := WorldPosition.from_meters(scene.sim.region_id, float(patch.x + 6) + 0.5, float(patch.y + 2) + 0.5, 0)
	scene.zombie_mgr.zombies.append({
		"id": "z_raid_preview_1",
		"chunk_id": ck.to_id(),
		"pos": raider_pos,
		"variant": 0,
		"hp": 2,
		"facing": Vector2(-1, 0),
		"state": "chase",
		"is_raider": true,
		"hit_cd": 0.0,
		"trap_cd": 0.0,
	})
	scene.trigger_storyteller_raid(3)
	scene.combat_tracers.append({"from": scene.pawn.pos.duplicate_pos(), "to": raider_pos, "ttl": 2.0, "melee": false})

	scene.camera_focus_world_pos = WorldPosition.from_meters(scene.sim.region_id, float(patch.x + 2) + 0.5, float(patch.y + 2) + 0.5, 0)
	scene.colony_hud.active_category = ColonyHud.ArchitectCategory.FURNITURE
	scene.colony_hud.selected_tool_id = "bp_spike_trap"
	scene.placement = "bp_spike_trap"
	scene._sync_all_indoor_buildings()
	scene._invalidate_terrain_cache()

	for _f in 4:
		await process_frame

	var img := root.get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.integration"))
	var out_path := ProjectSettings.globalize_path("res://.integration/m7_preview.png")
	img.save_png(out_path)
	print("SAVED M7 PREVIEW:", out_path)
	scene.queue_free()
	await process_frame
	quit(0)
