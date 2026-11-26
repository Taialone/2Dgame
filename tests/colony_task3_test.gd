extends SceneTree

const MapScript := preload("res://scripts/world/world_m3_map.gd")
const JobRunner := preload("res://src/colony/jobs/colony_job_runner.gd")
const Equipment := preload("res://src/colony/combat/colony_equipment.gd")
const Tactics := preload("res://src/colony/combat/colony_tactics.gd")
const CombatResolver := preload("res://src/colony/combat/colony_combat_resolver.gd")
const InputController := preload("res://src/colony/ui/colony_input_controller.gd")


func _fail(msg: String) -> void:
	push_error("TASK 3 TEST FAILED: " + msg)
	quit(1)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_fail(msg)


func _key_ev(kc: Key, ctrl: bool = false) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.pressed = true
	ev.physical_keycode = kc
	ev.ctrl_pressed = ctrl
	return ev


func _make_zombie(sim: WorldSimulation, zid: String, pos: WorldPosition, hp: int = 5, state: String = "idle") -> Dictionary:
	return {
		"id": zid,
		"chunk_id": pos.to_chunk_key().to_id(),
		"pos": pos,
		"variant": 0,
		"hp": hp,
		"facing": Vector2(1.0, 0.0),
		"state": state,
		"wander_dir": Vector2(1.0, 0.0),
		"wander_timer": 1.0,
		"hit_cd": 0.0,
		"trap_cd": 0.0,
	}


func _clear_arena(scene: Node2D, base: Vector2i, width: int, height: int) -> void:
	var sim: WorldSimulation = scene.sim
	var touched: Dictionary = {}
	for y in range(base.y, base.y + height):
		for x in range(base.x, base.x + width):
			sim.streamer.set_tile_override(sim.region_id, x, y, 0, ChunkData.TileType.GRASS)
			sim.streamer.mark_tree_cleared(sim.region_id, x, y, 0)
			var ck := WorldPosition.from_meters(sim.region_id, float(x) + 0.5, float(y) + 0.5, 0).to_chunk_key()
			touched[ck.to_id()] = ck
	for ck: ChunkKey in touched.values():
		ChunkColliderBuilder.rebuild_chunk_collider_and_nav(sim, ck, scene.physics_root, scene.chunk_bodies)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var scene: Node2D = MapScript.new()
	get_root().add_child(scene)
	await process_frame
	scene._load_world_mode(false)
	await process_frame
	scene.zombie_mgr.zombies.clear()

	var sim: WorldSimulation = scene.sim
	var p1: ColonistPawn = scene.pawn
	var patch: Vector2i = p1.get_tile_coords()
	_clear_arena(scene, patch - Vector2i(2, 2), 34, 16)
	p1.pos = WorldPosition.from_meters(sim.region_id, float(patch.x) + 3.5, float(patch.y) + 4.5, 0)
	p1.hunger = 95.0
	p1.rest = 95.0

	# 1. Weapon slot: spear knockback & silent; bow silent & no ammo; rifle ammo & noise alert
	p1.equip_item("weapon", "spear")
	p1.attack_cooldown_sec = 0.0
	var z_spear := _make_zombie(sim, "z_sp", WorldPosition.new(sim.region_id, p1.pos.east_mm + 1800, p1.pos.north_mm, 0), 10)
	scene.zombie_mgr.zombies.assign([z_spear])
	var sp_before_e: int = (z_spear["pos"] as WorldPosition).east_mm
	var sp_res: Dictionary = scene.zombie_mgr.colonist_attack_nearest(sim, p1, z_spear, 7.5)
	_assert(bool(sp_res.get("hit", false)) and is_equal_approx(float(sp_res.get("noise_m", 9.0)), 0.0), "Spear strikes silently without noise")
	_assert((z_spear["pos"] as WorldPosition).east_mm > sp_before_e + 1200, "Spear knocks zombie back >= 1.2m")

	p1.set_drafted(true)
	p1.equip_item("weapon", "bow")
	p1.ammo_count = 0
	p1.attack_cooldown_sec = 0.0
	var z_bow := _make_zombie(sim, "z_bw", WorldPosition.new(sim.region_id, p1.pos.east_mm + 8500, p1.pos.north_mm, 0), 5)
	scene.zombie_mgr.zombies.assign([z_bow])
	var bw_res: Dictionary = scene.zombie_mgr.colonist_attack_nearest(sim, p1, z_bow, 7.5)
	_assert(bool(bw_res.get("hit", false)) and float(bw_res.get("noise_m", 99.0)) <= 2.5, "Bow hits at 8.5m without requiring ammo and stays quiet")

	p1.equip_item("weapon", "rifle")
	p1.ammo_count = 0
	p1.attack_cooldown_sec = 0.0
	var z_empty := _make_zombie(sim, "z_em", WorldPosition.new(sim.region_id, p1.pos.east_mm + 9000, p1.pos.north_mm, 0), 5)
	scene.zombie_mgr.zombies.assign([z_empty])
	var no_ammo_res: Dictionary = scene.zombie_mgr.colonist_attack_nearest(sim, p1, z_empty, 7.5)
	_assert(not bool(no_ammo_res.get("hit", true)) and bool(no_ammo_res.get("out_of_ammo", false)), "Rifle returns out_of_ammo when ammo is 0")

	p1.ammo_count = 2
	p1.attack_cooldown_sec = 0.0
	p1.set_drafted(true)
	var z_far_listener := _make_zombie(sim, "z_far", WorldPosition.new(sim.region_id, p1.pos.east_mm + 24000, p1.pos.north_mm, 0), 5, "wander")
	scene.zombie_mgr.zombies.assign([z_empty, z_far_listener])
	p1.attack_target = z_empty
	scene._step_colonist(0.1)
	_assert(p1.ammo_count == 1 and int(z_empty["hp"]) < 5, "Rifle consumes 1 ammo and damages distant zombie")
	_assert(String(z_far_listener["state"]) == "chase" and float(z_far_listener.get("noise_timer", 0.0)) > 0.0, "Gunshot noise alerts distant zombie 24m away")

	# 2. Armor & Utility slots
	var dummy_unarmored := ColonistPawn.new("arm_0", "Plain", p1.pos.duplicate_pos(), 1)
	var dummy_armored := ColonistPawn.new("arm_1", "Armored", p1.pos.duplicate_pos(), 1)
	dummy_armored.equip_item("armor", "tactical_armor")
	dummy_unarmored.take_damage(12)
	dummy_armored.take_damage(12)
	_assert(dummy_armored.hp > dummy_unarmored.hp and dummy_armored.injuries.is_empty(), "Tactical armor reduces damage and prevents minor injury")

	p1.equip_item("utility", "backpack")
	_assert(p1.get_carry_capacity() == 45, "Backpack increases carry capacity to 45")
	p1.equip_item("utility", "toolkit")
	_assert(is_equal_approx(p1.get_utility_work_mult(), 1.35), "Toolkit sets utility work multiplier to 1.35x")
	p1.equip_item("utility", "binoculars")
	_assert(is_equal_approx(p1.get_vision_bonus_m(), 8.0), "Binoculars grant +8m vision bonus")

	# 3. Control groups (Ctrl+1, 1, double-tap, unbound 3 -> speed 3x)
	scene.zombie_mgr.zombies.clear()
	p1.set_drafted(false)
	var p2 := ColonistPawn.new("sq_2", "Nam", WorldPosition.from_meters(sim.region_id, float(patch.x) + 4.5, float(patch.y) + 4.5, 0), 2)
	var p3 := ColonistPawn.new("sq_3", "Khoa", WorldPosition.from_meters(sim.region_id, float(patch.x) + 5.5, float(patch.y) + 4.5, 0), 3)
	scene.colonists.assign([p1, p2, p3])
	p1.is_selected = true
	p2.is_selected = true
	p3.is_selected = false
	scene._unhandled_key_input(_key_ev(KEY_1, true))
	_assert(scene.control_groups.get(1, []).size() == 2, "Ctrl+1 binds 2 selected colonists to Group 1")
	p1.is_selected = false
	p2.is_selected = false
	p3.is_selected = true
	scene._unhandled_key_input(_key_ev(KEY_1, false))
	_assert(p1.is_selected and p2.is_selected and not p3.is_selected, "Pressing 1 selects Group 1")
	scene._pan_camera(Vector2(20.0, 20.0))
	scene._unhandled_key_input(_key_ev(KEY_1, false))
	_assert(scene.camera_focus_world_pos.distance_meters_to(p1.pos) < 1.0, "Double-tap 1 centers camera on Group 1")
	scene._unhandled_key_input(_key_ev(KEY_3, false))
	_assert(is_equal_approx(scene.sim_time_scale, 3.0), "Unbound slot 3 preserves 3x speed shortcut")

	# 4. Formations (LINE, COLUMN, ESCORT_LEADER -> distinct non-overlapping tiles)
	var group_pawns: Array[ColonistPawn] = [p1, p2, p3]
	var f_target: Vector2i = patch + Vector2i(4, 4)
	for form_id: int in [Tactics.Formation.LINE, Tactics.Formation.COLUMN, Tactics.Formation.ESCORT_LEADER]:
		var f_map: Dictionary = Tactics.compute_formation_tiles(sim, group_pawns, f_target, form_id, Vector2(1, 0))
		_assert(f_map.size() == 3, "Formation %d assigns tile to all 3 pawns" % form_id)
		var unique_tiles: Dictionary = {}
		for k in f_map.keys():
			unique_tiles[f_map[k]] = true
		_assert(unique_tiles.size() == 3, "Formation %d keeps all 3 pawns on distinct tiles" % form_id)
		if form_id == Tactics.Formation.ESCORT_LEADER:
			_assert(f_map[p1.pawn_id] == f_target, "Escort formation places leader at target center")

	# 5. Stances & Tactical Orders (Hold Position, Attack-Move, Patrol)
	Tactics.order_hold_position(scene, [p1])
	_assert(p1.combat_stance == ColonistPawn.CombatStance.STAND_GROUND and p1.tactical_order == ColonistPawn.TacticalOrder.HOLD_POSITION, "Hold Position sets STAND_GROUND + HOLD_POSITION")
	var hold_start: WorldPosition = p1.pos.duplicate_pos()
	var z_hold := _make_zombie(sim, "z_hd", WorldPosition.new(sim.region_id, p1.pos.east_mm + 16000, p1.pos.north_mm, 0), 5)
	scene.zombie_mgr.zombies.assign([z_hold])
	p1.attack_target = z_hold
	scene._step_colonist(0.2)
	_assert(p1.pos.distance_meters_to(hold_start) < 0.05, "STAND_GROUND prevents chasing distant zombie")

	p1.combat_stance = ColonistPawn.CombatStance.AGGRESSIVE
	p1.tactical_order = ColonistPawn.TacticalOrder.NONE
	p1.attack_target = {}
	scene._step_colonist(0.3)
	_assert(not p1.attack_target.is_empty() and not p1.nav_path_tiles.is_empty(), "AGGRESSIVE stance automatically engages and moves toward nearby zombie")

	scene.zombie_mgr.zombies.clear()
	p1.set_drafted(false)
	var pat_b: Vector2i = patch + Vector2i(7, 4)
	Tactics.order_patrol(scene, [p1], pat_b)
	_assert(p1.tactical_order == ColonistPawn.TacticalOrder.PATROL and not p1.nav_path_tiles.is_empty(), "Patrol order initiates movement toward patrol endpoint")

	var am_dest: Vector2i = patch + Vector2i(7, 5)
	Tactics.order_attack_move(scene, [p1], am_dest)
	_assert(p1.tactical_order == ColonistPawn.TacticalOrder.ATTACK_MOVE and not p1.nav_path_tiles.is_empty(), "Attack-Move order initiates movement toward destination")

	# 6. Base Gate (colonists walk through, zombies blocked & breach, encloses room) & Watchtower (+5m range & absorbs hits)
	scene.colonists.assign([p1])
	scene.zombie_mgr.zombies.clear()
	var gate_tile: Vector2i = patch + Vector2i(3, 6)
	var gate_bp: Dictionary = scene.blueprints.place_blueprint(sim.region_id, gate_tile, BlueprintManager.BuildableKind.GATE, 0)
	scene.blueprints.complete_blueprint(gate_bp, sim)
	_assert(sim.is_tile_walkable(gate_tile.x, gate_tile.y, 0), "Colonists can walk through Base Gate")
	_assert(not CombatResolver.can_stand_at(sim, gate_tile.x * 1000 + 500, gate_tile.y * 1000 + 500, 0), "Zombies are blocked by Base Gate")

	# Build small 3x3 enclosed room using walls + Base Gate to verify room enclosure
	for rx in range(patch.x + 2, patch.x + 5):
		for ry in range(patch.y + 6, patch.y + 9):
			if rx == gate_tile.x and ry == gate_tile.y:
				continue
			if rx == patch.x + 2 or rx == patch.x + 4 or ry == patch.y + 6 or ry == patch.y + 8:
				var wbp: Dictionary = scene.blueprints.place_blueprint(sim.region_id, Vector2i(rx, ry), BlueprintManager.BuildableKind.WOOD_WALL, 0)
				scene.blueprints.complete_blueprint(wbp, sim)
	scene.room_detector.recompute_rooms_around(sim, patch + Vector2i(3, 7), 0)
	_assert(scene.room_detector.has_roof_at(patch + Vector2i(3, 7)), "Base Gate encloses room alongside walls")

	var tower_tile: Vector2i = patch + Vector2i(6, 2)
	var t_bp: Dictionary = scene.blueprints.place_blueprint(sim.region_id, tower_tile, BlueprintManager.BuildableKind.WATCHTOWER, 0)
	scene.blueprints.complete_blueprint(t_bp, sim)
	p1.pos = WorldPosition.from_meters(sim.region_id, float(tower_tile.x) + 0.5, float(tower_tile.y) + 0.5, 0)
	p1.equip_item("weapon", "rifle")
	p1.ammo_count = 3
	p1.attack_cooldown_sec = 0.0
	p1.set_drafted(true)
	p1.hp = 100
	var z_tower_far := _make_zombie(sim, "z_tf", WorldPosition.new(sim.region_id, p1.pos.east_mm + 17000, p1.pos.north_mm, 0), 5)
	scene.zombie_mgr.zombies.assign([z_tower_far])
	var t_shot: Dictionary = scene.zombie_mgr.colonist_attack_nearest(sim, p1, {}, 7.5)
	_assert(bool(t_shot.get("hit", false)), "Watchtower boosts rifle range (+5m -> 19m) to hit zombie at 17m")

	var z_tower_adj := _make_zombie(sim, "z_ta", WorldPosition.from_meters(sim.region_id, float(tower_tile.x - 1) + 0.5, float(tower_tile.y) + 0.5, 0), 10, "chase")
	scene.zombie_mgr.zombies.assign([z_tower_adj])
	var tower_hp_before: int = int(sim.streamer.get_placed_structure(sim.region_id, tower_tile.x, tower_tile.y, 0).get("hp", 0))
	scene.zombie_mgr.update_colony(sim, 0.1, [p1], scene.room_detector, scene.physics_root, scene.chunk_bodies)
	var tower_hp_after: int = int(sim.streamer.get_placed_structure(sim.region_id, tower_tile.x, tower_tile.y, 0).get("hp", 0))
	_assert(p1.hp == 100 and tower_hp_after < tower_hp_before, "Zombie attacks watchtower base instead of colonist standing on it")

	scene.queue_free()
	await process_frame
	print("COLONY TASK 3 TEST PASSED: Equipment (weapon/armor/utility + ammo/noise), control groups, stances, orders, formations, Base Gate & Watchtower verified.")
	quit(0)
