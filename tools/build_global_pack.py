#!/usr/bin/env python3
"""Compile Natural Earth worldwide country boundaries into global streaming & strategic map packs.

Outputs into data/packs/:
  - global_land.bin      : Hierarchical 16,384m macro grid + lazy-compressed 64m coastal bitmasks.
  - global_map.png       : 10 km/px strategic world basemap with biome shading.
  - global_metadata.json : Projection constants, ~250 countries, 140+ world cities, borders.
"""

from __future__ import annotations

import json
import math
import struct
import time
import zlib
from pathlib import Path

import pyproj
import shapefile
from PIL import Image, ImageDraw
from shapely.geometry import MultiPolygon, Polygon, box, shape
from shapely.ops import transform as shp_transform
from shapely.ops import unary_union
from shapely.strtree import STRtree

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "data" / "packs"
BOUNDARY_ZIP = ROOT / ".integration" / "archives" / "country-boundaries.zip"

BLOCK_M = 16384  # 256 * 64 m chunks per macro cell
CHUNK_M = 64
ORIGIN_UTM = (695424.0, 1201152.0)

BIOME_COLORS: dict[str, tuple[int, int, int]] = {
    "tropical": (42, 82, 56),
    "monsoon": (48, 84, 54),
    "temperate": (46, 80, 60),
    "boreal": (36, 66, 54),
    "steppe": (66, 78, 56),
    "highland": (74, 78, 76),
    "arid": (84, 78, 58),
    "desert": (96, 86, 62),
}

DESERT_ISOS = {
    "SAU", "ARE", "QAT", "KWT", "BHR", "OMN", "YEM", "EGY", "LBY", "DZA",
    "MRT", "MLI", "NER", "TCD", "SDN", "SOM", "DJI", "ESH", "TKM", "NAM", "BWA",
}
ARID_ISOS = {
    "AFG", "IRN", "IRQ", "JOR", "ISR", "PSX", "LBN", "SYR", "TUR", "CYP",
    "PAK", "UZB", "AZE", "MAR", "TUN", "MEX", "AUS",
}
HIGHLAND_ISOS = {"NPL", "BTN", "GEO", "ARM", "KGZ", "TJK", "CHE", "AUT", "BOL", "PER", "ETH"}
STEPPE_ISOS = {"MNG", "KAZ", "UKR", "ARG", "ZAF"}
BOREAL_ISOS = {"RUS", "CAN", "FIN", "SWE", "NOR", "ISL", "GRL"}

# Global cities (lat, lon, display_name, iso, tier) tier 1 = mega/capital, tier 2 = regional
WORLD_CITIES: list[list] = [
    # Vietnam & Asia
    [21.0285, 105.8542, "Hà Nội", "VNM", 1],
    [10.7758, 106.7010, "TP. Hồ Chí Minh", "VNM", 1],
    [16.0677, 108.2208, "Đà Nẵng", "VNM", 2],
    [13.7563, 100.5018, "Bangkok", "THA", 1],
    [17.9757, 102.6331, "Viêng Chăn", "LAO", 1],
    [11.5564, 104.9282, "Phnôm Pênh", "KHM", 1],
    [16.8409, 96.1735, "Yangon", "MMR", 1],
    [3.1390, 101.6869, "Kuala Lumpur", "MYS", 1],
    [1.3521, 103.8198, "Singapore", "SGP", 1],
    [-6.2088, 106.8456, "Jakarta", "IDN", 1],
    [14.5995, 120.9842, "Manila", "PHL", 1],
    [39.9042, 116.4074, "Bắc Kinh", "CHN", 1],
    [31.2304, 121.4737, "Thượng Hải", "CHN", 1],
    [23.1291, 113.2644, "Quảng Châu", "CHN", 1],
    [30.5728, 104.0668, "Thành Đô", "CHN", 2],
    [22.3193, 114.1694, "Hồng Kông", "HKG", 1],
    [25.0330, 121.5654, "Đài Bắc", "TWN", 1],
    [35.6762, 139.6503, "Tokyo", "JPN", 1],
    [34.6937, 135.5023, "Osaka", "JPN", 2],
    [37.5665, 126.9780, "Seoul", "KOR", 1],
    [39.0392, 125.7625, "Bình Nhưỡng", "PRK", 2],
    [47.8864, 106.9057, "Ulaanbaatar", "MNG", 1],
    [28.6139, 77.2090, "New Delhi", "IND", 1],
    [19.0760, 72.8777, "Mumbai", "IND", 1],
    [12.9716, 77.5946, "Bengaluru", "IND", 2],
    [22.5726, 88.3639, "Kolkata", "IND", 2],
    [24.8607, 67.0011, "Karachi", "PAK", 1],
    [33.6844, 73.0479, "Islamabad", "PAK", 2],
    [23.8103, 90.4125, "Dhaka", "BGD", 1],
    [27.7172, 85.3240, "Kathmandu", "NPL", 2],
    [6.9271, 79.8612, "Colombo", "LKA", 2],
    [34.5553, 69.2075, "Kabul", "AFG", 2],
    [35.6892, 51.3890, "Tehran", "IRN", 1],
    [33.3152, 44.3661, "Baghdad", "IRQ", 1],
    [24.7136, 46.6753, "Riyadh", "SAU", 1],
    [25.2048, 55.2708, "Dubai", "ARE", 1],
    [32.0853, 34.7818, "Tel Aviv", "ISR", 2],
    [39.9334, 32.8597, "Ankara", "TUR", 1],
    [41.0082, 28.9784, "Istanbul", "TUR", 1],
    [51.1694, 71.4491, "Astana", "KAZ", 1],
    [41.2995, 69.2401, "Tashkent", "UZB", 2],
    [55.0084, 82.9357, "Novosibirsk", "RUS", 1],
    [43.1155, 131.8855, "Vladivostok", "RUS", 2],
    # Europe
    [55.7558, 37.6173, "Moscow", "RUS", 1],
    [59.9343, 30.3351, "Saint Petersburg", "RUS", 2],
    [51.5074, -0.1278, "London", "GBR", 1],
    [48.8566, 2.3522, "Paris", "FRA", 1],
    [52.5200, 13.4050, "Berlin", "DEU", 1],
    [48.1351, 11.5820, "Munich", "DEU", 2],
    [40.4168, -3.7038, "Madrid", "ESP", 1],
    [41.3851, 2.1734, "Barcelona", "ESP", 2],
    [38.7223, -9.1393, "Lisbon", "PRT", 1],
    [41.9028, 12.4964, "Rome", "ITA", 1],
    [45.4642, 9.1900, "Milan", "ITA", 2],
    [52.3676, 4.9041, "Amsterdam", "NLD", 1],
    [50.8503, 4.3517, "Brussels", "BEL", 2],
    [47.3769, 8.5417, "Zurich", "CHE", 2],
    [48.2082, 16.3738, "Vienna", "AUT", 1],
    [50.0755, 14.4378, "Prague", "CZE", 2],
    [52.2297, 21.0122, "Warsaw", "POL", 1],
    [50.4501, 30.5234, "Kyiv", "UKR", 1],
    [47.4979, 19.0402, "Budapest", "HUN", 2],
    [44.4268, 26.1025, "Bucharest", "ROU", 2],
    [37.9838, 23.7275, "Athens", "GRC", 1],
    [59.3293, 18.0686, "Stockholm", "SWE", 1],
    [59.9139, 10.7522, "Oslo", "NOR", 1],
    [60.1699, 24.9384, "Helsinki", "FIN", 1],
    [55.6761, 12.5683, "Copenhagen", "DNK", 2],
    [53.3498, -6.2603, "Dublin", "IRL", 2],
    [64.1466, -21.9426, "Reykjavik", "ISL", 2],
    # Africa
    [30.0444, 31.2357, "Cairo", "EGY", 1],
    [33.5731, -7.5898, "Casablanca", "MAR", 1],
    [36.7538, 3.0588, "Algiers", "DZA", 1],
    [36.8065, 10.1815, "Tunis", "TUN", 2],
    [6.5244, 3.3792, "Lagos", "NGA", 1],
    [5.6037, -0.1870, "Accra", "GHA", 2],
    [14.7167, -17.4677, "Dakar", "SEN", 2],
    [9.0320, 38.7469, "Addis Ababa", "ETH", 1],
    [-1.2921, 36.8219, "Nairobi", "KEN", 1],
    [-6.7924, 39.2083, "Dar es Salaam", "TZA", 2],
    [-4.4419, 15.2663, "Kinshasa", "COD", 1],
    [-8.8390, 13.2894, "Luanda", "AGO", 2],
    [-26.2041, 28.0473, "Johannesburg", "ZAF", 1],
    [-33.9249, 18.4241, "Cape Town", "ZAF", 1],
    [-18.8792, 47.5079, "Antananarivo", "MDG", 2],
    # North & Central America
    [40.7128, -74.0060, "New York", "USA", 1],
    [34.0522, -118.2437, "Los Angeles", "USA", 1],
    [41.8781, -87.6298, "Chicago", "USA", 1],
    [29.7604, -95.3698, "Houston", "USA", 2],
    [37.7749, -122.4194, "San Francisco", "USA", 1],
    [47.6062, -122.3321, "Seattle", "USA", 2],
    [25.7617, -80.1918, "Miami", "USA", 2],
    [38.9072, -77.0369, "Washington D.C.", "USA", 1],
    [43.6532, -79.3832, "Toronto", "CAN", 1],
    [45.5017, -73.5673, "Montreal", "CAN", 2],
    [49.2827, -123.1207, "Vancouver", "CAN", 1],
    [19.4326, -99.1332, "Mexico City", "MEX", 1],
    [20.6597, -103.3496, "Guadalajara", "MEX", 2],
    [23.1136, -82.3666, "Havana", "CUB", 1],
    [8.9824, -79.5199, "Panama City", "PAN", 2],
    [9.9281, -84.0907, "San José", "CRI", 2],
    # South America
    [-23.5505, -46.6333, "São Paulo", "BRA", 1],
    [-22.9068, -43.1729, "Rio de Janeiro", "BRA", 1],
    [-15.7975, -47.8919, "Brasília", "BRA", 2],
    [-34.6037, -58.3816, "Buenos Aires", "ARG", 1],
    [-33.4489, -70.6693, "Santiago", "CHL", 1],
    [-12.0464, -77.0428, "Lima", "PER", 1],
    [4.7110, -74.0721, "Bogotá", "COL", 1],
    [10.4806, -66.9036, "Caracas", "VEN", 1],
    [-0.1807, -78.4678, "Quito", "ECU", 2],
    [-16.4897, -68.1193, "La Paz", "BOL", 2],
    # Oceania
    [-33.8688, 151.2093, "Sydney", "AUS", 1],
    [-37.8136, 144.9631, "Melbourne", "AUS", 1],
    [-27.4698, 153.0251, "Brisbane", "AUS", 2],
    [-31.9505, 115.8605, "Perth", "AUS", 2],
    [-36.8485, 174.7633, "Auckland", "NZL", 1],
    [-41.2865, 174.7762, "Wellington", "NZL", 2],
    [-9.4438, 147.1803, "Port Moresby", "PNG", 2],
]


def infer_biome(iso: str, lat: float) -> str:
    if iso in DESERT_ISOS:
        return "desert"
    if iso in ARID_ISOS:
        return "arid"
    if iso in HIGHLAND_ISOS:
        return "highland"
    if iso in STEPPE_ISOS:
        return "steppe"
    if iso in BOREAL_ISOS:
        return "boreal"
    alat = abs(lat)
    if alat < 22.0:
        return "tropical"
    if alat < 52.0:
        return "temperate"
    return "boreal"


def make_projector():
    t_utm = pyproj.Transformer.from_crs(4326, 32648, always_xy=True)
    origin_lon, origin_lat = t_utm.transform(ORIGIN_UTM[0], ORIGIN_UTM[1], direction="INVERSE")
    merc_r = 6378137.0 * math.cos(math.radians(origin_lat))
    origin_merc_y = math.asinh(math.tan(math.radians(origin_lat)))

    def wgs_to_world(lon: float, lat: float) -> tuple[float, float]:
        lat = max(-80.0, min(80.0, lat))
        x = merc_r * math.radians(lon - origin_lon)
        y = merc_r * (math.asinh(math.tan(math.radians(lat))) - origin_merc_y)
        return x, y

    return t_utm, origin_lon, origin_lat, merc_r, origin_merc_y, wgs_to_world


def iter_polygons(geom):
    if geom.is_empty:
        return
    if isinstance(geom, Polygon):
        yield geom
    elif isinstance(geom, MultiPolygon):
        for g in geom.geoms:
            if not g.is_empty:
                yield g
    else:
        for g in getattr(geom, "geoms", []):
            yield from iter_polygons(g)


def draw_shapely_geom(draw: ImageDraw.ImageDraw, geom, fill, to_px, outline=None, width=1):
    for poly in iter_polygons(geom):
        ext = [to_px(x, y) for x, y in poly.exterior.coords]
        if len(ext) >= 3:
            draw.polygon(ext, fill=fill, outline=outline)
            if outline is not None and width > 1:
                draw.line(ext + [ext[0]], fill=outline, width=width)
        for hole in poly.interiors:
            hpts = [to_px(x, y) for x, y in hole.coords]
            if len(hpts) >= 3:
                draw.polygon(hpts, fill=0 if isinstance(fill, int) else (10, 30, 46))


def main() -> None:
    t0 = time.time()
    t_utm, origin_lon, origin_lat, merc_r, origin_merc_y, wgs_to_world = make_projector()
    sf = shapefile.Reader(str(BOUNDARY_ZIP))
    fields = [f[0] for f in sf.fields[1:]]
    iiso = fields.index("ADM0_A3")
    iname = fields.index("NAME")
    iname_vi = fields.index("NAME_VI") if "NAME_VI" in fields else -1
    ipop = fields.index("POP_EST") if "POP_EST" in fields else -1

    records: list[dict] = []
    cid_counter = 1
    world_box = box(-179.9, -60.0, 179.9, 80.0)
    for rec, shp in zip(sf.records(), sf.shapes()):
        iso = str(rec[iiso])
        if iso in ("ATA", "IOA"):
            continue
        pop = float(rec[ipop]) if ipop >= 0 and rec[ipop] is not None else 0.0
        if pop < 1000.0 and cid_counter > 220:
            continue
        geom = shape(shp.__geo_interface__).buffer(0).intersection(world_box).simplify(0.002, preserve_topology=True)
        if geom.is_empty:
            continue
        if cid_counter > 255:
            continue
        name_en = str(rec[iname])
        name_vi = str(rec[iname_vi]).strip() if iname_vi >= 0 and rec[iname_vi] else ""
        display_name = name_vi if name_vi else name_en
        rep = geom.representative_point()
        biome = infer_biome(iso, rep.y)
        records.append({
            "id": cid_counter,
            "iso": iso,
            "name": display_name,
            "name_en": name_en,
            "biome": biome,
            "geom": geom,
        })
        cid_counter += 1

    print(f"Loaded {len(records)} global regions in {time.time() - t0:.2f}s")

    min_x, min_y = math.inf, math.inf
    max_x, max_y = -math.inf, -math.inf
    for item in records:
        x0, y0, x1, y1 = item["geom"].bounds
        for lo in (x0, x1):
            for la in (y0, y1):
                mx, my = wgs_to_world(lo, la)
                min_x = min(min_x, mx)
                max_x = max(max_x, mx)
                min_y = min(min_y, my)
                max_y = max(max_y, my)

    bx_min = math.floor(min_x / BLOCK_M) - 2
    by_min = math.floor(min_y / BLOCK_M) - 2
    bx_max = math.ceil(max_x / BLOCK_M) + 2
    by_max = math.ceil(max_y / BLOCK_M) + 2
    grid_w = bx_max - bx_min
    grid_h = by_max - by_min
    print(f"Global macro grid: {grid_w} x {grid_h} ({BLOCK_M}m cells), bx=[{bx_min}..{bx_max}), by=[{by_min}..{by_max})")

    def poly_to_world(x, y, z=None):
        if hasattr(x, "__iter__"):
            out_x, out_y = [], []
            for lo, la in zip(x, y):
                mx, my = wgs_to_world(lo, la)
                out_x.append(mx)
                out_y.append(my)
            return (out_x, out_y)
        return wgs_to_world(x, y)

    for item in records:
        item["world_geom"] = shp_transform(poly_to_world, item["geom"]).buffer(0)

    # 1. Rasterize country_id macro grid (4x subpixel = 4,096m px)
    sub = 4
    macro_img = Image.new("L", (grid_w * sub, grid_h * sub), 0)
    macro_draw = ImageDraw.Draw(macro_img)

    def world_to_macro_px(mx: float, my: float) -> tuple[float, float]:
        return ((mx / BLOCK_M) - bx_min) * sub, ((my / BLOCK_M) - by_min) * sub

    for item in records:
        draw_shapely_geom(macro_draw, item["world_geom"], item["id"], world_to_macro_px)

    sub_bytes = macro_img.tobytes()
    stride_sub = grid_w * sub

    macro_country = bytearray(grid_w * grid_h)
    macro_mask = bytearray(grid_w * grid_h)
    coastal_cells: list[tuple[int, int]] = []
    playable_cells: list[tuple[int, int]] = []

    raw_hits = bytearray(grid_w * grid_h)
    for gy in range(grid_h):
        for gx in range(grid_w):
            idx = gy * grid_w + gx
            c_votes: dict[int, int] = {}
            hits = 0
            for sy in range(sub):
                row_off = (gy * sub + sy) * stride_sub + gx * sub
                for sx in range(sub):
                    cid = sub_bytes[row_off + sx]
                    if cid > 0:
                        hits += 1
                        c_votes[cid] = c_votes.get(cid, 0) + 1
            raw_hits[idx] = hits
            if c_votes:
                macro_country[idx] = max(c_votes, key=c_votes.get)

    for gy in range(grid_h):
        for gx in range(grid_w):
            idx = gy * grid_w + gx
            hits = raw_hits[idx]
            has_sea_neighbor = False
            for ny in range(max(0, gy - 1), min(grid_h, gy + 2)):
                for nx in range(max(0, gx - 1), min(grid_w, gx + 2)):
                    if raw_hits[ny * grid_w + nx] < sub * sub:
                        has_sea_neighbor = True
                        break
                if has_sea_neighbor:
                    break
            if hits == 0 and not has_sea_neighbor:
                continue
            if hits == sub * sub and not has_sea_neighbor:
                macro_mask[idx] = 1
                playable_cells.append((bx_min + gx, by_min + gy))
            elif hits > 0 or has_sea_neighbor:
                if hits == 0:
                    continue
                macro_mask[idx] = 2
                coastal_cells.append((bx_min + gx, by_min + gy))
                playable_cells.append((bx_min + gx, by_min + gy))

    print(f"Classified macro cells: {len(playable_cells):,} land, {len(coastal_cells):,} coastal/border")

    # Group coastal cells into 16x16 macro-cell super-tiles (4096x4096 1-bit image = 2 MB)
    # so each country polygon is drawn only once per super-tile instead of per 16km cell!
    poly_list: list[tuple[tuple[float, float, float, float], Polygon, int]] = []
    for item in records:
        for poly in iter_polygons(item["world_geom"]):
            poly_list.append((poly.bounds, poly, item["id"]))
    poly_geoms = [p[1] for p in poly_list]
    tree = STRtree(poly_geoms)

    SUPER = 16
    super_groups: dict[tuple[int, int], list[tuple[int, int]]] = {}
    for bx, by in coastal_cells:
        sx = math.floor((bx - bx_min) / SUPER)
        sy = math.floor((by - by_min) / SUPER)
        super_groups.setdefault((sx, sy), []).append((bx, by))

    coast_entries: list[tuple[int, int, bytes]] = []
    nonempty_coast = 0
    done_groups = 0
    total_groups = len(super_groups)
    print(f"Rasterizing {len(coastal_cells):,} coastal cells across {total_groups:,} super-tiles...", flush=True)

    for (sx, sy), cells_in_group in super_groups.items():
        done_groups += 1
        if done_groups % 150 == 0 or done_groups == total_groups:
            print(f"  super-tile {done_groups}/{total_groups} ({nonempty_coast:,} coast masks)...", flush=True)
        gbx0 = bx_min + sx * SUPER
        gby0 = by_min + sy * SUPER
        gx0 = gbx0 * BLOCK_M
        gy0 = gby0 * BLOCK_M
        gx1 = gx0 + SUPER * BLOCK_M
        gy1 = gy0 + SUPER * BLOCK_M
        super_box = box(gx0 - 128, gy0 - 128, gx1 + 128, gy1 + 128)
        hit_indices = tree.query(super_box)
        if len(hit_indices) == 0:
            for bx, by in cells_in_group:
                idx = (by - by_min) * grid_w + (bx - bx_min)
                macro_mask[idx] = 0
                macro_country[idx] = 0
            continue

        simg = Image.new("1", (SUPER * 256, SUPER * 256), 0)
        sdraw = ImageDraw.Draw(simg)

        def super_to_px(mx: float, my: float, ox=gx0, oy=gy0) -> tuple[float, float]:
            return (mx - ox) / CHUNK_M, (my - oy) / CHUNK_M

        best_cid_default = 0
        for gi in hit_indices:
            b, poly, cid = poly_list[gi]
            if b[2] < gx0 - 128 or b[0] > gx1 + 128 or b[3] < gy0 - 128 or b[1] > gy1 + 128:
                continue
            draw_shapely_geom(sdraw, poly, 1, super_to_px)
            if best_cid_default == 0:
                best_cid_default = cid

        for bx, by in cells_in_group:
            gx = bx - bx_min
            gy = by - by_min
            idx = gy * grid_w + gx
            lx = (bx - gbx0) * 256
            ly = (by - gby0) * 256
            raw_mask = simg.crop((lx, ly, lx + 256, ly + 256)).tobytes()
            if raw_mask == b"\x00" * 8192:
                macro_mask[idx] = 0
                macro_country[idx] = 0
                continue
            if raw_mask == b"\xff" * 8192:
                macro_mask[idx] = 1
                if macro_country[idx] == 0:
                    macro_country[idx] = best_cid_default
                continue
            if macro_country[idx] == 0:
                macro_country[idx] = best_cid_default
            coast_entries.append((bx, by, zlib.compress(raw_mask, 6)))
            nonempty_coast += 1

    print(f"Rasterized {nonempty_coast:,} exact 64m coastal masks in {time.time() - t0:.2f}s", flush=True)

    comp_country = zlib.compress(bytes(macro_country), 6)
    comp_mask = zlib.compress(bytes(macro_mask), 6)
    play_buf = bytearray()
    for pbx, pby in playable_cells:
        play_buf.extend(struct.pack("<hh", pbx - bx_min, pby - by_min))
    comp_play = zlib.compress(bytes(play_buf), 6)

    coast_entries.sort(key=lambda e: (e[0], e[1]))
    header_size = struct.calcsize("<6sHiiiiIIIII")
    index_offset = header_size + len(comp_country) + len(comp_mask) + len(comp_play)
    blob_cursor = index_offset + len(coast_entries) * 20

    global_bin_path = OUT / "global_land.bin"
    with global_bin_path.open("wb") as f:
        f.write(struct.pack(
            "<6sHiiiiIIIII",
            b"GLBL1\x00", 1, bx_min, by_min, grid_w, grid_h,
            len(coast_entries), len(playable_cells),
            len(comp_country), len(comp_mask), len(comp_play),
        ))
        f.write(comp_country)
        f.write(comp_mask)
        f.write(comp_play)
        for bx, by, blob in coast_entries:
            f.write(struct.pack("<iiQI", bx, by, blob_cursor, len(blob)))
            blob_cursor += len(blob)
        for _, _, blob in coast_entries:
            f.write(blob)
    print(f"Wrote {global_bin_path.name}: {global_bin_path.stat().st_size / (1024*1024):.2f} MB")

    # 3. Render Strategic World Map PNG (12 km/px -> ~3,280 x 2,580 px)
    px_m = 12000.0
    map_x0 = bx_min * BLOCK_M
    map_y0 = by_min * BLOCK_M
    map_w_m = grid_w * BLOCK_M
    map_h_m = grid_h * BLOCK_M
    img_w = max(512, math.ceil(map_w_m / px_m))
    img_h = max(512, math.ceil(map_h_m / px_m))
    map_img = Image.new("RGBA", (img_w, img_h), (10, 30, 46, 255))

    def world_to_map_px(mx: float, my: float) -> tuple[float, float]:
        return (mx - map_x0) / px_m, (map_y0 + map_h_m - my) / px_m

    shelf_mask = Image.new("L", (img_w, img_h), 0)
    sdraw = ImageDraw.Draw(shelf_mask)
    for item in records:
        draw_shapely_geom(sdraw, item["world_geom"].buffer(64000.0), 1, world_to_map_px)
    shelf_layer = Image.new("RGBA", (img_w, img_h), (18, 52, 72, 255))
    map_img.paste(shelf_layer, (0, 0), shelf_mask.point(lambda p: 165 if p else 0))

    mdraw = ImageDraw.Draw(map_img)
    for item in records:
        col = BIOME_COLORS.get(item["biome"], (44, 78, 58))
        draw_shapely_geom(mdraw, item["world_geom"], col + (255,), world_to_map_px, outline=(28, 58, 52, 255))

    for lat, lon, _, _, tier in WORLD_CITIES:
        mx, my = wgs_to_world(lon, lat)
        px, py = world_to_map_px(mx, my)
        r = 2 if tier == 1 else 1
        mdraw.ellipse((px - r, py - r, px + r, py + r), fill=(240, 188, 82, 220))

    global_png_path = OUT / "global_map.png"
    map_img.save(global_png_path, optimize=True)
    print(f"Wrote {global_png_path.name} ({img_w}x{img_h}): {global_png_path.stat().st_size / 1024:.1f} KB")

    # 4. Extract simplified vector borders & metadata JSON
    borders: list[list[list[float]]] = []
    for item in records:
        simp = item["geom"].simplify(0.15, preserve_topology=True)
        for poly in iter_polygons(simp):
            pts = []
            for lo, la in poly.exterior.coords:
                mx, my = wgs_to_world(lo, la)
                pts.append([round(mx / 500.0) * 500, round(my / 500.0) * 500])
            if len(pts) >= 3:
                borders.append(pts)

    countries_meta = []
    for item in records:
        c = item["geom"].representative_point()
        cmx, cmy = wgs_to_world(c.x, c.y)
        countries_meta.append({
            "id": item["id"],
            "iso": item["iso"],
            "name": item["name"],
            "biome": item["biome"],
            "label_m": [round(cmx), round(cmy)],
            "area_deg": round(item["geom"].area, 2),
        })

    meta = {
        "crs": "GLOBAL_MERCATOR",
        "origin_lon": origin_lon,
        "origin_lat": origin_lat,
        "merc_r": merc_r,
        "origin_merc_y": origin_merc_y,
        "utm48_origin_easting": ORIGIN_UTM[0],
        "utm48_origin_northing": ORIGIN_UTM[1],
        "block_m": BLOCK_M,
        "bx_min": bx_min,
        "by_min": by_min,
        "grid_w": grid_w,
        "grid_h": grid_h,
        "map_bounds_m": [map_x0, map_y0, map_x0 + img_w * px_m, map_y0 + img_h * px_m],
        "countries": countries_meta,
        "cities": WORLD_CITIES,
        "borders": borders,
    }
    global_meta_path = OUT / "global_metadata.json"
    global_meta_path.write_text(json.dumps(meta, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(f"Wrote {global_meta_path.name}: {global_meta_path.stat().st_size / 1024:.1f} KB (total {time.time() - t0:.2f}s)")


if __name__ == "__main__":
    main()
