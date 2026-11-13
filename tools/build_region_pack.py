#!/usr/bin/env python3
"""Offline GIS-to-Game Pack Builder (Milestone 2).

Reads a pinned OpenStreetMap snapshot (.osm / .osm.pbf), projects WGS84 coordinates
to the region metric CRS (EPSG:32648 with fixed origin 695424, 1201152), classifies
roads, water, bridges, buildings, entrances, and parks, runs a monolithic-vs-chunked
128x128m seam check, and writes:
  1. Canonical SQLite pack matching the Section 7 schema (.sqlite)
  2. Zero-dependency Godot binary pack mirror (.dair) with identical zlib blocks
  3. Build report (.report.json) with checksums, tag diagnostics, and metrics
"""

from __future__ import annotations

import argparse
import hashlib
import importlib.metadata
import json
import math
import re
import sqlite3
import struct
import time
import zlib
from pathlib import Path
from typing import Any

import numpy as np
import osmium
import pyproj
import shapely
import shapely.ops
import shapely.wkb
from shapely.geometry import LineString, MultiPolygon, Point, Polygon, box
from shapely.strtree import STRtree

# Region constants for UIT / VNU-HCM test domain (Section 2.2)
REGION_ID = "asia_uit_sample"
CRS_EPSG = "EPSG:32648"
ORIGIN_EASTING = 695424.0
ORIGIN_NORTHING = 1201152.0
DOMAIN_METERS = 2048
CHUNK_SIZE = 64
BLOCK_CHUNKS = 4
BLOCK_SIZE = CHUNK_SIZE * BLOCK_CHUNKS  # 256m x 256m
BLOCKS_PER_AXIS = DOMAIN_METERS // BLOCK_SIZE  # 8 x 8 = 64 blocks

# Tile codes matching ChunkData.TileType in Godot
TILE_GRASS = 0
TILE_ROAD = 1
TILE_WATER = 2
TILE_BRIDGE = 3
TILE_FLOOR = 4
TILE_WALL = 5
TILE_DOOR_CLOSED = 6

HIGHWAY_DEFAULT_WIDTHS = {
    "motorway": 14.0,
    "trunk": 14.0,
    "primary": 10.0,
    "secondary": 8.0,
    "tertiary": 7.0,
    "unclassified": 6.5,
    "residential": 5.5,
    "living_street": 5.0,
    "service": 4.5,
    "track": 3.0,
    "footway": 1.8,
    "path": 1.5,
    "pedestrian": 2.5,
    "cycleway": 2.0,
    "steps": 1.8,
}

WATERWAY_DEFAULT_WIDTHS = {
    "river": 12.0,
    "canal": 6.0,
    "stream": 3.0,
    "drain": 2.0,
    "ditch": 1.5,
}


def parse_width_meters(tags: dict[str, str], default_w: float) -> tuple[float, bool]:
    raw_w = tags.get("width", "").strip()
    if raw_w:
        m = re.match(r"^([0-9]+(?:\.[0-9]+)?)", raw_w)
        if m:
            val = float(m.group(1))
            if 0.4 <= val <= 60.0:
                return val, False
    raw_lanes = tags.get("lanes", "").strip()
    if raw_lanes:
        m = re.match(r"^([0-9]+)", raw_lanes)
        if m:
            lanes = int(m.group(1))
            if 1 <= lanes <= 12:
                return lanes * 3.2, False
    return default_w, True


def parse_levels(tags: dict[str, str]) -> tuple[int, bool]:
    raw = tags.get("building:levels", "").strip()
    if raw:
        m = re.match(r"^([0-9]+)", raw)
        if m:
            lv = int(m.group(1))
            if 1 <= lv <= 60:
                return lv, False
    return 1, True


class OsmExtractor(osmium.SimpleHandler):
    def __init__(self, transformer: pyproj.Transformer) -> None:
        super().__init__()
        self.transformer = transformer
        self.wkb = osmium.geom.WKBFactory()
        self.features: list[dict[str, Any]] = []
        self.entrances: list[dict[str, Any]] = []
        self.repaired_count = 0
        self.skipped: dict[str, int] = {}
        self.seen_area_keys: set[tuple[str, int]] = set()

    def _skip(self, reason: str) -> None:
        self.skipped[reason] = self.skipped.get(reason, 0) + 1

    def _to_local_metric(self, geom: shapely.Geometry) -> shapely.Geometry:
        def _xf(coords: np.ndarray) -> np.ndarray:
            e, n = self.transformer.transform(coords[:, 0], coords[:, 1])
            return np.column_stack((e - ORIGIN_EASTING, n - ORIGIN_NORTHING))

        return shapely.transform(geom, _xf, include_z=False)

    def _clean_geom(self, geom: shapely.Geometry, role: str) -> shapely.Geometry | None:
        if geom.is_empty:
            self._skip(f"{role}:empty_geometry")
            return None
        if not geom.is_valid:
            repaired = shapely.make_valid(geom)
            if repaired.is_empty or not repaired.is_valid:
                self._skip(f"{role}:unrecoverable_invalid")
                return None
            self.repaired_count += 1
            geom = repaired
        return geom

    def node(self, n: osmium.Node) -> None:
        if "entrance" in n.tags and n.location.valid():
            e, north = self.transformer.transform(n.location.lon, n.location.lat)
            x = e - ORIGIN_EASTING
            y = north - ORIGIN_NORTHING
            if -64.0 <= x <= DOMAIN_METERS + 64.0 and -64.0 <= y <= DOMAIN_METERS + 64.0:
                self.entrances.append({
                    "entity_id": f"node/{n.id}",
                    "x": float(x),
                    "y": float(y),
                    "entrance_type": str(n.tags.get("entrance", "yes")),
                })

    def way(self, w: osmium.Way) -> None:
        tags = {t.k: t.v for t in w.tags}
        hw = tags.get("highway")
        ww = tags.get("waterway")
        if not hw and not ww:
            return
        try:
            raw_wkb = self.wkb.create_linestring(w)
            geom = shapely.wkb.loads(raw_wkb)
        except Exception:
            self._skip("way:wkb_build_failed")
            return

        local_geom = self._to_local_metric(geom)
        domain_halo = box(-64.0, -64.0, DOMAIN_METERS + 64.0, DOMAIN_METERS + 64.0)
        if not local_geom.intersects(domain_halo):
            return

        if hw:
            is_tunnel = tags.get("tunnel", "no") not in ("no", "false", "0", "")
            layer_val = 0
            try:
                layer_val = int(tags.get("layer", "0"))
            except ValueError:
                layer_val = 0
            is_bridge = tags.get("bridge", "no") not in ("no", "false", "0", "") or layer_val > 0
            default_w = HIGHWAY_DEFAULT_WIDTHS.get(hw, 4.0)
            width_m, inferred_w = parse_width_meters(tags, default_w)
            poly = local_geom.buffer(width_m * 0.5, cap_style="round", join_style="round")
            poly = self._clean_geom(poly, "highway")
            if poly is None:
                return
            role = "bridge" if is_bridge else ("tunnel" if (is_tunnel or layer_val < 0) else "road")
            self.features.append({
                "entity_id": f"way/{w.id}:{role}",
                "source_type": "way",
                "source_id": w.id,
                "role": role,
                "geom": poly,
                "meta": {
                    "highway": hw,
                    "width_m": round(width_m, 2),
                    "inferred_width": inferred_w,
                    "surface": tags.get("surface", ""),
                    "bridge": is_bridge,
                    "tunnel": is_tunnel,
                },
            })
        elif ww and not w.is_closed():
            default_w = WATERWAY_DEFAULT_WIDTHS.get(ww, 2.5)
            width_m, inferred_w = parse_width_meters(tags, default_w)
            poly = local_geom.buffer(width_m * 0.5, cap_style="round", join_style="round")
            poly = self._clean_geom(poly, "waterway")
            if poly is None:
                return
            self.features.append({
                "entity_id": f"way/{w.id}:water",
                "source_type": "way",
                "source_id": w.id,
                "role": "water",
                "geom": poly,
                "meta": {"waterway": ww, "width_m": round(width_m, 2), "inferred_width": inferred_w},
            })

    def area(self, a: osmium.Area) -> None:
        tags = {t.k: t.v for t in a.tags}
        is_building = "building" in tags and tags.get("building") != "no"
        is_water = (
            tags.get("natural") == "water"
            or "water" in tags
            or tags.get("landuse") in ("reservoir", "basin")
            or tags.get("waterway") == "riverbank"
        )
        is_park = (
            tags.get("leisure") == "park"
            or tags.get("natural") == "wood"
            or tags.get("landuse") in ("forest", "grass", "meadow")
        )
        if not (is_building or is_water or is_park):
            return

        src_type = "way" if a.from_way() else "relation"
        src_id = a.orig_id()
        role = "building" if is_building else ("water" if is_water else "park")

        dedup_key = (f"{src_type}:{role}", src_id)
        if dedup_key in self.seen_area_keys:
            return
        self.seen_area_keys.add(dedup_key)

        try:
            raw_wkb = self.wkb.create_multipolygon(a)
            geom = shapely.wkb.loads(raw_wkb)
        except Exception:
            self._skip(f"{role}:wkb_build_failed")
            return

        local_geom = self._to_local_metric(geom)
        local_geom = self._clean_geom(local_geom, role)
        if local_geom is None:
            return

        domain_halo = box(-64.0, -64.0, DOMAIN_METERS + 64.0, DOMAIN_METERS + 64.0)
        if not local_geom.intersects(domain_halo):
            return

        meta: dict[str, Any] = {}
        if role == "building":
            levels, inferred_levels = parse_levels(tags)
            meta = {
                "building": tags.get("building", "yes"),
                "levels": levels,
                "inferred_levels": inferred_levels,
                "name": tags.get("name", ""),
                "entrances": [],
            }
        elif role == "water":
            meta = {"natural": tags.get("natural", ""), "water": tags.get("water", "")}
        else:
            meta = {"leisure": tags.get("leisure", ""), "landuse": tags.get("landuse", ""), "natural": tags.get("natural", "")}

        self.features.append({
            "entity_id": f"{src_type}/{src_id}:{role}",
            "source_type": src_type,
            "source_id": src_id,
            "role": role,
            "geom": local_geom,
            "meta": meta,
        })


def attach_building_entrances(features: list[dict[str, Any]], entrances: list[dict[str, Any]]) -> None:
    buildings = [f for f in features if f["role"] == "building"]
    if not buildings:
        return

    roads = [f["geom"] for f in features if f["role"] == "road"]
    road_tree = STRtree(roads) if roads else None

    for b in buildings:
        geom = b["geom"]
        matched: list[list[int]] = []
        for ent in entrances:
            pt = Point(ent["x"], ent["y"])
            if geom.distance(pt) <= 1.8:
                matched.append([int(math.floor(ent["x"])), int(math.floor(ent["y"]))])
        if matched:
            b["meta"]["entrances"] = sorted(matched)
            b["meta"]["inferred_entrance"] = False
        else:
            # Deterministic fallback entrance on perimeter nearest a nearby road (or south-center boundary).
            b["meta"]["inferred_entrance"] = True
            target_pt = None
            if road_tree is not None:
                c = geom.centroid
                near_idx = road_tree.nearest(c)
                if near_idx is not None:
                    near_road = roads[int(near_idx)]
                    p_on_b, _ = shapely.ops.nearest_points(geom.boundary, near_road)
                    target_pt = p_on_b
            if target_pt is None:
                minx, miny, maxx, maxy = geom.bounds
                target_pt, _ = shapely.ops.nearest_points(geom.boundary, Point((minx + maxx) * 0.5, miny - 1.0))
            b["meta"]["entrances"] = [[int(math.floor(target_pt.x)), int(math.floor(target_pt.y))]]


def rasterize_window(
    x0: int,
    y0: int,
    width: int,
    height: int,
    features: list[dict[str, Any]],
    tree: STRtree,
) -> tuple[np.ndarray, list[dict[str, Any]]]:
    """Deterministically rasterize a metric window [x0, x0+width) x [y0, y0+height).

    Uses tile-center sampling (tx+0.5, ty+0.5) and a 1-tile halo for building wall
    extraction so splitting into 64x64 chunks vs 256x256 blocks vs 128x128 monolithic
    windows produces bit-for-bit identical tiles.
    """
    grid = np.full((height, width), TILE_GRASS, dtype=np.uint8)
    query_box = box(float(x0) - 2.0, float(y0) - 2.0, float(x0 + width) + 2.0, float(y0 + height) + 2.0)
    cand_indices = tree.query(query_box)
    cand_features = [features[int(i)] for i in cand_indices]
    cand_features.sort(key=lambda f: f["entity_id"])

    by_role: dict[str, list[dict[str, Any]]] = {"water": [], "road": [], "building": [], "bridge": []}
    intersecting: list[dict[str, Any]] = []
    exact_box = box(float(x0), float(y0), float(x0 + width), float(y0 + height))
    for f in cand_features:
        if f["geom"].intersects(exact_box):
            intersecting.append(f)
        if f["role"] in by_role and f["geom"].intersects(query_box):
            by_role[f["role"]].append(f)

    def _paint_role(role_list: list[dict[str, Any]], tile_code: int) -> None:
        for f in role_list:
            g = f["geom"]
            minx, miny, maxx, maxy = g.bounds
            ix0 = max(x0, int(math.floor(minx)))
            ix1 = min(x0 + width, int(math.ceil(maxx)))
            iy0 = max(y0, int(math.floor(miny)))
            iy1 = min(y0 + height, int(math.ceil(maxy)))
            if ix1 <= ix0 or iy1 <= iy0:
                continue
            xs = np.arange(ix0, ix1, dtype=np.float64) + 0.5
            ys = np.arange(iy0, iy1, dtype=np.float64) + 0.5
            gx, gy = np.meshgrid(xs, ys)
            mask = shapely.contains_xy(g, gx, gy)
            sub = grid[(iy0 - y0):(iy1 - y0), (ix0 - x0):(ix1 - x0)]
            sub[mask] = tile_code

    # Layer 1: Water
    _paint_role(by_role["water"], TILE_WATER)
    # Layer 2: Non-bridge Roads
    _paint_role(by_role["road"], TILE_ROAD)

    # Layer 3: Buildings (with 1-tile halo for consistent border walls)
    for b in by_role["building"]:
        g = b["geom"]
        minx, miny, maxx, maxy = g.bounds
        ix0 = max(x0, int(math.floor(minx)))
        ix1 = min(x0 + width, int(math.ceil(maxx)))
        iy0 = max(y0, int(math.floor(miny)))
        iy1 = min(y0 + height, int(math.ceil(maxy)))
        if ix1 <= ix0 or iy1 <= iy0:
            continue

        # Evaluate 1 tile extra on all 4 sides using global geometry
        hx0, hx1 = ix0 - 1, ix1 + 1
        hy0, hy1 = iy0 - 1, iy1 + 1
        xs = np.arange(hx0, hx1, dtype=np.float64) + 0.5
        ys = np.arange(hy0, hy1, dtype=np.float64) + 0.5
        gx, gy = np.meshgrid(xs, ys)
        hmask = shapely.contains_xy(g, gx, gy)

        center = hmask[1:-1, 1:-1]
        all_neighbors_inside = (
            hmask[0:-2, 1:-1]
            & hmask[2:, 1:-1]
            & hmask[1:-1, 0:-2]
            & hmask[1:-1, 2:]
        )
        wall_mask = center & (~all_neighbors_inside)
        floor_mask = center & all_neighbors_inside

        # Identify wall cells that connect outside directly to interior FLOOR along a cardinal axis (never blocked corners).
        n_out = ~hmask[2:, 1:-1]
        s_out = ~hmask[0:-2, 1:-1]
        e_out = ~hmask[1:-1, 2:]
        w_out = ~hmask[1:-1, 0:-2]
        padded_floor = np.pad(floor_mask, 1, constant_values=False)
        n_floor = padded_floor[2:, 1:-1]
        s_floor = padded_floor[0:-2, 1:-1]
        e_floor = padded_floor[1:-1, 2:]
        w_floor = padded_floor[1:-1, 0:-2]
        passable_wall_mask = wall_mask & (
            (n_out & s_floor) | (s_out & n_floor) | (e_out & w_floor) | (w_out & e_floor)
        )

        sub = grid[(iy0 - y0):(iy1 - y0), (ix0 - x0):(ix1 - x0)]
        sub[floor_mask] = TILE_FLOOR
        sub[wall_mask] = TILE_WALL

        # Place door on passable wall tile nearest to entrance coordinate.
        for ex, ey in b["meta"].get("entrances", []):
            wy_idx, wx_idx = np.where(passable_wall_mask)
            if len(wx_idx) == 0:
                wy_idx, wx_idx = np.where(wall_mask)
            if len(wx_idx) > 0:
                wx_abs = wx_idx + ix0
                wy_abs = wy_idx + iy0
                d2 = (wx_abs - ex) ** 2 + (wy_abs - ey) ** 2
                best = int(np.argmin(d2))
                if d2[best] <= 16:  # within 4m snap tolerance
                    grid[wy_abs[best] - y0, wx_abs[best] - x0] = TILE_DOOR_CLOSED

    # Layer 4: Bridges override water & surface roads
    _paint_role(by_role["bridge"], TILE_BRIDGE)

    return grid, intersecting


def verify_128m_seam(features: list[dict[str, Any]], tree: STRtree) -> dict[str, Any]:
    """Section 4.3 check: compare 128x128m monolithic window vs four 64x64m chunks."""
    # Test around reference UIT coordinate x=960..1088, y=960..1088 (crosses chunk 15/16 boundaries!)
    x0, y0 = 960, 960
    mono, _ = rasterize_window(x0, y0, 128, 128, features, tree)

    assembled = np.zeros((128, 128), dtype=np.uint8)
    for cy in range(2):
        for cx in range(2):
            sub, _ = rasterize_window(x0 + cx * 64, y0 + cy * 64, 64, 64, features, tree)
            assembled[cy * 64:(cy + 1) * 64, cx * 64:(cx + 1) * 64] = sub

    mismatches = int(np.sum(mono != assembled))
    return {
        "window_origin_m": [x0, y0],
        "window_size_m": [128, 128],
        "mismatch_tiles": mismatches,
        "passed": mismatches == 0,
    }


def write_sqlite_and_dair(
    sqlite_path: Path,
    dair_path: Path,
    blocks: list[dict[str, Any]],
    features: list[dict[str, Any]],
    block_features: list[tuple[int, int, str]],
    meta_info: dict[str, str],
) -> None:
    if sqlite_path.exists():
        sqlite_path.unlink()

    conn = sqlite3.connect(str(sqlite_path))
    cur = conn.cursor()
    cur.execute("""
        CREATE TABLE block (
            bx INTEGER NOT NULL,
            by INTEGER NOT NULL,
            codec TEXT NOT NULL,
            raw_bytes INTEGER NOT NULL,
            payload BLOB NOT NULL,
            sha256_raw BLOB NOT NULL,
            PRIMARY KEY (bx, by)
        ) WITHOUT ROWID;
    """)
    cur.execute("""
        CREATE TABLE feature (
            entity_id TEXT PRIMARY KEY,
            role TEXT NOT NULL,
            geometry BLOB NOT NULL
        );
    """)
    cur.execute("""
        CREATE TABLE block_feature (
            bx INTEGER NOT NULL,
            by INTEGER NOT NULL,
            entity_id TEXT NOT NULL,
            PRIMARY KEY (bx, by, entity_id)
        ) WITHOUT ROWID;
    """)
    cur.execute("CREATE TABLE pack_meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);")

    for k, v in sorted(meta_info.items()):
        cur.execute("INSERT INTO pack_meta(key, value) VALUES (?, ?)", (k, str(v)))

    for blk in blocks:
        cur.execute(
            "INSERT INTO block(bx, by, codec, raw_bytes, payload, sha256_raw) VALUES (?, ?, ?, ?, ?, ?)",
            (blk["bx"], blk["by"], "zlib", blk["raw_bytes"], blk["payload"], blk["sha256_raw"]),
        )

    used_eids = {eid for _, _, eid in block_features}
    used_features = [f for f in features if f["entity_id"] in used_eids]
    used_features.sort(key=lambda f: f["entity_id"])

    feature_records_json: dict[str, bytes] = {}
    for f in used_features:
        minx, miny, maxx, maxy = f["geom"].bounds
        rec = {
            "entity_id": f["entity_id"],
            "role": f["role"],
            "bounds": [round(minx, 2), round(miny, 2), round(maxx, 2), round(maxy, 2)],
            "meta": f["meta"],
        }
        rec_bytes = json.dumps(rec, sort_keys=True, separators=(",", ":")).encode("utf-8")
        feature_records_json[f["entity_id"]] = rec_bytes
        cur.execute(
            "INSERT INTO feature(entity_id, role, geometry) VALUES (?, ?, ?)",
            (f["entity_id"], f["role"], rec_bytes),
        )

    for bx, by, eid in sorted(block_features):
        cur.execute(
            "INSERT INTO block_feature(bx, by, entity_id) VALUES (?, ?, ?)",
            (bx, by, eid),
        )

    conn.commit()
    conn.close()

    # Write zero-dependency Godot binary mirror (.dair) with identical block payloads.
    # Format:
    #   Magic: b"DAIR1\x00\x00\x00" (8 bytes)
    #   Header JSON len (uint32 LE) + Header JSON UTF-8
    #   Block count (uint32 LE)
    #   For each block: bx (int32), by (int32), raw_bytes (uint32), payload_len (uint32), sha256_raw (32 bytes), offset (uint64)
    #   Feature count (uint32 LE)
    #   For each feature: json_len (uint32), json_bytes
    #   BlockFeature count (uint32 LE)
    #   For each link: bx (int32), by (int32), eid_len (uint16), eid_utf8
    #   Followed by raw payload blobs at recorded offsets
    header_json = json.dumps(meta_info, sort_keys=True, separators=(",", ":")).encode("utf-8")
    feature_blobs = [feature_records_json[f["entity_id"]] for f in used_features]
    sorted_links = sorted(block_features)

    # Calculate header + index size to compute exact payload offsets
    dir_bytes = bytearray()
    dir_bytes.extend(b"DAIR1\x00\x00\x00")
    dir_bytes.extend(struct.pack("<I", len(header_json)))
    dir_bytes.extend(header_json)
    dir_bytes.extend(struct.pack("<I", len(blocks)))

    # Placeholder block table (each entry = 4+4+4+4+32+8 = 56 bytes)
    block_table_start = len(dir_bytes)
    dir_bytes.extend(b"\x00" * (len(blocks) * 56))

    dir_bytes.extend(struct.pack("<I", len(feature_blobs)))
    for fb in feature_blobs:
        dir_bytes.extend(struct.pack("<I", len(fb)))
        dir_bytes.extend(fb)

    dir_bytes.extend(struct.pack("<I", len(sorted_links)))
    for bx, by, eid in sorted_links:
        eb = eid.encode("utf-8")
        dir_bytes.extend(struct.pack("<iiH", bx, by, len(eb)))
        dir_bytes.extend(eb)

    payload_cursor = len(dir_bytes)
    payload_blobs = bytearray()
    for i, blk in enumerate(blocks):
        p = blk["payload"]
        entry = struct.pack(
            "<iiII32sQ",
            blk["bx"],
            blk["by"],
            blk["raw_bytes"],
            len(p),
            blk["sha256_raw"],
            payload_cursor,
        )
        pos = block_table_start + i * 56
        dir_bytes[pos:pos + 56] = entry
        payload_blobs.extend(p)
        payload_cursor += len(p)

    with open(dair_path, "wb") as f:
        f.write(dir_bytes)
        f.write(payload_blobs)


def build_pack(snapshot_path: Path, out_dir: Path) -> dict[str, Any]:
    t0 = time.perf_counter()
    raw_bytes_file = snapshot_path.read_bytes()
    snapshot_sha256 = hashlib.sha256(raw_bytes_file).hexdigest()

    transformer = pyproj.Transformer.from_crs("EPSG:4326", CRS_EPSG, always_xy=True)
    extractor = OsmExtractor(transformer)
    extractor.apply_file(str(snapshot_path), locations=True)
    attach_building_entrances(extractor.features, extractor.entrances)

    extractor.features.sort(key=lambda f: f["entity_id"])
    geoms = [f["geom"] for f in extractor.features]
    tree = STRtree(geoms)

    seam_result = verify_128m_seam(extractor.features, tree)
    if not seam_result["passed"]:
        raise RuntimeError(f"128x128m seam check failed: {seam_result}")

    blocks: list[dict[str, Any]] = []
    block_features: list[tuple[int, int, str]] = []
    total_raw = 0
    total_compressed = 0
    tile_histogram: dict[int, int] = {}

    for by in range(BLOCKS_PER_AXIS):
        for bx in range(BLOCKS_PER_AXIS):
            grid, intersecting = rasterize_window(
                bx * BLOCK_SIZE,
                by * BLOCK_SIZE,
                BLOCK_SIZE,
                BLOCK_SIZE,
                extractor.features,
                tree,
            )
            raw_payload = grid.tobytes(order="C")
            compressed_payload = zlib.compress(raw_payload, level=6)
            sha_raw = hashlib.sha256(raw_payload).digest()

            blocks.append({
                "bx": bx,
                "by": by,
                "raw_bytes": len(raw_payload),
                "payload": compressed_payload,
                "sha256_raw": sha_raw,
            })
            total_raw += len(raw_payload)
            total_compressed += len(compressed_payload)

            unique_vals, counts = np.unique(grid, return_counts=True)
            for uv, cnt in zip(unique_vals.tolist(), counts.tolist()):
                tile_histogram[uv] = tile_histogram.get(uv, 0) + cnt

            for f in intersecting:
                block_features.append((bx, by, f["entity_id"]))

    out_dir.mkdir(parents=True, exist_ok=True)
    sqlite_path = out_dir / f"{REGION_ID}.sqlite"
    dair_path = out_dir / f"{REGION_ID}.dair"
    report_path = out_dir / f"{REGION_ID}.report.json"

    meta_info = {
        "region_id": REGION_ID,
        "crs": CRS_EPSG,
        "origin_easting": str(int(ORIGIN_EASTING)),
        "origin_northing": str(int(ORIGIN_NORTHING)),
        "domain_meters": str(DOMAIN_METERS),
        "chunk_size": str(CHUNK_SIZE),
        "block_chunks": str(BLOCK_CHUNKS),
        "snapshot_file": snapshot_path.name,
        "snapshot_sha256": snapshot_sha256,
        "schema_version": "1",
    }

    write_sqlite_and_dair(sqlite_path, dair_path, blocks, extractor.features, block_features, meta_info)

    # Verify SQLite block decompression & SHA-256 integrity
    conn = sqlite3.connect(str(sqlite_path))
    rows = conn.execute("SELECT bx, by, raw_bytes, payload, sha256_raw FROM block ORDER BY bx, by").fetchall()
    assert len(rows) == BLOCKS_PER_AXIS * BLOCKS_PER_AXIS
    for _, _, rb, pl, sha in rows:
        decomp = zlib.decompress(pl)
        assert len(decomp) == rb
        assert hashlib.sha256(decomp).digest() == sha
    conn.close()

    role_counts: dict[str, int] = {}
    for f in extractor.features:
        r = f["role"]
        role_counts[r] = role_counts.get(r, 0) + 1

    elapsed_s = round(time.perf_counter() - t0, 3)
    report = {
        "region_id": REGION_ID,
        "crs": CRS_EPSG,
        "origin": [ORIGIN_EASTING, ORIGIN_NORTHING],
        "domain_meters": DOMAIN_METERS,
        "chunks_total": (DOMAIN_METERS // CHUNK_SIZE) ** 2,
        "blocks_total": len(blocks),
        "snapshot_path": str(snapshot_path.as_posix()),
        "snapshot_sha256": snapshot_sha256,
        "tools": {
            "osmium": importlib.metadata.version("osmium"),
            "pyproj": getattr(pyproj, "__version__", "unknown"),
            "shapely": getattr(shapely, "__version__", "unknown"),
        },
        "feature_counts_by_role": role_counts,
        "entrances_osm": len(extractor.entrances),
        "repaired_geometries": extractor.repaired_count,
        "skipped_geometries": extractor.skipped,
        "tile_histogram": tile_histogram,
        "seam_check": seam_result,
        "sqlite_pack_bytes": sqlite_path.stat().st_size,
        "dair_pack_bytes": dair_path.stat().st_size,
        "raw_grid_bytes": total_raw,
        "compressed_blocks_bytes": total_compressed,
        "sqlite_sha256": hashlib.sha256(sqlite_path.read_bytes()).hexdigest(),
        "dair_sha256": hashlib.sha256(dair_path.read_bytes()).hexdigest(),
        "build_seconds": elapsed_s,
    }
    report_path.write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")
    return report


def main() -> None:
    parser = argparse.ArgumentParser(description="Build UIT / Asia region SQLite & DAIR pack from OSM snapshot.")
    parser.add_argument("--snapshot", default="data/gis/raw/uit_snapshot.osm", help="Input .osm or .osm.pbf snapshot")
    parser.add_argument("--out-dir", default="data/packs", help="Output directory for .sqlite, .dair, and .report.json")
    args = parser.parse_args()

    report = build_pack(Path(args.snapshot), Path(args.out_dir))
    print(json.dumps(report, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
