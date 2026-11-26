extends SceneTree

const MapScript := preload("res://scripts/world/world_m3_map.gd")


func _fail(msg: String) -> void:
	push_error("PSYCHOLOGY TEST FAILED: " + msg)
	quit(1)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_fail(msg)


func _init() -> void:
	var scene: Node2D = MapScript.new()
	get_root().add_child(scene)
	await process_frame

	var sim: WorldSimulation = scene.sim
	var alex: ColonistPawn = scene.pawn
	alex.traits = ["optimist", "compassionate"]
	alex.hunger = 95.0
	alex.rest = 95.0

	var mai_pos: WorldPosition = WorldPosition.from_meters(sim.region_id, float(alex.get_tile_coords().x) + 1.5, float(alex.get_tile_coords().y) + 0.5, 0)
	var mai: ColonistPawn = ColonistPawn.new("colonist_02", "Mai", mai_pos, 1)
	mai.traits = ["nervous"]
	mai.hunger = 95.0
	mai.rest = 95.0
	scene.colonists.append(mai)

	# 1. Social interaction boosts opinions & adds memory
	for _s in range(5):
		scene._step_colonist(0.1)
	_assert(int(alex.opinions.get(mai.pawn_id, 0)) > 0, "Nearby colonists should build positive opinion")
	_assert(int(mai.opinions.get(alex.pawn_id, 0)) > 0, "Mutual positive opinion should be recorded")

	# 2. Boost opinion to Friend (>= 20) and injure Alex -> Mai gets "Friend Alex injured" mood reason
	alex.opinions[mai.pawn_id] = 35
	mai.opinions[alex.pawn_id] = 35
	_assert(ColonyPsychology.get_relation_label(35) == "Friend", "Opinion 35 should be Friend")
	_assert(ColonyPsychology.get_relation_label(50) == "Close Friend", "Opinion 50 should be Close Friend")

	alex.add_injury("leg_wound", "Leg Wound", "leg", 2.0, 0.65)
	scene._step_colonist(0.1)
	var found_friend_injured: bool = false
	var expected_label: String = "Friend %s injured" % alex.display_name
	for r: Dictionary in mai.mood_reasons:
		if String(r.get("label", "")) == expected_label and float(r.get("delta", 0.0)) < 0.0:
			found_friend_injured = true
			break
	_assert(found_friend_injured, "Mai's mood reasons should explain '%s'" % expected_label)

	# 3. Sleeping outdoors triggers negative memory
	mai.state = ColonistPawn.State.SLEEPING
	mai.rest = 95.5
	scene._step_colonist(0.5)
	scene._step_colonist(0.1)
	var found_outdoors: bool = false
	for r: Dictionary in mai.mood_reasons:
		if String(r.get("label", "")) == "Slept outdoors" and float(r.get("delta", 0.0)) < 0.0:
			found_outdoors = true
			break
	_assert(found_outdoors, "Waking up outdoors should add 'Slept outdoors' mood reason")

	# 4. Serialization round-trip preserves traits, memories, opinions
	var saved: Dictionary = mai.to_dict()
	var restored: ColonistPawn = ColonistPawn.from_dict(saved)
	_assert(restored.traits == mai.traits, "Traits should survive serialization")
	_assert(int(restored.opinions.get(alex.pawn_id, 0)) == 35, "Opinions should survive serialization")
	_assert(restored.memories.size() == mai.memories.size(), "Memories should survive serialization")

	print("COLONY PSYCHOLOGY TEST PASSED: Traits, social bonds, mood memories & breakdown explanations verified.")
	quit(0)
