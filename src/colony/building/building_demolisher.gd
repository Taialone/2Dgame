class_name BuildingDemolisher
extends RefCounted
## 1-click building demolition tool: queues DECONSTRUCT tickets on a building's
## perimeter walls to salvage wood/scrap and removes its roof once cleared.

const MAX_WALL_TICKETS_PER_CLICK := 32


static func _find_any_building_at_tile(sim: WorldSimulation, tile: Vector2i, floor_id: int) -> Dictionary:
	var direct := BuildingAdapter.find_building_at_tile(sim, tile, floor_id)
	if not direct.is_empty():
		return direct
	if sim == null or sim.streamer == null:
		return {}
	for ch_raw: Variant in sim.streamer.loaded_chunks.values():
		var ch := ch_raw as ChunkData
		if ch == null or ch.key.floor_id != floor_id:
			continue
		for ent: Dictionary in ch.entities:
			var kind_or_role := String(ent.get("kind", ent.get("role", "")))
			if kind_or_role != "building":
				continue
			var rect := BuildingAdapter._building_bounds_rect(ent)
			if rect.size.x > 0 and rect.size.y > 0 and rect.has_point(tile):
				return ent
	return {}


static func designate_building_demolish(
	sim: WorldSimulation,
	scheduler: ColonyJobScheduler,
	tile: Vector2i,
	floor_id: int = 0
) -> Dictionary:
	if sim == null or sim.streamer == null or scheduler == null:
		return {"ok": false, "reason": "No simulation"}
	var bldg := _find_any_building_at_tile(sim, tile, floor_id)
	if bldg.is_empty():
		return {"ok": false, "reason": "No building at tile"}
	var eid := String(bldg.get("entity_id", ""))
	var rect := BuildingAdapter._building_bounds_rect(bldg)
	if rect.size.x <= 0 or rect.size.y <= 0:
		return {"ok": false, "reason": "Invalid building bounds"}

	var queued := 0
	for ty in range(rect.position.y, rect.end.y):
		for tx in range(rect.position.x, rect.end.x):
			if queued >= MAX_WALL_TICKETS_PER_CLICK:
				break
			var t := sim.streamer.get_tile_at(sim.region_id, tx, ty, floor_id)
			if t != ChunkData.TileType.WALL and t != ChunkData.TileType.DOOR_CLOSED and t != ChunkData.TileType.DOOR_OPEN:
				continue
			var wt := Vector2i(tx, ty)
			if not scheduler.get_tickets_at_tile(wt).is_empty():
				continue
			var wpos := WorldPosition.from_meters(sim.region_id, float(tx) + 0.5, float(ty) + 0.5, floor_id)
			scheduler.create_ticket(JobTicket.JobType.DECONSTRUCT, wpos, 2.2, {
				"tile": wt,
				"floor_id": floor_id,
				"demolish_building_id": eid,
				"demolish_bounds": [rect.position.x, rect.position.y, rect.end.x, rect.end.y],
			})
			queued += 1
		if queued >= MAX_WALL_TICKETS_PER_CLICK:
			break

	if queued > 0 and eid != "":
		sim.streamer.set_entity_delta(eid, {"demolishing": true})
	return {
		"ok": queued > 0,
		"queued": queued,
		"entity_id": eid,
		"msg": "Marked %d walls of %s for demolition" % [queued, eid] if queued > 0 else "Nothing left to demolish on %s" % eid,
	}


static func on_demolish_tile_completed(sim: WorldSimulation, ticket: JobTicket) -> bool:
	if sim == null or sim.streamer == null or ticket == null:
		return false
	var eid := String(ticket.payload.get("demolish_building_id", ""))
	var b_arr: Array = ticket.payload.get("demolish_bounds", []) as Array
	if eid == "" or b_arr.size() != 4:
		return false
	var x0 := int(b_arr[0])
	var y0 := int(b_arr[1])
	var x1 := int(b_arr[2])
	var y1 := int(b_arr[3])
	var fid := int(ticket.payload.get("floor_id", 0))
	for ty in range(y0, y1):
		for tx in range(x0, x1):
			var t := sim.streamer.get_tile_at(sim.region_id, tx, ty, fid)
			if t == ChunkData.TileType.WALL or t == ChunkData.TileType.DOOR_CLOSED or t == ChunkData.TileType.DOOR_OPEN:
				return false
	sim.streamer.set_entity_delta(eid, {"demolishing": false, "demolished": true})
	return true
