class_name JobTicket
extends RefCounted
## Đơn vị công việc trong hàng đợi căn cứ (Colony Job Queue - Mốc 5 & Mốc 6).
## Lưu vị trí mục tiêu theo WorldPosition (milimét nguyên) và tọa độ ô lưới nguyên (Vector2i).

enum JobType {
	CHOP_TREE = 0,
	DECONSTRUCT = 1,
	HAUL_ITEM = 2,
	CONSTRUCT_BLUEPRINT = 3,
	RESCUE_SURVIVOR = 4,
	PLANT_CROP = 5,
	HARVEST_CROP = 6,
	REPAIR_STRUCTURE = 7,
	CRAFT_BILL = 8,
	CARRY_TO_BED = 9,
	TEND_PATIENT = 10,
	REFUEL_GENERATOR = 11,
	RESEARCH = 12,
	SALVAGE_VEHICLE = 13,
	SCAVENGE_BUILDING = 14,
}

enum Status {
	PENDING = 0,
	RESERVED = 1,
	IN_PROGRESS = 2,
	COMPLETED = 3,
	CANCELLED = 4,
}

var ticket_id: String = ""
var job_type: int = JobType.CHOP_TREE
var status: int = Status.PENDING
var target_pos: WorldPosition
var target_tile: Vector2i = Vector2i.ZERO
var destination_tile: Vector2i = Vector2i.ZERO
var assigned_pawn_id: String = ""
var base_priority: int = 2
var player_forced: bool = false
var work_left_sec: float = 3.0
var work_total_sec: float = 3.0
var payload: Dictionary = {}


func _init(
	p_id: String = "",
	p_type: int = JobType.CHOP_TREE,
	p_target_pos: WorldPosition = null,
	p_work_sec: float = 3.0,
	p_payload: Dictionary = {}
) -> void:
	ticket_id = p_id
	job_type = p_type
	target_pos = p_target_pos.duplicate_pos() if p_target_pos != null else WorldPosition.new()
	target_tile = target_pos.to_tile_coords()
	work_left_sec = maxf(0.1, p_work_sec)
	work_total_sec = work_left_sec
	payload = p_payload.duplicate()


func is_available() -> bool:
	return status == Status.PENDING and assigned_pawn_id.is_empty()


func reserve_for(pawn_id: String) -> void:
	assigned_pawn_id = pawn_id
	status = Status.RESERVED


func release_reservation() -> void:
	if status == Status.RESERVED or status == Status.IN_PROGRESS:
		assigned_pawn_id = ""
		status = Status.PENDING
		player_forced = false


func get_work_category() -> String:
	match job_type:
		JobType.CHOP_TREE:
			return "chop"
		JobType.DECONSTRUCT, JobType.CONSTRUCT_BLUEPRINT, JobType.REPAIR_STRUCTURE, JobType.SALVAGE_VEHICLE:
			return "construct"
		JobType.HAUL_ITEM, JobType.SCAVENGE_BUILDING:
			return "haul"
		JobType.RESCUE_SURVIVOR, JobType.CARRY_TO_BED, JobType.TEND_PATIENT:
			return "doctor"
		JobType.PLANT_CROP, JobType.HARVEST_CROP:
			return "plant"
		JobType.CRAFT_BILL:
			return String(payload.get("work_category", "craft"))
		JobType.REFUEL_GENERATOR:
			return "haul"
		JobType.RESEARCH:
			return "craft"
		_:
			return "haul"


func get_progress_ratio() -> float:
	if work_total_sec <= 0.0:
		return 1.0
	return clampf(1.0 - (work_left_sec / work_total_sec), 0.0, 1.0)


static func _encode_value(v: Variant) -> Variant:
	if v is Vector2i:
		var vi := v as Vector2i
		return {"__v2i": [vi.x, vi.y]}
	if v is WorldPosition:
		return {"__wpos": (v as WorldPosition).to_dict()}
	if v is Dictionary:
		var out: Dictionary = {}
		for k in (v as Dictionary).keys():
			out[k] = _encode_value((v as Dictionary)[k])
		return out
	if v is Array:
		var arr: Array = []
		for item in (v as Array):
			arr.append(_encode_value(item))
		return arr
	return v


static func _decode_value(v: Variant) -> Variant:
	if v is Dictionary:
		var d := v as Dictionary
		if d.has("__v2i") and d["__v2i"] is Array and (d["__v2i"] as Array).size() >= 2:
			var a := d["__v2i"] as Array
			return Vector2i(int(a[0]), int(a[1]))
		if d.has("__wpos") and d["__wpos"] is Dictionary:
			return WorldPosition.from_dict(d["__wpos"] as Dictionary)
		var out: Dictionary = {}
		for k in d.keys():
			out[k] = _decode_value(d[k])
		return out
	if v is Array:
		var arr: Array = []
		for item in (v as Array):
			arr.append(_decode_value(item))
		return arr
	return v


func to_dict() -> Dictionary:
	return {
		"ticket_id": ticket_id,
		"job_type": job_type,
		"status": status,
		"target_pos": target_pos.to_dict() if target_pos != null else {},
		"target_tile": [target_tile.x, target_tile.y],
		"destination_tile": [destination_tile.x, destination_tile.y],
		"assigned_pawn_id": assigned_pawn_id,
		"base_priority": base_priority,
		"player_forced": player_forced,
		"work_left_sec": work_left_sec,
		"work_total_sec": work_total_sec,
		"payload": _encode_value(payload),
	}


static func from_dict(data: Dictionary) -> JobTicket:
	var tp := WorldPosition.from_dict(data.get("target_pos", {}) as Dictionary)
	var pld: Dictionary = _decode_value(data.get("payload", {})) as Dictionary
	var t := JobTicket.new(
		String(data.get("ticket_id", "")),
		int(data.get("job_type", JobType.CHOP_TREE)),
		tp,
		float(data.get("work_total_sec", 3.0)),
		pld
	)
	t.status = int(data.get("status", Status.PENDING))
	t.work_left_sec = float(data.get("work_left_sec", t.work_total_sec))
	if data.has("target_tile") and data["target_tile"] is Array and (data["target_tile"] as Array).size() >= 2:
		var tt := data["target_tile"] as Array
		t.target_tile = Vector2i(int(tt[0]), int(tt[1]))
	if data.has("destination_tile") and data["destination_tile"] is Array and (data["destination_tile"] as Array).size() >= 2:
		var dt := data["destination_tile"] as Array
		t.destination_tile = Vector2i(int(dt[0]), int(dt[1]))
	t.assigned_pawn_id = String(data.get("assigned_pawn_id", ""))
	t.base_priority = int(data.get("base_priority", 2))
	t.player_forced = bool(data.get("player_forced", false))
	return t
