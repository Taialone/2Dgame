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
			for py in range(-1, 6):
				for px in range(-1, 6):
					var c := base + Vector2i(px, py)
					if scene.sim.streamer.get_tile_at(scene.sim.region_id, c.x, c.y, 0) != ChunkData.TileType.GRASS or JobRunner.has_tree_at(scene.sim, c, 0):
						ok = false
						break
				if not ok:
					break
			if ok:
				patch = base
				break

	# Stockpile (green) + Home Zone (amber) + Ground Items
	scene.zones.paint_rect(patch - Vector2i(1, 1), patch + Vector2i(5, 3), ZoneManager.ZoneType.HOME, 0)
	scene.zones.paint_rect(patch + Vector2i(0, 4), patch + Vector2i(2, 5), ZoneManager.ZoneType.STOCKPILE, 0)
	scene.sim.spawn_ground_item("wood", 40, patch + Vector2i(0, 4), 0)
	scene.sim.spawn_ground_item("scrap", 18, patch + Vector2i(1, 4), 0)
	scene.sim.spawn_ground_item("food", 8, patch + Vector2i(2, 4), 0)

	# Build a finished enclosed room (floor, walls, door, bed) -> EnclosedRoomDetector roof
	var wall_tiles := [
		patch + Vector2i(0, 0), patch + Vector2i(1, 0), patch + Vector2i(2, 0),
		patch + Vector2i(0, 1),                         patch + Vector2i(2, 1),
		patch + Vector2i(0, 2),                         patch + Vector2i(2, 2),
	]
	for wt: Vector2i in wall_tiles:
		var bp: Dictionary = scene.blueprints.place_blueprint(scene.sim.region_id, wt, BlueprintManager.BuildableKind.WOOD_WALL, 0)
		scene.blueprints.complete_blueprint(bp, scene.sim)
	var floor_bp: Dictionary = scene.blueprints.place_blueprint(scene.sim.region_id, patch + Vector2i(1, 1), BlueprintManager.BuildableKind.WOOD_FLOOR, 0)
	scene.blueprints.complete_blueprint(floor_bp, scene.sim)
	var bed_bp: Dictionary = scene.blueprints.place_blueprint(scene.sim.region_id, patch + Vector2i(1, 1), BlueprintManager.BuildableKind.BED, 0)
	scene.blueprints.complete_blueprint(bed_bp, scene.sim)
	var door_bp: Dictionary = scene.blueprints.place_blueprint(scene.sim.region_id, patch + Vector2i(1, 2), BlueprintManager.BuildableKind.WOOD_DOOR, 0)
	scene.blueprints.complete_blueprint(door_bp, scene.sim)

	# Plus outdoor wood_floor patio + bed + sandbag + storage crate + Ghost Blueprints
	var patio_fl: Dictionary = scene.blueprints.place_blueprint(scene.sim.region_id, patch + Vector2i(3, 2), BlueprintManager.BuildableKind.WOOD_FLOOR, 0)
	scene.blueprints.complete_blueprint(patio_fl, scene.sim)
	var patio_bed: Dictionary = scene.blueprints.place_blueprint(scene.sim.region_id, patch + Vector2i(3, 2), BlueprintManager.BuildableKind.BED, 0)
	scene.blueprints.complete_blueprint(patio_bed, scene.sim)
	var sb_bp: Dictionary = scene.blueprints.place_blueprint(scene.sim.region_id, patch + Vector2i(4, 2), BlueprintManager.BuildableKind.SANDBAG, 0)
	scene.blueprints.complete_blueprint(sb_bp, scene.sim)
	var crate_bp: Dictionary = scene.blueprints.place_blueprint(scene.sim.region_id, patch + Vector2i(3, 4), BlueprintManager.BuildableKind.STORAGE_CRATE, 0)
	scene.blueprints.complete_blueprint(crate_bp, scene.sim)

	scene.blueprints.place_blueprint(scene.sim.region_id, patch + Vector2i(4, 0), BlueprintManager.BuildableKind.METAL_WALL, 0)
	var wb_bp: Dictionary = scene.blueprints.place_blueprint(scene.sim.region_id, patch + Vector2i(4, 1), BlueprintManager.BuildableKind.WORKBENCH, 0)
	wb_bp["work_left_sec"] = 2.0

	var ck: ChunkKey = scene.pawn.pos.to_chunk_key()
	ChunkColliderBuilder.rebuild_chunk_collider_and_nav(scene.sim, ck, scene.physics_root, scene.chunk_bodies)
	scene.room_detector.recompute_rooms_around(scene.sim, patch + Vector2i(1, 1), 0)
	scene.camera_focus_world_pos = WorldPosition.from_meters(scene.sim.region_id, float(patch.x + 2) + 0.5, float(patch.y + 2) + 0.5, 0)
	scene.colony_hud.active_category = ColonyHud.ArchitectCategory.STRUCTURE
	scene.colony_hud.selected_tool_id = "bp_wood_wall"
	scene.placement = "bp_wood_wall"
	scene._invalidate_terrain_cache()

	for _f in 4:
		await process_frame

	var img := root.get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.integration"))
	var out_path := ProjectSettings.globalize_path("res://.integration/m5_preview.png")
	img.save_png(out_path)
	print("SAVED M5 PREVIEW:", out_path)
	scene.queue_free()
	await process_frame
	quit(0)
