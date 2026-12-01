class_name AsyncChunkStreamer
extends ChunkStreamer
## Asynchronous chunk streamer using WorkerThreadPool + 2 ms/frame commit budget
## and camera_generation cancellation (Section 6).

const DEFAULT_COMMIT_BUDGET_USEC := 2000
const MAX_QUEUED_TASKS := 32

var camera_generation: int = 1
var auto_gen_houses: bool = false
var chunk_colliders: Dictionary = {} # cid -> {"static_rects": Array[Rect2i], "door_tiles": Array[Vector2i]}
var discarded_stale_count: int = 0
var last_commit_usec: int = 0

var _in_flight: Dictionary = {} # cid -> int (WorkerThreadPool task id)
var _pending_keys: Array[ChunkKey] = []
var _ready_queue: Array[Dictionary] = []
var _queue_mutex: Mutex = Mutex.new()
var anchored_chunks: Dictionary = {}
var _last_center: ChunkKey = null


func request_window_async(center: ChunkKey, velocity_dir: Vector2 = Vector2.ZERO) -> void:
	_last_center = center

	# 1. Unload chunks outside hysteresis UNLOAD_RADIUS.
	var unload_r := maxi(UNLOAD_RADIUS, active_load_radius + 1)
	var to_unload: Array[String] = []
	for cid in loaded_chunks.keys():
		var chunk: ChunkData = loaded_chunks[cid]
		if not anchored_chunks.has(cid) and (
			chunk.key.region_id != center.region_id
			or chunk.key.floor_id != center.floor_id
			or chunk.key.chebyshev_distance(center) > unload_r
		):
			to_unload.append(cid)

	for cid in to_unload:
		loaded_chunks.erase(cid)
		chunk_colliders.erase(cid)
		unload_count += 1

	# 2. Collect missing chunks sorted by priority (distance + velocity direction).
	var candidates: Array[Dictionary] = []
	for cid in anchored_chunks:
		if not loaded_chunks.has(cid) and not _in_flight.has(cid):
			candidates.append({"key": anchored_chunks[cid], "cid": cid, "score": -100.0})
	var norm_vel := velocity_dir.normalized() if velocity_dir.length_squared() > 0.001 else Vector2.ZERO
	for dy in range(-active_load_radius, active_load_radius + 1):
		for dx in range(-active_load_radius, active_load_radius + 1):
			var key := ChunkKey.new(center.region_id, center.cx + dx, center.cy + dy, center.floor_id)
			var cid := key.to_id()
			if anchored_chunks.has(cid) or loaded_chunks.has(cid) or _in_flight.has(cid):
				continue
			var cheb := maxi(absi(dx), absi(dy))
			var dir_vec := Vector2(float(dx), float(dy)).normalized() if (dx != 0 or dy != 0) else Vector2.ZERO
			var score := float(cheb) * 10.0 - dir_vec.dot(norm_vel) * 3.0
			candidates.append({"key": key, "cid": cid, "score": score})

	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["score"]) < float(b["score"]))

	_pending_keys.clear()
	for c in candidates:
		if _in_flight.size() < MAX_QUEUED_TASKS:
			_dispatch_task(c["key"] as ChunkKey, String(c["cid"]))
		else:
			_pending_keys.append(c["key"] as ChunkKey)


func _dispatch_task(key: ChunkKey, cid: String) -> void:
	var gen := camera_generation
	var gen_houses := auto_gen_houses
	var tid := WorkerThreadPool.add_task(
		func() -> void:
			var chunk: ChunkData = reader.call("read_chunk", key)
			if gen_houses:
				ProceduralHouseGenerator.decorate_chunk(chunk)
			var col_data := ChunkColliderBuilder.build_collision_data(chunk)
			_queue_mutex.lock()
			_ready_queue.append({
				"cid": cid,
				"key": key,
				"generation": gen,
				"chunk": chunk,
				"collision_data": col_data,
			})
			_queue_mutex.unlock()
	)
	_in_flight[cid] = tid


func pump_commit_budget(budget_usec: int = DEFAULT_COMMIT_BUDGET_USEC) -> Array[String]:
	var t_start := Time.get_ticks_usec()
	var committed: Array[String] = []

	while true:
		_queue_mutex.lock()
		if _ready_queue.is_empty():
			_queue_mutex.unlock()
			break
		var job: Dictionary = _ready_queue.pop_front()
		_queue_mutex.unlock()

		var cid := String(job["cid"])
		if _in_flight.has(cid):
			var tid := int(_in_flight[cid])
			WorkerThreadPool.wait_for_task_completion(tid)
			_in_flight.erase(cid)

		var job_gen := int(job["generation"])
		var job_key := job["key"] as ChunkKey
		var unload_r := maxi(UNLOAD_RADIUS, active_load_radius + 1)
		var out_of_range := (_last_center != null and job_key.chebyshev_distance(_last_center) > unload_r)
		if job_gen != camera_generation or (out_of_range and not anchored_chunks.has(cid)):
			discarded_stale_count += 1
			continue

		var chunk := job["chunk"] as ChunkData
		var tiles_changed := _apply_deltas_to_chunk(chunk)
		loaded_chunks[cid] = chunk
		if tiles_changed or chunk_structures.has(cid):
			chunk_colliders[cid] = ChunkColliderBuilder.build_collision_data(chunk, get_chunk_blocking_locals(cid))
		else:
			chunk_colliders[cid] = job["collision_data"]
		load_count += 1
		committed.append(cid)

		if int(Time.get_ticks_usec() - t_start) >= budget_usec or (budget_usec <= DEFAULT_COMMIT_BUDGET_USEC and committed.size() >= 2):
			break

	# Backfill pending queue up to MAX_QUEUED_TASKS
	while not _pending_keys.is_empty() and _in_flight.size() < MAX_QUEUED_TASKS:
		var next_key: ChunkKey = _pending_keys.pop_front()
		var ncid := next_key.to_id()
		if not loaded_chunks.has(ncid) and not _in_flight.has(ncid):
			_dispatch_task(next_key, ncid)

	last_commit_usec = int(Time.get_ticks_usec() - t_start)
	return committed


func invalidate_generation() -> void:
	camera_generation += 1
	_pending_keys.clear()


func force_unload_all() -> void:
	wait_for_all_pending()
	super.force_unload_all()
	chunk_colliders.clear()


func wait_for_all_pending() -> void:
	while not _in_flight.is_empty() or not _pending_keys.is_empty():
		var tids := _in_flight.values()
		for tid in tids:
			WorkerThreadPool.wait_for_task_completion(int(tid))
		_in_flight.clear()
		pump_commit_budget(10_000_000) # 10s drain


func get_pending_count() -> int:
	_queue_mutex.lock()
	var qn := _ready_queue.size()
	_queue_mutex.unlock()
	return _in_flight.size() + _pending_keys.size() + qn
