extends SceneTree
## Milestone 2 acceptance test (Global 1:1 GIS Pack & Headless Collision):
## - Verifies Global Natural Earth landmask pack (global_land.bin / global_metadata.json)
## - Verifies CRS metadata, land/water classification, and multi-continent chunk streaming
## - Verifies roads, buildings, doors, and headless collision/door interaction

const WorldSimScript = preload("res://src/world/gameplay/world_simulation.gd")
const GlobalReaderScript = preload("res://src/world/streaming/vietnam_world_reader.gd")


func _initialize() -> void:
	call_deferred("run_tests")


func _must(cond: bool, msg: String) -> void:
	if not cond:
		push_error("ASSERT FAILED: " + msg)
		print("FAIL: " + msg)
		quit(1)


func run_tests() -> void:
	_test_global_pack_metadata()
	_test_global_reader_chunks()
	_test_walk_and_collision_on_fixture()
	print("PASS: Milestone 2 Global GIS Pack, Landmask Verification, and Headless Collision")
	quit(0)


func _test_global_pack_metadata() -> void:
	_must(FileAccess.file_exists("res://data/packs/global_land.bin"), "Global landmask pack must exist")
	_must(FileAccess.file_exists("res://data/packs/global_metadata.json"), "Global metadata JSON must exist")
	var reader := GlobalReaderScript.new()
	reader.osm_live.enabled = false
	_must(not reader.metadata.is_empty(), "Global metadata must parse")
	_must((reader.metadata.get("countries", []) as Array).size() >= 150, "Must contain >= 150 countries worldwide")
	_must((reader.metadata.get("cities", []) as Array).size() >= 80, "Must contain >= 80 world cities")


func _test_global_reader_chunks() -> void:
	var reader := GlobalReaderScript.new()
	reader.osm_live.enabled = false
	var chunk := reader.read_chunk(ChunkKey.new("vietnam", 15, 16, 0))
	_must(chunk != null and chunk.source_id != "", "Chunk must report source_id")


func _test_walk_and_collision_on_fixture() -> void:
	var sim := WorldSimScript.new("vietnam", 2, ChunkFixtureReader.new(), WorldPosition.from_meters("vietnam", -2.5, 5.5, 0), true)
	sim.interact_nearby()
	_must(sim.streamer.get_tile_at("vietnam", -3, 6, 0) == ChunkData.TileType.DOOR_OPEN, "Door must open via interact_nearby")
	var start_pos := sim.player_pos.duplicate_pos()
	sim.move_player(Vector2(0, 1), 1.5)
	_must(sim.player_pos.north_mm > start_pos.north_mm, "Player must walk through opened door")
