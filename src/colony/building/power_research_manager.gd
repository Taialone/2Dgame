class_name PowerResearchManager
extends RefCounted
## Manages colony electrical power grid (generators, fuel, power consumers),
## food refrigeration / spoilage during blackouts, and specialist-gated tech research.

const Leadership = preload("res://src/colony/pawn/colony_leadership.gd")

const GENERATOR_OUTPUT_W: int = 600
const GENERATOR_RADIUS_TILES: float = 12.0
const FRIDGE_CONSUMPTION_W: int = 150
const LAMP_CONSUMPTION_W: int = 40
const FUEL_PER_WOOD_BATCH: float = 120.0
const FUEL_PER_GAS_UNIT: float = 240.0
const FOOD_SPOIL_SEC: float = 180.0
const MEAL_SPOIL_SEC: float = 240.0

const TECHS: Dictionary = {
	"power_basics": {
		"id": "power_basics",
		"label": "Power & Generator",
		"cost": 15.0,
		"requires": "",
		"requires_specialist": "",
		"requires_leader_skill": "",
		"unlocks": ["generator"],
	},
	"refrigeration": {
		"id": "refrigeration",
		"label": "Refrigeration",
		"cost": 25.0,
		"requires": "power_basics",
		"requires_specialist": "",
		"requires_leader_skill": "",
		"unlocks": ["fridge"],
	},
	"field_pharma": {
		"id": "field_pharma",
		"label": "Field Pharmacy",
		"cost": 20.0,
		"requires": "",
		"requires_specialist": "medic",
		"requires_leader_skill": "",
		"unlocks": ["medkit_pro"],
	},
	"engineering_forts": {
		"id": "engineering_forts",
		"label": "Engineering & Base Gates",
		"cost": 20.0,
		"requires": "power_basics",
		"requires_specialist": "engineer",
		"requires_leader_skill": "",
		"unlocks": ["gate", "toolkit"],
	},
	"ballistics_arms": {
		"id": "ballistics_arms",
		"label": "Ballistics & Watchtowers",
		"cost": 25.0,
		"requires": "",
		"requires_specialist": "soldier",
		"requires_leader_skill": "tactician",
		"unlocks": ["watchtower", "ammo", "rifle"],
	},
	"recon_logistics": {
		"id": "recon_logistics",
		"label": "Recon & Field Gear",
		"cost": 20.0,
		"requires": "",
		"requires_specialist": "scout",
		"requires_leader_skill": "",
		"unlocks": ["binoculars", "backpack", "bow"],
	},
	"modern_agronomy": {
		"id": "modern_agronomy",
		"label": "Modern Agronomy",
		"cost": 20.0,
		"requires": "",
		"requires_specialist": "botanist_cook",
		"requires_leader_skill": "",
		"unlocks": ["preserved_meals"],
	},
}

var unlocked_techs: Dictionary = {}
var tech_progress: Dictionary = {}
var active_research_id: String = "power_basics"

var total_power_w: int = 0
var used_power_w: int = 0
var grid_powered: bool = false
var powered_fridge_tiles: Dictionary = {}


func clear() -> void:
	unlocked_techs.clear()
	tech_progress.clear()
	active_research_id = "power_basics"
	total_power_w = 0
	used_power_w = 0
	grid_powered = false
	powered_fridge_tiles.clear()


func unlock_tech(tech_id: String) -> void:
	if TECHS.has(tech_id):
		unlocked_techs[tech_id] = true
		if active_research_id == tech_id:
			active_research_id = "refrigeration" if tech_id == "power_basics" and not unlocked_techs.has("refrigeration") else ""


func is_tech_unlocked(tech_id: String) -> bool:
	return bool(unlocked_techs.get(tech_id, false))


func is_buildable_unlocked(buildable_id: String) -> bool:
	if buildable_id == "generator":
		return is_tech_unlocked("power_basics")
	if buildable_id == "fridge":
		return is_tech_unlocked("refrigeration")
	if buildable_id == "gate":
		return is_tech_unlocked("engineering_forts")
	if buildable_id == "watchtower":
		return is_tech_unlocked("ballistics_arms")
	return true


func has_specialist(colonists: Array, prof: String) -> bool:
	if prof == "":
		return true
	for c_raw in colonists:
		var c := c_raw as ColonistPawn
		if c != null and not c.is_prisoner and not c.is_on_strike and c.hp > 0 and c.profession == prof:
			return true
	return false


func can_research_tech(tech_id: String, colonists: Array) -> Dictionary:
	if tech_id == "" or not TECHS.has(tech_id):
		return {"ok": false, "reason": "Unknown tech"}
	if is_tech_unlocked(tech_id):
		return {"ok": false, "reason": "Already unlocked"}
	var tech: Dictionary = TECHS[tech_id] as Dictionary
	var req := String(tech.get("requires", ""))
	if req != "" and not is_tech_unlocked(req):
		return {"ok": false, "reason": "Requires %s" % String((TECHS[req] as Dictionary).get("label", req))}
	var req_spec := String(tech.get("requires_specialist", ""))
	if req_spec != "" and not has_specialist(colonists, req_spec):
		return {"ok": false, "reason": "Need specialist: %s" % req_spec.capitalize()}
	var req_skill := String(tech.get("requires_leader_skill", ""))
	if req_skill != "" and not Leadership.has_leader_skill(colonists, req_skill):
		return {"ok": false, "reason": "Need Leader Skill: %s" % req_skill.capitalize()}
	return {"ok": true, "reason": ""}


func set_active_research(tech_id: String, colonists: Array) -> Dictionary:
	var check := can_research_tech(tech_id, colonists)
	if not bool(check.get("ok", false)):
		return check
	active_research_id = tech_id
	return {"ok": true, "reason": "", "label": String((TECHS[tech_id] as Dictionary).get("label", tech_id))}


func add_research_points(points: float, colonists: Array = []) -> Dictionary:
	if active_research_id == "" or not TECHS.has(active_research_id) or is_tech_unlocked(active_research_id):
		return {"completed": false, "tech_id": ""}
	var tech: Dictionary = TECHS[active_research_id] as Dictionary
	var req: String = String(tech.get("requires", ""))
	if req != "" and not is_tech_unlocked(req):
		return {"completed": false, "tech_id": ""}
	var eff_points := points
	if not colonists.is_empty():
		var chk := can_research_tech(active_research_id, colonists)
		if not bool(chk.get("ok", false)):
			return {"completed": false, "tech_id": "", "blocked_reason": String(chk.get("reason", ""))}
		var spec := String(tech.get("requires_specialist", ""))
		if spec != "" and has_specialist(colonists, spec):
			eff_points *= 1.5
	var cur: float = float(tech_progress.get(active_research_id, 0.0)) + eff_points
	tech_progress[active_research_id] = cur
	if cur >= float(tech.get("cost", 15.0)):
		var done_id: String = active_research_id
		unlock_tech(done_id)
		return {"completed": true, "tech_id": done_id, "label": String(tech.get("label", done_id))}
	return {"completed": false, "tech_id": active_research_id}


func get_research_ratio() -> float:
	if active_research_id == "" or not TECHS.has(active_research_id):
		return 0.0
	var cost: float = float((TECHS[active_research_id] as Dictionary).get("cost", 15.0))
	return clampf(float(tech_progress.get(active_research_id, 0.0)) / maxf(1.0, cost), 0.0, 1.0)


func step_power_and_spoilage(sim: WorldSimulation, dt: float) -> Dictionary:
	if sim == null or sim.streamer == null:
		return {"blackout": false, "spoiled_count": 0, "event_msg": ""}
	var was_powered: bool = grid_powered
	total_power_w = 0
	used_power_w = 0
	powered_fridge_tiles.clear()

	var active_gens: Array[Vector2i] = []
	var fridges: Array[Dictionary] = []

	for st_raw in sim.streamer.placed_structures.values():
		var st: Dictionary = st_raw as Dictionary
		var sid: String = String(st.get("id", ""))
		var tile := Vector2i(int(st.get("tile_x", 0)), int(st.get("tile_y", 0)))
		if sid == "generator":
			if not st.has("fuel_sec"):
				st["fuel_sec"] = FUEL_PER_WOOD_BATCH
			var fuel: float = float(st.get("fuel_sec", 0.0))
			if fuel > 0.0:
				fuel = maxf(0.0, fuel - dt)
				st["fuel_sec"] = fuel
				if fuel > 0.0:
					total_power_w += GENERATOR_OUTPUT_W
					active_gens.append(tile)
		elif sid == "fridge":
			fridges.append(st)
		elif sid == "lamp":
			if _within_generator_range(tile, active_gens):
				used_power_w += LAMP_CONSUMPTION_W

	for f_st: Dictionary in fridges:
		var ftile := Vector2i(int(f_st.get("tile_x", 0)), int(f_st.get("tile_y", 0)))
		if _within_generator_range(ftile, active_gens) and (used_power_w + FRIDGE_CONSUMPTION_W) <= total_power_w:
			used_power_w += FRIDGE_CONSUMPTION_W
			f_st["powered"] = true
			powered_fridge_tiles[ftile] = true
		else:
			f_st["powered"] = false

	grid_powered = total_power_w > 0 and total_power_w >= used_power_w

	# Step spoilage on perishable ground items ("food", "meal")
	var spoiled_count: int = 0
	for iid: String in sim.streamer.ground_items.keys():
		var item: Dictionary = sim.streamer.ground_items[iid] as Dictionary
		var itype: String = String(item.get("item_type", ""))
		if itype != "food" and itype != "meal":
			continue
		if not item.has("freshness"):
			item["freshness"] = 1.0
		var itile := Vector2i(int(item.get("tile_x", 0)), int(item.get("tile_y", 0)))
		if is_tile_refrigerated(itile):
			continue
		var spoil_dur: float = MEAL_SPOIL_SEC if itype == "meal" else FOOD_SPOIL_SEC
		var fresh: float = float(item.get("freshness", 1.0)) - dt / spoil_dur
		item["freshness"] = fresh
		if fresh <= 0.0:
			spoiled_count += int(item.get("count", 1))
			sim.streamer.ground_items.erase(iid)

	var msg: String = ""
	var blackout: bool = was_powered and not grid_powered
	if blackout:
		msg = "POWER OUT! Generator ran out of fuel — food may spoil!"
	elif spoiled_count > 0:
		msg = "Warning: %d food ration(s) spoiled without refrigeration!" % spoiled_count
	return {"blackout": blackout, "spoiled_count": spoiled_count, "event_msg": msg}


func is_tile_refrigerated(tile: Vector2i) -> bool:
	if powered_fridge_tiles.has(tile):
		return true
	for f_tile: Vector2i in powered_fridge_tiles.keys():
		if absi(f_tile.x - tile.x) <= 1 and absi(f_tile.y - tile.y) <= 1:
			return true
	return false


func _within_generator_range(tile: Vector2i, gens: Array[Vector2i]) -> bool:
	for g: Vector2i in gens:
		if Vector2(tile - g).length() <= GENERATOR_RADIUS_TILES:
			return true
	return false


func to_dict() -> Dictionary:
	return {
		"unlocked_techs": unlocked_techs.duplicate(true),
		"tech_progress": tech_progress.duplicate(true),
		"active_research_id": active_research_id,
	}


func from_dict(data: Dictionary) -> void:
	clear()
	unlocked_techs = Dictionary(data.get("unlocked_techs", {})).duplicate(true)
	tech_progress = Dictionary(data.get("tech_progress", {})).duplicate(true)
	active_research_id = String(data.get("active_research_id", "power_basics"))
