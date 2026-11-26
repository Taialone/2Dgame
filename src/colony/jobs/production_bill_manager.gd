class_name ProductionBillManager
extends RefCounted
## Manages crafting/cooking recipes and repeating production bills (DO_X_TIMES, MAINTAIN_COUNT, DO_FOREVER)
## attached to colony crafting stations such as workbenches.

enum BillMode {
	DO_X_TIMES = 0,
	MAINTAIN_COUNT = 1,
	DO_FOREVER = 2,
}

const MODE_LABELS: Dictionary = {
	BillMode.DO_X_TIMES: "Do X",
	BillMode.MAINTAIN_COUNT: "Maintain",
	BillMode.DO_FOREVER: "Forever",
}

const RECIPE_ORDER: Array[String] = [
	"cook_meal",
	"craft_medkit",
	"craft_medkit_pro",
	"craft_ammo",
	"craft_bow",
	"craft_cloth_vest",
	"craft_toolkit",
	"craft_backpack",
]

const RECIPES: Dictionary = {
	"cook_meal": {
		"id": "cook_meal",
		"label": "Cook Meal",
		"station_ids": ["workbench"],
		"work_category": "cook",
		"ingredients": {"food": 1},
		"output_item": "meal",
		"output_count": 2,
		"work_sec": 2.5,
	},
	"craft_medkit": {
		"id": "craft_medkit",
		"label": "Craft Medkit",
		"station_ids": ["workbench"],
		"work_category": "craft",
		"ingredients": {"wood": 2, "food": 1},
		"output_item": "medkit",
		"output_count": 1,
		"work_sec": 3.5,
	},
	"craft_medkit_pro": {
		"id": "craft_medkit_pro",
		"label": "Field Medkit",
		"station_ids": ["workbench"],
		"work_category": "craft",
		"ingredients": {"cloth": 2, "components": 1},
		"output_item": "medkit",
		"output_count": 2,
		"work_sec": 3.2,
	},
	"craft_ammo": {
		"id": "craft_ammo",
		"label": "Craft Ammo",
		"station_ids": ["workbench"],
		"work_category": "craft",
		"ingredients": {"scrap": 2, "components": 1},
		"output_item": "ammo",
		"output_count": 6,
		"work_sec": 3.0,
	},
	"craft_bow": {
		"id": "craft_bow",
		"label": "Craft Bow",
		"station_ids": ["workbench"],
		"work_category": "craft",
		"ingredients": {"wood": 4, "cloth": 1},
		"output_item": "bow",
		"output_count": 1,
		"work_sec": 3.2,
	},
	"craft_cloth_vest": {
		"id": "craft_cloth_vest",
		"label": "Cloth Vest",
		"station_ids": ["workbench"],
		"work_category": "craft",
		"ingredients": {"cloth": 3, "scrap": 1},
		"output_item": "cloth_vest",
		"output_count": 1,
		"work_sec": 3.5,
	},
	"craft_toolkit": {
		"id": "craft_toolkit",
		"label": "Craft Toolkit",
		"station_ids": ["workbench"],
		"work_category": "craft",
		"ingredients": {"scrap": 3, "components": 2},
		"output_item": "toolkit",
		"output_count": 1,
		"work_sec": 3.5,
	},
	"craft_backpack": {
		"id": "craft_backpack",
		"label": "Craft Backpack",
		"station_ids": ["workbench"],
		"work_category": "craft",
		"ingredients": {"cloth": 4, "wood": 1},
		"output_item": "backpack",
		"output_count": 1,
		"work_sec": 3.2,
	},
}

var bills: Array[Dictionary] = []
var _next_bill_seq: int = 1


func clear() -> void:
	bills.clear()
	_next_bill_seq = 1


static func get_recipe(recipe_id: String) -> Dictionary:
	return (RECIPES.get(recipe_id, {}) as Dictionary).duplicate(true)


static func get_recipes_for_station(station_id: String) -> Array[Dictionary]:
	var hits: Array[Dictionary] = []
	for key: String in RECIPE_ORDER:
		var rec: Dictionary = RECIPES[key] as Dictionary
		var stations: Array = rec.get("station_ids", []) as Array
		if station_id in stations:
			hits.append(rec.duplicate(true))
	return hits


func add_bill(
	recipe_id: String,
	station_tile: Vector2i,
	floor_id: int = 0,
	mode: int = BillMode.MAINTAIN_COUNT,
	target_count: int = 10
) -> Dictionary:
	var rec: Dictionary = RECIPES.get(recipe_id, {}) as Dictionary
	if rec.is_empty():
		return {}
	var safe_target: int = maxi(1, target_count)
	var bid: String = "bill_%04d" % _next_bill_seq
	_next_bill_seq += 1
	var bill: Dictionary = {
		"bill_id": bid,
		"recipe_id": recipe_id,
		"station_tile": station_tile,
		"floor_id": floor_id,
		"mode": mode,
		"target_count": safe_target,
		"remaining_count": safe_target,
		"paused": false,
		"delivered": {},
	}
	bills.append(bill)
	return bill


func remove_bill(bill_id: String) -> bool:
	for i in range(bills.size()):
		if String(bills[i].get("bill_id", "")) == bill_id:
			bills.remove_at(i)
			return true
	return false


func get_bill(bill_id: String) -> Dictionary:
	for b: Dictionary in bills:
		if String(b.get("bill_id", "")) == bill_id:
			return b
	return {}


func get_bills_at_station(station_tile: Vector2i, floor_id: int = 0) -> Array[Dictionary]:
	var hits: Array[Dictionary] = []
	for b: Dictionary in bills:
		if (b.get("station_tile", Vector2i.ZERO) as Vector2i) == station_tile and int(b.get("floor_id", 0)) == floor_id:
			hits.append(b)
	return hits


func remove_bills_at_station(station_tile: Vector2i, floor_id: int = 0) -> void:
	for i in range(bills.size() - 1, -1, -1):
		var b: Dictionary = bills[i]
		if (b.get("station_tile", Vector2i.ZERO) as Vector2i) == station_tile and int(b.get("floor_id", 0)) == floor_id:
			bills.remove_at(i)


func adjust_bill_target(bill_id: String, delta: int) -> void:
	var b: Dictionary = get_bill(bill_id)
	if b.is_empty():
		return
	var next_target: int = maxi(1, int(b.get("target_count", 1)) + delta)
	b["target_count"] = next_target
	if int(b.get("mode", BillMode.MAINTAIN_COUNT)) == BillMode.DO_X_TIMES:
		b["remaining_count"] = maxi(1, int(b.get("remaining_count", 1)) + delta)


func cycle_bill_mode(bill_id: String) -> void:
	var b: Dictionary = get_bill(bill_id)
	if b.is_empty():
		return
	var next_mode: int = (int(b.get("mode", BillMode.MAINTAIN_COUNT)) + 1) % 3
	b["mode"] = next_mode
	if next_mode == BillMode.DO_X_TIMES:
		b["remaining_count"] = maxi(1, int(b.get("target_count", 1)))


func toggle_bill_paused(bill_id: String) -> void:
	var b: Dictionary = get_bill(bill_id)
	if b.is_empty():
		return
	b["paused"] = not bool(b.get("paused", false))


static func get_missing_ingredients(bill: Dictionary) -> Dictionary:
	var rec: Dictionary = RECIPES.get(String(bill.get("recipe_id", "")), {}) as Dictionary
	var req: Dictionary = rec.get("ingredients", {}) as Dictionary
	var deliv: Dictionary = bill.get("delivered", {}) as Dictionary
	var missing: Dictionary = {}
	for mat_key: String in req.keys():
		var need: int = int(req[mat_key]) - int(deliv.get(mat_key, 0))
		if need > 0:
			missing[mat_key] = need
	return missing


static func deliver_ingredient(bill: Dictionary, item_type: String, amount: int) -> int:
	if amount <= 0 or bill.is_empty():
		return 0
	var missing: Dictionary = get_missing_ingredients(bill)
	var need: int = int(missing.get(item_type, 0))
	if need <= 0:
		return 0
	var used: int = mini(need, amount)
	var deliv: Dictionary = bill.get("delivered", {}) as Dictionary
	deliv[item_type] = int(deliv.get(item_type, 0)) + used
	bill["delivered"] = deliv
	return used


func is_bill_active(bill: Dictionary, sim: WorldSimulation, zones: ZoneManager = null) -> bool:
	if bill.is_empty() or bool(bill.get("paused", false)):
		return false
	var rec: Dictionary = RECIPES.get(String(bill.get("recipe_id", "")), {}) as Dictionary
	if rec.is_empty():
		return false
	var mode: int = int(bill.get("mode", BillMode.MAINTAIN_COUNT))
	match mode:
		BillMode.DO_X_TIMES:
			return int(bill.get("remaining_count", 0)) > 0
		BillMode.MAINTAIN_COUNT:
			if sim == null:
				return false
			var ledger: Dictionary = sim.get_colony_resource_ledger(zones)
			var total: Dictionary = ledger.get("total", {}) as Dictionary
			var out_item: String = String(rec.get("output_item", ""))
			var cur_count: int = int(total.get(out_item, 0))
			return cur_count < int(bill.get("target_count", 0))
		BillMode.DO_FOREVER:
			return true
		_:
			return false


func complete_bill_cycle(bill_id: String) -> Dictionary:
	var b: Dictionary = get_bill(bill_id)
	if b.is_empty():
		return {}
	var rec: Dictionary = RECIPES.get(String(b.get("recipe_id", "")), {}) as Dictionary
	b["delivered"] = {}
	if int(b.get("mode", BillMode.MAINTAIN_COUNT)) == BillMode.DO_X_TIMES:
		var rem: int = int(b.get("remaining_count", 0)) - 1
		b["remaining_count"] = rem
		if rem <= 0:
			remove_bill(bill_id)
	return rec


func to_dict() -> Dictionary:
	var serialized: Array[Dictionary] = []
	for b: Dictionary in bills:
		var tile: Vector2i = b.get("station_tile", Vector2i.ZERO) as Vector2i
		serialized.append({
			"bill_id": String(b.get("bill_id", "")),
			"recipe_id": String(b.get("recipe_id", "")),
			"tile_x": tile.x,
			"tile_y": tile.y,
			"floor_id": int(b.get("floor_id", 0)),
			"mode": int(b.get("mode", BillMode.MAINTAIN_COUNT)),
			"target_count": int(b.get("target_count", 1)),
			"remaining_count": int(b.get("remaining_count", 1)),
			"paused": bool(b.get("paused", false)),
			"delivered": (b.get("delivered", {}) as Dictionary).duplicate(true),
		})
	return {
		"bills": serialized,
		"next_bill_seq": _next_bill_seq,
	}


func from_dict(data: Dictionary) -> void:
	clear()
	_next_bill_seq = int(data.get("next_bill_seq", 1))
	var raw_bills: Array = data.get("bills", []) as Array
	for item in raw_bills:
		var d: Dictionary = item as Dictionary
		if d.is_empty():
			continue
		bills.append({
			"bill_id": String(d.get("bill_id", "")),
			"recipe_id": String(d.get("recipe_id", "")),
			"station_tile": Vector2i(int(d.get("tile_x", 0)), int(d.get("tile_y", 0))),
			"floor_id": int(d.get("floor_id", 0)),
			"mode": int(d.get("mode", BillMode.MAINTAIN_COUNT)),
			"target_count": int(d.get("target_count", 1)),
			"remaining_count": int(d.get("remaining_count", 1)),
			"paused": bool(d.get("paused", false)),
			"delivered": Dictionary(d.get("delivered", {})).duplicate(true),
		})
