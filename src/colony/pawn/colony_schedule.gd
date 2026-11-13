class_name ColonySchedule
extends RefCounted
## Manages 24-hour colonist schedules (Anything, Work, Sleep, Recreation),
## allowed area restrictions, and Colony Shelter-in-Place Alert rules.

enum Activity {
	ANYTHING = 0,
	WORK = 1,
	SLEEP = 2,
	RECREATION = 3,
}

const AREA_UNRESTRICTED := "UNRESTRICTED"
const AREA_HOME_ONLY := "HOME_ONLY"
const AREA_INDOORS_ONLY := "INDOORS_ONLY"


static func make_default_schedule() -> Array[int]:
	var sched: Array[int] = []
	for h in range(24):
		if h <= 5 or h >= 22:
			sched.append(Activity.SLEEP)
		elif h >= 18 and h <= 21:
			sched.append(Activity.RECREATION)
		else:
			sched.append(Activity.WORK)
	return sched


static func get_activity_at(pawn: ColonistPawn, hour: int) -> int:
	if pawn == null or pawn.schedule.size() != 24:
		return Activity.ANYTHING
	return int(pawn.schedule[clampi(hour, 0, 23)])


static func is_tile_allowed(
	pawn: ColonistPawn,
	tile: Vector2i,
	floor_id: int,
	zones: ZoneManager,
	room_detector: EnclosedRoomDetector,
	colony_alert: bool = false
) -> bool:
	if pawn == null or pawn.is_drafted:
		return true
	var effective_area: String = pawn.allowed_area
	if colony_alert and not pawn.is_defender:
		effective_area = AREA_INDOORS_ONLY

	match effective_area:
		AREA_HOME_ONLY:
			if zones == null:
				return true
			return zones.get_zone_at(tile, floor_id) == ZoneManager.ZoneType.HOME
		AREA_INDOORS_ONLY:
			if room_detector != null and room_detector.has_roof_at(tile):
				return true
			if zones != null and not room_detector_has_any_roof(room_detector):
				return zones.get_zone_at(tile, floor_id) == ZoneManager.ZoneType.HOME
			return false
		_:
			return true


static func room_detector_has_any_roof(room_detector: EnclosedRoomDetector) -> bool:
	return room_detector != null and not room_detector.tile_to_room_id.is_empty()


static func find_nearest_safe_tile(
	pawn: ColonistPawn,
	sim: WorldSimulation,
	zones: ZoneManager,
	room_detector: EnclosedRoomDetector,
	colony_alert: bool = false
) -> Vector2i:
	var unset := Vector2i(2147483647, 2147483647)
	if pawn == null or sim == null:
		return unset
	var origin: Vector2i = pawn.get_tile_coords()
	var floor_id: int = pawn.pos.floor_id
	var best: Vector2i = unset
	var best_dist: int = 999999999

	if room_detector != null and not room_detector.tile_to_room_id.is_empty():
		for key_tile in room_detector.tile_to_room_id.keys():
			var t: Vector2i = key_tile as Vector2i
			var tt: int = sim.streamer.get_tile_at(sim.region_id, t.x, t.y, floor_id)
			if tt < 0 or ChunkData.is_blocking_tile(tt) or sim.is_structure_blocking_tile(sim.region_id, t.x, t.y, floor_id):
				continue
			if not is_tile_allowed(pawn, t, floor_id, zones, room_detector, colony_alert):
				continue
			var d: int = absi(t.x - origin.x) + absi(t.y - origin.y)
			if d < best_dist:
				best_dist = d
				best = t
		if best != unset:
			return best

	if zones != null:
		for t: Vector2i in zones.get_tiles_of_type(ZoneManager.ZoneType.HOME, floor_id):
			var tt: int = sim.streamer.get_tile_at(sim.region_id, t.x, t.y, floor_id)
			if tt < 0 or ChunkData.is_blocking_tile(tt) or sim.is_structure_blocking_tile(sim.region_id, t.x, t.y, floor_id):
				continue
			var d: int = absi(t.x - origin.x) + absi(t.y - origin.y)
			if d < best_dist:
				best_dist = d
				best = t
	return best
