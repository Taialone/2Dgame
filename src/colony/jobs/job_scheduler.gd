class_name ColonyJobScheduler
extends RefCounted
## Bộ điều phối công việc toàn căn cứ (RimWorld-style Job Queue Scheduler).
## Tự động tìm ColonistPawn rảnh rỗi (không ở trạng thái Draft) có độ ưu tiên Work Tab
## cao nhất và khoảng cách WorldPosition gần nhất để giao JobTicket.

var tickets: Array[JobTicket] = []
var _next_ticket_seq: int = 1
var auto_scan_accum: float = 999.0


func clear() -> void:
	tickets.clear()
	_next_ticket_seq = 1
	auto_scan_accum = 999.0


func should_auto_scan(interval: float = 0.4) -> bool:
	if auto_scan_accum >= interval:
		auto_scan_accum = 0.0
		return true
	return false


func create_ticket(
	job_type: int,
	target_pos: WorldPosition,
	work_sec: float = 3.0,
	payload: Dictionary = {}
) -> JobTicket:
	if tickets.size() >= 128:
		var kept: Array[JobTicket] = []
		for t in tickets:
			if t != null and t.status != JobTicket.Status.COMPLETED and t.status != JobTicket.Status.CANCELLED:
				kept.append(t)
		tickets = kept
	var tid := "job_%05d" % _next_ticket_seq
	_next_ticket_seq += 1
	var ticket := JobTicket.new(tid, job_type, target_pos, work_sec, payload)
	tickets.append(ticket)
	return ticket


func get_ticket(ticket_id: String) -> JobTicket:
	for t in tickets:
		if t.ticket_id == ticket_id:
			return t
	return null


func get_tickets_at_tile(tile: Vector2i) -> Array[JobTicket]:
	var result: Array[JobTicket] = []
	for t in tickets:
		if (t.status == JobTicket.Status.PENDING or t.status == JobTicket.Status.RESERVED or t.status == JobTicket.Status.IN_PROGRESS) and t.target_tile == tile:
			result.append(t)
	return result


func cancel_tickets_at_tile(tile: Vector2i) -> int:
	var cancelled := 0
	for t in tickets:
		if t.target_tile == tile and t.status != JobTicket.Status.COMPLETED and t.status != JobTicket.Status.CANCELLED:
			t.status = JobTicket.Status.CANCELLED
			t.assigned_pawn_id = ""
			cancelled += 1
	return cancelled


## Tìm công việc phù hợp nhất cho 1 ColonistPawn dựa trên bảng Work Priorities (1..4) và khoảng cách.
func request_best_job_for_pawn(pawn: ColonistPawn, filter: Callable = Callable()) -> JobTicket:
	if pawn == null or pawn.is_drafted or pawn.player_controlled:
		return null

	var best_ticket: JobTicket = null
	var best_priority: int = 999
	var best_dist_m: float = INF

	for t in tickets:
		if not t.is_available():
			continue
		if filter.is_valid() and not bool(filter.call(t)):
			continue
		var category := t.get_work_category()
		var prio := int(pawn.work_priorities.get(category, 0))
		if bool(t.payload.get("leader", false)):
			prio = 0
		elif prio <= 0:
			continue
		elif bool(t.payload.get("auto_quota", false)):
			prio = maxi(prio, 4)
		var dist_m := pawn.pos.distance_meters_to(t.target_pos)
		if prio < best_priority or (prio == best_priority and dist_m < best_dist_m):
			best_priority = prio
			best_dist_m = dist_m
			best_ticket = t

	if best_ticket != null:
		best_ticket.reserve_for(pawn.pawn_id)
		pawn.current_job_id = best_ticket.ticket_id
	return best_ticket


func get_pending_count() -> int:
	var n := 0
	for t in tickets:
		if t.status != JobTicket.Status.COMPLETED and t.status != JobTicket.Status.CANCELLED:
			n += 1
	return n


## Ép một Pawn thực hiện ngay công việc tại ô được click chuột phải ("Ưu tiên làm việc này").
func force_assign_ticket(pawn: ColonistPawn, ticket: JobTicket) -> bool:
	if pawn == null or ticket == null:
		return false
	if ticket.status == JobTicket.Status.COMPLETED or ticket.status == JobTicket.Status.CANCELLED:
		return false
	if ticket.assigned_pawn_id != "" and ticket.assigned_pawn_id != pawn.pawn_id:
		return false
	var old := get_ticket(pawn.current_job_id)
	if old != null:
		old.release_reservation()
	pawn.clear_navigation()
	pawn.active_need_goal = ""
	pawn.job_retry_delays.erase(ticket.ticket_id)
	ticket.release_reservation()
	ticket.player_forced = true
	ticket.reserve_for(pawn.pawn_id)
	pawn.is_drafted = false
	pawn.current_job_id = ticket.ticket_id
	return true


func to_dict() -> Dictionary:
	var arr: Array[Dictionary] = []
	for t in tickets:
		if t == null or t.status == JobTicket.Status.COMPLETED or t.status == JobTicket.Status.CANCELLED:
			continue
		arr.append(t.to_dict())
	return {
		"next_ticket_seq": _next_ticket_seq,
		"tickets": arr,
	}


func from_dict(data: Dictionary) -> void:
	clear()
	_next_ticket_seq = maxi(1, int(data.get("next_ticket_seq", 1)))
	for raw_t in data.get("tickets", []):
		if raw_t is Dictionary:
			tickets.append(JobTicket.from_dict(raw_t as Dictionary))
