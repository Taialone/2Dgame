class_name BlueprintManager
extends RefCounted
## Quản lý đặt bản vẽ xây dựng (Ghost Blueprints) trên lưới tile Isometric 1m×1m (Mốc 5).
## Kiểm tra ô hợp lệ, theo dõi nguyên liệu Pawn mang tới, và khi xây xong thì ghi nhận
## vào WorldSimulation (tile_overrides / placed_structures / built_doors) kèm cập nhật collider/AStarGrid2D.

enum BuildableKind {
	WOOD_WALL = 0,
	METAL_WALL = 1,
	WOOD_DOOR = 2,
	WOOD_FLOOR = 3,
	SANDBAG = 4,
	BED = 5,
	WORKBENCH = 6,
	STORAGE_CRATE = 7,
	SPIKE_TRAP = 8,
	LAMP = 9,
	GENERATOR = 10,
	FRIDGE = 11,
	WATCHTOWER = 12,
	GATE = 13,
}

const CATALOG: Dictionary = {
	BuildableKind.WOOD_WALL: {
		"id": "wood_wall",
		"label": "Wood Wall",
		"cost": {"wood": 5},
		"work_sec": 2.5,
		"blocks_movement": true,
		"encloses_room": true,
		"hp": 120,
	},
	BuildableKind.METAL_WALL: {
		"id": "metal_wall",
		"label": "Metal Wall",
		"cost": {"scrap": 5},
		"work_sec": 3.5,
		"blocks_movement": true,
		"encloses_room": true,
		"hp": 240,
	},
	BuildableKind.WOOD_DOOR: {
		"id": "wood_door",
		"label": "Wood Door",
		"cost": {"wood": 6},
		"work_sec": 2.5,
		"blocks_movement": false,
		"encloses_room": true,
		"hp": 100,
	},
	BuildableKind.WOOD_FLOOR: {
		"id": "wood_floor",
		"label": "Wood Floor",
		"cost": {"wood": 2},
		"work_sec": 1.5,
		"blocks_movement": false,
		"encloses_room": false,
		"hp": 80,
	},
	BuildableKind.SANDBAG: {
		"id": "sandbag",
		"label": "Sandbag",
		"cost": {"scrap": 3},
		"work_sec": 2.0,
		"blocks_movement": false,
		"encloses_room": false,
		"hp": 160,
	},
	BuildableKind.BED: {
		"id": "bed",
		"label": "Bed",
		"cost": {"wood": 8},
		"work_sec": 3.0,
		"blocks_movement": false,
		"encloses_room": false,
		"hp": 90,
	},
	BuildableKind.WORKBENCH: {
		"id": "workbench",
		"label": "Workbench",
		"cost": {"wood": 10, "scrap": 5},
		"work_sec": 4.0,
		"blocks_movement": true,
		"encloses_room": false,
		"hp": 140,
	},
	BuildableKind.STORAGE_CRATE: {
		"id": "storage_crate",
		"label": "Storage Crate",
		"cost": {"wood": 6},
		"work_sec": 2.0,
		"blocks_movement": true,
		"encloses_room": false,
		"hp": 100,
	},
	BuildableKind.SPIKE_TRAP: {
		"id": "spike_trap",
		"label": "Spike Trap",
		"cost": {"wood": 4, "scrap": 2},
		"work_sec": 2.0,
		"blocks_movement": false,
		"encloses_room": false,
		"hp": 70,
	},
	BuildableKind.LAMP: {
		"id": "lamp",
		"label": "Lamp",
		"cost": {"scrap": 3},
		"work_sec": 1.5,
		"blocks_movement": false,
		"encloses_room": false,
		"hp": 60,
	},
	BuildableKind.GENERATOR: {
		"id": "generator",
		"label": "Generator",
		"cost": {"wood": 8, "scrap": 8},
		"work_sec": 3.5,
		"blocks_movement": true,
		"encloses_room": false,
		"hp": 180,
	},
	BuildableKind.FRIDGE: {
		"id": "fridge",
		"label": "Fridge",
		"cost": {"wood": 4, "scrap": 6},
		"work_sec": 2.5,
		"blocks_movement": true,
		"encloses_room": false,
		"hp": 120,
	},
	BuildableKind.WATCHTOWER: {
		"id": "watchtower",
		"label": "Watchtower",
		"cost": {"wood": 12, "scrap": 6},
		"work_sec": 4.5,
		"blocks_movement": false,
		"blocks_zombies": true,
		"encloses_room": false,
		"hp": 220,
		"range_bonus_m": 5.0,
		"vision_bonus_m": 6.0,
	},
	BuildableKind.GATE: {
		"id": "gate",
		"label": "Base Gate",
		"cost": {"wood": 10, "scrap": 8},
		"work_sec": 3.5,
		"blocks_movement": false,
		"blocks_zombies": true,
		"encloses_room": true,
		"hp": 260,
	},
}

## Lưu bản vẽ theo khóa chuỗi "%s:%d:%d:%d" % [region_id, tile_x, tile_y, floor_id]
var blueprints: Dictionary = {}


static func make_tile_key(region_id: String, tile: Vector2i, floor_id: int = 0) -> String:
	return "%s:%d:%d:%d" % [region_id, tile.x, tile.y, floor_id]


func clear() -> void:
	blueprints.clear()


func has_blueprint_at(region_id: String, tile: Vector2i, floor_id: int = 0) -> bool:
	return blueprints.has(make_tile_key(region_id, tile, floor_id))


func get_blueprint_at(region_id: String, tile: Vector2i, floor_id: int = 0) -> Dictionary:
	return blueprints.get(make_tile_key(region_id, tile, floor_id), {}) as Dictionary


func get_placement_error(sim: WorldSimulation, tile: Vector2i, kind: int, floor_id: int = 0) -> String:
	if not CATALOG.has(kind):
		return "Choose a building tool"
	if has_blueprint_at(sim.region_id, tile, floor_id):
		return "Blueprint already here"
	var ground := sim.streamer.get_tile_at(sim.region_id, tile.x, tile.y, floor_id)
	if ground < 0:
		return "Terrain still loading"
	var structure := sim.streamer.get_placed_structure(sim.region_id, tile.x, tile.y, floor_id)
	var door_replaces_wall := kind == BuildableKind.WOOD_DOOR and ground == ChunkData.TileType.WALL
	if not structure.is_empty() and String(structure.get("id", "")) != "wood_floor" and not door_replaces_wall:
		return "Existing structure · deconstruct it first"
	if String(structure.get("id", "")) == "wood_floor" and kind == BuildableKind.WOOD_FLOOR:
		return "Floor already built"
	if ChunkData.is_blocking_tile(ground) and not door_replaces_wall:
		return "Blocked terrain"
	return ""


func cancel_blueprint(sim: WorldSimulation, tile: Vector2i, floor_id: int = 0) -> bool:
	var bp := get_blueprint_at(sim.region_id, tile, floor_id)
	if bp.is_empty():
		return false
	for material in (bp["delivered_materials"] as Dictionary):
		sim.spawn_ground_item(String(material), int(bp["delivered_materials"][material]), tile, floor_id)
	return remove_blueprint(sim.region_id, tile, floor_id)


static func get_status(bp: Dictionary, scheduler: ColonyJobScheduler, colonists: Array[ColonistPawn], paused: bool) -> String:
	if paused:
		return "Paused · Space to start construction"
	var builders := 0
	for colonist in colonists:
		if not colonist.is_drafted and not colonist.downed and int(colonist.work_priorities.get("construct", 0)) > 0:
			builders += 1
	if builders == 0:
		return "No available builder · R/F: undraft · Tab: enable Construct"
	var reason := String(bp.get("waiting_reason", ""))
	if reason != "":
		return reason
	for ticket in scheduler.get_tickets_at_tile(bp["tile"]):
		if ticket.job_type == JobTicket.JobType.CONSTRUCT_BLUEPRINT and ticket.assigned_pawn_id != "":
			return "Building" if is_materials_ready(bp) else "Builder collecting and delivering materials"
	return "Waiting for builder" if is_materials_ready(bp) else "Waiting for materials and builder"


func place_blueprint(
	region_id: String,
	tile: Vector2i,
	kind: int,
	floor_id: int = 0
) -> Dictionary:
	var key := make_tile_key(region_id, tile, floor_id)
	if blueprints.has(key) or not CATALOG.has(kind):
		return {}
	var spec: Dictionary = CATALOG[kind]
	var wpos := WorldPosition.from_meters(region_id, float(tile.x) + 0.5, float(tile.y) + 0.5, floor_id)
	var bp := {
		"key": key,
		"region_id": region_id,
		"tile": tile,
		"floor_id": floor_id,
		"pos": wpos,
		"kind": kind,
		"id": spec["id"],
		"label": spec["label"],
		"required_materials": (spec["cost"] as Dictionary).duplicate(),
		"delivered_materials": {},
		"work_left_sec": float(spec["work_sec"]),
		"work_total_sec": float(spec["work_sec"]),
		"blocks_movement": bool(spec.get("blocks_movement", false)),
		"blocks_zombies": bool(spec.get("blocks_zombies", false)),
		"encloses_room": bool(spec.get("encloses_room", false)),
		"hp": int(spec.get("hp", 100)),
		"range_bonus_m": float(spec.get("range_bonus_m", 0.0)),
		"vision_bonus_m": float(spec.get("vision_bonus_m", 0.0)),
	}
	blueprints[key] = bp
	return bp


func remove_blueprint(region_id: String, tile: Vector2i, floor_id: int = 0) -> bool:
	return blueprints.erase(make_tile_key(region_id, tile, floor_id))


static func get_missing_materials(bp: Dictionary) -> Dictionary:
	var req := bp.get("required_materials", {}) as Dictionary
	var deliv := bp.get("delivered_materials", {}) as Dictionary
	var missing: Dictionary = {}
	for mat_type in req.keys():
		var need := int(req[mat_type]) - int(deliv.get(mat_type, 0))
		if need > 0:
			missing[mat_type] = need
	return missing


static func is_materials_ready(bp: Dictionary) -> bool:
	return get_missing_materials(bp).is_empty()


static func deliver_material(bp: Dictionary, item_type: String, amount: int) -> int:
	if amount <= 0:
		return 0
	var missing := get_missing_materials(bp)
	var need := int(missing.get(item_type, 0))
	if need <= 0:
		return 0
	var used := mini(need, amount)
	var deliv := bp["delivered_materials"] as Dictionary
	deliv[item_type] = int(deliv.get(item_type, 0)) + used
	return used


## Hoàn thành 1 bản vẽ: xóa Ghost Blueprint và ghi tile_override / built_door / placed_structure
## vào WorldSimulation (ChunkDelta). Trả về chunk_id bị thay đổi để rebuild collider + nav.
func complete_blueprint(bp: Dictionary, sim: WorldSimulation) -> String:
	if bp.is_empty() or sim == null or sim.streamer == null:
		return ""
	var region_id := String(bp["region_id"])
	var tile := bp["tile"] as Vector2i
	var floor_id := int(bp["floor_id"])
	var kind := int(bp["kind"])
	var max_hp := int(bp.get("hp", 100))

	remove_blueprint(region_id, tile, floor_id)
	sim.streamer.mark_tree_cleared(region_id, tile.x, tile.y, floor_id)

	var structure := {
		"id": String(bp["id"]),
		"kind": kind,
		"label": String(bp["label"]),
		"blocks_movement": bool(bp.get("blocks_movement", false)),
		"blocks_zombies": bool(bp.get("blocks_zombies", false)),
		"encloses_room": bool(bp.get("encloses_room", false)),
		"cost": (bp.get("required_materials", {}) as Dictionary).duplicate(),
		"hp": max_hp,
		"max_hp": max_hp,
		"range_bonus_m": float(bp.get("range_bonus_m", 0.0)),
		"vision_bonus_m": float(bp.get("vision_bonus_m", 0.0)),
	}
	var cid := sim.streamer.set_placed_structure(region_id, tile.x, tile.y, floor_id, structure)

	match kind:
		BuildableKind.WOOD_WALL, BuildableKind.METAL_WALL:
			cid = sim.streamer.set_tile_override(region_id, tile.x, tile.y, floor_id, ChunkData.TileType.WALL)
		BuildableKind.WOOD_DOOR:
			cid = sim.streamer.set_tile_override(region_id, tile.x, tile.y, floor_id, ChunkData.TileType.DOOR_CLOSED)
			var door_eid := "built_door:%d:%d:%d" % [tile.x, tile.y, floor_id]
			sim.streamer.add_built_door(region_id, tile.x, tile.y, floor_id, door_eid)
		BuildableKind.WOOD_FLOOR:
			cid = sim.streamer.set_tile_override(region_id, tile.x, tile.y, floor_id, ChunkData.TileType.FLOOR)
		BuildableKind.STORAGE_CRATE:
			cid = sim.streamer.set_tile_override(region_id, tile.x, tile.y, floor_id, ChunkData.TileType.CRATE)
		_:
			pass

	return cid


func to_dict() -> Dictionary:
	var items: Array[Dictionary] = []
	for k in blueprints.keys():
		var bp := blueprints[k] as Dictionary
		var t: Vector2i = bp.get("tile", Vector2i.ZERO) as Vector2i
		items.append({
			"region_id": String(bp.get("region_id", "")),
			"x": t.x,
			"y": t.y,
			"floor_id": int(bp.get("floor_id", 0)),
			"kind": int(bp.get("kind", BuildableKind.WOOD_WALL)),
			"delivered_materials": (bp.get("delivered_materials", {}) as Dictionary).duplicate(true),
			"work_left_sec": float(bp.get("work_left_sec", 2.0)),
			"work_total_sec": float(bp.get("work_total_sec", 2.0)),
		})
	return {"items": items}


func from_dict(data: Dictionary) -> void:
	clear()
	for raw_bp in data.get("items", []):
		if not (raw_bp is Dictionary):
			continue
		var d := raw_bp as Dictionary
		var bp := place_blueprint(
			String(d.get("region_id", "")),
			Vector2i(int(d.get("x", 0)), int(d.get("y", 0))),
			int(d.get("kind", BuildableKind.WOOD_WALL)),
			int(d.get("floor_id", 0))
		)
		if bp.is_empty():
			continue
		if d.has("delivered_materials") and d["delivered_materials"] is Dictionary:
			bp["delivered_materials"] = (d["delivered_materials"] as Dictionary).duplicate(true)
		bp["work_left_sec"] = float(d.get("work_left_sec", bp["work_left_sec"]))
		bp["work_total_sec"] = float(d.get("work_total_sec", bp["work_total_sec"]))
