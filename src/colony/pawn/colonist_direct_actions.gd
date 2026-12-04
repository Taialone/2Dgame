class_name ColonistDirectActions
extends RefCounted
## Executes per-frame colonist navigation, needs, self-defense / drafted combat,
## autonomous job stepping, and door opening during travel.

const Navigation = preload("res://src/colony/pawn/colony_navigation.gd")
const Leadership = preload("res://src/colony/pawn/colony_leadership.gd")
const Equipment = preload("res://src/colony/combat/colony_equipment.gd")
const Tactics = preload("res://src/colony/combat/colony_tactics.gd")
const VehicleRenderer = preload("res://src/world/render/world_vehicle_renderer.gd")


static func move_pawn_direct(map: Node2D, c_pawn: ColonistPawn, metric_dir: Vector2, dt: float, sprint: bool = false) -> bool:
	if map == null or map.sim == null or c_pawn == null or c_pawn.downed or c_pawn.on_expedition or dt <= 0.0:
		return false
	if metric_dir.length_squared() <= 0.000001:
		return false
	var norm_dir := metric_dir.normalized()
	var speed := (2.95 if sprint else ColonistPawn.DEFAULT_DRAFT_SPEED_MPS) * c_pawn.get_move_speed_multiplier()
	var total_mm := speed * dt * float(WorldPosition.TILE_MM)
	var dx_mm := roundi(norm_dir.x * total_mm)
	var dy_mm := roundi(norm_dir.y * total_mm)
	if dx_mm == 0 and dy_mm == 0:
		dx_mm = signi(roundi(norm_dir.x * 100.0))
		dy_mm = signi(roundi(norm_dir.y * 100.0))
	var prev_ck := c_pawn.get_chunk_key().to_id()
	var moved := false
	for axis in 2:
		var rem := dx_mm if axis == 0 else dy_mm
		while rem != 0:
			var step := clampi(rem, -100, 100)
			rem -= step
			var ce := c_pawn.pos.east_mm + (step if axis == 0 else 0)
			var cn := c_pawn.pos.north_mm + (0 if axis == 0 else step)
			var front_tile := WorldPosition.new(c_pawn.pos.region_id, ce, cn, c_pawn.pos.floor_id).to_tile_coords()
			ColonistSimStepper.open_door_if_closed(map, c_pawn, front_tile)
			if map.sim._can_stand_at(ce, cn, c_pawn.pos.floor_id):
				c_pawn.pos.east_mm = ce
				c_pawn.pos.north_mm = cn
				moved = true
			else:
				break
	c_pawn.set_meta("facing_metric", norm_dir)
	var iso_dir := FloatingOrigin.meters_to_iso(norm_dir).normalized()
	c_pawn.facing = iso_dir
	c_pawn.state = ColonistPawn.State.MOVING if moved else ColonistPawn.State.IDLE
	map.is_walking = moved
	map.facing_dir = iso_dir
	ColonistSimStepper._sync_carried_pawn(map, c_pawn)
	map.sim.player_pos = c_pawn.pos
	map.camera_focus_world_pos = c_pawn.pos.duplicate_pos()
	if map.sim.floating_origin.update_for_camera(map.camera_focus_world_pos):
		map._reposition_physics_bodies_after_origin_shift()
	if c_pawn.get_chunk_key().to_id() != prev_ck:
		map._refresh_window()
	try_auto_dropoff_inventory(map, c_pawn)
	return moved


static func try_auto_dropoff_inventory(map: Node2D, c_pawn: ColonistPawn) -> int:
	if map == null or map.sim == null or map.zones == null or c_pawn == null or c_pawn.inventory.is_empty():
		return 0
	var pt := c_pawn.get_tile_coords()
	var fid := c_pawn.pos.floor_id
	var is_sp: bool = map.zones.get_zone_at(pt, fid) == ZoneManager.ZoneType.STOCKPILE
	if not is_sp:
		var st: Dictionary = map.sim.streamer.get_placed_structure(map.sim.region_id, pt.x, pt.y, fid)
		is_sp = String(st.get("id", "")) == "storage_crate"
	if not is_sp:
		return 0
	var total_deposited := 0
	for k_raw in c_pawn.inventory.keys().duplicate():
		var k := String(k_raw)
		var cnt := int(c_pawn.inventory[k_raw])
		if k != "" and cnt > 0 and map.zones.is_item_allowed_at_stockpile(pt, k, fid):
			map.sim.spawn_ground_item(k, cnt, pt, fid)
			c_pawn.inventory.erase(k)
			total_deposited += cnt
	if total_deposited > 0:
		map.last_event_msg = "%s auto-deposited %d items into Stockpile" % [c_pawn.display_name, total_deposited]
	return total_deposited


static func barricade_door_at(map: Node2D, c_pawn: ColonistPawn, tile: Vector2i) -> Dictionary:
	if map == null or map.sim == null:
		return {"ok": false, "reason": "No simulation"}
	var fid := c_pawn.pos.floor_id if c_pawn != null else 0
	var door_tile := Vector2i(2147483647, 2147483647)
	var door_eid := ""
	var candidates: Array[Vector2i] = [tile, tile + Vector2i.UP, tile + Vector2i.DOWN, tile + Vector2i.LEFT, tile + Vector2i.RIGHT]
	for ct: Vector2i in candidates:
		var tt: int = map.sim.streamer.get_tile_at(map.sim.region_id, ct.x, ct.y, fid)
		if tt == ChunkData.TileType.DOOR_CLOSED or tt == ChunkData.TileType.DOOR_OPEN:
			door_tile = ct
			break
	if door_tile.x == 2147483647:
		return {"ok": false, "reason": "No door nearby to barricade"}

	var dpos := WorldPosition.from_meters(map.sim.region_id, float(door_tile.x) + 0.5, float(door_tile.y) + 0.5, fid)
	for ent: Dictionary in map.sim.streamer.find_entities_near(dpos, 1.2):
		if ent.get("kind") == "door" and Vector2i(int(ent["tile_x"]), int(ent["tile_y"])) == door_tile:
			door_eid = String(ent.get("entity_id", ""))
			break

	# Pay 2 wood from pawn inventory or stockpile
	var have_w := (c_pawn.get_inventory_count("wood") if c_pawn != null else 0) + int(map.sim.get_colony_resource_ledger(map.zones).get("stockpile", {}).get("wood", 0))
	if have_w < 2:
		map.last_event_msg = "Need 2 Wood to barricade door"
		return {"ok": false, "reason": "Need 2 Wood"}
	var rem := 2
	if c_pawn != null:
		rem -= c_pawn.remove_inventory_item("wood", rem)
	if rem > 0:
		map.sim.consume_colony_item("wood", rem, map.zones)

	if door_eid != "":
		map.sim.streamer.set_entity_delta(door_eid, {"open": false, "barricade_hp": 180})
		map._update_door_physics_shape(door_eid, false)
	else:
		map.sim.streamer.set_tile_override(map.sim.region_id, door_tile.x, door_tile.y, fid, ChunkData.TileType.DOOR_CLOSED)
		var dck := dpos.to_chunk_key()
		ChunkColliderBuilder.rebuild_chunk_collider_and_nav(map.sim, dck, map.physics_root, map.chunk_bodies)

	var obs_key := "%s:%d:%d:%d" % [map.sim.region_id, door_tile.x, door_tile.y, fid]
	var cur_hp := int(map.zombie_mgr.obstacle_hp.get(obs_key, 100))
	var new_hp := cur_hp + 180
	map.zombie_mgr.obstacle_hp[obs_key] = new_hp
	map.zombie_mgr.alert_noise(dpos, 5.0)
	map.emit_noise_ripple(dpos, 5.0)
	map._invalidate_terrain_cache()
	map.last_event_msg = "Barricaded door (%d HP)" % new_hp
	return {"ok": true, "tile": door_tile, "hp": new_hp}


static func direct_attack_toward(map: Node2D, c_pawn: ColonistPawn, click_px: Vector2, world_pos: WorldPosition) -> Dictionary:
	if map == null or map.sim == null or c_pawn == null or c_pawn.downed or c_pawn.on_expedition:
		return {"hit": false}
	var dx_m := float(world_pos.east_mm - c_pawn.pos.east_mm) * 0.001
	var dy_m := float(world_pos.north_mm - c_pawn.pos.north_mm) * 0.001
	var aim_metric := Vector2(dx_m, dy_m)
	if aim_metric.length_squared() > 0.0001:
		aim_metric = aim_metric.normalized()
		c_pawn.set_meta("facing_metric", aim_metric)
		c_pawn.facing = FloatingOrigin.meters_to_iso(aim_metric).normalized()
	var wid := String(c_pawn.equipment.get("weapon", ""))
	var wspec := Equipment.get_weapon(wid)
	var eff_range := 1.6 if wid == "" else float(wspec.get("range_m", 1.6))
	var is_melee_w := wid == "" or String(wspec.get("kind", "")) == "melee"
	var reach := eff_range + (0.15 if is_melee_w else 0.5)
	var best_z: Dictionary = {}
	var best_score := INF
	for z: Dictionary in map.zombie_mgr.zombies:
		var zpos := z.get("pos") as WorldPosition
		if zpos == null or zpos.floor_id != c_pawn.pos.floor_id:
			continue
		var zscr: Vector2 = map._screen_pos(zpos)
		var hit_box := Rect2(zscr - Vector2(18, 48) * map.zoom_level, Vector2(36, 52) * map.zoom_level)
		var d := c_pawn.pos.distance_meters_to(zpos)
		if d > reach:
			continue
		if hit_box.has_point(click_px):
			best_z = z
			break
		var zvec := Vector2(float(zpos.east_mm - c_pawn.pos.east_mm), float(zpos.north_mm - c_pawn.pos.north_mm))
		var dot_val := 1.0 if zvec.length_squared() <= 0.0001 else aim_metric.dot(zvec.normalized())
		if (dot_val >= 0.35 or d <= 1.6) and d < best_score:
			best_score = d
			best_z = z
	if best_z.is_empty():
		map.last_event_msg = "%s swings/aims — no zombie in range" % c_pawn.display_name
		return {"hit": false}
	var atk: Dictionary = map.zombie_mgr.colonist_attack_nearest(map.sim, c_pawn, best_z, reach)
	if bool(atk.get("hit", false)):
		if float(atk.get("noise_m", 0.0)) > 0.0:
			map.zombie_mgr.alert_noise(c_pawn.pos, float(atk["noise_m"]))
		map.combat_tracers.append({"from": atk["from"], "to": atk["to"], "ttl": 0.16, "melee": bool(atk.get("melee", false))})
		if bool(atk.get("defeated", false)):
			Leadership.add_renown(map.colonists, 2 if c_pawn.is_leader else 1)
			map.last_event_msg = "%s defeated a zombie!" % c_pawn.display_name
		else:
			map.last_event_msg = "%s hit zombie!" % c_pawn.display_name
		map._refresh_window()
	elif bool(atk.get("out_of_ammo", false)):
		map.last_event_msg = "%s is out of ammo!" % c_pawn.display_name
	return atk


static func direct_interact_nearby(map: Node2D, c_pawn: ColonistPawn) -> Dictionary:
	if map == null or map.sim == null or c_pawn == null or c_pawn.downed or c_pawn.on_expedition:
		return {"ok": false}
	var fid := c_pawn.pos.floor_id
	var ptile := c_pawn.get_tile_coords()
	# 1. Drop carried downed ally (to nearby bed if present, else gently on ground)
	if c_pawn.carrying_pawn_id != "":
		for ally: ColonistPawn in map.colonists:
			if ally.pawn_id == c_pawn.carrying_pawn_id:
				ally.pos = c_pawn.pos.duplicate_pos()
				break
		c_pawn.carrying_pawn_id = ""
		map.last_event_msg = "%s set down carried survivor" % c_pawn.display_name
		return {"ok": true, "kind": "drop_pawn"}
	# 2. Treat or pick up nearby downed colonist
	for ally: ColonistPawn in map.colonists:
		if ally == null or ally == c_pawn or not ally.downed or ally.pos.floor_id != fid:
			continue
		if c_pawn.pos.distance_meters_to(ally.pos) <= 2.2:
			if c_pawn.carrying_item_id == "medkit" and c_pawn.carrying_count > 0:
				c_pawn.carrying_count -= 1
				if c_pawn.carrying_count <= 0:
					c_pawn.carrying_item_id = ""
				ally.treat_injuries(int(c_pawn.skills.get("medical", 3)), true)
				map.last_event_msg = "%s treated %s with medkit" % [c_pawn.display_name, ally.display_name]
				return {"ok": true, "kind": "treat_ally"}
			c_pawn.carrying_pawn_id = ally.pawn_id
			ColonistSimStepper._sync_carried_pawn(map, c_pawn)
			map.last_event_msg = "%s is carrying %s" % [c_pawn.display_name, ally.display_name]
			return {"ok": true, "kind": "carry_ally"}
	# 3. Rescue nearby unrescued survivor
	for surv: Dictionary in map._collect_visible_unrescued_survivors():
		var st := Vector2i(int(surv.get("tile_x", 0)), int(surv.get("tile_y", 0)))
		var spos := WorldPosition.from_meters(map.sim.region_id, float(st.x) + 0.5, float(st.y) + 0.5, fid)
		if c_pawn.pos.distance_meters_to(spos) <= 2.2:
			var np: ColonistPawn = map.recruit_survivor(surv, st)
			if np != null:
				return {"ok": true, "kind": "rescue_survivor", "pawn_id": np.pawn_id}
	# 4. Toggle nearby OSM door or loot crate
	for ent: Dictionary in map.sim.streamer.find_entities_near(c_pawn.pos, 2.0):
		var ekind := String(ent.get("kind", ""))
		if ekind == "door":
			var dtile := Vector2i(int(ent.get("tile_x", 0)), int(ent.get("tile_y", 0)))
			var is_open := bool(ent.get("open", ent.get("default_open", false)))
			if is_open and dtile == ptile:
				continue
			map.sim.streamer.set_entity_delta(String(ent["entity_id"]), {"open": not is_open})
			map._update_door_physics_shape(String(ent["entity_id"]), not is_open)
			map._invalidate_terrain_cache()
			map.last_event_msg = "%s %s door" % [c_pawn.display_name, "closed" if is_open else "opened"]
			return {"ok": true, "kind": "door", "open": not is_open}
		elif (ekind == "crate" or (ekind == "furniture" and bool(ent.get("lootable", false)))) and not ContainerInspector.is_entity_looted(map.sim, ent):
			var lres := loot_crate_entity(map, c_pawn, ent)
			if bool(lres.get("ok", false)):
				return lres
	# 5. Toggle nearby player-built door / gate
	for off: Vector2i in [Vector2i.ZERO, Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		var dt := ptile + off
		var tt: int = map.sim.streamer.get_tile_at(map.sim.region_id, dt.x, dt.y, fid)
		if tt == ChunkData.TileType.DOOR_CLOSED or (tt == ChunkData.TileType.DOOR_OPEN and off != Vector2i.ZERO):
			var next_tt := ChunkData.TileType.DOOR_OPEN if tt == ChunkData.TileType.DOOR_CLOSED else ChunkData.TileType.DOOR_CLOSED
			map.sim.streamer.set_tile_override(map.sim.region_id, dt.x, dt.y, fid, next_tt)
			var dck := WorldPosition.from_meters(map.sim.region_id, float(dt.x) + 0.5, float(dt.y) + 0.5, fid).to_chunk_key()
			ChunkColliderBuilder.rebuild_chunk_collider_and_nav(map.sim, dck, map.physics_root, map.chunk_bodies)
			map._invalidate_terrain_cache()
			map.last_event_msg = "%s %s door" % [c_pawn.display_name, "opened" if next_tt == ChunkData.TileType.DOOR_OPEN else "closed"]
			return {"ok": true, "kind": "built_door"}
	# 6. Pick up nearby ground item into 100/type inventory (or deposit bag onto Stockpile)
	for off: Vector2i in [Vector2i.ZERO, Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		var pk_res := pickup_ground_items_at(map, c_pawn, ptile + off)
		if bool(pk_res.get("ok", false)):
			return pk_res
	if not c_pawn.inventory.is_empty():
		for off: Vector2i in [Vector2i.ZERO, Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var st_t := ptile + off
			var is_sp: bool = map.zones.get_zone_at(st_t, fid) == ZoneManager.ZoneType.STOCKPILE
			if not is_sp:
				var st_d: Dictionary = map.sim.streamer.get_placed_structure(map.sim.region_id, st_t.x, st_t.y, fid)
				is_sp = String(st_d.get("id", "")) == "storage_crate"
			if is_sp:
				var dep_types := 0
				for k_raw in c_pawn.inventory.keys():
					var k := String(k_raw)
					var cnt_d := int(c_pawn.inventory[k_raw])
					if k != "" and cnt_d > 0:
						map.sim.spawn_ground_item(k, cnt_d, st_t, fid)
						dep_types += 1
				c_pawn.inventory.clear()
				map.last_event_msg = "%s deposited %d resource type(s) into Stockpile" % [c_pawn.display_name, dep_types]
				return {"ok": true, "kind": "deposit_bag"}
	map.last_event_msg = "Nothing nearby to interact with"
	return {"ok": false}


static func pickup_ground_items_at(map: Node2D, c_pawn: ColonistPawn, tile: Vector2i) -> Dictionary:
	if map == null or map.sim == null or c_pawn == null or c_pawn.downed:
		return {"ok": false}
	var fid := c_pawn.pos.floor_id
	var items: Array = map.sim.get_ground_items_at_tile(tile, fid)
	var picked_any := false
	var last_summary := ""
	for item: Dictionary in items:
		var itype := String(item.get("item_type", ""))
		var iid := String(item.get("item_id", ""))
		var cnt := int(item.get("count", 0))
		if itype == "" or cnt <= 0:
			continue
		if itype == "ammo":
			var took_a: int = map.sim.consume_ground_item(iid, cnt)
			c_pawn.ammo_count += took_a
			last_summary = "%s loaded +%d ammo" % [c_pawn.display_name, took_a]
			picked_any = true
			continue
		var room: int = c_pawn.get_inventory_free(itype)
		if room > 0:
			var took: int = map.sim.consume_ground_item(iid, mini(cnt, room))
			if took > 0:
				c_pawn.add_inventory_item(itype, took)
				last_summary = "%s stored %d %s in Bag (%d/%d)" % [c_pawn.display_name, took, itype, c_pawn.get_inventory_count(itype), ColonistPawn.MAX_PER_TYPE_INVENTORY]
				picked_any = true
	if picked_any:
		map.last_event_msg = last_summary
		map._refresh_window()
		return {"ok": true, "kind": "pickup_item"}
	return {"ok": false}


static func try_npc_bag_pickup(map: Node2D, c_pawn: ColonistPawn, dt: float) -> bool:
	if map == null or map.sim == null or map.zones == null or c_pawn == null:
		return false
	if c_pawn.is_leader or c_pawn.player_controlled or c_pawn.is_on_strike or c_pawn.downed:
		return false
	if c_pawn.current_job_id != "" or not c_pawn.nav_path_tiles.is_empty() or c_pawn.state != ColonistPawn.State.IDLE:
		return false
	if int(c_pawn.work_priorities.get("haul", 3)) <= 0 or c_pawn.has_meta("pending_pickup_tile"):
		return false
	var cd := float(c_pawn.get_meta("_npc_bag_cd", 0.0)) - dt
	if cd > 0.0:
		c_pawn.set_meta("_npc_bag_cd", cd)
		return false
	c_pawn.set_meta("_npc_bag_cd", 0.5)
	if map.sim.streamer == null or map.sim.streamer.ground_items.is_empty():
		return false
	var fid := c_pawn.pos.floor_id
	var pt := c_pawn.get_tile_coords()
	var best_tile := Vector2i(2147483647, 2147483647)
	var best_dist := 25
	for iid: String in map.sim.streamer.ground_items.keys():
		var item := map.sim.streamer.ground_items[iid] as Dictionary
		if String(item.get("region_id", "")) != c_pawn.pos.region_id or int(item.get("floor_id", 0)) != fid:
			continue
		var itype := String(item.get("item_type", ""))
		var cnt := int(item.get("count", 0))
		if itype == "" or cnt <= 0:
			continue
		if itype != "ammo" and c_pawn.get_inventory_free(itype) <= 0:
			continue
		var itile := Vector2i(int(item.get("tile_x", 0)), int(item.get("tile_y", 0)))
		if map.zones.get_zone_at(itile, fid) == ZoneManager.ZoneType.STOCKPILE and map.zones.is_item_allowed_at_stockpile(itile, itype, fid):
			continue
		if map.zones.find_nearest_stockpile_tile(itile, map.sim, itype, fid).x != 2147483647:
			continue
		var dist: int = absi(itile.x - pt.x) + absi(itile.y - pt.y)
		if dist >= best_dist:
			continue
		var claimed := false
		for other_p: ColonistPawn in map.colonists:
			if other_p != c_pawn and other_p.has_meta("pending_pickup_tile") and (other_p.get_meta("pending_pickup_tile") as Vector2i) == itile:
				claimed = true
				break
		if claimed:
			continue
		best_dist = dist
		best_tile = itile
	if best_tile.x == 2147483647:
		return false
	if Navigation.is_adjacent_or_on(pt, best_tile):
		return bool(pickup_ground_items_at(map, c_pawn, best_tile).get("ok", false))
	var path := Navigation.find_path_to_work_tile(map.sim, pt, best_tile, true, fid)
	if path.is_empty():
		return false
	c_pawn.nav_path_tiles = path
	c_pawn.state = ColonistPawn.State.MOVING
	c_pawn.set_meta("pending_pickup_tile", best_tile)
	return true


static func mount_pawn_to_vehicle(map: Node2D, c_pawn: ColonistPawn, veh: Dictionary) -> void:
	if not VehicleRenderer.VEHICLES_ENABLED or c_pawn == null or c_pawn.downed or veh.is_empty():
		return
	var vid := String(veh.get("vehicle_id", ""))
	if vid == "":
		return
	if c_pawn.is_mounted():
		dismount_pawn(map, c_pawn)
	map.claimed_vehicles[vid] = c_pawn.pawn_id
	c_pawn.mounted_vehicle_id = vid
	c_pawn.mounted_vehicle_tex = String(veh.get("tex_id", "motorbike_red"))
	c_pawn.mounted_vehicle_flip = bool(veh.get("flip", false))
	c_pawn.pending_mount_vehicle = {}
	var vlabel := "motorbike" if c_pawn.mounted_vehicle_tex.begins_with("motorbike_") else "car"
	map.last_event_msg = "%s mounted %s ([X] or Right-Click self to dismount)" % [c_pawn.display_name, vlabel]
	map.queue_redraw()


static func dismount_pawn(map: Node2D, c_pawn: ColonistPawn) -> void:
	if c_pawn == null or not c_pawn.is_mounted():
		return
	var ptile := c_pawn.get_tile_coords()
	var drop_id := "parked_%s_%d_%d_%d" % [c_pawn.pawn_id, ptile.x, ptile.y, roundi(float(map.elapsed) * 10.0)]
	map.parked_vehicles[drop_id] = {
		"vehicle_id": drop_id,
		"tile": ptile,
		"world_m": Vector2(float(c_pawn.pos.east_mm) / 1000.0, float(c_pawn.pos.north_mm) / 1000.0),
		"tex_id": c_pawn.mounted_vehicle_tex,
		"flip": c_pawn.mounted_vehicle_flip,
	}
	c_pawn.clear_mount()
	map.last_event_msg = "%s dismounted vehicle" % c_pawn.display_name
	map.queue_redraw()


static func find_lootable_crate_at(sim: WorldSimulation, tile: Vector2i, floor_id: int) -> Dictionary:
	var probe := WorldPosition.from_meters(sim.region_id, float(tile.x) + 0.5, float(tile.y) + 0.5, floor_id)
	for ent: Dictionary in sim.streamer.find_entities_near(probe, 1.2):
		var ek := String(ent.get("kind", ""))
		if (ek == "crate" or (ek == "furniture" and bool(ent.get("lootable", false)))) and not ContainerInspector.is_entity_looted(sim, ent):
			if Vector2i(int(ent.get("tile_x", 0)), int(ent.get("tile_y", 0))) == tile:
				return ent
	return {}


static func loot_crate_entity(map: Node2D, c_pawn: ColonistPawn, ent: Dictionary) -> Dictionary:
	if c_pawn == null or ent.is_empty():
		return {"ok": false}
	var eid := String(ent.get("entity_id", ""))
	if eid == "" or ContainerInspector.is_entity_looted(map.sim, ent):
		map.last_event_msg = "Crate is already empty."
		return {"ok": false}
	var items: Array = ent.get("items", []) if (ent.has("items") and not (ent.get("items", []) as Array).is_empty()) else ent.get("default_items", [])
	if "supply_crate_popup" in map and map.supply_crate_popup != null and map.get_tree() != null and map.get_tree().current_scene == map and DisplayServer.get_name() != "headless":
		map.supply_crate_popup.open_for(map, c_pawn, ent)
		return {"ok": true, "entity_id": eid, "opened_popup": true}
	var taken: Array[String] = []
	for item in items:
		var s := String(item)
		map.sim.player_inventory.append(s)
		taken.append(s)
	map.sim.streamer.set_entity_delta(eid, {"looted": true, "items": []})
	map.last_event_msg = "%s looted from crate: %s" % [c_pawn.display_name, ", ".join(PackedStringArray(taken)) if not taken.is_empty() else "empty"]
	map._invalidate_terrain_cache()
	map.queue_redraw()
	return {"ok": true, "entity_id": eid, "items_taken": taken}

