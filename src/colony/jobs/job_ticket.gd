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
		JobType.DECONSTRUCT, JobType.CONSTRUCT_BLUEPRINT, JobType.REPAIR_STRUCTURE:
			return "construct"
		JobType.HAUL_ITEM:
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
