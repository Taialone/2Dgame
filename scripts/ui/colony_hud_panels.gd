class_name ColonyHudPanels
extends RefCounted

const Exploration = preload("res://src/colony/director/colony_exploration.gd")
const Leadership = preload("res://src/colony/pawn/colony_leadership.gd")
## Renders modal/side HUD panels: Work Priorities, Station Bills, Factions, Tech, and Join Offers.


static func _draw_work_tab(hud: ColonyHud, 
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
	var panel_w := pad * 2.0 + name_col_w + float(hud.WORK_COLUMNS.size()) * cell_w
	var panel_h := pad * 2.0 + hdr_h + float(colonists.size()) * row_h + 18.0
	var panel := Rect2(16.0, bottom_y - panel_h, panel_w, panel_h)
	hud._work_panel_rect = panel
	canvas.draw_rect(panel, Color(0.04, 0.06, 0.08, 0.94))
	canvas.draw_rect(panel, Color("63e0e8"), false, 1.3)

	var hx := panel.position.x + pad + name_col_w
	var hy := panel.position.y + pad + 18.0
	canvas.draw_string(font, Vector2(panel.position.x + pad, hy), "WORK PRIORITIES (1=High .. 4=Low, -=Off)", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("63e0e8"))
	hy += 14.0
	for c_idx in hud.WORK_COLUMNS.size():
		var col_def := hud.WORK_COLUMNS[c_idx]
		var cx := hx + float(c_idx) * cell_w
		canvas.draw_string(font, Vector2(cx + 6.0, hy), String(col_def["label"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("d8ae62"))

	for r_idx in colonists.size():
		var p := colonists[r_idx]
		var ry := hy + 8.0 + float(r_idx) * row_h
		var sw := hud.VARIANT_SWATCHES[absi(p.palette_variant) % hud.VARIANT_SWATCHES.size()]
		canvas.draw_rect(Rect2(panel.position.x + pad, ry + 4.0, 8.0, row_h - 8.0), sw)
		canvas.draw_string(font, Vector2(panel.position.x + pad + 14.0, ry + 17.0), "%s (%s)" % [p.display_name, p.role_title.left(8)], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("f4f1de"))
		for c_idx in hud.WORK_COLUMNS.size():
			var cat_id := String(hud.WORK_COLUMNS[c_idx]["id"])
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
			hud._button_rects.append({"rect": crect, "kind": "work_cell", "pawn_idx": r_idx, "category": cat_id})


static func draw_station_bills(hud: ColonyHud, 
	canvas: CanvasItem,
	font: Font,
	viewport_size: Vector2,
	bills: ProductionBillManager,
	sim: WorldSimulation,
	zones: ZoneManager
) -> void:
	if canvas == null or font == null or bills == null or not hud.has_station_bills_open():
		return
	var st_bills: Array[Dictionary] = bills.get_bills_at_station(hud.active_station_tile, hud.active_station_floor)
	var recipes: Array[Dictionary] = ProductionBillManager.get_recipes_for_station(hud.active_station_id)
	var panel_w: float = 360.0
	var panel_h: float = 72.0 + float(st_bills.size()) * 26.0 + float(recipes.size()) * 22.0
	var px: float = viewport_size.x - panel_w - 16.0
	var py: float = 124.0
	hud._bills_panel_rect = Rect2(px, py, panel_w, panel_h)
	canvas.draw_rect(hud._bills_panel_rect, Color(0.05, 0.07, 0.08, 0.94))
	canvas.draw_rect(hud._bills_panel_rect, Color("e6c278"), false, 1.5)
	canvas.draw_string(font, Vector2(px + 12.0, py + 22.0), "WORKBENCH BILLS (%d, %d)" % [hud.active_station_tile.x, hud.active_station_tile.y], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("f5d27a"))

	var close_rect := Rect2(px + panel_w - 30.0, py + 6.0, 22.0, 20.0)
	canvas.draw_rect(close_rect, Color(0.28, 0.10, 0.10, 0.95))
	canvas.draw_string(font, close_rect.position + Vector2(6.0, 15.0), "X", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("f5d27a"))
	hud._button_rects.append({"kind": "bill_close", "rect": close_rect})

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
		hud._button_rects.append({"kind": "bill_dec", "bill_id": bid, "rect": dec_r})
		hud._button_rects.append({"kind": "bill_inc", "bill_id": bid, "rect": inc_r})
		hud._button_rects.append({"kind": "bill_mode", "bill_id": bid, "rect": mode_r})
		hud._button_rects.append({"kind": "bill_pause", "bill_id": bid, "rect": pause_r})
		hud._button_rects.append({"kind": "bill_del", "bill_id": bid, "rect": del_r})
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
		hud._button_rects.append({"kind": "bill_add", "recipe_id": rid, "rect": add_r})
		row_y += 22.0


static func draw_factions_panel(hud: ColonyHud, 
	canvas: CanvasItem,
	font: Font,
	viewport_size: Vector2,
	factions_mgr: FactionExpeditionManager,
	exploration: RefCounted = null
) -> void:
	if canvas == null or font == null or factions_mgr == null or not hud.show_factions_tab:
		hud._factions_panel_rect = Rect2()
		return
	var poi_list: Array[Dictionary] = exploration.get_unlooted_pois() if exploration != null else []
	var max_pois: int = mini(3, poi_list.size())
	var panel_w: float = 360.0
	var poi_h: float = (18.0 + float(max_pois) * 24.0) if max_pois > 0 else 0.0
	var panel_h: float = 224.0 + poi_h + float(factions_mgr.active_expeditions.size() + factions_mgr.active_caravans.size()) * 20.0
	var px: float = viewport_size.x - panel_w - 16.0
	var py: float = maxf(96.0, viewport_size.y - panel_h - 116.0)
	hud._factions_panel_rect = Rect2(px, py, panel_w, panel_h)
	canvas.draw_rect(hud._factions_panel_rect, Color(0.05, 0.07, 0.09, 0.94))
	canvas.draw_rect(hud._factions_panel_rect, Color("f5d27a"), false, 1.4)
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
		hud._button_rects.append({"kind": String(pair[2]), "rect": r_box})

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
			hud._button_rects.append({"kind": "caravan_poi", "poi_id": String(poi.get("building_id", "")), "rect": r_poi})
			ey += 24.0

	for exp_rec: Dictionary in factions_mgr.active_expeditions:
		canvas.draw_string(font, Vector2(px + 12.0, ey + 8.0), "Active Exp: %s (%.0fs)" % [String(exp_rec.get("mission_id", "")), float(exp_rec.get("remaining_sec", 0.0))], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("8bd48b"))
		ey += 20.0
	for car_rec: Dictionary in factions_mgr.active_caravans:
		canvas.draw_string(font, Vector2(px + 12.0, ey + 8.0), "Caravan: %s (%s)" % [String(car_rec.get("poi_name", "POI")).left(18), String(car_rec.get("phase", ""))], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("63e0e8"))
		ey += 20.0


static func draw_tech_panel(hud: ColonyHud, 
	canvas: CanvasItem,
	font: Font,
	viewport_size: Vector2,
	power_mgr: PowerResearchManager,
	colonists: Array[ColonistPawn]
) -> void:
	if canvas == null or font == null or power_mgr == null or not hud.show_tech_tab:
		hud._tech_panel_rect = Rect2()
		return
	var leader := Leadership.find_leader(colonists)
	var sp := Leadership.available_skill_points(leader)
	var tech_keys: Array = PowerResearchManager.TECHS.keys()
	var panel_w := 430.0
	var panel_h := 96.0 + float(Leadership.LEADER_SKILLS.size()) * 24.0 + float(tech_keys.size()) * 26.0
	var px := viewport_size.x - panel_w - 16.0
	var py := 118.0
	hud._tech_panel_rect = Rect2(px, py, panel_w, panel_h)
	canvas.draw_rect(hud._tech_panel_rect, Color(0.05, 0.07, 0.09, 0.95))
	canvas.draw_rect(hud._tech_panel_rect, Color("63e0e8"), false, 1.4)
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
		hud._button_rects.append({"kind": "unlock_leader_skill", "skill_id": sk_id, "rect": r_sk})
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
		hud._button_rects.append({"kind": "select_research", "tech_id": tid, "rect": r_t})
		y += 26.0


static func draw_join_request_notification(hud: ColonyHud, 
	canvas: CanvasItem,
	font: Font,
	vp: Vector2,
	pending_wanderers: Array,
	colonists: Array
) -> void:
	if canvas == null or font == null or pending_wanderers.is_empty():
		hud._join_card_rect = Rect2()
		return
	var cand := pending_wanderers[0] as ColonistPawn
	if cand == null:
		hud._join_card_rect = Rect2()
		return
	var card_w := 312.0
	var card_h := 102.0
	var top_y := maxf(16.0, maxf(hud._inspect_panel_rect.end.y + 8.0, hud._tracker_panel_rect.end.y + 8.0))
	top_y = minf(top_y, maxf(16.0, vp.y - card_h - 240.0))
	hud._join_card_rect = Rect2(vp.x - card_w - 16.0, top_y, card_w, card_h)
	canvas.draw_rect(hud._join_card_rect, Color(0.05, 0.08, 0.10, 0.94))
	canvas.draw_rect(hud._join_card_rect, Color("ffd34d"), false, 1.5)
	canvas.draw_string(font, hud._join_card_rect.position + Vector2(12, 20), "SURVIVOR DISCOVERED · JOIN REQUEST", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("ffd34d"))
	var info := "%s (%s)" % [cand.display_name, cand.role_title]
	canvas.draw_string(font, hud._join_card_rect.position + Vector2(12, 39), info, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("f4f1de"))
	var req := cand.recruit_requirement
	var req_txt := "Free to join" if req.is_empty() else "Needs %d Renown + %d %s" % [int(req.get("renown", 0)), int(req.get("item_count", 0)), String(req.get("item_type", "food"))]
	var can_rec := Leadership.can_recruit(colonists)
	if not can_rec:
		req_txt = "Command Cap full (earn Renown)"
	canvas.draw_string(font, hud._join_card_rect.position + Vector2(12, 56), req_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("c7dec5") if can_rec else Color("e05a47"))

	var acc_r := Rect2(hud._join_card_rect.position + Vector2(12, 68), Vector2(136, 24))
	canvas.draw_rect(acc_r, Color(0.14, 0.28, 0.16, 0.95) if can_rec else Color(0.14, 0.16, 0.18, 0.90))
	canvas.draw_rect(acc_r, Color("8bd48b") if can_rec else Color(0.45, 0.50, 0.52), false, 1.1)
	canvas.draw_string(font, acc_r.position + Vector2(44, 16), "Accept", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("8bd48b") if can_rec else Color("97aaa4"))
	hud._button_rects.append({"kind": "accept_wanderer_card", "pawn": cand, "rect": acc_r})

	var dec_r := Rect2(hud._join_card_rect.position + Vector2(162, 68), Vector2(136, 24))
	canvas.draw_rect(dec_r, Color(0.28, 0.10, 0.10, 0.95))
	canvas.draw_rect(dec_r, Color("e05a47"), false, 1.1)
	canvas.draw_string(font, dec_r.position + Vector2(42, 16), "Decline", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("e05a47"))
	hud._button_rects.append({"kind": "decline_wanderer_card", "pawn": cand, "rect": dec_r})

