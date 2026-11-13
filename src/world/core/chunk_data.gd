class_name ChunkData
extends RefCounted
## Pure data representation of a single 64m x 64m chunk (4096 tiles at 1m x 1m).

enum TileType {
	GRASS = 0,
	ROAD = 1,
	WATER = 2,
	BRIDGE = 3,
	FLOOR = 4,
	WALL = 5,
	DOOR_CLOSED = 6,
	DOOR_OPEN = 7,
	CRATE = 8,
}

const SIZE := 64

var key: ChunkKey
var tiles: PackedByteArray
var entities: Array[Dictionary] = []
var source_id: String = ""


func _init(p_key: ChunkKey, p_default_tile: int = TileType.GRASS) -> void:
	key = p_key
	tiles = PackedByteArray()
	tiles.resize(SIZE * SIZE)
	tiles.fill(p_default_tile)


func get_tile(lx: int, ly: int) -> int:
	if lx < 0 or lx >= SIZE or ly < 0 or ly >= SIZE:
		return TileType.GRASS
	return tiles[ly * SIZE + lx]


func set_tile(lx: int, ly: int, tile_type: int) -> void:
	if lx < 0 or lx >= SIZE or ly < 0 or ly >= SIZE:
		return
	tiles[ly * SIZE + lx] = tile_type


func add_entity(entity: Dictionary) -> void:
	entities.append(entity)


static func is_blocking_tile(tile_type: int) -> bool:
	return (
		tile_type == TileType.WATER
		or tile_type == TileType.WALL
		or tile_type == TileType.DOOR_CLOSED
		or tile_type == TileType.CRATE
	)


static func tile_name(tile_type: int) -> String:
	match tile_type:
		TileType.GRASS:
			return "GRASS"
		TileType.ROAD:
			return "ROAD"
		TileType.WATER:
			return "WATER"
		TileType.BRIDGE:
			return "BRIDGE"
		TileType.FLOOR:
			return "FLOOR"
		TileType.WALL:
			return "WALL"
		TileType.DOOR_CLOSED:
			return "DOOR_CLOSED"
		TileType.DOOR_OPEN:
			return "DOOR_OPEN"
		TileType.CRATE:
			return "CRATE"
		_:
			return "UNKNOWN"
