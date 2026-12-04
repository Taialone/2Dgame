class_name ColonyEquipment
extends RefCounted
## Equipment catalog for colonist weapon, armor, and utility slots.

const WEAPONS: Dictionary = {
	"": {"id": "", "label": "Unarmed", "kind": "unarmed", "damage": 1, "range_m": 1.8, "melee_range_m": 1.8, "cooldown": 0.85, "melee_cooldown": 0.65, "knockback_mm": 900, "noise_m": 0.0, "uses_ammo": false, "ammo_per_shot": 0},
	"baseball_bat": {"id": "baseball_bat", "label": "Baseball Bat", "kind": "melee", "damage": 1, "range_m": 1.45, "cooldown": 0.50, "knockback_mm": 800, "noise_m": 1.0, "uses_ammo": false, "ammo_per_shot": 0},
	"machete": {"id": "machete", "label": "Machete", "kind": "melee", "damage": 2, "range_m": 1.8, "cooldown": 0.55, "knockback_mm": 1200, "noise_m": 0.0, "uses_ammo": false, "ammo_per_shot": 0},
	"spear": {"id": "spear", "label": "Spear", "kind": "melee", "damage": 2, "range_m": 2.3, "cooldown": 0.65, "knockback_mm": 1800, "noise_m": 0.0, "uses_ammo": false, "ammo_per_shot": 0},
	"bow": {"id": "bow", "label": "Recurve Bow", "kind": "ranged", "damage": 2, "range_m": 9.5, "cooldown": 0.90, "knockback_mm": 0, "noise_m": 2.0, "uses_ammo": false, "ammo_per_shot": 0},
	"pistol": {"id": "pistol", "label": "9mm Pistol", "kind": "ranged", "damage": 3, "range_m": 10.0, "cooldown": 0.65, "knockback_mm": 300, "noise_m": 20.0, "uses_ammo": true, "ammo_per_shot": 1},
	"shotgun": {"id": "shotgun", "label": "Shotgun", "kind": "ranged", "damage": 5, "range_m": 6.5, "cooldown": 1.05, "knockback_mm": 1100, "noise_m": 28.0, "uses_ammo": true, "ammo_per_shot": 1},
	"rifle": {"id": "rifle", "label": "Assault Rifle", "kind": "ranged", "damage": 4, "range_m": 14.0, "cooldown": 0.75, "knockback_mm": 400, "noise_m": 32.0, "uses_ammo": true, "ammo_per_shot": 1},
}

const ARMORS: Dictionary = {
	"": {"id": "", "label": "None", "damage_reduction": 0.0, "injury_chance_mult": 1.0},
	"cloth_vest": {"id": "cloth_vest", "label": "Cloth Vest", "damage_reduction": 0.20, "injury_chance_mult": 0.75},
	"bite_guard": {"id": "bite_guard", "label": "Bite Guard", "damage_reduction": 0.35, "injury_chance_mult": 0.45},
	"tactical_armor": {"id": "tactical_armor", "label": "Tactical Armor", "damage_reduction": 0.55, "injury_chance_mult": 0.20},
}

const UTILITIES: Dictionary = {
	"": {"id": "", "label": "None", "carry_bonus": 0, "work_speed_mult": 1.0, "vision_bonus_m": 0.0},
	"backpack": {"id": "backpack", "label": "Backpack", "carry_bonus": 20, "work_speed_mult": 1.0, "vision_bonus_m": 0.0},
	"toolkit": {"id": "toolkit", "label": "Toolkit", "carry_bonus": 0, "work_speed_mult": 1.35, "vision_bonus_m": 0.0},
	"binoculars": {"id": "binoculars", "label": "Binoculars", "carry_bonus": 0, "work_speed_mult": 1.0, "vision_bonus_m": 8.0},
}


static func get_weapon(id: String) -> Dictionary:
	return WEAPONS.get(id, WEAPONS[""]) as Dictionary


static func get_armor(id: String) -> Dictionary:
	return ARMORS.get(id, ARMORS[""]) as Dictionary


static func get_utility(id: String) -> Dictionary:
	return UTILITIES.get(id, UTILITIES[""]) as Dictionary


static func is_valid_for_slot(slot: String, item_id: String) -> bool:
	match slot:
		"weapon":
			return WEAPONS.has(item_id)
		"armor":
			return ARMORS.has(item_id)
		"utility":
			return UTILITIES.has(item_id)
		_:
			return false


static func get_slot_for_item(item_id: String) -> String:
	if item_id == "":
		return ""
	if WEAPONS.has(item_id):
		return "weapon"
	if ARMORS.has(item_id):
		return "armor"
	if UTILITIES.has(item_id):
		return "utility"
	return ""
