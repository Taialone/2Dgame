class_name ProceduralInteriorBuilder
extends RefCounted
## Furnishes procedural and OSM building interiors with Project Zomboid-style loot containers.

const _INTERIOR_FURNITURE_LOOT: Dictionary = {
	"table": ["food", "water"],
	"shelf": ["wood", "scrap", "ammo"],
	"med_cabinet": ["medkit", "water"],
	"stove": ["food", "wood"],
	"sofa": ["cloth", "food"],
	"counter": ["food", "scrap"],
}


static func _tile_near_door(chunk: ChunkData, lx: int, ly: int) -> bool:
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var t := chunk.get_tile(lx + dx, ly + dy)
			if t == ChunkData.TileType.DOOR_CLOSED or t == ChunkData.TileType.DOOR_OPEN:
				return true
	return false


static func _furnish_loot_for_prop(prop_id: String) -> Array[String]:
	match prop_id:
		"fridge":
			return ["food", "Water Bottle"]
		"stove":
			return ["Canned Soup", "food"]
		"med_cabinet":
			return ["medkit", "Bandage"]
		"workbench":
			return ["scrap", "components"]
		"shelf":
			return ["food", "scrap"]
		"counter":
			return ["food", "cloth"]
		"bed":
			return ["cloth", "Bandage"]
		_:
			return ["wood", "food"]


static func _furnish_building_interior(
	chunk: ChunkData,
	base_tx: int,
	base_ty: int,
	local_rect: Rect2i,
	archetype: String,
	seed_val: int,
	house_id: String,
	allow_partition: bool = false
) -> void:
	var lx0 := local_rect.position.x
	var ly0 := local_rect.position.y
	var w := local_rect.size.x
	var h_len := local_rect.size.y
	if w < 4 or h_len < 4:
		return

	# Optional interior partition wall with a doorway on medium/large houses
	if allow_partition and w >= 7 and h_len >= 6 and (seed_val & 1) == 0:
		var split_y := ly0 + (h_len >> 1)
		if chunk.get_tile(lx0, split_y) == ChunkData.TileType.WALL and chunk.get_tile(lx0 + w - 1, split_y) == ChunkData.TileType.WALL:
			var door_x := lx0 + (w >> 1)
			var safe_row := true
			for px in range(lx0 + 1, lx0 + w - 1):
				if chunk.get_tile(px, split_y) != ChunkData.TileType.FLOOR or _tile_near_door(chunk, px, split_y):
					safe_row = false
					break
			if safe_row:
				for px in range(lx0 + 1, lx0 + w - 1):
					chunk.set_tile(px, split_y, ChunkData.TileType.DOOR_CLOSED if px == door_x else ChunkData.TileType.WALL)
				chunk.add_entity({
					"entity_id": "%s_int_door" % house_id,
					"kind": "door",
					"tile_x": base_tx + door_x,
					"tile_y": base_ty + split_y,
					"default_open": false,
				})

	var prop_list: Array[String] = ["table", "bed", "fridge", "stove", "sofa"]
	if archetype == "minimart_vn":
		prop_list = ["counter", "shelf", "fridge", "shelf", "table"]
	elif archetype == "supermarket_vn":
		prop_list = ["shelf", "shelf", "fridge", "counter", "shelf", "shelf"]
	elif archetype == "clinic_vn":
		prop_list = ["med_cabinet", "bed", "table", "med_cabinet", "sofa"]
	elif archetype == "workshop_vn":
		prop_list = ["workbench", "shelf", "storage_crate", "table", "workbench"]

	var used: Dictionary = {}
	var placed := 0
	var max_props := 14 if archetype == "supermarket_vn" else 5
	var step_x := 3 if archetype == "supermarket_vn" else 2
	var step_y := 3 if archetype == "supermarket_vn" else 2
	for ly in range(ly0 + 1, ly0 + h_len - 1, step_y):
		for lx in range(lx0 + 1, lx0 + w - 1, step_x):
			if placed >= max_props:
				return
			if chunk.get_tile(lx, ly) != ChunkData.TileType.FLOOR:
				continue
			if _tile_near_door(chunk, lx, ly) or used.has(Vector2i(lx, ly)):
				continue
			used[Vector2i(lx, ly)] = true
			var pid := prop_list[placed % prop_list.size()]
			chunk.add_entity({
				"entity_id": "%s_prop_%d" % [house_id, placed],
				"kind": "furniture",
				"prop_id": pid,
				"tile_x": base_tx + lx,
				"tile_y": base_ty + ly,
				"lootable": true,
				"looted": false,
				"items": _furnish_loot_for_prop(pid),
			})
			placed += 1


static func _furnish_osm_buildings(chunk: ChunkData, base_tx: int, base_ty: int) -> void:
	var furnished_prefixes: Dictionary = {}
	for f_ent: Dictionary in chunk.entities:
		if String(f_ent.get("kind", "")) == "furniture":
			var fid := String(f_ent.get("entity_id", ""))
			var p_idx := fid.rfind("_prop_")
			if p_idx > 0:
				furnished_prefixes[fid.substr(0, p_idx)] = true
	for ent: Dictionary in chunk.entities:
		if String(ent.get("kind", ent.get("role", ""))) != "building":
			continue
		var eid := String(ent.get("entity_id", ent.get("id", "")))
		if (not eid.begins_with("osm:") and not eid.begins_with("way/")) or furnished_prefixes.has(eid):
			continue
		var b: Variant = ent.get("bounds")
		if not (b is Rect2i):
			continue
		var br := b as Rect2i
		var local_rect := Rect2i(br.position.x - base_tx, br.position.y - base_ty, br.size.x, br.size.y)
		var meta: Dictionary = ent.get("meta", {}) as Dictionary
		var arch := String(meta.get("archetype", "cottage_vn"))
		_furnish_building_interior(chunk, base_tx, base_ty, local_rect, arch, absi(eid.hash()), eid, false)

