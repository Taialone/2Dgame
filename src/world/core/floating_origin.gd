class_name FloatingOrigin
extends RefCounted
## Keeps render coordinates within <=256m of origin to avoid float precision jitter.

const SHIFT_THRESHOLD_MM := 256000

var origin_east_mm: int = 0
var origin_north_mm: int = 0
var shift_count: int = 0


func _init(p_east_mm: int = 0, p_north_mm: int = 0) -> void:
	origin_east_mm = p_east_mm
	origin_north_mm = p_north_mm


func update_for_camera(cam_pos: WorldPosition) -> bool:
	var dx_mm := absi(cam_pos.east_mm - origin_east_mm)
	var dy_mm := absi(cam_pos.north_mm - origin_north_mm)
	if dx_mm > SHIFT_THRESHOLD_MM or dy_mm > SHIFT_THRESHOLD_MM:
		var ck := cam_pos.to_chunk_key()
		origin_east_mm = ck.origin_east_mm()
		origin_north_mm = ck.origin_north_mm()
		shift_count += 1
		return true
	return false


func force_shift_to_chunk(cx: int, cy: int) -> void:
	origin_east_mm = cx * WorldPosition.CHUNK_MM
	origin_north_mm = cy * WorldPosition.CHUNK_MM
	shift_count += 1


func world_to_local_meters(pos: WorldPosition) -> Vector2:
	return pos.relative_meters(origin_east_mm, origin_north_mm)


func world_to_iso_local(pos: WorldPosition, z_px: float = 0.0) -> Vector2:
	return meters_to_iso(world_to_local_meters(pos), z_px)


static func meters_to_iso(local_m: Vector2, z_px: float = 0.0) -> Vector2:
	return Vector2(
		(local_m.x + local_m.y) * 32.0,
		(local_m.x - local_m.y) * 16.0 - z_px
	)


static func iso_to_meters(iso_px: Vector2) -> Vector2:
	return Vector2(
		iso_px.x / 64.0 + iso_px.y / 32.0,
		iso_px.x / 64.0 - iso_px.y / 32.0
	)
