class_name ContainerInspector
extends RefCounted
## Project Zomboid-style container & furniture inspection panel.
## Shows items inside hovered or nearby interior furniture/crates and marks looted containers.

const NeedsPanelRenderer = preload("res://scripts/ui/needs_panel_renderer.gd")

const PROP_LABELS: Dictionary = {
	"fridge": "Refrigerator",
	"shelf": "Storage Shelf",
	"med_cabinet": "Medical Cabinet",
	"stove": "Kitchen Stove",
	"counter": "Shop Counter",
	"table": "Wooden Table",
	"sofa": "Living Sofa",
	"workbench": "Tool Workbench",
	"bed": "Bedside Stash",
	"storage_crate": "Storage Crate",
	"crate": "Supply Crate",
	"sm_fridge": "Supermarket Fridge",
	"sm_shelf_food": "Grocery Shelf",
	"sm_shelf_supplies": "Supply Shelf",
	"sm_crate_pallet": "Supply Pallet",
	"sm_checkout": "Checkout Counter",
}


static func is_entity_looted(sim: WorldSimulation, ent: Dictionary) -> bool:
	if bool(ent.get("looted", false)):
		return true
	if sim != null and sim.streamer != null:
		var eid := String(ent.get("entity_id", ""))
		if eid != "" and bool(sim.streamer.get_entity_delta(eid).get("looted", false)):
			return true
	return false


static func get_container_label(ent: Dictionary) -> String:
	var pid := String(ent.get("prop_id", ent.get("kind", "crate")))
	return String(PROP_LABELS.get(pid, pid.capitalize()))


static func find_inspected_container(map: Node2D, hover_tile: Vector2i) -> Dictionary:
	if map == null or map.sim == null or map.sim.streamer == null:
		return {}
	var fid: int = map.sim.player_pos.floor_id
	# 1. Check hovered tile (and +-1 tile when zoomed in)
	var h_ck := WorldPosition.from_meters(map.sim.region_id, float(hover_tile.x) + 0.5, float(hover_tile.y) + 0.5, fid).to_chunk_key()
	var h_chunk: ChunkData = map.sim.streamer.get_chunk(h_ck.region_id, h_ck.cx, h_ck.cy, fid)
	if h_chunk != null:
		for ent: Dictionary in h_chunk.entities:
			var ek := String(ent.get("kind", ""))
			if ek != "furniture" and ek != "crate":
				continue
			var et := Vector2i(int(ent.get("tile_x", 0)), int(ent.get("tile_y", 0)))
			if et == hover_tile:
				return ent

	# 2. Fallback: nearest unlooted container within 2.4m of controlled/selected pawn
	var focus_pawn: ColonistPawn = map.get_direct_controlled_pawn() if map.commander_mode else map.pawn
	if focus_pawn == null or focus_pawn.downed:
		return {}
	var best_ent: Dictionary = {}
	var best_d := 2.45
	for ent: Dictionary in map.sim.streamer.find_entities_near(focus_pawn.pos, 2.4):
		var ek := String(ent.get("kind", ""))
		if ek != "furniture" and ek != "crate":
			continue
		if is_entity_looted(map.sim, ent):
			continue
		var epos := WorldPosition.from_meters(map.sim.region_id, float(ent.get("tile_x", 0)) + 0.5, float(ent.get("tile_y", 0)) + 0.5, fid)
		var d := focus_pawn.pos.distance_meters_to(epos)
		if d < best_d:
			best_d = d
			best_ent = ent
	return best_ent


static func draw_container_panel(map: Node2D, font: Font, vp: Vector2) -> void:
	if map == null or map.sim == null or font == null or not map.isometric_mode:
		return
	var mouse := map.get_viewport().get_mouse_position()
	var hover_tile: Vector2i = map._screen_tile(mouse)
	var ent := find_inspected_container(map, hover_tile)
	if ent.is_empty():
		return

	var looted := is_entity_looted(map.sim, ent)
	var lbl := get_container_label(ent)
	var status_txt := "[EMPTY]" if looted else "[UNLOOTED]"
	var status_col := Color("7d8684") if looted else Color("f5d27a")
	var items_arr: Array = ent.get("items", []) as Array
	var item_names := PackedStringArray()
	for it: Variant in items_arr:
		item_names.append(String(it).capitalize())
	var body_txt := "Already searched & emptied" if looted else (", ".join(item_names) if not item_names.is_empty() else "Misc Supplies")

	var w := 284.0
	var h := 88.0
	var pos := Vector2(vp.x - w - 16.0, vp.y - h - 228.0)
	var rect := Rect2(pos, Vector2(w, h))
	NeedsPanelRenderer.draw_world_telemetry_frame(map, rect)
	map.draw_string(font, pos + Vector2(18.0, 25.0), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("e8ebd8"))
	map.draw_string(font, pos + Vector2(w - 86.0, 25.0), status_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, status_col)
	map.draw_string(font, pos + Vector2(18.0, 46.0), body_txt, HORIZONTAL_ALIGNMENT_LEFT, int(w - 36.0), 11, Color("b8c4bc") if not looted else Color("6e7775"))
	var hint := "[E] Loot (Direct) · Right-Click: Scavenge" if not looted else "Container empty"
	map.draw_string(font, pos + Vector2(18.0, 68.0), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("63e0e8") if not looted else Color("6e7775"))
