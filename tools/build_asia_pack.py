#!/usr/bin/env python3
"""Compile Natural Earth Asian country boundaries into pan-Asia streaming & strategic map packs.

Outputs into data/packs/:
  - asia_land.bin      : Hierarchical 16,384m macro grid + lazy-compressed 64m coastal bitmasks.
  - asia_map.png       : 6 km/px strategic continental basemap with biome shading & VN vector density.
  - asia_metadata.json : Projection constants, country catalog, Asian cities, VN provinces, borders.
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
from shapely.geometry import MultiPolygon, Polygon, box
from shapely.ops import unary_union
from shapely.prepared import prep

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "data" / "packs"
BOUNDARY_ZIP = ROOT / ".integration" / "country-boundaries.zip"
VN_IDX = OUT / "vietnam_vectors.idx"

BLOCK_M = 16384  # 256 * 64 m chunks per macro cell
CHUNK_M = 64
ORIGIN_UTM = (695424.0, 1201152.0)

# Bilingual Vietnamese/English names, capitals & biome hints for major Asian countries
COUNTRY_INFO: dict[str, tuple[str, str, str]] = {
    "VNM": ("Việt Nam", "Hà Nội", "tropical"),
    "THA": ("Thái Lan", "Bangkok", "tropical"),
    "LAO": ("Lào", "Viêng Chăn", "tropical"),
    "KHM": ("Campuchia", "Phnôm Pênh", "tropical"),
    "MMR": ("Myanmar", "Naypyidaw", "tropical"),
    "MYS": ("Malaysia", "Kuala Lumpur", "tropical"),
    "SGP": ("Singapore", "Singapore", "tropical"),
    "IDN": ("Indonesia", "Jakarta", "tropical"),
    "PHL": ("Philippines", "Manila", "tropical"),
    "BRN": ("Brunei", "Bandar Seri Begawan", "tropical"),
    "TLS": ("Đông Timor", "Dili", "tropical"),
    "CHN": ("Trung Quốc", "Bắc Kinh", "temperate"),
    "TWN": ("Đài Loan", "Đài Bắc", "temperate"),
    "HKG": ("Hồng Kông", "Hồng Kông", "temperate"),
    "MAC": ("Ma Cao", "Ma Cao", "temperate"),
    "JPN": ("Nhật Bản", "Tokyo", "temperate"),
    "KOR": ("Hàn Quốc", "Seoul", "temperate"),
    "PRK": ("Triều Tiên", "Bình Nhưỡng", "temperate"),
    "MNG": ("Mông Cổ", "Ulaanbaatar", "steppe"),
    "IND": ("Ấn Độ", "New Delhi", "monsoon"),
    "PAK": ("Pakistan", "Islamabad", "arid"),
    "BGD": ("Bangladesh", "Dhaka", "tropical"),
    "NPL": ("Nepal", "Kathmandu", "highland"),
    "BTN": ("Bhutan", "Thimphu", "highland"),
    "LKA": ("Sri Lanka", "Colombo", "tropical"),
    "AFG": ("Afghanistan", "Kabul", "arid"),
    "IRN": ("Iran", "Tehran", "arid"),
    "IRQ": ("Iraq", "Baghdad", "arid"),
    "SAU": ("Ả Rập Xê Út", "Riyadh", "desert"),
    "ARE": ("UAE", "Abu Dhabi", "desert"),
    "QAT": ("Qatar", "Doha", "desert"),
    "KWT": ("Kuwait", "Kuwait City", "desert"),
    "BHR": ("Bahrain", "Manama", "desert"),
    "OMN": ("Oman", "Muscat", "desert"),
    "YEM": ("Yemen", "Sana'a", "desert"),
    "JOR": ("Jordan", "Amman", "arid"),
    "ISR": ("Israel", "Jerusalem", "arid"),
    "PSX": ("Palestine", "Ramallah", "arid"),
    "LBN": ("Lebanon", "Beirut", "arid"),
    "SYR": ("Syria", "Damascus", "arid"),
    "TUR": ("Thổ Nhĩ Kỳ", "Ankara", "arid"),
    "CYP": ("Síp", "Nicosia", "arid"),
    "CYN": ("Bắc Síp", "Nicosia", "arid"),
    "GEO": ("Gruzia", "Tbilisi", "highland"),
    "ARM": ("Armenia", "Yerevan", "highland"),
    "AZE": ("Azerbaijan", "Baku", "arid"),
    "KAZ": ("Kazakhstan", "Astana", "steppe"),
    "UZB": ("Uzbekistan", "Tashkent", "arid"),
    "TKM": ("Turkmenistan", "Ashgabat", "desert"),
    "KGZ": ("Kyrgyzstan", "Bishkek", "highland"),
    "TJK": ("Tajikistan", "Dushanbe", "highland"),
    "RUS": ("Nga (Siberia)", "Novosibirsk", "boreal"),
    "EGY": ("Ai Cập (Sinai)", "Sharm El-Sheikh", "desert"),
}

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

# Major Asian hubs (lat, lon, display_name, iso, tier) tier 1 = mega/capital, tier 2 = regional center
ASIA_CITIES: list[list] = [
    [21.0285, 105.8542, "Hà Nội", "VNM", 1],
    [10.7758, 106.7010, "TP. Hồ Chí Minh", "VNM", 1],
    [16.0677, 108.2208, "Đà Nẵng", "VNM", 2],
    [13.7563, 100.5018, "Bangkok", "THA", 1],
    [18.7883, 98.9853, "Chiang Mai", "THA", 2],
    [17.9757, 102.6331, "Viêng Chăn", "LAO", 1],
    [11.5564, 104.9282, "Phnôm Pênh", "KHM", 1],
    [16.8409, 96.1735, "Yangon", "MMR", 1],
    [19.7633, 96.0785, "Naypyidaw", "MMR", 2],
    [3.1390, 101.6869, "Kuala Lumpur", "MYS", 1],
    [1.3521, 103.8198, "Singapore", "SGP", 1],
    [-6.2088, 106.8456, "Jakarta", "IDN", 1],
    [-7.2575, 112.7521, "Surabaya", "IDN", 2],
    [3.5952, 98.6722, "Medan", "IDN", 2],
    [14.5995, 120.9842, "Manila", "PHL", 1],
    [10.3157, 123.8854, "Cebu", "PHL", 2],
    [4.9031, 114.9398, "Bandar Seri Begawan", "BRN", 2],
    [-8.5569, 125.5603, "Dili", "TLS", 2],
    [39.9042, 116.4074, "Bắc Kinh", "CHN", 1],
    [31.2304, 121.4737, "Thượng Hải", "CHN", 1],
    [23.1291, 113.2644, "Quảng Châu", "CHN", 1],
    [22.5431, 114.0579, "Thâm Quyến", "CHN", 2],
    [30.5728, 104.0668, "Thành Đô", "CHN", 1],
    [29.5630, 106.5516, "Trùng Khánh", "CHN", 2],
    [34.3416, 108.9398, "Tây An", "CHN", 2],
    [30.5928, 114.3055, "Vũ Hán", "CHN", 2],
    [45.8038, 126.5350, "Cáp Nhĩ Tân", "CHN", 2],
    [43.8256, 87.6168, "Urumqi", "CHN", 2],
    [29.6525, 91.1721, "Lhasa", "CHN", 2],
    [22.3193, 114.1694, "Hồng Kông", "HKG", 1],
    [25.0330, 121.5654, "Đài Bắc", "TWN", 1],
    [35.6762, 139.6503, "Tokyo", "JPN", 1],
    [34.6937, 135.5023, "Osaka", "JPN", 1],
    [43.0618, 141.3545, "Sapporo", "JPN", 2],
    [33.5904, 130.4017, "Fukuoka", "JPN", 2],
    [37.5665, 126.9780, "Seoul", "KOR", 1],
    [35.1796, 129.0756, "Busan", "KOR", 2],
    [39.0392, 125.7625, "Bình Nhưỡng", "PRK", 1],
    [47.8864, 106.9057, "Ulaanbaatar", "MNG", 1],
    [28.6139, 77.2090, "New Delhi", "IND", 1],
    [19.0760, 72.8777, "Mumbai", "IND", 1],
    [12.9716, 77.5946, "Bengaluru", "IND", 1],
    [22.5726, 88.3639, "Kolkata", "IND", 1],
    [13.0827, 80.2707, "Chennai", "IND", 2],
    [33.6844, 73.0479, "Islamabad", "PAK", 1],
    [24.8607, 67.0011, "Karachi", "PAK", 1],
    [31.5204, 74.3587, "Lahore", "PAK", 2],
    [23.8103, 90.4125, "Dhaka", "BGD", 1],
    [27.7172, 85.3240, "Kathmandu", "NPL", 1],
    [27.4728, 89.6393, "Thimphu", "BTN", 2],
    [6.9271, 79.8612, "Colombo", "LKA", 1],
    [34.5553, 69.2075, "Kabul", "AFG", 1],
    [35.6892, 51.3890, "Tehran", "IRN", 1],
    [33.3152, 44.3661, "Baghdad", "IRQ", 1],
    [24.7136, 46.6753, "Riyadh", "SAU", 1],
    [21.4858, 39.1925, "Jeddah", "SAU", 2],
    [24.4539, 54.3773, "Abu Dhabi", "ARE", 2],
    [25.2048, 55.2708, "Dubai", "ARE", 1],
    [25.2854, 51.5310, "Doha", "QAT", 2],
    [29.3759, 47.9774, "Kuwait City", "KWT", 2],
    [23.5880, 58.3829, "Muscat", "OMN", 2],
    [15.3694, 44.1910, "Sana'a", "YEM", 2],
    [31.9454, 35.9284, "Amman", "JOR", 2],
    [32.0853, 34.7818, "Tel Aviv", "ISR", 1],
    [33.8938, 35.5018, "Beirut", "LBN", 2],
    [33.5138, 36.2765, "Damascus", "SYR", 2],
    [39.9334, 32.8597, "Ankara", "TUR", 1],
    [41.0082, 28.9784, "Istanbul", "TUR", 1],
    [41.7151, 44.8271, "Tbilisi", "GEO", 2],
    [40.1872, 44.5152, "Yerevan", "ARM", 2],
    [40.4093, 49.8671, "Baku", "AZE", 1],
    [51.1694, 71.4491, "Astana", "KAZ", 1],
    [43.2220, 76.8512, "Almaty", "KAZ", 2],
    [41.2995, 69.2401, "Tashkent", "UZB", 1],
    [37.9601, 58.3261, "Ashgabat", "TKM", 2],
    [42.8746, 74.5698, "Bishkek", "KGZ", 2],
    [38.5598, 68.7870, "Dushanbe", "TJK", 2],
    [55.0084, 82.9357, "Novosibirsk", "RUS", 1],
    [56.8389, 60.6057, "Yekaterinburg", "RUS", 2],
    [56.0153, 92.8932, "Krasnoyarsk", "RUS", 2],
    [52.2869, 104.3050, "Irkutsk", "RUS", 2],
    [62.0355, 129.6755, "Yakutsk", "RUS", 2],
    [43.1155, 131.8855, "Vladivostok", "RUS", 1],
    [53.0452, 158.6503, "Petropavlovsk", "RUS", 2],
]


def make_projector():
    t_utm = pyproj.Transformer.from_crs(4326, 32648, always_xy=True)
    origin_lon, origin_lat = t_utm.transform(ORIGIN_UTM[0], ORIGIN_UTM[1], direction="INVERSE")
    merc_r = 6378137.0 * math.cos(math.radians(origin_lat))
    origin_merc_y = math.asinh(math.tan(math.radians(origin_lat)))

    def wgs_to_asia(lon: float, lat: float) -> tuple[float, float]:
        lat = max(-80.0, min(80.0, lat))
        x = merc_r * math.radians(lon - origin_lon)
        y = merc_r * (math.asinh(math.tan(math.radians(lat))) - origin_merc_y)
        return x, y

    return t_utm, origin_lon, origin_lat, merc_r, origin_merc_y, wgs_to_asia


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


def draw_shapely_geom(draw: ImageDraw.ImageDraw, geom, fill, wgs_to_px, outline=None, width=1):
    for poly in iter_polygons(geom):
        ext = [wgs_to_px(x, y) for x, y in poly.exterior.coords]
        if len(ext) >= 3:
            draw.polygon(ext, fill=fill, outline=outline)
            if outline is not None and width > 1:
                draw.line(ext + [ext[0]], fill=outline, width=width)
        for hole in poly.interiors:
            hpts = [wgs_to_px(x, y) for x, y in hole.coords]
            if len(hpts) >= 3:
                draw.polygon(hpts, fill=0 if isinstance(fill, int) else (10, 30, 46))


def main() -> None:
    t0 = time.time()
    t_utm, origin_lon, origin_lat, merc_r, origin_merc_y, wgs_to_asia = make_projector()
    sf = shapefile.Reader(str(BOUNDARY_ZIP))
    fields = [f[0] for f in sf.fields[1:]]
    ic = fields.index("CONTINENT")
    iiso = fields.index("ADM0_A3")
    iname = fields.index("NAME")

    records: list[dict] = []
    cid_counter = 1
    for rec, shp in zip(sf.records(), sf.shapes()):
        iso = str(rec[iiso])
        cont = str(rec[ic])
        if iso == "IOA":
            continue
        include = (cont == "Asia") or (iso in ("RUS", "EGY"))
        if not include:
            continue
        from shapely.geometry import shape
        geom = shape(shp.__geo_interface__).buffer(0)
        if iso == "RUS":
            geom = geom.intersection(box(50.0, 40.0, 179.9, 77.8))
        elif iso == "EGY":
            geom = geom.intersection(box(32.32, 27.5, 36.9, 31.6))
        if geom.is_empty:
            continue
        info = COUNTRY_INFO.get(iso, (str(rec[iname]), "", "temperate"))
        records.append({
            "id": cid_counter,
            "iso": iso,
            "name": info[0],
            "name_en": str(rec[iname]),
            "capital": info[1],
            "biome": info[2],
            "geom": geom,
            "prep": prep(geom),
        })
        cid_counter += 1

    print(f"Loaded {len(records)} Asian regions in {time.time() - t0:.2f}s")

    # Compute Asia Mercator extent rounded to 16,384m blocks
    min_x, min_y = math.inf, math.inf
    max_x, max_y = -math.inf, -math.inf
    for item in records:
        x0, y0, x1, y1 = item["geom"].bounds
        for lo in (x0, x1):
            for la in (y0, y1):
                mx, my = wgs_to_asia(lo, la)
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
    print(f"Macro grid: {grid_w} x {grid_h} ({BLOCK_M}m cells), bx=[{bx_min}..{bx_max}), by=[{by_min}..{by_max})")

    # Build Mercator shapely polygons once for fast C-level Pillow rasterization!
    from shapely.ops import transform as shp_transform

    def poly_to_asia(x, y, z=None):
        # Supports vector or scalar from shapely.ops.transform
        if hasattr(x, "__iter__"):
            out_x, out_y = [], []
            for lo, la in zip(x, y):
                mx, my = wgs_to_asia(lo, la)
                out_x.append(mx)
                out_y.append(my)
            return (out_x, out_y)
        return wgs_to_asia(x, y)

    for item in records:
        item["asia_geom"] = shp_transform(poly_to_asia, item["geom"]).buffer(0)

    # 1. Rasterize country_id macro grid (grid_w x grid_h) and detect coastal/border cells
    # Draw countries at 4x resolution (4,096m px) in C to classify every 16,384m cell cleanly!
    sub = 4
    macro_img = Image.new("L", (grid_w * sub, grid_h * sub), 0)
    macro_draw = ImageDraw.Draw(macro_img)
    coast_edge_img = Image.new("1", (grid_w, grid_h), 0)
    coast_edge_draw = ImageDraw.Draw(coast_edge_img)

    def asia_to_macro_px(mx: float, my: float) -> tuple[float, float]:
        return ((mx / BLOCK_M) - bx_min) * sub, ((my / BLOCK_M) - by_min) * sub

    def asia_to_cell_px(mx: float, my: float) -> tuple[float, float]:
        return (mx / BLOCK_M) - bx_min, (my / BLOCK_M) - by_min

    # Union all Asia polygons to extract exterior coastline boundary accurately
    asia_union = unary_union([item["asia_geom"] for item in records])
    for item in records:
        draw_shapely_geom(macro_draw, item["asia_geom"], item["id"], asia_to_macro_px)

    # Mark any 16,384m cell crossed by an external coastline (buffer by 0.65 cells) as mixed coast
    coast_lines = asia_union.boundary
    for g in getattr(coast_lines, "geoms", [coast_lines]):
        if hasattr(g, "coords"):
            pts = [asia_to_cell_px(x, y) for x, y in g.coords]
            if len(pts) >= 2:
                coast_edge_draw.line(pts, fill=1, width=2)

    sub_bytes = macro_img.tobytes()
    coast_bytes = coast_edge_img.tobytes()
    stride_sub = grid_w * sub

    macro_country = bytearray(grid_w * grid_h)
    macro_mask = bytearray(grid_w * grid_h)  # 0=sea, 1=full land, 2=coastal mixed
    coastal_cells: list[tuple[int, int]] = []
    playable_cells: list[tuple[int, int]] = []

    for gy in range(grid_h):
        for gx in range(grid_w):
            idx = gy * grid_w + gx
            # Sample 4x4 subpixels inside this 16,384m cell
            c_votes: dict[int, int] = {}
            hits = 0
            for sy in range(sub):
                row_off = (gy * sub + sy) * stride_sub + gx * sub
                for sx in range(sub):
                    cid = sub_bytes[row_off + sx]
                    if cid > 0:
                        hits += 1
                        c_votes[cid] = c_votes.get(cid, 0) + 1
            is_edge = (coast_bytes[gy * ((grid_w + 7) // 8) + (gx >> 3)] & (128 >> (gx & 7))) != 0
            if hits == 0 and not is_edge:
                continue
            dom_cid = max(c_votes, key=c_votes.get) if c_votes else 0
            if hits == sub * sub and not is_edge:
                macro_country[idx] = dom_cid
                macro_mask[idx] = 1
                playable_cells.append((bx_min + gx, by_min + gy))
            else:
                # Could intersect coastline near cell border; rasterize 256x256 chunks for exact match
                macro_country[idx] = dom_cid
                macro_mask[idx] = 2
                coastal_cells.append((bx_min + gx, by_min + gy))
                if hits > 0:
                    playable_cells.append((bx_min + gx, by_min + gy))

    print(f"Classified macro cells: {len(playable_cells):,} land, {len(coastal_cells):,} coastal/border")

    # 2. Rasterize exact 256x256 chunk masks for every coastal cell (64m/px in C via Pillow!)
    from shapely.strtree import STRtree
    asia_geoms = [item["asia_geom"] for item in records]
    tree = STRtree(asia_geoms)

    coast_entries: list[tuple[int, int, bytes]] = []
    nonempty_coast = 0
    for bx, by in coastal_cells:
        gx = bx - bx_min
        gy = by - by_min
        idx = gy * grid_w + gx
        x0 = bx * BLOCK_M
        y0 = by * BLOCK_M
        cell_box = box(x0 - 128, y0 - 128, x0 + BLOCK_M + 128, y0 + BLOCK_M + 128)
        hit_indices = tree.query(cell_box)
        if len(hit_indices) == 0:
            macro_mask[idx] = 0
            macro_country[idx] = 0
            continue
        cimg = Image.new("1", (256, 256), 0)
        cdraw = ImageDraw.Draw(cimg)

        def cell_to_px(mx: float, my: float, ox=x0, oy=y0) -> tuple[float, float]:
            return (mx - ox) / CHUNK_M, (my - oy) / CHUNK_M

        best_cid = macro_country[idx]
        for gi in hit_indices:
            clip = asia_geoms[gi].intersection(cell_box)
            if not clip.is_empty:
                draw_shapely_geom(cdraw, clip, 1, cell_to_px)
                if best_cid == 0:
                    best_cid = records[gi]["id"]

        raw_mask = cimg.tobytes()
        # Check empty or completely solid 256x256
        if raw_mask == b"\x00" * 8192:
            macro_mask[idx] = 0
            macro_country[idx] = 0
            continue
        if raw_mask == b"\xff" * 8192:
            macro_mask[idx] = 1
            macro_country[idx] = best_cid
            continue
        if macro_country[idx] == 0:
            macro_country[idx] = best_cid
        coast_entries.append((bx, by, zlib.compress(raw_mask, 6)))
        nonempty_coast += 1

    print(f"Rasterized {nonempty_coast:,} exact 64m coastal masks in {time.time() - t0:.2f}s")

    # Write binary data/packs/asia_land.bin
    # Format:
    #   header: <6sHiiiiII (ASIA1\0, version=1, bx_min, by_min, grid_w, grid_h, coast_count, playable_count)
    #   macro_country_comp_len (uint32), macro_mask_comp_len (uint32), playable_comp_len (uint32)
    #   macro_country_zlib, macro_mask_zlib, playable_cells_zlib (int16 pairs dx, dy from bx_min, by_min)
    #   coast_index: coast_count * <iiQI (bx, by, file_offset, comp_len)
    #   coast_blobs...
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

    asia_bin_path = OUT / "asia_land.bin"
    with asia_bin_path.open("wb") as f:
        f.write(struct.pack(
            "<6sHiiiiIIIII",
            b"ASIA1\x00", 1, bx_min, by_min, grid_w, grid_h,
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
    print(f"Wrote {asia_bin_path.name}: {asia_bin_path.stat().st_size / (1024*1024):.2f} MB")

    # 3. Render Strategic Asia Map PNG (6 km/px -> ~2,800 x 2,530 px)
    px_m = 6000.0
    map_x0 = bx_min * BLOCK_M
    map_y0 = by_min * BLOCK_M
    map_w_m = grid_w * BLOCK_M
    map_h_m = grid_h * BLOCK_M
    img_w = max(512, math.ceil(map_w_m / px_m))
    img_h = max(512, math.ceil(map_h_m / px_m))
    # Ensure exact bounds match image pixel extent
    map_img = Image.new("RGBA", (img_w, img_h), (10, 30, 46, 255))
    mdraw = ImageDraw.Draw(map_img)

    def asia_to_map_px(mx: float, my: float) -> tuple[float, float]:
        # Note image Y=0 is TOP (northmost max Y)
        return (mx - map_x0) / px_m, (map_y0 + map_h_m - my) / px_m

    # Continental shelf halo (light cyan ocean gradient around landmass)
    shelf_mask = Image.new("L", (img_w, img_h), 0)
    sdraw = ImageDraw.Draw(shelf_mask)
    for item in records:
        draw_shapely_geom(sdraw, item["asia_geom"].buffer(48000.0), 1, asia_to_map_px)
    shelf_bytes = shelf_mask.tobytes()
    # Paint shallow shelf quickly via composite
    shelf_layer = Image.new("RGBA", (img_w, img_h), (18, 52, 72, 255))
    map_img.paste(shelf_layer, (0, 0), shelf_mask.point(lambda p: 170 if p else 0))

    # Draw land biomes & crisp borders
    mdraw = ImageDraw.Draw(map_img)
    for item in records:
        col = BIOME_COLORS.get(item["biome"], (44, 78, 58))
        draw_shapely_geom(mdraw, item["asia_geom"], col + (255,), asia_to_map_px, outline=(28, 58, 52, 255))

    # Overlay real Vietnam OSM density heatmap from vietnam_vectors.idx!
    if VN_IDX.exists():
        idx_raw = VN_IDX.read_bytes()
        for off in range(0, len(idx_raw), 24):
            ux_b, uy_b, _, _, ulen = struct.unpack_from("<iiQII", idx_raw, off)
            # Approximate center of 1024m UTM block -> WGS84 -> Asia Mercator -> map px
            lo, la = t_utm.transform(ORIGIN_UTM[0] + ux_b * 1024 + 512, ORIGIN_UTM[1] + uy_b * 1024 + 512, direction="INVERSE")
            mx, my = wgs_to_asia(lo, la)
            px, py = asia_to_map_px(mx, my)
            ix, iy = int(round(px)), int(round(py))
            if 0 <= ix < img_w and 0 <= iy < img_h:
                if ulen > 28000:
                    map_img.putpixel((ix, iy), (240, 188, 82, 255))
                elif ulen > 6500:
                    map_img.putpixel((ix, iy), (158, 152, 84, 255))
                elif ulen > 0:
                    map_img.putpixel((ix, iy), (91, 120, 86, 255))

    # Paint glow dots on major Asian city hubs
    for lat, lon, _, _, tier in ASIA_CITIES:
        mx, my = wgs_to_asia(lon, lat)
        px, py = asia_to_map_px(mx, my)
        r = 2 if tier == 1 else 1
        mdraw.ellipse((px - r, py - r, px + r, py + r), fill=(240, 188, 82, 220))

    asia_png_path = OUT / "asia_map.png"
    map_img.save(asia_png_path, optimize=True)
    print(f"Wrote {asia_png_path.name} ({img_w}x{img_h}): {asia_png_path.stat().st_size / 1024:.1f} KB")

    # 4. Extract simplified vector borders & metadata JSON
    borders: list[list[list[float]]] = []
    for item in records:
        simp = item["geom"].simplify(0.08, preserve_topology=True)
        for poly in iter_polygons(simp):
            pts = []
            for lo, la in poly.exterior.coords:
                mx, my = wgs_to_asia(lo, la)
                pts.append([round(mx / 100.0) * 100, round(my / 100.0) * 100])
            if len(pts) >= 3:
                borders.append(pts)

    countries_meta = []
    for item in records:
        c = item["geom"].representative_point()
        cmx, cmy = wgs_to_asia(c.x, c.y)
        countries_meta.append({
            "id": item["id"],
            "iso": item["iso"],
            "name": item["name"],
            "biome": item["biome"],
            "label_m": [round(cmx), round(cmy)],
            "area_deg": round(item["geom"].area, 2),
        })

    meta = {
        "crs": "ASIA_MERCATOR",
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
        "cities": ASIA_CITIES,
        "borders": borders,
    }
    asia_meta_path = OUT / "asia_metadata.json"
    asia_meta_path.write_text(json.dumps(meta, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(f"Wrote {asia_meta_path.name}: {asia_meta_path.stat().st_size / 1024:.1f} KB (total {time.time() - t0:.2f}s)")


if __name__ == "__main__":
    main()
