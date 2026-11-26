extends SceneTree

const MapScript := preload("res://scripts/world/world_m3_map.gd")
const OsmStreamer := preload("res://src/world/streaming/osm_on_demand_streamer.gd")
const ContainerUI := preload("res://src/colony/loot/container_inspector.gd")
const Stepper := preload("res://src/colony/pawn/colonist_sim_stepper.gd")
const SaveManager := preload("res://src/colony/save/colony_save_manager.gd")
const Leadership := preload("res://src/colony/pawn/colony_leadership.gd")

var failures: Array[String] = []


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		failures.append(msg)
		printerr("FAILED: ", msg)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	# 1. Giant untagged residential OSM block (32x28) parcelizes into multiple compact 1-2 story houses with furniture
	var res_chunk := ChunkData.new(ChunkKey.new("vietnam", 2, 2, 0), ChunkData.TileType.GRASS)
	var res_pts: Array[Vector2] = [Vector2(6, 6), Vector2(38, 6), Vector2(38, 34), Vector2(6, 34)]
	OsmStreamer.rasterize_massed_building_local(res_chunk, 128, 128, res_pts, "way/99003", {"role": "residential", "btype": "yes"})
	var parcel_bldgs: Array[Dictionary] = []
	var parcel_furn := 0
	for ent: Dictionary in res_chunk.entities:
		var k := String(ent.get("kind", ""))
		if k == "building":
			parcel_bldgs.append(ent)
			var b: Rect2i = ent["bounds"] as Rect2i
			_assert(b.size.x <= 10 and b.size.y <= 10, "Parcelized house must be compact <=10m (got %s)" % str(b.size))
		elif k == "furniture":
			parcel_furn += 1
	_assert(parcel_bldgs.size() >= 2, "Giant untagged residential block parcelizes into >=2 compact houses (got %d)" % parcel_bldgs.size())
	_assert(parcel_furn >= 4, "Parcelized houses include interior furniture props (got %d)" % parcel_furn)

	# 2. Explicit tagged supermarket stays unified with closed walls and interior shelves
	var sm_chunk := ChunkData.new(ChunkKey.new("vietnam", 3, 2, 0), ChunkData.TileType.GRASS)
	var sm_pts: Array[Vector2] = [Vector2(8, 8), Vector2(36, 8), Vector2(36, 32), Vector2(8, 32)]
	OsmStreamer.rasterize_massed_building_local(sm_chunk, 192, 128, sm_pts, "way/99002", {"role": "market", "btype": "supermarket"})
	var sm_bldgs := 0
	var sm_shelves := 0
	for ent: Dictionary in sm_chunk.entities:
		if String(ent.get("kind", "")) == "building":
			sm_bldgs += 1
		elif String(ent.get("kind", "")) == "furniture" and String(ent.get("prop_id", "")) == "shelf":
			sm_shelves += 1
	_assert(sm_bldgs == 1 and sm_shelves >= 2, "Explicit supermarket stays unified and gets interior shelves")

	# 3. ContainerInspector & [E] direct_interact_nearby + ColonyProgression milestone evaluation & Save/Load
	var scene := MapScript.new()
	root.add_child(scene)
	await process_frame
	scene._load_world_mode(false)
	await process_frame
	scene.set_process(false)
	scene.leader_dialog.hide()
	scene.autosave_enabled = false

	var sim: WorldSimulation = scene.sim
	var leader: ColonistPawn = scene.pawn
	var c_tile := leader.get_tile_coords() + Vector2i(1, 0)
	var c_ck := WorldPosition.from_meters(sim.region_id, float(c_tile.x) + 0.5, float(c_tile.y) + 0.5, 0).to_chunk_key()
	var c_chunk := sim.streamer.get_chunk(c_ck.region_id, c_ck.cx, c_ck.cy, 0)
	var test_fridge := {
		"entity_id": "test_fridge_1",
		"kind": "furniture",
		"prop_id": "fridge",
		"tile_x": c_tile.x,
		"tile_y": c_tile.y,
		"lootable": true,
		"looted": false,
		"items": ["food", "Water Bottle"],
	}
	c_chunk.add_entity(test_fridge)
	var found_c := ContainerUI.find_inspected_container(scene, c_tile)
	_assert(String(found_c.get("entity_id", "")) == "test_fridge_1" and not ContainerUI.is_entity_looted(sim, found_c), "ContainerInspector detects unlooted fridge")

	var loot_res := Stepper.direct_interact_nearby(scene, leader)
	_assert(bool(loot_res.get("ok", false)) and ContainerUI.is_entity_looted(sim, test_fridge), "[E] direct_interact_nearby loots furniture container")

	# Advance ColonyProgression Tier 1 -> Tier 2
	var sp_base := leader.get_tile_coords() + Vector2i(2, 2)
	scene.zones.paint_rect(sp_base, sp_base + Vector2i(1, 1), ZoneManager.ZoneType.STOCKPILE, 0)
	sim.spawn_ground_item("wood", 20, sp_base, 0)
	sim.streamer.set_entity_delta("extra_loot_2", {"looted": true})
	var renown_before: int = leader.renown
	var promoted := scene.progression.evaluate(scene)
	_assert(promoted and scene.progression.current_tier == 2 and leader.renown > renown_before, "ColonyProgression promotes Tier 1 -> Tier 2 and grants Renown")

	var sp := "user://test_scav_prog.json"
	var bp := "user://test_scav_prog.bak.json"
	SaveManager.save_to_file(scene, sp, bp)
	scene.progression.current_tier = 1
	var lr := SaveManager.load_from_file(scene, sp, bp)
	_assert(bool(lr.get("ok", false)) and scene.progression.current_tier == 2, "ColonyProgression tier persists across Save/Load")
	for p_clean: String in [sp, bp]:
		if FileAccess.file_exists(p_clean):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p_clean))

	scene.queue_free()
	await process_frame
	if failures.is_empty():
		print("ALL SCAVENGE & PROGRESSION TESTS PASSED")
		quit(0)
	else:
		quit(1)
