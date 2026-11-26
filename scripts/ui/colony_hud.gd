class_name ColonyHud
extends RefCounted
## Bộ vẽ & xử lý click giao diện Quản lý Căn cứ kiểu RimWorld (Mốc 4 -> Mốc 7):
## - Cạnh trên: Thanh Colonist Bar (avatar/trạng thái từng ColonistPawn, click để chọn/nhảy camera).
## - Góc trái: Kho dự trữ chung của căn cứ (Colony Resource Ledger: Gỗ, Sắt vụn, Thức ăn, Thuốc).
## - Góc dưới: Thanh Architect (Orders / Zones / Structure / Furniture) có thể bấm chuột chọn công cụ.

const Leadership = preload("res://src/colony/pawn/colony_leadership.gd")
const Equipment = preload("res://src/colony/combat/colony_equipment.gd")
const Tactics = preload("res://src/colony/combat/colony_tactics.gd")
const Exploration = preload("res://src/colony/director/colony_exploration.gd")
const Templates = preload("res://src/colony/building/building_templates.gd")

enum ArchitectCategory {
	NONE = 0,
	ORDERS = 1,
	ZONES = 2,
	STRUCTURE = 3,
	FURNITURE = 4,
}

const CATEGORIES: Array[Dictionary] = [
	{"id": ArchitectCategory.ORDERS, "label": "Orders [C]"},
	{"id": ArchitectCategory.ZONES, "label": "Zones [P]"},
	{"id": ArchitectCategory.STRUCTURE, "label": "Build [B]"},
	{"id": ArchitectCategory.FURNITURE, "label": "Furniture"},
]

const TOOLS_BY_CATEGORY: Dictionary = {
	ArchitectCategory.ORDERS: [
		{"id": "chop_tree", "label": "Chop Trees [C]"},
		{"id": "deconstruct", "label": "Deconstruct [Del]"},
		{"id": "scavenge_building", "label": "Scavenge Bldg"},
		{"id": "adapt_building", "label": "Adapt Bldg"},
		{"id": "barricade_door", "label": "Barricade (2W)"},
		{"id": "clear_area", "label": "Clear Area"},
		{"id": "scout_recon", "label": "Scout Recon [O]"},
		{"id": "cancel", "label": "Cancel"},
	],
	ArchitectCategory.ZONES: [
		{"id": "zone_stockpile", "label": "Stockpile [P]"},
		{"id": "zone_growing", "label": "Growing Zone"},
		{"id": "zone_forestry", "label": "Logging Zone"},
		{"id": "zone_home", "label": "Home Zone [J]"},
		{"id": "zone_clear", "label": "Clear Zone"},
	],
	ArchitectCategory.STRUCTURE: [
		{"id": "tpl_cap4_small", "label": "Small House 4x4"},
		{"id": "tpl_storage_shed", "label": "Storage 4x3"},
		{"id": "tpl_workshop", "label": "Workshop 5x4"},
		{"id": "tpl_vn_family_house", "label": "VN House 5x5"},
		{"id": "tpl_watchpost", "label": "Watchpost 3x3"},
		{"id": "tpl_gatehouse", "label": "Gatehouse 5x1"},
	],
	ArchitectCategory.FURNITURE: [
		{"id": "bp_bed", "label": "Bed (8W)"},
		{"id": "bp_workbench", "label": "Workbench (10W/5S)"},
		{"id": "bp_storage_crate", "label": "Storage Crate (6W)"},
		{"id": "bp_sandbag", "label": "Sandbag (3S)"},
		{"id": "bp_spike_trap", "label": "Spike Trap (4W/2S)"},
		{"id": "bp_lamp", "label": "Lamp (3S)"},
		{"id": "bp_generator", "label": "Generator (8W/8S)"},
		{"id": "bp_fridge", "label": "Fridge (4W/6S)"},
	],
}

const WORK_COLUMNS: Array[Dictionary] = [
	{"id": "doctor", "label": "Doctor"},
	{"id": "construct", "label": "Construct"},
	{"id": "cook", "label": "Cook"},
	{"id": "craft", "label": "Craft"},
	{"id": "chop", "label": "Chop"},
	{"id": "plant", "label": "Plant"},
	{"id": "haul", "label": "Haul"},
	{"id": "clean", "label": "Clean"},
]

const VARIANT_SWATCHES: Array[Color] = [
	Color("9e8658"),
	Color("3a6c94"),
	Color("a45634"),
	Color("90343a"),
	Color("4c8052"),
	Color("3e8084"),
]

var active_category: int = ArchitectCategory.NONE
var selected_tool_id: String = ""
var show_work_tab: bool = false
var show_factions_tab: bool = false
var show_tech_tab: bool = false
var _button_rects: Array[Dictionary] = []
var _colonist_rects: Array[Dictionary] = []
var _work_panel_rect := Rect2()
var _factions_panel_rect := Rect2()
var _tech_panel_rect := Rect2()
var _inspect_panel_rect := Rect2()
var _join_card_rect := Rect2()
var active_station_tile: Vector2i = Vector2i(2147483647, 2147483647)
var active_station_floor: int = 0
var active_station_id: String = ""
var _bills_panel_rect := Rect2()


func open_station_bills(tile: Vector2i, floor_id: int, station_id: String) -> void:
	active_station_tile = tile
	active_station_floor = floor_id
	active_station_id = station_id


func close_station_bills() -> void:
	active_station_tile = Vector2i(2147483647, 2147483647)
	active_station_id = ""
	_bills_panel_rect = Rect2()


func has_station_bills_open() -> bool:
	return active_station_id != "" and active_station_tile.x != 2147483647


func is_pointer_over_ui(point: Vector2, viewport_size: Vector2) -> bool:
	if Rect2(16, 10, 624, 40).has_point(point) or Rect2(16, 54, 610, 148).has_point(point) or Rect2(16, 208, 260, 290).has_point(point):
		return true
	if _inspect_panel_rect.has_point(point) or _join_card_rect.has_point(point):
		return true
	if Rect2(16.0, viewport_size.y - 62.0, maxf(0.0, viewport_size.x - 32.0), 44.0).has_point(point):
		return true
	if show_work_tab and _work_panel_rect.has_point(point):
		return true
	if show_factions_tab and _factions_panel_rect.has_point(point):
		return true
	if show_tech_tab and _tech_panel_rect.has_point(point):
		return true
	if has_station_bills_open() and _bills_panel_rect.has_point(point):
		return true
	for entry in _button_rects + _colonist_rects:
		if (entry["rect"] as Rect2).has_point(point):
			return true
	return false


func draw_colonist_bar(
	canvas: CanvasItem,
	font: Font,
	viewport_size: Vector2,
	colonists: Array[ColonistPawn],
	sim_time_scale: float,
	is_tactical_paused: bool,
	avatar_textures: Dictionary = {}
) -> void:
	if canvas == null or font == null:
		return
	_colonist_rects.clear()
	var left_safe_x := 650.0 if viewport_size.x >= 980.0 else 16.0
	var avail_w := maxf(240.0, viewport_size.x - 16.0 - left_safe_x)
	var gap := 6.0
	var count := maxi(1, colonists.size())
	var default_w := 128.0 if colonists.size() > 1 else 118.0
	var card_w := clampf(floor((avail_w - float(count - 1) * gap) / float(count)), 88.0, default_w)
	var card_h := 48.0
	var total_w := float(colonists.size()) * card_w + float(maxi(0, colonists.size() - 1)) * gap
	var start_x := left_safe_x + maxf(0.0, (avail_w - total_w) * 0.5)
	var top_y := 10.0

	for i in colonists.size():
		var pawn := colonists[i]
		var rect := Rect2(start_x + float(i) * (card_w + gap), top_y, card_w, card_h)
		var bg := Color(0.08, 0.13, 0.15, 0.92) if pawn.is_selected else Color(0.04, 0.06, 0.07, 0.86)
		var border := Color("ffd34d") if pawn.is_leader else (Color("f5d27a") if pawn.is_selected else (Color("e05a47") if pawn.is_drafted else Color(0.55, 0.62, 0.60, 0.55)))
		var border_w := (2.5 if pawn.is_selected else 2.0) if pawn.is_leader else (1.5 if pawn.is_selected else 1.0)
		canvas.draw_rect(rect, bg)
		canvas.draw_rect(rect, border, false, border_w)

		var swatch := VARIANT_SWATCHES[absi(pawn.palette_variant) % VARIANT_SWATCHES.size()]
		var avatar_box := Rect2(rect.position + Vector2(5, 6), Vector2(28, 36))
		canvas.draw_rect(avatar_box, Color(0.11, 0.15, 0.17, 0.95))
		canvas.draw_rect(avatar_box, swatch, false, 1.0)
		if pawn.is_leader:
			var cx := avatar_box.position.x + 6.0
			var cy := rect.position.y + 4.0
			var crown := PackedVector2Array([
				Vector2(cx, cy),
				Vector2(cx, cy - 5.0),
				Vector2(cx + 4.0, cy - 2.0),
				Vector2(cx + 8.0, cy - 6.0),
				Vector2(cx + 12.0, cy - 2.0),
				Vector2(cx + 16.0, cy - 5.0),
				Vector2(cx + 16.0, cy),
			])
			canvas.draw_colored_polygon(crown, Color("ffd34d"))
		elif pawn.in_command_aura:
			canvas.draw_circle(rect.position + Vector2(card_w - 7.0, 7.0), 3.0, Color("ffd34d"))
		var v_key := "player_v%d_front_idle.png" % (absi(pawn.palette_variant) % VARIANT_SWATCHES.size())
		var atex := avatar_textures.get(v_key, avatar_textures.get("player_front_idle.png", null)) as Texture2D
		if atex != null:
			canvas.draw_texture_rect_region(atex, avatar_box, Rect2(14.0, 8.0, 36.0, 44.0))

		var tx := rect.position.x + 38.0
		canvas.draw_string(font, Vector2(tx, rect.position.y + 18.0), pawn.display_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("f4f1de"))
		canvas.draw_string(font, Vector2(tx, rect.position.y + 32.0), "%s · %s" % [pawn.role_title.left(5), pawn.get_state_label()], HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("97aaa4"))
		var hp_ratio := clampf(float(pawn.hp) / float(maxi(1, pawn.max_hp)), 0.0, 1.0)
		var bar_w := card_w - 44.0
		canvas.draw_rect(Rect2(tx, rect.position.y + 37.0, bar_w, 3.0), Color(0.14, 0.16, 0.18, 0.9))
		canvas.draw_rect(Rect2(tx, rect.position.y + 37.0, bar_w * hp_ratio, 3.0), Color("8bd48b") if hp_ratio > 0.45 else Color("e05a47"))
		var food_ratio := clampf(pawn.hunger / 100.0, 0.0, 1.0)
		var rest_ratio := clampf(pawn.rest / 100.0, 0.0, 1.0)
		canvas.draw_rect(Rect2(tx, rect.position.y + 42.0, bar_w * 0.48, 2.0), Color(0.14, 0.16, 0.18, 0.9))
		canvas.draw_rect(Rect2(tx, rect.position.y + 42.0, bar_w * 0.48 * food_ratio, 2.0), Color("e6a952"))
		canvas.draw_rect(Rect2(tx + bar_w * 0.52, rect.position.y + 42.0, bar_w * 0.48, 2.0), Color(0.14, 0.16, 0.18, 0.9))
		canvas.draw_rect(Rect2(tx + bar_w * 0.52, rect.position.y + 42.0, bar_w * 0.48 * rest_ratio, 2.0), Color("63e0e8"))
		_colonist_rects.append({"rect": rect, "index": i, "pawn_id": pawn.pawn_id})

	if ("pending_wanderers" in canvas) and not (canvas.pending_wanderers as Array).is_empty():
		var w_list: Array = canvas.pending_wanderers as Array
		var w_first: ColonistPawn = w_list[0] as ColonistPawn
		var w_x: float = start_x + float(colonists.size()) * (card_w + gap)
		var w_rect := Rect2(w_x, top_y, card_w, card_h)
		canvas.draw_rect(w_rect, Color(0.22, 0.16, 0.04, 0.92))
		canvas.draw_rect(w_rect, Color("ffdd66"), false, 1.2)
		canvas.draw_string(font, Vector2(w_x + 8.0, top_y + 20.0), "+ %s" % w_first.display_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("ffdd66"))
		var can_rec := Leadership.can_recruit(colonists)
		var badge_txt := "[Cap full]"
		if can_rec:
			var req: Dictionary = w_first.recruit_requirement
			if req.is_empty():
				badge_txt = "[Persuade]"
			else:
				badge_txt = "[%dR + %d %s]" % [int(req.get("renown", 0)), int(req.get("item_count", 0)), String(req.get("item_type", "food"))]
		canvas.draw_string(font, Vector2(w_x + 8.0, top_y + 36.0), badge_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("e0dfca") if can_rec else Color("97aaa4"))
		_colonist_rects.append({"rect": w_rect, "is_wanderer": true, "pawn": w_first})

	var speed_label := "PAUSED [Space]" if is_tactical_paused else "SPEED %.0fx [1/2/3]" % sim_time_scale
	var cmd_lbl := Leadership.get_command_label(colonists)
	if cmd_lbl != "":
		speed_label += " · " + cmd_lbl
	if ("commander_mode" in canvas) and bool(canvas.commander_mode):
		var ctrl_p: ColonistPawn = canvas.get_direct_controlled_pawn() if canvas.has_method("get_direct_controlled_pawn") else null
		var lname := ctrl_p.display_name if ctrl_p != null else "Leader"
		speed_label += " · DIRECT: %s (WASD/LMB/E · ] Switch · L: RTS)" % lname
	var speed_col := Color("e05a47") if is_tactical_paused else Color("8bd48b")
	canvas.draw_string(font, Vector2(start_x + maxf(0.0, total_w * 0.5 - 56.0), top_y + card_h + 18.0), speed_label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, speed_col)


func _draw_resource_icon(canvas: CanvasItem, kind: String, pos: Vector2) -> void:
	match kind:
		"wood":
			canvas.draw_rect(Rect2(pos + Vector2(1, 3), Vector2(10, 5)), Color("9e6b3b"))
			canvas.draw_rect(Rect2(pos + Vector2(1, 3), Vector2(3, 5)), Color("d8a962"))
		"scrap":
			canvas.draw_circle(pos + Vector2(6, 5.5), 4.5, Color("9bb6c9"))
			canvas.draw_circle(pos + Vector2(6, 5.5), 1.8, Color("192329"))
		"food":
			canvas.draw_circle(pos + Vector2(6, 6), 4.2, Color("7cc966"))
			canvas.draw_rect(Rect2(pos + Vector2(5, 1), Vector2(2, 3)), Color("5c8d45"))
		"components":
			canvas.draw_rect(Rect2(pos + Vector2(2, 2), Vector2(8, 8)), Color("3898a8"))
			canvas.draw_rect(Rect2(pos + Vector2(4, 4), Vector2(4, 4)), Color("8ff0ff"))
		"fuel":
			canvas.draw_rect(Rect2(pos + Vector2(2, 2), Vector2(8, 8)), Color("d96b30"))
			canvas.draw_rect(Rect2(pos + Vector2(3, 1), Vector2(3, 2)), Color("f5b963"))
		"medkit":
			canvas.draw_rect(Rect2(pos + Vector2(1, 2), Vector2(10, 8)), Color("e8edf0"))
			canvas.draw_rect(Rect2(pos + Vector2(5, 3), Vector2(2, 6)), Color("d94545"))
			canvas.draw_rect(Rect2(pos + Vector2(3, 5), Vector2(6, 2)), Color("d94545"))
		"ammo":
			canvas.draw_rect(Rect2(pos + Vector2(2, 2), Vector2(3, 8)), Color("d9a632"))
			canvas.draw_rect(Rect2(pos + Vector2(7, 2), Vector2(3, 8)), Color("d9a632"))
		"cloth":
			canvas.draw_rect(Rect2(pos + Vector2(2, 2), Vector2(8, 8)), Color("b896d4"))
			canvas.draw_line(pos + Vector2(2, 6), pos + Vector2(10, 6), Color("e5d4f5"), 1.0)
		_:
			canvas.draw_rect(Rect2(pos + Vector2(2, 2), Vector2(8, 8)), Color("ffe066"))


func draw_resource_ledger(
	canvas: CanvasItem,
	font: Font,
	ledger: Dictionary,
	pending_jobs: int,
	power_mgr: PowerResearchManager = null
) -> void:
	if canvas == null or font == null:
		return
	var stock := ledger.get("stockpile", {}) as Dictionary
	var used_cap := int(ledger.get("used", 0))
	var total_cap := int(ledger.get("capacity", 0))
	var bar_rect := Rect2(16, 10, 624, 40)
	canvas.draw_rect(bar_rect, Color(0.04, 0.06, 0.07, 0.92))
	canvas.draw_rect(bar_rect, Color(0.75, 0.62, 0.34, 0.60), false, 1.2)

	var entries := [
		["wood", "Wood", int(stock.get("wood", 0)), Color("d8a962")],
		["scrap", "Scrap", int(stock.get("scrap", 0)), Color("9bb6c9")],
		["food", "Food", int(stock.get("food", 0)) + int(stock.get("meal", 0)), Color("9ed47b")],
		["components", "Comp", int(stock.get("components", 0)), Color("63e0e8")],
		["fuel", "Fuel", int(stock.get("fuel", 0)), Color("f29d4b")],
		["medkit", "Med", int(stock.get("medkit", 0)), Color("e88484")],
		["ammo", "Ammo", int(stock.get("ammo", 0)), Color("f0c674")],
		["cloth", "Cloth", int(stock.get("cloth", 0)), Color("d4b8e8")],
	]
	var rx := 24.0
	for item: Array in entries:
		_draw_resource_icon(canvas, String(item[0]), Vector2(rx, 15.0))
		var val_str := str(int(item[2]))
		canvas.draw_string(font, Vector2(rx + 15.0, 25.0), val_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, item[3] as Color)
		rx += maxf(54.0, 26.0 + font.get_string_size(val_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x)

	var cap_txt := "Stockpile: %d/%d" % [used_cap, total_cap] if total_cap > 0 else "Paint Stockpile [P] to count loot"
	var pwr_txt := ""
	if power_mgr != null:
		pwr_txt = " · %d/%dW" % [power_mgr.used_power_w, power_mgr.total_power_w] if power_mgr.grid_powered else " · NO PWR"
	var sub_txt := "%s%s · Jobs: %d" % [cap_txt, pwr_txt, pending_jobs]
	canvas.draw_string(font, Vector2(24.0, 43.0), sub_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("97aaa4") if total_cap > 0 else Color("e6a952"))
	var map_cnt := int(stock.get("area_map", 0))
	if map_cnt > 0:
		var use_map_r := Rect2(548.0, 31.0, 82.0, 16.0)
		canvas.draw_rect(use_map_r, Color(0.22, 0.24, 0.10, 0.95))
		canvas.draw_rect(use_map_r, Color("ffe066"), false, 1.0)
		canvas.draw_string(font, use_map_r.position + Vector2(6.0, 12.0), "Map x%d [M]" % map_cnt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("ffe066"))
		_button_rects.append({"kind": "use_area_map", "rect": use_map_r})


func draw_colonist_needs(
	canvas: CanvasItem,
	font: Font,
	viewport_size: Vector2,
	selected_pawn: ColonistPawn,
	time_label: String,
	colony_wealth: float,
	raid_alert_timer: float
) -> void:
	if canvas == null or font == null:
		return
	if raid_alert_timer > 0.0:
		var pulse := 0.72 + 0.25 * sin(raid_alert_timer * 8.0)
		var pill := Rect2(viewport_size.x - 376.0, 88.0, 360.0, 28.0)
		canvas.draw_rect(pill, Color(0.32, 0.07, 0.06, 0.92 * pulse))
		canvas.draw_rect(pill, Color("e05a47"), false, 1.5)
		canvas.draw_string(font, pill.position + Vector2(10.0, 19.0), "ZOMBIE RAID INCOMING! [R/F] Draft Defenders", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("f5d27a"))

	if selected_pawn == null:
		return
	var extra_rows: int = 4 + (1 if not selected_pawn.injuries.is_empty() else 0) + (1 if not selected_pawn.traits.is_empty() else 0) + mini(3, selected_pawn.mood_reasons.size())
	var extra_h: float = float(extra_rows) * 16.0 + (4.0 if extra_rows > 0 else 0.0)
	var panel := Rect2(16, 208, 260, 122.0 + extra_h)
	canvas.draw_rect(panel, Color(0.04, 0.06, 0.07, 0.88))
	canvas.draw_rect(panel, Color(0.85, 0.68, 0.38, 0.50), false, 1.0)
	canvas.draw_string(font, Vector2(28, 227), "NEEDS: %s (%s)" % [selected_pawn.display_name, selected_pawn.role_title], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("f5d27a"))
	canvas.draw_string(font, Vector2(28, 243), "%s · Wealth %.0f" % [time_label, colony_wealth], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("97aaa4"))

	var bars := [
		["Health", float(selected_pawn.hp) / float(maxi(1, selected_pawn.max_hp)), "%d/%d" % [selected_pawn.hp, selected_pawn.max_hp], Color("8bd48b") if selected_pawn.hp > 45 else Color("e05a47")],
		["Food", selected_pawn.hunger / 100.0, "%.0f%%" % selected_pawn.hunger, Color("e6a952")],
		["Rest", selected_pawn.rest / 100.0, "%.0f%%" % selected_pawn.rest, Color("63e0e8")],
		["Mood", selected_pawn.morale / 100.0, "%.0f%%" % selected_pawn.morale, Color("d49ef0")],
	]
	for idx in bars.size():
		var b: Array = bars[idx]
		var y := 260.0 + float(idx) * 18.0
		var ratio := clampf(float(b[1]), 0.0, 1.0)
		var col := b[3] as Color
		canvas.draw_string(font, Vector2(28, y), String(b[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("e0dfca"))
		canvas.draw_rect(Rect2(84.0, y - 9.0, 126.0, 8.0), Color(0.12, 0.16, 0.18, 0.95))
		canvas.draw_rect(Rect2(84.0, y - 9.0, 126.0 * ratio, 8.0), col)
		canvas.draw_string(font, Vector2(216.0, y), String(b[2]), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, col)
	var info_y: float = 332.0
	var extra_cap := Leadership.get_colony_carry_bonus(canvas.colonists) if ("colonists" in canvas) else 0
	var carry_cap := selected_pawn.get_carry_capacity(extra_cap)
	var carry_str: String = "Carrying: %s (%d/%d)" % [selected_pawn.carrying_item_id.capitalize(), selected_pawn.carrying_count, carry_cap] if selected_pawn.carrying_item_id != "" else "Empty hands (0/%d)" % carry_cap
	var carry_col: Color = Color("d8a962") if selected_pawn.carrying_item_id != "" else Color("97aaa4")
	canvas.draw_string(font, Vector2(28, info_y), carry_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, carry_col)
	info_y += 16.0
	var bag_sum: String = selected_pawn.get_inventory_summary()
	var bag_txt := "Bag: %s (100/type)" % bag_sum if bag_sum != "" else "Bag: Empty (100/type)"
	canvas.draw_string(font, Vector2(28, info_y), bag_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("8bd48b") if bag_sum != "" else Color("768684"))
	info_y += 16.0
	var loy_txt := "Leader · Loyalty 100%" if selected_pawn.is_leader else ("STRIKE · Loyalty %.0f%%" % selected_pawn.loyalty if selected_pawn.is_on_strike else "Loyalty: %.0f%%" % selected_pawn.loyalty)
	var loy_col := Color("ffd34d") if selected_pawn.is_leader else (Color("e05a47") if selected_pawn.is_on_strike else Color("8bd48b"))
	canvas.draw_string(font, Vector2(28, info_y), loy_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, loy_col)
	info_y += 16.0
	var w_lbl := String(Equipment.get_weapon(String(selected_pawn.equipment.get("weapon", ""))).get("label", "Unarmed"))
	var a_lbl := String(Equipment.get_armor(String(selected_pawn.equipment.get("armor", ""))).get("label", "None"))
	var u_lbl := String(Equipment.get_utility(String(selected_pawn.equipment.get("utility", ""))).get("label", "None"))
	var eq_txt := "Eq: %s/%s/%s" % [w_lbl.left(7), a_lbl.left(6), u_lbl.left(6)]
	if selected_pawn.is_drafted:
		eq_txt += " · %s" % Tactics.STANCE_LABELS[clampi(selected_pawn.combat_stance, 0, 2)]
	canvas.draw_string(font, Vector2(28, info_y), eq_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("9bb6c9"))
	info_y += 16.0
	if not selected_pawn.injuries.is_empty():
		var inj: Dictionary = selected_pawn.injuries[0]
		var inj_status: String = "Treated" if bool(inj.get("treated", false)) else "Untreated"
		var inj_col: Color = Color("8bd48b") if bool(inj.get("treated", false)) else Color("e05a47")
		canvas.draw_string(font, Vector2(28, info_y), "%s · %s (%.1fd)" % [String(inj.get("label", "Injury")), inj_status, float(inj.get("remaining_days", 0.0))], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, inj_col)
		info_y += 16.0
	if not selected_pawn.traits.is_empty():
		var t_names: PackedStringArray = []
		for tid: String in selected_pawn.traits:
			t_names.append(ColonyPsychology.get_trait_label(tid))
		canvas.draw_string(font, Vector2(28, info_y), "Traits: %s" % ", ".join(t_names), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("63e0e8"))
		info_y += 16.0
	for r_idx in range(mini(3, selected_pawn.mood_reasons.size())):
		var mr: Dictionary = selected_pawn.mood_reasons[r_idx]
		var d_val: float = float(mr.get("delta", 0.0))
		var r_col: Color = Color("8bd48b") if d_val >= 0.0 else Color("e08568")
		var sign_str: String = "+" if d_val >= 0.0 else ""
		canvas.draw_string(font, Vector2(28, info_y), "%s%.0f %s" % [sign_str, d_val, String(mr.get("label", ""))], HORIZONTAL_ALIGNMENT_LEFT, -1, 10, r_col)
		info_y += 16.0


func draw_architect_bar(
	canvas: CanvasItem,
	font: Font,
	viewport_size: Vector2,
	colonists: Array[ColonistPawn] = [],
	colony_alert: bool = false,
	commander_active: bool = false
) -> void:
	if canvas == null or font == null:
		return
	_button_rects.clear()
	var bar_y := viewport_size.y - 102.0
	var x := 16.0
	var cat_w := 102.0
	var btn_h := 28.0
	var gap := 6.0

	for cat in CATEGORIES:
		var cid := int(cat["id"])
		var rect := Rect2(x, bar_y, cat_w, btn_h)
		var is_open := active_category == cid
		canvas.draw_rect(rect, Color(0.12, 0.19, 0.22, 0.94) if is_open else Color(0.05, 0.08, 0.09, 0.90))
		canvas.draw_rect(rect, Color("f5d27a") if is_open else Color(0.55, 0.65, 0.62, 0.55), false, 1.2)
		canvas.draw_string(font, rect.position + Vector2(10, 19), String(cat["label"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("f4f1de"))
		_button_rects.append({"rect": rect, "kind": "category", "id": cid})
		x += cat_w + gap

	var work_rect := Rect2(x, bar_y, 98.0, btn_h)
	canvas.draw_rect(work_rect, Color(0.16, 0.22, 0.28, 0.95) if show_work_tab else Color(0.05, 0.08, 0.09, 0.90))
	canvas.draw_rect(work_rect, Color("63e0e8") if show_work_tab else Color(0.55, 0.65, 0.62, 0.55), false, 1.2)
	canvas.draw_string(font, work_rect.position + Vector2(10, 19), "Work [Tab]", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("f4f1de"))
	_button_rects.append({"rect": work_rect, "kind": "work_tab_toggle"})
	x += 98.0 + gap

	var any_drafted := false
	for cp: ColonistPawn in colonists:
		if cp != null and cp.is_selected and cp.is_drafted:
			any_drafted = true
			break
	var draft_rect := Rect2(x, bar_y, 96.0, btn_h)
	canvas.draw_rect(draft_rect, Color(0.42, 0.12, 0.10, 0.95) if any_drafted else Color(0.05, 0.08, 0.09, 0.90))
	canvas.draw_rect(draft_rect, Color("e05a47") if any_drafted else Color(0.55, 0.65, 0.62, 0.55), false, 1.2)
	canvas.draw_string(font, draft_rect.position + Vector2(10, 19), "DRAFTED" if any_drafted else "Draft [R]", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("f5d27a") if any_drafted else Color("f4f1de"))
	_button_rects.append({"rect": draft_rect, "kind": "draft_toggle"})
	x += 96.0 + gap

	var gps_rect := Rect2(x, bar_y, 82.0, btn_h)
	canvas.draw_rect(gps_rect, Color(0.06, 0.12, 0.14, 0.92))
	canvas.draw_rect(gps_rect, Color("8bd48b"), false, 1.2)
	canvas.draw_string(font, gps_rect.position + Vector2(10, 19), "GPS [T]", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("8bd48b"))
	_button_rects.append({"rect": gps_rect, "kind": "teleport_open"})
	x += 82.0 + gap

	var alert_rect := Rect2(x, bar_y, 102.0, btn_h)
	canvas.draw_rect(alert_rect, Color(0.42, 0.10, 0.08, 0.95) if colony_alert else Color(0.06, 0.09, 0.10, 0.92))
	canvas.draw_rect(alert_rect, Color("e05a47") if colony_alert else Color(0.55, 0.65, 0.62, 0.55), false, 1.2)
	canvas.draw_string(font, alert_rect.position + Vector2(10, 19), "ALERT: ON" if colony_alert else "Alert: Off", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("f5d27a") if colony_alert else Color("e0dfca"))
	_button_rects.append({"rect": alert_rect, "kind": "alert_toggle"})
	x += 102.0 + gap

	var fac_rect := Rect2(x, bar_y, 92.0, btn_h)
	canvas.draw_rect(fac_rect, Color(0.16, 0.22, 0.28, 0.95) if show_factions_tab else Color(0.06, 0.09, 0.10, 0.92))
	canvas.draw_rect(fac_rect, Color("f5d27a") if show_factions_tab else Color(0.55, 0.65, 0.62, 0.55), false, 1.2)
	canvas.draw_string(font, fac_rect.position + Vector2(10, 19), "Factions", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("f4f1de"))
	_button_rects.append({"rect": fac_rect, "kind": "factions_toggle"})
	x += 92.0 + gap

	var cmd_rect := Rect2(x, bar_y, 114.0, btn_h)
	canvas.draw_rect(cmd_rect, Color(0.28, 0.22, 0.06, 0.95) if commander_active else Color(0.06, 0.09, 0.10, 0.92))
	canvas.draw_rect(cmd_rect, Color("ffd34d") if commander_active else Color(0.55, 0.65, 0.62, 0.55), false, 1.2)
	canvas.draw_string(font, cmd_rect.position + Vector2(10, 19), "RTS Mode [L]" if commander_active else "Direct [L]", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("ffd34d") if commander_active else Color("f4f1de"))
	_button_rects.append({"rect": cmd_rect, "kind": "commander_toggle"})
	x += 114.0 + gap

	var tech_rect := Rect2(x, bar_y, 78.0, btn_h)
	canvas.draw_rect(tech_rect, Color(0.16, 0.22, 0.28, 0.95) if show_tech_tab else Color(0.06, 0.09, 0.10, 0.92))
	canvas.draw_rect(tech_rect, Color("63e0e8") if show_tech_tab else Color(0.55, 0.65, 0.62, 0.55), false, 1.2)
	canvas.draw_string(font, tech_rect.position + Vector2(10, 19), "Tech", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("f4f1de"))
	_button_rects.append({"rect": tech_rect, "kind": "tech_toggle"})
	x += 78.0 + gap

	var save_rect := Rect2(x, bar_y, 58.0, btn_h)
	canvas.draw_rect(save_rect, Color(0.06, 0.12, 0.10, 0.92))
	canvas.draw_rect(save_rect, Color("8bd48b"), false, 1.2)
	canvas.draw_string(font, save_rect.position + Vector2(10, 19), "Save", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("8bd48b"))
	_button_rects.append({"rect": save_rect, "kind": "save_game"})
	x += 58.0 + gap

	var load_rect := Rect2(x, bar_y, 58.0, btn_h)
	canvas.draw_rect(load_rect, Color(0.06, 0.10, 0.14, 0.92))
	canvas.draw_rect(load_rect, Color("63e0e8"), false, 1.2)
	canvas.draw_string(font, load_rect.position + Vector2(10, 19), "Load", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("63e0e8"))
	_button_rects.append({"rect": load_rect, "kind": "load_game"})

	if any_drafted:
		var tac_y := bar_y - (68.0 if active_category != ArchitectCategory.NONE else 34.0)
		var tac_x := 16.0
		var sel_stance := 1
		for cp2: ColonistPawn in colonists:
			if cp2 != null and cp2.is_selected:
				sel_stance = clampi(cp2.combat_stance, 0, 2)
				break
		var cur_form := int(canvas.active_formation) if ("active_formation" in canvas) else 0
		var tac_btns: Array = [
			["cycle_stance", "Stance [N]: %s" % Tactics.STANCE_LABELS[sel_stance], 162.0],
			["cycle_formation", "Form [K]: %s" % Tactics.FORMATION_LABELS[clampi(cur_form, 0, 2)], 136.0],
			["order_attack_move", "Atk-Move [Z]", 106.0],
			["order_patrol", "Patrol [Y]", 88.0],
			["order_hold", "Hold [G]", 80.0],
		]
		for tb: Array in tac_btns:
			var t_rect := Rect2(tac_x, tac_y, float(tb[2]), btn_h)
			canvas.draw_rect(t_rect, Color(0.16, 0.11, 0.08, 0.92))
			canvas.draw_rect(t_rect, Color("e6a952"), false, 1.0)
			canvas.draw_string(font, t_rect.position + Vector2(8, 19), String(tb[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("f5d27a"))
			_button_rects.append({"rect": t_rect, "kind": String(tb[0])})
			tac_x += float(tb[2]) + gap

	if active_category != ArchitectCategory.NONE and TOOLS_BY_CATEGORY.has(active_category):
		var tools: Array = TOOLS_BY_CATEGORY[active_category]
		var tx := 16.0
		var ty := bar_y - 34.0
		for tool_def in tools:
			var tid := String((tool_def as Dictionary)["id"])
			var label := String((tool_def as Dictionary)["label"])
			var tw := maxf(136.0, font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 20.0)
			var trect := Rect2(tx, ty, tw, btn_h)
			var active := selected_tool_id == tid
			canvas.draw_rect(trect, Color(0.16, 0.26, 0.20, 0.95) if active else Color(0.05, 0.08, 0.09, 0.90))
			canvas.draw_rect(trect, Color("63e0e8") if active else Color(0.50, 0.60, 0.58, 0.50), false, 1.2)
			canvas.draw_string(font, trect.position + Vector2(8, 19), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("f4f1de"))
			_button_rects.append({"rect": trect, "kind": "tool", "id": tid})
			tx += tw + gap
		if selected_tool_id != "":
			var esc_rect := Rect2(tx, ty, 124.0, btn_h)
			canvas.draw_rect(esc_rect, Color(0.28, 0.10, 0.10, 0.92))
			canvas.draw_rect(esc_rect, Color("e05a47"), false, 1.0)
			canvas.draw_string(font, esc_rect.position + Vector2(10, 19), "Cancel Tool [Esc]", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("f5d27a"))
			_button_rects.append({"rect": esc_rect, "kind": "cancel_tool"})

	if show_work_tab and not colonists.is_empty():
		_draw_work_tab(canvas, font, bar_y - 42.0, colonists)


func _draw_work_tab(
	canvas: CanvasItem,
	font: Font,
	bottom_y: float,
	colonists: Array[ColonistPawn]
) -> void:
	var name_col_w := 172.0
	var cell_w := 68.0
	var row_h := 26.0
	var hdr_h := 28.0
	var pad := 8.0
	var panel_w := pad * 2.0 + name_col_w + float(WORK_COLUMNS.size()) * cell_w
	var panel_h := pad * 2.0 + hdr_h + float(colonists.size()) * row_h + 18.0
	var panel := Rect2(16.0, bottom_y - panel_h, panel_w, panel_h)
	_work_panel_rect = panel
	canvas.draw_rect(panel, Color(0.04, 0.06, 0.08, 0.94))
	canvas.draw_rect(panel, Color("63e0e8"), false, 1.3)

	var hx := panel.position.x + pad + name_col_w
	var hy := panel.position.y + pad + 18.0
	canvas.draw_string(font, Vector2(panel.position.x + pad, hy), "WORK PRIORITIES (1=High .. 4=Low, -=Off)", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("63e0e8"))
	hy += 14.0
	for c_idx in WORK_COLUMNS.size():
		var col_def := WORK_COLUMNS[c_idx]
		var cx := hx + float(c_idx) * cell_w
		canvas.draw_string(font, Vector2(cx + 6.0, hy), String(col_def["label"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("d8ae62"))

	for r_idx in colonists.size():
		var p := colonists[r_idx]
		var ry := hy + 8.0 + float(r_idx) * row_h
		var sw := VARIANT_SWATCHES[absi(p.palette_variant) % VARIANT_SWATCHES.size()]
		canvas.draw_rect(Rect2(panel.position.x + pad, ry + 4.0, 8.0, row_h - 8.0), sw)
		canvas.draw_string(font, Vector2(panel.position.x + pad + 14.0, ry + 17.0), "%s (%s)" % [p.display_name, p.role_title.left(8)], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("f4f1de"))
		for c_idx in WORK_COLUMNS.size():
			var cat_id := String(WORK_COLUMNS[c_idx]["id"])
			var prio := int(p.work_priorities.get(cat_id, 0))
			var crect := Rect2(hx + float(c_idx) * cell_w + 4.0, ry + 2.0, cell_w - 8.0, row_h - 4.0)
			var pcol := Color("7b8a88")
			if prio == 1:
				pcol = Color("6ee88a")
			elif prio == 2:
				pcol = Color("63e0e8")
			elif prio == 3:
				pcol = Color("e0dfca")
			elif prio <= 0:
				pcol = Color("c45448")
			canvas.draw_rect(crect, Color(0.09, 0.13, 0.15, 0.92))
			canvas.draw_rect(crect, pcol, false, 1.0)
			canvas.draw_string(font, crect.position + Vector2(24.0, 16.0), str(prio) if prio > 0 else "-", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, pcol)
			_button_rects.append({"rect": crect, "kind": "work_cell", "pawn_idx": r_idx, "category": cat_id})


func draw_station_bills(
	canvas: CanvasItem,
	font: Font,
	viewport_size: Vector2,
	bills: ProductionBillManager,
	sim: WorldSimulation,
	zones: ZoneManager
) -> void:
	if canvas == null or font == null or bills == null or not has_station_bills_open():
		return
	var st_bills: Array[Dictionary] = bills.get_bills_at_station(active_station_tile, active_station_floor)
	var recipes: Array[Dictionary] = ProductionBillManager.get_recipes_for_station(active_station_id)
	var panel_w: float = 360.0
	var panel_h: float = 72.0 + float(st_bills.size()) * 26.0 + float(recipes.size()) * 22.0
	var px: float = viewport_size.x - panel_w - 16.0
	var py: float = 124.0
	_bills_panel_rect = Rect2(px, py, panel_w, panel_h)
	canvas.draw_rect(_bills_panel_rect, Color(0.05, 0.07, 0.08, 0.94))
	canvas.draw_rect(_bills_panel_rect, Color("e6c278"), false, 1.5)
	canvas.draw_string(font, Vector2(px + 12.0, py + 22.0), "WORKBENCH BILLS (%d, %d)" % [active_station_tile.x, active_station_tile.y], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("f5d27a"))

	var close_rect := Rect2(px + panel_w - 30.0, py + 6.0, 22.0, 20.0)
	canvas.draw_rect(close_rect, Color(0.28, 0.10, 0.10, 0.95))
	canvas.draw_string(font, close_rect.position + Vector2(6.0, 15.0), "X", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("f5d27a"))
	_button_rects.append({"kind": "bill_close", "rect": close_rect})

	var total_ledger: Dictionary = sim.get_colony_resource_ledger(zones).get("total", {}) as Dictionary if sim != null else {}
	var row_y: float = py + 38.0
	for b: Dictionary in st_bills:
		var bid: String = String(b.get("bill_id", ""))
		var rec: Dictionary = ProductionBillManager.get_recipe(String(b.get("recipe_id", "")))
		var mode: int = int(b.get("mode", ProductionBillManager.BillMode.MAINTAIN_COUNT))
		var mode_lbl: String = String(ProductionBillManager.MODE_LABELS.get(mode, "Maintain"))
		var target_cnt: int = int(b.get("target_count", 1))
		var paused: bool = bool(b.get("paused", false))
		var out_item: String = String(rec.get("output_item", ""))
		var have_cnt: int = int(total_ledger.get(out_item, 0))
		var status_txt: String = "%s · %s %d (%d)" % [String(rec.get("label", "")), mode_lbl, target_cnt, have_cnt]
		if mode == ProductionBillManager.BillMode.DO_X_TIMES:
			status_txt = "%s · Do %dx" % [String(rec.get("label", "")), int(b.get("remaining_count", 0))]
		elif mode == ProductionBillManager.BillMode.DO_FOREVER:
			status_txt = "%s · Forever" % String(rec.get("label", ""))
		var col: Color = Color("869492") if paused else Color("e0dfca")
		canvas.draw_string(font, Vector2(px + 12.0, row_y + 15.0), status_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, col)

		var btn_x: float = px + 196.0
		var dec_r := Rect2(btn_x, row_y, 22.0, 20.0)
		var inc_r := Rect2(btn_x + 25.0, row_y, 22.0, 20.0)
		var mode_r := Rect2(btn_x + 50.0, row_y, 50.0, 20.0)
		var pause_r := Rect2(btn_x + 103.0, row_y, 26.0, 20.0)
		var del_r := Rect2(btn_x + 132.0, row_y, 22.0, 20.0)
		for pair: Array in [[dec_r, "-", Color(0.16, 0.21, 0.23)], [inc_r, "+", Color(0.16, 0.21, 0.23)], [mode_r, mode_lbl, Color(0.18, 0.24, 0.22)], [pause_r, "||" if not paused else ">", Color(0.24, 0.20, 0.14)], [del_r, "X", Color(0.28, 0.12, 0.12)]]:
			var r_box: Rect2 = pair[0] as Rect2
			canvas.draw_rect(r_box, pair[2] as Color)
			canvas.draw_rect(r_box, Color(0.45, 0.56, 0.54, 0.6), false, 1.0)
			canvas.draw_string(font, r_box.position + Vector2(5.0, 14.0), String(pair[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("f5d27a"))
		_button_rects.append({"kind": "bill_dec", "bill_id": bid, "rect": dec_r})
		_button_rects.append({"kind": "bill_inc", "bill_id": bid, "rect": inc_r})
		_button_rects.append({"kind": "bill_mode", "bill_id": bid, "rect": mode_r})
		_button_rects.append({"kind": "bill_pause", "bill_id": bid, "rect": pause_r})
		_button_rects.append({"kind": "bill_del", "bill_id": bid, "rect": del_r})
		row_y += 26.0

	row_y += 4.0
	canvas.draw_string(font, Vector2(px + 12.0, row_y + 10.0), "Add Recipe:", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("8bd48b"))
	row_y += 15.0
	for rec: Dictionary in recipes:
		var rid: String = String(rec.get("id", ""))
		var add_r := Rect2(px + 12.0, row_y, panel_w - 24.0, 19.0)
		canvas.draw_rect(add_r, Color(0.11, 0.16, 0.17, 0.95))
		canvas.draw_rect(add_r, Color("63e0e8"), false, 1.0)
		canvas.draw_string(font, add_r.position + Vector2(8.0, 14.0), "+ %s (Maintain 10)" % String(rec.get("label", "")), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("e0dfca"))
		_button_rects.append({"kind": "bill_add", "recipe_id": rid, "rect": add_r})
		row_y += 22.0


func draw_factions_panel(
	canvas: CanvasItem,
	font: Font,
	viewport_size: Vector2,
	factions_mgr: FactionExpeditionManager,
	exploration: Exploration = null
) -> void:
	if canvas == null or font == null or factions_mgr == null or not show_factions_tab:
		_factions_panel_rect = Rect2()
		return
	var poi_list: Array[Dictionary] = exploration.get_unlooted_pois() if exploration != null else []
	var max_pois: int = mini(3, poi_list.size())
	var panel_w: float = 360.0
	var poi_h: float = (18.0 + float(max_pois) * 24.0) if max_pois > 0 else 0.0
	var panel_h: float = 224.0 + poi_h + float(factions_mgr.active_expeditions.size() + factions_mgr.active_caravans.size()) * 20.0
	var px: float = viewport_size.x - panel_w - 16.0
	var py: float = maxf(96.0, viewport_size.y - panel_h - 116.0)
	_factions_panel_rect = Rect2(px, py, panel_w, panel_h)
	canvas.draw_rect(_factions_panel_rect, Color(0.05, 0.07, 0.09, 0.94))
	canvas.draw_rect(_factions_panel_rect, Color("f5d27a"), false, 1.4)
	canvas.draw_string(font, Vector2(px + 12.0, py + 22.0), "FACTIONS, POIS & CARAVANS", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("f5d27a"))

	var y: float = py + 44.0
	for fid: String in factions_mgr.factions.keys():
		var fac: Dictionary = factions_mgr.factions[fid] as Dictionary
		canvas.draw_string(font, Vector2(px + 12.0, y), "%s · Rep %d" % [String(fac.get("name", fid)), int(fac.get("relation", 0))], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("e0dfca"))
		y += 18.0

	y += 4.0
	var tr1 := Rect2(px + 12.0, y, panel_w - 24.0, 22.0)
	var tr2 := Rect2(px + 12.0, y + 26.0, panel_w - 24.0, 22.0)
	var ex1 := Rect2(px + 12.0, y + 54.0, panel_w - 24.0, 22.0)
	var ex2 := Rect2(px + 12.0, y + 80.0, panel_w - 24.0, 22.0)
	for pair: Array in [
		[tr1, "Trade: 5 Wood -> 2 Medkit (Tram Y Te)", "faction_trade_med"],
		[tr2, "Trade: 5 Scrap -> 4 Meal (Cho Nong San)", "faction_trade_meal"],
		[ex1, "Dispatch: Medical Run (2 Pawns -> 4 Medkit)", "exp_medical_run"],
		[ex2, "Dispatch: Scavenge Depot (1 Pawn -> 12W/10S)", "exp_supply_scavenge"],
	]:
		var r_box: Rect2 = pair[0] as Rect2
		canvas.draw_rect(r_box, Color(0.11, 0.16, 0.18, 0.95))
		canvas.draw_rect(r_box, Color("63e0e8"), false, 1.0)
		canvas.draw_string(font, r_box.position + Vector2(8.0, 15.0), String(pair[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("f4f1de"))
		_button_rects.append({"kind": String(pair[2]), "rect": r_box})

	var ey: float = y + 112.0
	if max_pois > 0:
		canvas.draw_string(font, Vector2(px + 12.0, ey + 10.0), "Discovered POIs (Send Caravan):", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("ffe066"))
		ey += 16.0
		for pi in max_pois:
			var poi: Dictionary = poi_list[pi]
			var role: String = String(poi.get("poi_role", "residential"))
			var tag: String = Exploration.get_poi_short_tag(role)
			var pname: String = String(poi.get("name", tag)).left(20)
			var r_poi := Rect2(px + 12.0, ey, panel_w - 24.0, 21.0)
			canvas.draw_rect(r_poi, Color(0.12, 0.18, 0.14, 0.95))
			canvas.draw_rect(r_poi, Exploration.get_poi_color(role), false, 1.0)
			canvas.draw_string(font, r_poi.position + Vector2(8.0, 14.0), "Caravan: [%s] %s" % [tag, pname], HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("f4f1de"))
			_button_rects.append({"kind": "caravan_poi", "poi_id": String(poi.get("building_id", "")), "rect": r_poi})
			ey += 24.0

	for exp_rec: Dictionary in factions_mgr.active_expeditions:
		canvas.draw_string(font, Vector2(px + 12.0, ey + 8.0), "Active Exp: %s (%.0fs)" % [String(exp_rec.get("mission_id", "")), float(exp_rec.get("remaining_sec", 0.0))], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("8bd48b"))
		ey += 20.0
	for car_rec: Dictionary in factions_mgr.active_caravans:
		canvas.draw_string(font, Vector2(px + 12.0, ey + 8.0), "Caravan: %s (%s)" % [String(car_rec.get("poi_name", "POI")).left(18), String(car_rec.get("phase", ""))], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("63e0e8"))
		ey += 20.0


func draw_tech_panel(
	canvas: CanvasItem,
	font: Font,
	viewport_size: Vector2,
	power_mgr: PowerResearchManager,
	colonists: Array[ColonistPawn]
) -> void:
	if canvas == null or font == null or power_mgr == null or not show_tech_tab:
		_tech_panel_rect = Rect2()
		return
	var leader := Leadership.find_leader(colonists)
	var sp := Leadership.available_skill_points(leader)
	var tech_keys: Array = PowerResearchManager.TECHS.keys()
	var panel_w := 430.0
	var panel_h := 96.0 + float(Leadership.LEADER_SKILLS.size()) * 24.0 + float(tech_keys.size()) * 26.0
	var px := viewport_size.x - panel_w - 16.0
	var py := 118.0
	_tech_panel_rect = Rect2(px, py, panel_w, panel_h)
	canvas.draw_rect(_tech_panel_rect, Color(0.05, 0.07, 0.09, 0.95))
	canvas.draw_rect(_tech_panel_rect, Color("63e0e8"), false, 1.4)
	canvas.draw_string(font, Vector2(px + 12.0, py + 22.0), "LEADER SKILLS (SP: %d) & SPECIALIST TECH" % sp, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("ffd34d"))

	var y := py + 38.0
	for sk_id: String in Leadership.LEADER_SKILLS.keys():
		var sk: Dictionary = Leadership.LEADER_SKILLS[sk_id] as Dictionary
		var owned := leader != null and bool(leader.leader_skills.get(sk_id, false))
		var can_up := Leadership.can_unlock_leader_skill(leader, sk_id)
		var r_sk := Rect2(px + 12.0, y, panel_w - 24.0, 21.0)
		canvas.draw_rect(r_sk, Color(0.14, 0.24, 0.16, 0.95) if owned else (Color(0.16, 0.20, 0.12, 0.95) if can_up else Color(0.09, 0.12, 0.14, 0.95)))
		canvas.draw_rect(r_sk, Color("8bd48b") if owned else (Color("ffd34d") if can_up else Color(0.35, 0.42, 0.44)), false, 1.0)
		var tag := "[OWNED]" if owned else ("[UNLOCK]" if can_up else "[15R/SP]")
		canvas.draw_string(font, r_sk.position + Vector2(8.0, 15.0), "%s · %s %s" % [String(sk["label"]), String(sk["desc"]), tag], HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("f4f1de"))
		_button_rects.append({"kind": "unlock_leader_skill", "skill_id": sk_id, "rect": r_sk})
		y += 24.0

	y += 10.0
	canvas.draw_string(font, Vector2(px + 12.0, y + 10.0), "Specialist Research:", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("63e0e8"))
	y += 18.0
	for tid: String in tech_keys:
		var t_rec: Dictionary = PowerResearchManager.TECHS[tid] as Dictionary
		var unlocked := power_mgr.is_tech_unlocked(tid)
		var is_act := power_mgr.active_research_id == tid
		var chk := power_mgr.can_research_tech(tid, colonists)
		var r_t := Rect2(px + 12.0, y, panel_w - 24.0, 22.0)
		canvas.draw_rect(r_t, Color(0.12, 0.25, 0.16, 0.95) if unlocked else (Color(0.16, 0.24, 0.30, 0.95) if is_act else Color(0.09, 0.12, 0.14, 0.95)))
		canvas.draw_rect(r_t, Color("8bd48b") if unlocked else (Color("63e0e8") if is_act else Color(0.42, 0.52, 0.54)), false, 1.0)
		var st_str := "UNLOCKED" if unlocked else ("ACTIVE %.0f%%" % (power_mgr.get_research_ratio() * 100.0) if is_act else ("READY" if bool(chk.get("ok", false)) else String(chk.get("reason", "Locked"))))
		canvas.draw_string(font, r_t.position + Vector2(8.0, 15.0), "%s · %s" % [String(t_rec["label"]), st_str], HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("f4f1de"))
		_button_rects.append({"kind": "select_research", "tech_id": tid, "rect": r_t})
		y += 26.0


func draw_join_request_notification(
	canvas: CanvasItem,
	font: Font,
	vp: Vector2,
	pending_wanderers: Array,
	colonists: Array
) -> void:
	if canvas == null or font == null or pending_wanderers.is_empty():
		_join_card_rect = Rect2()
		return
	var cand := pending_wanderers[0] as ColonistPawn
	if cand == null:
		_join_card_rect = Rect2()
		return
	var card_w := 312.0
	var card_h := 102.0
	_join_card_rect = Rect2(vp.x - card_w - 16.0, 96.0, card_w, card_h)
	canvas.draw_rect(_join_card_rect, Color(0.05, 0.08, 0.10, 0.94))
	canvas.draw_rect(_join_card_rect, Color("ffd34d"), false, 1.5)
	canvas.draw_string(font, _join_card_rect.position + Vector2(12, 20), "SURVIVOR DISCOVERED · JOIN REQUEST", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("ffd34d"))
	var info := "%s (%s)" % [cand.display_name, cand.role_title]
	canvas.draw_string(font, _join_card_rect.position + Vector2(12, 39), info, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("f4f1de"))
	var req := cand.recruit_requirement
	var req_txt := "Free to join" if req.is_empty() else "Needs %d Renown + %d %s" % [int(req.get("renown", 0)), int(req.get("item_count", 0)), String(req.get("item_type", "food"))]
	var can_rec := Leadership.can_recruit(colonists)
	if not can_rec:
		req_txt = "Command Cap full (earn Renown)"
	canvas.draw_string(font, _join_card_rect.position + Vector2(12, 56), req_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("c7dec5") if can_rec else Color("e05a47"))

	var acc_r := Rect2(_join_card_rect.position + Vector2(12, 68), Vector2(136, 24))
	canvas.draw_rect(acc_r, Color(0.14, 0.28, 0.16, 0.95) if can_rec else Color(0.14, 0.16, 0.18, 0.90))
	canvas.draw_rect(acc_r, Color("8bd48b") if can_rec else Color(0.45, 0.50, 0.52), false, 1.1)
	canvas.draw_string(font, acc_r.position + Vector2(44, 16), "Accept", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("8bd48b") if can_rec else Color("97aaa4"))
	_button_rects.append({"kind": "accept_wanderer_card", "pawn": cand, "rect": acc_r})

	var dec_r := Rect2(_join_card_rect.position + Vector2(162, 68), Vector2(136, 24))
	canvas.draw_rect(dec_r, Color(0.28, 0.10, 0.10, 0.95))
	canvas.draw_rect(dec_r, Color("e05a47"), false, 1.1)
	canvas.draw_string(font, dec_r.position + Vector2(42, 16), "Decline", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("e05a47"))
	_button_rects.append({"kind": "decline_wanderer_card", "pawn": cand, "rect": dec_r})


func handle_click(
	point: Vector2,
	colonists: Array[ColonistPawn] = [],
	scheduler: ColonyJobScheduler = null,
	reverse: bool = false,
	bills: ProductionBillManager = null
) -> Dictionary:
	for cr in _colonist_rects:
		if (cr["rect"] as Rect2).has_point(point):
			if bool(cr.get("is_wanderer", false)):
				return {"handled": true, "tool": selected_tool_id, "accept_wanderer": cr.get("pawn")}
			return {"handled": true, "tool": selected_tool_id, "selected_colonist_index": int(cr["index"])}

	# The Work table is drawn last and must receive clicks before controls behind it.
	for i in range(_button_rects.size() - 1, -1, -1):
		var b := _button_rects[i]
		var rect := b["rect"] as Rect2
		if rect.has_point(point):
			var bkind := String(b["kind"])
			if bkind == "work_tab_toggle":
				show_work_tab = not show_work_tab
				return {"handled": true, "tool": selected_tool_id, "work_tab_toggled": true}
			if bkind == "draft_toggle":
				return {"handled": true, "tool": selected_tool_id, "draft_toggle": true}
			if bkind == "commander_toggle":
				return {"handled": true, "tool": selected_tool_id, "commander_toggle": true}
			if bkind == "cancel_tool":
				selected_tool_id = ""
				return {"handled": true, "tool": ""}
			if bkind == "teleport_open":
				return {"handled": true, "tool": selected_tool_id, "teleport_open": true}
			if bkind == "alert_toggle":
				return {"handled": true, "tool": selected_tool_id, "alert_toggle": true}
			if bkind == "factions_toggle":
				show_factions_tab = not show_factions_tab
				return {"handled": true, "tool": selected_tool_id, "factions_toggled": true}
			if bkind == "tech_toggle":
				show_tech_tab = not show_tech_tab
				return {"handled": true, "tool": selected_tool_id, "tech_toggled": true}
			if bkind == "save_game":
				return {"handled": true, "tool": selected_tool_id, "save_game": true}
			if bkind == "load_game":
				return {"handled": true, "tool": selected_tool_id, "load_game": true}
			if bkind == "unlock_leader_skill":
				return {"handled": true, "tool": selected_tool_id, "unlock_leader_skill": String(b.get("skill_id", ""))}
			if bkind == "select_research":
				return {"handled": true, "tool": selected_tool_id, "select_research": String(b.get("tech_id", ""))}
			if bkind == "accept_wanderer_card":
				return {"handled": true, "tool": selected_tool_id, "accept_wanderer": b.get("pawn")}
			if bkind == "decline_wanderer_card":
				return {"handled": true, "tool": selected_tool_id, "decline_wanderer": b.get("pawn")}
			if bkind == "cycle_stance":
				return {"handled": true, "tool": selected_tool_id, "cycle_stance": true}
			if bkind == "cycle_formation":
				return {"handled": true, "tool": selected_tool_id, "cycle_formation": true}
			if bkind == "order_hold":
				return {"handled": true, "tool": selected_tool_id, "order_hold": true}
			if bkind == "order_attack_move":
				return {"handled": true, "tool": selected_tool_id, "order_attack_move": true}
			if bkind == "order_patrol":
				return {"handled": true, "tool": selected_tool_id, "order_patrol": true}
			if bkind.begins_with("faction_trade_") or bkind.begins_with("exp_"):
				return {"handled": true, "tool": selected_tool_id, "faction_action": bkind}
			if bkind == "use_area_map":
				return {"handled": true, "tool": selected_tool_id, "use_area_map": true}
			if bkind == "caravan_poi":
				return {"handled": true, "tool": selected_tool_id, "caravan_poi": String(b.get("poi_id", ""))}
			if bkind == "bill_close":
				close_station_bills()
				return {"handled": true, "tool": selected_tool_id, "bill_updated": true}
			if bkind == "bill_add" and bills != null and has_station_bills_open():
				var rid: String = String(b.get("recipe_id", ""))
				var def_target: int = 10 if rid == "cook_meal" else 3
				bills.add_bill(rid, active_station_tile, active_station_floor, ProductionBillManager.BillMode.MAINTAIN_COUNT, def_target)
				return {"handled": true, "tool": selected_tool_id, "bill_updated": true}
			if bkind == "bill_inc" and bills != null:
				bills.adjust_bill_target(String(b.get("bill_id", "")), 1)
				return {"handled": true, "tool": selected_tool_id, "bill_updated": true}
			if bkind == "bill_dec" and bills != null:
				bills.adjust_bill_target(String(b.get("bill_id", "")), -1)
				return {"handled": true, "tool": selected_tool_id, "bill_updated": true}
			if bkind == "bill_mode" and bills != null:
				bills.cycle_bill_mode(String(b.get("bill_id", "")))
				return {"handled": true, "tool": selected_tool_id, "bill_updated": true}
			if bkind == "bill_pause" and bills != null:
				bills.toggle_bill_paused(String(b.get("bill_id", "")))
				return {"handled": true, "tool": selected_tool_id, "bill_updated": true}
			if bkind == "bill_del" and bills != null:
				bills.remove_bill(String(b.get("bill_id", "")))
				return {"handled": true, "tool": selected_tool_id, "bill_updated": true}
			if bkind == "work_cell":
				var p_idx := int(b["pawn_idx"])
				var cat := String(b["category"])
				if p_idx >= 0 and p_idx < colonists.size():
					var p := colonists[p_idx]
					var cur := int(p.work_priorities.get(cat, 0))
					var nxt := ((cur + 4) % 5) if reverse else ((cur + 1) % 5)
					p.work_priorities[cat] = nxt
					if nxt == 0 and scheduler != null and p.current_job_id != "":
						var t := scheduler.get_ticket(p.current_job_id)
						if t != null and t.get_work_category() == cat:
							t.release_reservation()
							p.current_job_id = ""
							p.clear_navigation()
					return {"handled": true, "tool": selected_tool_id, "work_updated": true}
			if bkind == "category":
				var cid := int(b["id"])
				if active_category == cid:
					active_category = ArchitectCategory.NONE
					selected_tool_id = ""
				else:
					active_category = cid
				return {"handled": true, "tool": selected_tool_id}
			var tid := String(b["id"])
			selected_tool_id = "" if selected_tool_id == tid else tid
			return {"handled": true, "tool": selected_tool_id}
	return {"handled": false, "tool": selected_tool_id}
