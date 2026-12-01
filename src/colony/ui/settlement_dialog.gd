class_name SettlementDialog
extends RefCounted
## Builds and drives an interactive AcceptDialog when pressing [E] at a physical Settlement trader.

var dialog: AcceptDialog = null
var _info_label: Label = null
var _trade_btn: Button = null
var _quest_btn: Button = null
var _recruit_btn: Button = null
var _raid_btn: Button = null
var _active_settlement: Dictionary = {}
var _map: Node2D = null


func setup(parent: Node2D) -> void:
	_map = parent
	dialog = AcceptDialog.new()
	dialog.title = "Survivor Settlement"
	dialog.ok_button_text = "Close"
	dialog.min_size = Vector2i(420, 220)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	_info_label = Label.new()
	_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_info_label)

	_trade_btn = Button.new()
	_trade_btn.pressed.connect(_on_trade_pressed)
	vb.add_child(_trade_btn)

	_quest_btn = Button.new()
	_quest_btn.pressed.connect(_on_quest_pressed)
	vb.add_child(_quest_btn)

	_recruit_btn = Button.new()
	_recruit_btn.pressed.connect(_on_recruit_pressed)
	vb.add_child(_recruit_btn)

	_raid_btn = Button.new()
	_raid_btn.pressed.connect(_on_raid_pressed)
	vb.add_child(_raid_btn)

	dialog.add_child(vb)
	parent.add_child(dialog)


func open_for(settlement: Dictionary) -> void:
	if dialog == null or settlement.is_empty():
		return
	_active_settlement = settlement
	_refresh_labels()
	dialog.popup_centered()


func _refresh_labels() -> void:
	if _active_settlement.is_empty() or _map == null:
		return
	var sname := String(_active_settlement.get("name", "Settlement"))
	var sid := String(_active_settlement.get("id", ""))
	var hostile := bool(_active_settlement.get("hostile", false))
	var rel := 0
	if _map.factions_mgr != null and _map.factions_mgr.factions.has(sid):
		rel = int((_map.factions_mgr.factions[sid] as Dictionary).get("relation", 0))
	dialog.title = sname
	if hostile:
		var cleared := bool(_active_settlement.get("raided", false))
		_info_label.text = "Hostile Raider Outpost (Relation: %d)\nStatus: %s" % [rel, "CLEARED" if cleared else "Defended & Stockpiled"]
		_trade_btn.visible = false
		_quest_btn.visible = false
		_recruit_btn.visible = false
		_raid_btn.visible = true
		_raid_btn.disabled = cleared
		_raid_btn.text = "Outpost Already Cleared" if cleared else "Raid Outpost (Ammo x6, Scrap x4, Food x2)"
	else:
		var distress := bool(_active_settlement.get("distress_active", false))
		var status := "UNDER ZOMBIE RAID — Needs Aid!" if distress else ("Allied" if rel >= 50 else "Friendly / Neutral")
		_info_label.text = "Relation: %d (%s)" % [rel, status]
		_raid_btn.visible = false
		_trade_btn.visible = true
		_trade_btn.text = "Trade: %dx %s -> %dx %s" % [
			int(_active_settlement.get("give_count", 3)),
			String(_active_settlement.get("give_item", "wood")).capitalize(),
			int(_active_settlement.get("get_count", 1)),
			String(_active_settlement.get("get_item", "medicine")).capitalize(),
		]
		var q_done := bool(_active_settlement.get("quest_done", false))
		_quest_btn.visible = true
		_quest_btn.disabled = q_done
		_quest_btn.text = "Request Completed" if q_done else "Deliver Request: %dx %s -> %dx %s (+20 Rel)" % [
			int(_active_settlement.get("quest_count", 10)),
			String(_active_settlement.get("quest_item", "wood")).capitalize(),
			int(_active_settlement.get("quest_reward_count", 3)),
			String(_active_settlement.get("quest_reward", "medkit")).capitalize(),
		]
		var rec_done := bool(_active_settlement.get("recruited", false))
		_recruit_btn.visible = true
		_recruit_btn.disabled = rec_done
		_recruit_btn.text = "Specialist Recruited" if rec_done else "Recruit %s (%dx Food)" % [
			String(_active_settlement.get("recruit_prof", "gatherer")).capitalize(),
			int(_active_settlement.get("recruit_cost_food", 5)),
		]


func _active_pawn() -> ColonistPawn:
	if _map == null:
		return null
	if _map.commander_mode and _map.has_method("get_direct_controlled_pawn"):
		return _map.get_direct_controlled_pawn()
	return _map.pawn


func _on_trade_pressed() -> void:
	var p := _active_pawn()
	if _map == null or p == null:
		return
	var res: Dictionary = _map.settlement_mgr.interact_with_settlement(_map.sim, _map.factions_mgr, p, _active_settlement)
	_map.last_event_msg = String(res.get("event_msg", ""))
	_refresh_labels()
	_map._refresh_window()


func _on_quest_pressed() -> void:
	var p := _active_pawn()
	if _map == null or p == null:
		return
	var res: Dictionary = _map.settlement_mgr.deliver_quest(_map.sim, _map.factions_mgr, _map.zones, p, _active_settlement)
	_map.last_event_msg = String(res.get("event_msg", ""))
	_refresh_labels()
	_map._refresh_window()


func _on_recruit_pressed() -> void:
	var p := _active_pawn()
	if _map == null or p == null:
		return
	var res: Dictionary = _map.settlement_mgr.recruit_specialist(_map.sim, _map.factions_mgr, _map.zones, _map.colonists, p.pos, _active_settlement)
	_map.last_event_msg = String(res.get("event_msg", ""))
	_refresh_labels()
	_map._refresh_window()


func _on_raid_pressed() -> void:
	_on_trade_pressed()
