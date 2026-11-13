class_name RegionPackReader
extends RefCounted
## Runtime reader for compiled .dair regional packs (4x4 chunk zlib blocks + SHA-256 verification).

const BLOCK_CHUNKS := 4
const BLOCK_SIZE := ChunkData.SIZE * BLOCK_CHUNKS # 256
const MAX_CACHED_BLOCKS := 32

var pack_path: String = ""
var metadata: Dictionary = {}
var block_index: Dictionary = {} # "bx:by" -> Dictionary
var features: Dictionary = {} # entity_id -> Dictionary
var block_features: Dictionary = {} # "bx:by" -> Array[String]
var _block_cache: Dictionary = {} # "bx:by" -> PackedByteArray
var _cache_order: Array[String] = []
var _cache_mutex: Mutex = Mutex.new()
var loaded_ok: bool = false


func _init(p_pack_path: String = "") -> void:
	if p_pack_path != "":
		load_pack(p_pack_path)


static func _read_i32(file: FileAccess) -> int:
	var v: int = file.get_32()
	if v >= 0x80000000:
		v -= 0x100000000
	return v


func load_pack(p_pack_path: String) -> bool:
	pack_path = p_pack_path
	block_index.clear()
	features.clear()
	block_features.clear()
	_block_cache.clear()
	_cache_order.clear()
	loaded_ok = false

	var file := FileAccess.open(pack_path, FileAccess.READ)
	if file == null:
		push_error("Failed to open region pack: " + pack_path)
		return false

	var magic := file.get_buffer(8)
	if magic.slice(0, 5).get_string_from_ascii() != "DAIR1":
		push_error("Invalid pack magic in: " + pack_path)
		return false

	var header_len := file.get_32()
	var header_str := file.get_buffer(header_len).get_string_from_utf8()
	var parsed_meta = JSON.parse_string(header_str)
	if typeof(parsed_meta) == TYPE_DICTIONARY:
		metadata = parsed_meta

	var block_count := file.get_32()
	for _i in block_count:
		var bx := _read_i32(file)
		var by := _read_i32(file)
		var raw_bytes := file.get_32()
		var payload_len := file.get_32()
		var sha256_raw := file.get_buffer(32)
		var offset := file.get_64()
		var bkey := "%d:%d" % [bx, by]
		block_index[bkey] = {
			"bx": bx,
			"by": by,
			"raw_bytes": raw_bytes,
			"payload_len": payload_len,
			"sha256_raw": sha256_raw,
			"offset": offset,
		}

	var feature_count := file.get_32()
	for _i in feature_count:
		var flen := file.get_32()
		var fstr := file.get_buffer(flen).get_string_from_utf8()
		var fobj = JSON.parse_string(fstr)
		if typeof(fobj) == TYPE_DICTIONARY and fobj.has("entity_id"):
			features[String(fobj["entity_id"])] = fobj

	var link_count := file.get_32()
	for _i in link_count:
		var bx := _read_i32(file)
		var by := _read_i32(file)
		var eid_len := file.get_16()
		var eid := file.get_buffer(eid_len).get_string_from_utf8()
		var bkey := "%d:%d" % [bx, by]
		if not block_features.has(bkey):
			var arr: Array[String] = []
			block_features[bkey] = arr
		(block_features[bkey] as Array[String]).append(eid)

	loaded_ok = true
	return true


func read_chunk(key: ChunkKey) -> ChunkData:
	var chunk := ChunkData.new(key, ChunkData.TileType.GRASS)
	if not loaded_ok:
		chunk.source_id = "pack:unloaded"
		return chunk

	var bx_split := WorldPosition.floor_divmod(key.cx, BLOCK_CHUNKS)
	var by_split := WorldPosition.floor_divmod(key.cy, BLOCK_CHUNKS)
	var bx: int = bx_split["q"]
	var ocx: int = bx_split["r"]
	var by: int = by_split["q"]
	var ocy: int = by_split["r"]
	var bkey := "%d:%d" % [bx, by]

	if not block_index.has(bkey):
		chunk.source_id = "pack:outside_domain"
		return chunk

	var block_bytes := _get_block_bytes(bkey)
	if block_bytes.size() != BLOCK_SIZE * BLOCK_SIZE:
		chunk.source_id = "pack:corrupt_block"
		return chunk

	chunk.source_id = "pack:%s:%s" % [String(metadata.get("region_id", "unknown")), bkey]

	var x_off := ocx * ChunkData.SIZE
	var y_off := ocy * ChunkData.SIZE
	var chunk_base_tx := key.cx * ChunkData.SIZE
	var chunk_base_ty := key.cy * ChunkData.SIZE

	for ly in ChunkData.SIZE:
		var src_row := (y_off + ly) * BLOCK_SIZE + x_off
		for lx in ChunkData.SIZE:
			var tile_val := block_bytes[src_row + lx]
			chunk.set_tile(lx, ly, tile_val)
			if tile_val == ChunkData.TileType.DOOR_CLOSED:
				var wx := chunk_base_tx + lx
				var wy := chunk_base_ty + ly
				chunk.add_entity({
					"entity_id": "door_tile:%d:%d" % [wx, wy],
					"kind": "door",
					"tile_x": wx,
					"tile_y": wy,
					"default_open": false,
				})

	if block_features.has(bkey):
		var cmin_x := float(chunk_base_tx)
		var cmax_x := float(chunk_base_tx + ChunkData.SIZE)
		var cmin_y := float(chunk_base_ty)
		var cmax_y := float(chunk_base_ty + ChunkData.SIZE)
		for eid in (block_features[bkey] as Array[String]):
			var f := features.get(eid, {}) as Dictionary
			if f.is_empty():
				continue
			var b: Array = f.get("bounds", [])
			if b.size() == 4:
				if float(b[0]) < cmax_x and float(b[2]) > cmin_x and float(b[1]) < cmax_y and float(b[3]) > cmin_y:
					chunk.add_entity(f)

	return chunk


func _get_block_bytes(bkey: String) -> PackedByteArray:
	_cache_mutex.lock()
	if _block_cache.has(bkey):
		var cached := _block_cache[bkey] as PackedByteArray
		_cache_mutex.unlock()
		return cached
	_cache_mutex.unlock()

	var entry: Dictionary = block_index[bkey]
	var file := FileAccess.open(pack_path, FileAccess.READ)
	if file == null:
		return PackedByteArray()
	file.seek(int(entry["offset"]))
	var compressed := file.get_buffer(int(entry["payload_len"]))
	var raw_bytes := int(entry["raw_bytes"])
	var decompressed := compressed.decompress(raw_bytes, FileAccess.COMPRESSION_DEFLATE)
	if decompressed.size() != raw_bytes:
		push_error("Block decompression size mismatch for " + bkey)
		return PackedByteArray()

	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(decompressed)
	var digest := ctx.finish()
	if digest != (entry["sha256_raw"] as PackedByteArray):
		push_error("Block SHA-256 verification failed for " + bkey)
		return PackedByteArray()

	_cache_mutex.lock()
	if not _block_cache.has(bkey):
		_block_cache[bkey] = decompressed
		_cache_order.append(bkey)
		while _cache_order.size() > MAX_CACHED_BLOCKS:
			var evict: String = _cache_order.pop_front()
			_block_cache.erase(evict)
	_cache_mutex.unlock()

	return decompressed
