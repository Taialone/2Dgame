class_name BuildingTemplates
extends RefCounted
## Ready-made Vietnamese-proportioned building templates (prefab houses & defenses)
## that place complete multi-tile blueprints (walls, doors, floors, furniture) in one click.

const BlueprintMgr = preload("res://src/colony/building/blueprint_manager.gd")

const ROT_LABELS: Array[String] = ["South", "West", "North", "East"]

const TEMPLATE_ORDER: Array[String] = [
	"tpl_cap4_small",
	"tpl_storage_shed",
	"tpl_workshop",
	"tpl_vn_family_house",
	"tpl_watchpost",
	"tpl_gatehouse",
]

static var _templates_cache: Dictionary = {}


static func _get_templates() -> Dictionary:
	if not _templates_cache.is_empty():
		return _templates_cache
	_templates_cache = {
		"tpl_cap4_small": {
			"id": "tpl_cap4_small",
			"label": "Small House 4x4",
			"size": Vector2i(4, 4),
			"roof_style": "terracotta",
			"items": _build_room_items(4, 4, BlueprintMgr.BuildableKind.WOOD_WALL, Vector2i(1, 0), BlueprintMgr.BuildableKind.WOOD_DOOR, {
				Vector2i(1, 2): BlueprintMgr.BuildableKind.BED,
			}),
		},
		"tpl_storage_shed": {
			"id": "tpl_storage_shed",
			"label": "Storage Shed 4x3",
			"size": Vector2i(4, 3),
			"roof_style": "corrugated",
			"items": _build_room_items(4, 3, BlueprintMgr.BuildableKind.WOOD_WALL, Vector2i(1, 0), BlueprintMgr.BuildableKind.WOOD_DOOR, {
				Vector2i(1, 1): BlueprintMgr.BuildableKind.STORAGE_CRATE,
				Vector2i(2, 1): BlueprintMgr.BuildableKind.STORAGE_CRATE,
			}),
		},
		"tpl_workshop": {
			"id": "tpl_workshop",
			"label": "Workshop 5x4",
			"size": Vector2i(5, 4),
			"roof_style": "corrugated",
			"items": _build_room_items(5, 4, BlueprintMgr.BuildableKind.WOOD_WALL, Vector2i(2, 0), BlueprintMgr.BuildableKind.WOOD_DOOR, {
				Vector2i(1, 2): BlueprintMgr.BuildableKind.WORKBENCH,
				Vector2i(3, 2): BlueprintMgr.BuildableKind.STORAGE_CRATE,
			}),
		},
		"tpl_vn_family_house": {
			"id": "tpl_vn_family_house",
			"label": "VN House 5x5",
			"size": Vector2i(5, 5),
			"roof_style": "terracotta",
			"items": _build_room_items(5, 5, BlueprintMgr.BuildableKind.METAL_WALL, Vector2i(2, 0), BlueprintMgr.BuildableKind.WOOD_DOOR, {
				Vector2i(1, 3): BlueprintMgr.BuildableKind.BED,
				Vector2i(3, 3): BlueprintMgr.BuildableKind.BED,
				Vector2i(2, 2): BlueprintMgr.BuildableKind.LAMP,
			}),
		},
		"tpl_watchpost": {
			"id": "tpl_watchpost",
			"label": "Watchpost 3x3",
			"size": Vector2i(3, 3),
			"roof_style": "none",
			"items": [
				{"off": Vector2i(1, 1), "kind": BlueprintMgr.BuildableKind.WATCHTOWER, "priority": 1, "is_door": false},
				{"off": Vector2i(0, 0), "kind": BlueprintMgr.BuildableKind.SANDBAG, "priority": 2, "is_door": false},
				{"off": Vector2i(1, 0), "kind": BlueprintMgr.BuildableKind.SANDBAG, "priority": 2, "is_door": false},
				{"off": Vector2i(2, 0), "kind": BlueprintMgr.BuildableKind.SANDBAG, "priority": 2, "is_door": false},
				{"off": Vector2i(0, 1), "kind": BlueprintMgr.BuildableKind.SANDBAG, "priority": 2, "is_door": false},
				{"off": Vector2i(2, 1), "kind": BlueprintMgr.BuildableKind.SANDBAG, "priority": 2, "is_door": false},
			],
		},
		"tpl_gatehouse": {
			"id": "tpl_gatehouse",
			"label": "Gatehouse 5x1",
			"size": Vector2i(5, 1),
			"roof_style": "none",
			"items": [
				{"off": Vector2i(0, 0), "kind": BlueprintMgr.BuildableKind.METAL_WALL, "priority": 2, "is_door": false},
				{"off": Vector2i(1, 0), "kind": BlueprintMgr.BuildableKind.METAL_WALL, "priority": 2, "is_door": false},
				{"off": Vector2i(2, 0), "kind": BlueprintMgr.BuildableKind.GATE, "priority": 1, "is_door": true},
				{"off": Vector2i(3, 0), "kind": BlueprintMgr.BuildableKind.METAL_WALL, "priority": 2, "is_door": false},
				{"off": Vector2i(4, 0), "kind": BlueprintMgr.BuildableKind.METAL_WALL, "priority": 2, "is_door": false},
			],
		},
	}
	return _templates_cache


static func _build_room_items(
	w: int,
	h: int,
	wall_kind: int,
	door_off: Vector2i,
	door_kind: int,
	furniture: Dictionary
) -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	for y in range(h):
		for x in range(w):
			var off := Vector2i(x, y)
			var is_edge := (x == 0 or x == w - 1 or y == 0 or y == h - 1)
			if off == door_off:
				items.append({"off": off, "kind": door_kind, "priority": 1, "is_door": true})
			elif is_edge:
				items.append({"off": off, "kind": wall_kind, "priority": 2, "is_door": false})
			elif furniture.has(off):
				items.append({"off": off, "kind": int(furniture[off]), "priority": 1, "is_door": false})
			else:
				items.append({"off": off, "kind": BlueprintMgr.BuildableKind.WOOD_FLOOR, "priority": 1, "is_door": false})
	return items


static func is_template_tool(tool_id: String) -> bool:
	return _get_templates().has(tool_id)


static func get_template(tpl_id: String) -> Dictionary:
	return (_get_templates().get(tpl_id, {}) as Dictionary).duplicate(true)


static func rotate_offset(off: Vector2i, sz: Vector2i, rot: int) -> Vector2i:
	match rot & 3:
		1:
			return Vector2i(sz.y - 1 - off.y, off.x)
		2:
			return Vector2i(sz.x - 1 - off.x, sz.y - 1 - off.y)
		3:
			return Vector2i(off.y, sz.x - 1 - off.x)
		_:
			return off


static func get_template_size(tpl_id: String, rot: int = 0) -> Vector2i:
	var tpl := _get_templates().get(tpl_id, {}) as Dictionary
	if tpl.is_empty():
		return Vector2i.ONE
	var sz: Vector2i = tpl.get("size", Vector2i.ONE) as Vector2i
	return Vector2i(sz.y, sz.x) if (rot & 1) == 1 else sz


static func get_template_tiles(tpl_id: String, origin: Vector2i, rot: int = 0) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var tpl := _get_templates().get(tpl_id, {}) as Dictionary
	if tpl.is_empty():
		return out
	var sz: Vector2i = tpl.get("size", Vector2i.ONE) as Vector2i
	for entry_var: Variant in tpl.get("items", []):
		var entry := entry_var as Dictionary
		var r_off := rotate_offset(entry["off"] as Vector2i, sz, rot)
		out.append({
			"tile": origin + r_off,
			"kind": int(entry["kind"]),
			"priority": int(entry.get("priority", 2)),
			"is_door": bool(entry.get("is_door", false)),
		})
	return out


static func get_template_cost(tpl_id: String) -> Dictionary:
	var cost: Dictionary = {}
	var tpl := _get_templates().get(tpl_id, {}) as Dictionary
	if tpl.is_empty():
		return cost
	for entry_var: Variant in tpl.get("items", []):
		var entry := entry_var as Dictionary
		var kind := int(entry["kind"])
		var spec: Dictionary = BlueprintMgr.CATALOG.get(kind, {}) as Dictionary
		var scost := spec.get("cost", {}) as Dictionary
		for mat_key in scost.keys():
			var m := String(mat_key)
			cost[m] = int(cost.get(m, 0)) + int(scost[mat_key])
	return cost


static func format_cost_short(cost: Dictionary) -> String:
	var parts: PackedStringArray = []
	for k in ["wood", "scrap", "components", "cloth"]:
		if int(cost.get(k, 0)) > 0:
			parts.append("%d %s" % [int(cost[k]), k.capitalize()])
	return ", ".join(parts) if not parts.is_empty() else "Free"


static func validate_template_placement(
	sim: WorldSimulation,
	blueprints: BlueprintMgr,
	power_mgr: PowerResearchManager,
	tpl_id: String,
	origin: Vector2i,
	rot: int = 0,
	floor_id: int = 0
) -> Dictionary:
	var tpl := _get_templates().get(tpl_id, {}) as Dictionary
	if tpl.is_empty() or sim == null or blueprints == null:
		return {"ok": false, "valid_tiles": [], "invalid_tiles": [], "reason": "Unknown template"}
	var valid_tiles: Array[Vector2i] = []
	var invalid_tiles: Array[Vector2i] = []
	var reason := ""
	for item: Dictionary in get_template_tiles(tpl_id, origin, rot):
		var t: Vector2i = item["tile"] as Vector2i
		var k: int = int(item["kind"])
		var bid := String((BlueprintMgr.CATALOG.get(k, {}) as Dictionary).get("id", ""))
		if power_mgr != null and bid != "" and not power_mgr.is_buildable_unlocked(bid):
			invalid_tiles.append(t)
			if reason == "":
				reason = "Locked: research %s in Tech panel" % bid.capitalize()
			continue
		var err := blueprints.get_placement_error(sim, t, k, floor_id)
		if err != "":
			invalid_tiles.append(t)
			if reason == "":
				reason = err
		else:
			valid_tiles.append(t)
	return {
		"ok": invalid_tiles.is_empty() and not valid_tiles.is_empty(),
		"valid_tiles": valid_tiles,
		"invalid_tiles": invalid_tiles,
		"reason": reason,
	}


static func place_template(
	sim: WorldSimulation,
	blueprints: BlueprintMgr,
	scheduler: ColonyJobScheduler,
	power_mgr: PowerResearchManager,
	tpl_id: String,
	origin: Vector2i,
	rot: int = 0,
	floor_id: int = 0
) -> Dictionary:
	var check := validate_template_placement(sim, blueprints, power_mgr, tpl_id, origin, rot, floor_id)
	if not bool(check.get("ok", false)):
		return {"ok": false, "placed": 0, "reason": String(check.get("reason", "Invalid placement"))}
	var tpl := _get_templates().get(tpl_id, {}) as Dictionary
	var placed := 0
	for item: Dictionary in get_template_tiles(tpl_id, origin, rot):
		var t: Vector2i = item["tile"] as Vector2i
		var k: int = int(item["kind"])
		var bp := blueprints.place_blueprint(sim.region_id, t, k, floor_id)
		if bp.is_empty():
			continue
		bp["template_id"] = tpl_id
		bp["house_style"] = String(tpl.get("roof_style", "terracotta"))
		if scheduler != null:
			var ticket := scheduler.create_ticket(
				JobTicket.JobType.CONSTRUCT_BLUEPRINT,
				bp["pos"],
				float(bp["work_total_sec"]),
				{"tile": t, "floor_id": floor_id, "template_id": tpl_id}
			)
			ticket.base_priority = int(item.get("priority", 2))
		placed += 1
	return {
		"ok": placed > 0,
		"placed": placed,
		"label": String(tpl.get("label", tpl_id)),
		"cost": get_template_cost(tpl_id),
		"reason": "",
	}
