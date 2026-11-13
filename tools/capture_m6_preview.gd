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

	# Home + Stockpile + Ground Items
	scene.zones.paint_rect(patch - Vector2i(1, 1), patch + Vector2i(5, 4), ZoneManager.ZoneType.HOME, 0)
	scene.zones.paint_rect(patch + Vector2i(0, 4), patch + Vector2i(2, 4), ZoneManager.ZoneType.STOCKPILE, 0)
	scene.sim.spawn_ground_item("wood", 45, patch + Vector2i(0, 4), 0)
	scene.sim.spawn_ground_item("scrap", 22, patch + Vector2i(1, 4), 0)
	scene.sim.spawn_ground_item("food", 10, patch + Vector2i(2, 4), 0)

	# Outdoor camp patio + sandbags + crate + workbench
	var patio_fl: Dictionary = scene.blueprints.place_blueprint(scene.sim.region_id, patch + Vector2i(1, 1), BlueprintManager.BuildableKind.WOOD_FLOOR, 0)
	scene.blueprints.complete_blueprint(patio_fl, scene.sim)
	var bed_bp: Dictionary = scene.blueprints.place_blueprint(scene.sim.region_id, patch + Vector2i(1, 1), BlueprintManager.BuildableKind.BED, 0)
	scene.blueprints.complete_blueprint(bed_bp, scene.sim)
	var sb_bp: Dictionary = scene.blueprints.place_blueprint(scene.sim.region_id, patch + Vector2i(3, 1), BlueprintManager.BuildableKind.SANDBAG, 0)
	scene.blueprints.complete_blueprint(sb_bp, scene.sim)
	var crate_bp: Dictionary = scene.blueprints.place_blueprint(scene.sim.region_id, patch + Vector2i(3, 3), BlueprintManager.BuildableKind.STORAGE_CRATE, 0)
	scene.blueprints.complete_blueprint(crate_bp, scene.sim)

	# 4 colonists with distinct Mốc 6 outfit palette variants positioned around camp
	scene.pawn.pos = WorldPosition.from_meters(scene.sim.region_id, float(patch.x) + 0.5, float(patch.y + 2) + 0.5, 0)
	var c2: ColonistPawn = scene.recruit_survivor({"display_name": "Mai", "role_title": "Builder", "palette_variant": 1, "entity_id": "m6_prev_c2", "work_priorities": {"doctor": 3, "construct": 1, "chop": 2, "plant": 0, "haul": 2, "clean": 4}}, patch + Vector2i(2, 2))
	c2.hp = 88.0
	var c3: ColonistPawn = scene.recruit_survivor({"display_name": "Hung", "role_title": "Scout", "palette_variant": 2, "entity_id": "m6_prev_c3", "work_priorities": {"doctor": 4, "construct": 2, "chop": 1, "plant": 2, "haul": 1, "clean": 0}}, patch + Vector2i(1, 3))
	c3.is_drafted = true
	var c4: ColonistPawn = scene.recruit_survivor({"display_name": "Lan", "role_title": "Medic", "palette_variant": 4, "entity_id": "m6_prev_c4", "work_priorities": {"doctor": 1, "construct": 4, "chop": 0, "plant": 2, "haul": 3, "clean": 2}}, patch + Vector2i(3, 2))
	c4.hp = 95.0

	# Unrescued SOS trapped survivor right in view + RESCUE_SURVIVOR ticket
	var sos_tile := patch + Vector2i(5, 2)
	var sos_ent := {
		"entity_id": "m6_prev_sos_1",
		"kind": "survivor",
		"tile_x": sos_tile.x,
		"tile_y": sos_tile.y,
		"floor_id": 0,
		"display_name": "Minh",
		"role_title": "Farmer",
		"palette_variant": 3,
		"rescued": false,
		"hp": 65.0,
	}
	scene.sim.streamer.add_dynamic_survivor(scene.sim.region_id, sos_tile.x, sos_tile.y, 0, sos_ent)
	JobRunner.designate_rescue_survivor(scene.sim, scene.scheduler, sos_ent, 0)

	# Center camera and open the Work Priorities Tab to verify full Mốc 6 HUD & actors
	scene.camera_focus_world_pos = WorldPosition.from_meters(scene.sim.region_id, float(patch.x + 2) + 0.5, float(patch.y + 2) + 0.5, 0)
	scene.colony_hud.show_work_tab = true
	scene.pawn.is_selected = true
	c3.is_selected = true
	scene.last_event_msg = "M6 Preview: 4 Colonists (v0/v1/v2/v4) + SOS Survivor [Minh] + Work Tab"
	scene._invalidate_terrain_cache()

	for _f in 4:
		await process_frame

	var img := root.get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.integration"))
	var out_path := ProjectSettings.globalize_path("res://.integration/m6_preview.png")
	img.save_png(out_path)
	print("SAVED M6 PREVIEW:", out_path)
	scene.queue_free()
	await process_frame
	quit(0)
