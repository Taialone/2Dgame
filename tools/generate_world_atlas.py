#!/usr/bin/env python3
"""Generates a deterministic 64x80-cell gritty isometric pixel-art atlas for Dead Air.

Base diamond occupies the bottom 64x32 region (y=48..80) with top vertex at (32, 48),
right at (64, 64), bottom at (32, 80), left at (0, 64).
Upper 48px (y=0..48) holds extruded walls, doors, crates, roofs, and trees.
"""

from __future__ import annotations

import json
from pathlib import Path
import subprocess
import numpy as np
from PIL import Image

CELL_W = 64
CELL_H = 80
COLS = 10
ROWS = 2


def hash2d(x: int, y: int, seed: int) -> int:
    v = (x * 374761393 + y * 668265263 + seed * 1442695041) & 0xFFFFFFFF
    v = ((v ^ (v >> 13)) * 1274126177) & 0xFFFFFFFF
    return v ^ (v >> 16)


def diamond_mask() -> np.ndarray:
    """Exact 64x32 isometric diamond mask aligned to screenX=(x+y)*32, screenY=(x-y)*16."""
    yy, xx = np.mgrid[0:32, 0:64]
    # Half-pixel center sampling inside diamond: |x-31.5|/32 + |y-15.5|/16 <= 1.0
    dx = np.abs((xx + 0.5) - 32.0) / 32.0
    dy = np.abs((yy + 0.5) - 16.0) / 16.0
    return (dx + dy) <= 1.005


def make_cell() -> np.ndarray:
    return np.zeros((CELL_H, CELL_W, 4), dtype=np.uint8)


def put_diamond(cell: np.ndarray, colors: np.ndarray, y_offset: int = 48) -> None:
    mask = diamond_mask()
    region = cell[y_offset:y_offset + 32, 0:64]
    region[mask] = colors[mask]


def paint_ground(variant: int, base_rgb: tuple[int, int, int], alt_rgb: tuple[int, int, int], accent_rgb: tuple[int, int, int], seed: int) -> np.ndarray:
    cell = make_cell()
    img = np.zeros((32, 64, 4), dtype=np.uint8)
    for y in range(32):
        for x in range(64):
            h = hash2d(x, y, seed + variant * 97)
            r, g, b = base_rgb
            if h % 11 == 0:
                r, g, b = alt_rgb
            elif h % 29 == 0:
                r, g, b = accent_rgb
            # Subtle pixel dither shading
            if ((x + y) % 4 == 0) and (h % 5 == 0):
                r = max(0, r - 4)
                g = max(0, g - 4)
                b = max(0, b - 4)
            img[y, x] = [r, g, b, 255]
    put_diamond(cell, img, 48)
    return cell


def paint_road(variant: int) -> np.ndarray:
    cell = paint_ground(variant, (56, 62, 64), (48, 54, 56), (68, 74, 76), 200)
    mask = diamond_mask()
    # Add gritty crack / worn puddle specks
    for y in range(32):
        for x in range(64):
            if not mask[y, x]:
                continue
            h = hash2d(x, y, 511 + variant * 31)
            if variant == 1 and abs(y - 16) <= 1 and (x % 8 < 5) and 18 < x < 46:
                cell[48 + y, x] = [135, 128, 102, 255]
            elif h % 43 == 0:
                cell[48 + y, x] = [38, 44, 48, 255]
    return cell


def paint_water() -> np.ndarray:
    cell = paint_ground(0, (28, 56, 70), (24, 49, 62), (42, 78, 92), 300)
    mask = diamond_mask()
    for y in range(6, 26, 5):
        for x in range(14, 50):
            if mask[y, x] and hash2d(x // 3, y, 777) % 5 == 0:
                cell[48 + y, x] = [56, 94, 108, 255]
    return cell


def paint_bridge() -> np.ndarray:
    cell = paint_ground(0, (96, 76, 56), (82, 64, 46), (112, 90, 68), 400)
    mask = diamond_mask()
    # Plank seams running diagonally across diamond
    for y in range(32):
        for x in range(64):
            if not mask[y, x]:
                continue
            if (x - y * 2) % 8 == 0:
                cell[48 + y, x] = [52, 40, 30, 255]
    return cell


def paint_floor() -> np.ndarray:
    cell = paint_ground(0, (78, 66, 54), (70, 58, 48), (88, 75, 62), 500)
    mask = diamond_mask()
    for y in range(32):
        for x in range(64):
            if not mask[y, x]:
                continue
            if (x + y * 2) % 16 == 0 or (x - y * 2) % 16 == 0:
                cell[48 + y, x] = [56, 46, 38, 255]
    return cell


def paint_iso_box(height_px: int, top_rgb: tuple[int, int, int], left_rgb: tuple[int, int, int], right_rgb: tuple[int, int, int], seed: int, door_mode: int = 0) -> np.ndarray:
    """Renders an extruded isometric box sitting cleanly on the 64x32 diamond at y=48..80.
    door_mode: 0=solid box, 1=closed door inset on faces, 2=open threshold archway.
    """
    cell = make_cell()
    mask = diamond_mask()
    top_y = 48 - height_px

    # Vertical front-left and front-right faces
    for x in range(64):
        # Bottom boundary of diamond at column x:
        # Left half x in 0..31: y_bot = 16 + x*0.5; Right half x in 32..63: y_bot = 16 + (63-x)*0.5
        if x < 32:
            y_bot = int(round(16 + (x + 0.5) * 0.5))
            face_rgb = left_rgb
            is_left = True
        else:
            y_bot = int(round(16 + (63.5 - x) * 0.5))
            face_rgb = right_rgb
            is_left = False

        y_start = 48 + y_bot - height_px
        y_end = 48 + y_bot
        for yy in range(max(0, y_start), min(CELL_H, y_end)):
            if door_mode == 2 and 16 <= x < 48 and yy >= y_end - int(height_px * 0.72):
                # Open doorway cutout in middle of wall
                if x == 16 or x == 47 or yy == y_end - int(height_px * 0.72):
                    cell[yy, x] = [92, 64, 42, 255]
                continue
            r, g, b = face_rgb
            h = hash2d(x, yy, seed)
            if h % 9 == 0:
                r, g, b = max(0, r - 6), max(0, g - 6), max(0, b - 6)
            elif h % 17 == 0:
                r, g, b = min(255, r + 5), min(255, g + 5), min(255, b + 5)
            # Mortar / brick horizontal groove
            if (yy - y_start) % 6 == 0 and h % 3 != 0:
                r, g, b = max(0, r - 8), max(0, g - 8), max(0, b - 8)

            # Door panel inlay on closed door
            if door_mode == 1 and 20 <= x < 44 and yy >= y_end - int(height_px * 0.76):
                if x in (20, 43) or yy == y_end - int(height_px * 0.76):
                    r, g, b = 52, 34, 24
                elif x in (31, 32) and yy == y_end - int(height_px * 0.35):
                    r, g, b = 186, 152, 78 # brass handle
                else:
                    r, g, b = (112, 66, 42) if is_left else (96, 56, 36)
            cell[yy, x] = [r, g, b, 255]

    # Top cap diamond
    if door_mode != 2:
        top_img = np.zeros((32, 64, 4), dtype=np.uint8)
        for y in range(32):
            for x in range(64):
                r, g, b = top_rgb
                h = hash2d(x, y, seed + 13)
                if h % 10 == 0:
                    r, g, b = max(0, r - 5), max(0, g - 5), max(0, b - 5)
                top_img[y, x] = [r, g, b, 255]
        # Crisp edge highlight along top-left & top-right diamond rims
        for x in range(64):
            yt = int(round(16 - (x + 0.5) * 0.5)) if x < 32 else int(round(16 - (63.5 - x) * 0.5))
            if 0 <= yt < 32:
                top_img[yt, x] = [min(255, top_rgb[0] + 14), min(255, top_rgb[1] + 14), min(255, top_rgb[2] + 14), 255]
        put_diamond(cell, top_img, top_y)
    else:
        # Doorway lintel cap
        top_img = np.zeros((32, 64, 4), dtype=np.uint8)
        top_img[:, :] = [top_rgb[0], top_rgb[1], top_rgb[2], 255]
        put_diamond(cell, top_img, top_y)

    return cell


def paint_crate() -> np.ndarray:
    cell = make_cell()
    cx0, cx1 = 16, 48
    h_px = 18
    for x in range(cx0, cx1):
        rel = x - cx0
        y_bot = int(round(16 + (rel if rel < 16 else 31 - rel) * 0.5))
        face = (146, 112, 60) if rel < 16 else (118, 88, 46)
        for yy in range(48 + y_bot - h_px, 48 + y_bot):
            r, g, b = face
            if yy == 48 + y_bot - h_px or yy == 48 + y_bot - 1 or rel in (0, 15, 16, 31):
                r, g, b = 78, 56, 30
            cell[yy, x] = [r, g, b, 255]
    # Top diamond of crate aligned flush at y_top = 48 + 8 - h_px
    for y in range(16):
        for x in range(32):
            dx = abs((x + 0.5) - 16.0) / 16.0
            dy = abs((y + 0.5) - 8.0) / 8.0
            if dx + dy <= 1.02:
                col = (168, 134, 78, 255) if (x % 6 != 0) else (126, 96, 52, 255)
                cell[48 + 8 + y - h_px, 16 + x] = col
    return cell


def paint_roof() -> np.ndarray:
    # Flat/corrugated dark slate roof sitting at z=32px height
    cell = make_cell()
    top_img = np.zeros((32, 64, 4), dtype=np.uint8)
    for y in range(32):
        for x in range(64):
            rib = ((x + y * 2) % 6) == 0
            h = hash2d(x, y, 888)
            base = (36, 44, 48) if not rib else (28, 34, 38)
            if h % 13 == 0:
                base = (48, 54, 56)
            top_img[y, x] = [base[0], base[1], base[2], 255]
    put_diamond(cell, top_img, 16)
    return cell


def paint_tree() -> np.ndarray:
    cell = make_cell()
    # Ground shadow ellipse
    for y in range(56, 70):
        for x in range(20, 44):
            if ((x - 32) / 11.0) ** 2 + ((y - 63) / 5.0) ** 2 <= 1.0:
                cell[y, x] = [12, 18, 16, 130]
    # Trunk
    for y in range(44, 65):
        for x in range(30, 35):
            cell[y, x] = [64, 48, 36, 255] if x < 33 else [48, 36, 26, 255]
    # Layered pine boughs
    tiers = [(12, 26, 8), (22, 38, 13), (33, 50, 17)]
    for y0, y1, max_r in tiers:
        for y in range(y0, y1):
            t = float(y - y0) / float(y1 - y0)
            half_w = int(round(2 + t * max_r))
            for x in range(32 - half_w, 32 + half_w + 1):
                h = hash2d(x, y, 991)
                if h % 7 == 0 and abs(x - 32) > half_w - 2:
                    continue
                if x < 31:
                    col = (46, 68, 52, 255) if h % 3 != 0 else (56, 80, 62, 255)
                else:
                    col = (30, 48, 38, 255) if h % 3 != 0 else (24, 38, 30, 255)
                cell[y, x] = col
    return cell


def build_atlas(out_dir: Path) -> None:
    atlas = np.zeros((ROWS * CELL_H, COLS * CELL_W, 4), dtype=np.uint8)
    row0 = [
        paint_ground(0, (38, 58, 43), (33, 51, 38), (48, 69, 50), 101),  # 0: grass 0
        paint_ground(1, (38, 58, 43), (45, 64, 46), (58, 72, 48), 102),  # 1: grass 1
        paint_ground(2, (36, 54, 40), (44, 52, 42), (52, 64, 44), 103),  # 2: grass 2
        paint_ground(3, (40, 58, 44), (32, 46, 36), (62, 74, 54), 104),  # 3: grass 3
        paint_road(0),                                                    # 4: road 0
        paint_road(1),                                                    # 5: road 1 (worn stripe)
        paint_water(),                                                    # 6: water
        paint_bridge(),                                                   # 7: bridge
        paint_floor(),                                                    # 8: floor
        make_cell(),                                                      # 9: unused
    ]
    row1 = [
        paint_iso_box(34, (74, 70, 64), (56, 52, 48), (42, 39, 36), 601, 0),   # 0: wall
        paint_iso_box(34, (74, 70, 64), (56, 52, 48), (42, 39, 36), 602, 1),   # 1: door closed
        paint_iso_box(34, (74, 70, 64), (56, 52, 48), (42, 39, 36), 603, 2),   # 2: door open
        paint_crate(),                                                          # 3: crate
        paint_roof(),                                                           # 4: roof
        paint_tree(),                                                           # 5: tree
    ]

    for col_idx, tile_img in enumerate(row0):
        atlas[0:CELL_H, col_idx * CELL_W:(col_idx + 1) * CELL_W] = tile_img
    for col_idx, tile_img in enumerate(row1):
        atlas[CELL_H:2 * CELL_H, col_idx * CELL_W:(col_idx + 1) * CELL_W] = tile_img

    out_dir.mkdir(parents=True, exist_ok=True)
    png_path = out_dir / "world_iso_atlas.png"
    meta_path = out_dir / "world_iso_atlas.json"
    Image.fromarray(atlas, mode="RGBA").save(png_path)
    meta = {
        "cell_w": CELL_W,
        "cell_h": CELL_H,
        "diamond_offset_y": 48,
        "tiles": {
            "grass_0": [0, 0], "grass_1": [1, 0], "grass_2": [2, 0], "grass_3": [3, 0],
            "road_0": [4, 0], "road_1": [5, 0], "water": [6, 0], "bridge": [7, 0], "floor": [8, 0],
            "wall": [0, 1], "door_closed": [1, 1], "door_open": [2, 1], "crate": [3, 1], "roof": [4, 1], "tree": [5, 1],
        },
    }
    meta_path.write_text(json.dumps(meta, indent=2), encoding="utf-8")
    print(f"Generated {png_path} ({atlas.shape[1]}x{atlas.shape[0]})")


def paint_blueprint_frame() -> np.ndarray:
    """Isometric wooden scaffolding outline for construction blueprints."""
    cell = make_cell()
    mask = diamond_mask()
    # Ground blueprint outline
    for y in range(32):
        for x in range(64):
            if not mask[y, x]:
                continue
            dx = abs((x + 0.5) - 32.0) / 32.0
            dy = abs((y + 0.5) - 16.0) / 16.0
            if dx + dy > 0.84:
                cell[48 + y, x] = [90, 195, 245, 220]
            elif (x + y) % 8 == 0:
                cell[48 + y, x] = [70, 155, 210, 90]
    # Vertical corner stakes
    for sx in (16, 31, 47):
        y_bot = 64 if sx in (16, 47) else 79
        for yy in range(y_bot - 22, y_bot):
            cell[yy, sx] = [125, 215, 255, 210]
    return cell


def paint_sandbag() -> np.ndarray:
    """Low defensive sandbag barrier."""
    cell = make_cell()
    for x in range(12, 52):
        rel = x - 12
        y_bot = 48 + int(round(16 + (rel * 0.5 if rel < 20 else (39 - rel) * 0.5)))
        for yy in range(y_bot - 12, y_bot):
            shade = (162, 146, 110) if rel < 20 else (136, 120, 88)
            if yy == y_bot - 12 or yy == y_bot - 6 or rel in (0, 19, 20, 39):
                shade = (96, 84, 60)
            cell[yy, x] = [shade[0], shade[1], shade[2], 255]
    return cell


def paint_bed() -> np.ndarray:
    """Simple survivor cot/bed inside isometric cell."""
    cell = make_cell()
    for y in range(8, 24):
        for x in range(16, 48):
            dx = abs((x + 0.5) - 32.0) / 16.0
            dy = abs((y + 0.5) - 16.0) / 8.0
            if dx + dy <= 1.0:
                col = (154, 72, 62, 255) if x > 26 else (218, 214, 196, 255)
                if dx + dy > 0.85:
                    col = (94, 66, 42, 255)
                cell[42 + y, x] = col
    for lx in (18, 45):
        for yy in range(56, 65):
            cell[yy, lx] = [84, 58, 36, 255]
    return cell


def paint_workbench() -> np.ndarray:
    """Crafting workbench with tools."""
    cell = paint_iso_box(16, (132, 98, 62), (98, 70, 44), (78, 56, 36), 705, 0)
    # Metal vise & tool accents on top
    for y in range(42, 48):
        for x in range(26, 38):
            if (x + y) % 3 == 0:
                cell[y, x] = [138, 150, 162, 255]
    return cell


def paint_crop(stage: int) -> np.ndarray:
    """Tilted soil diamond + 3 crop growth stages."""
    cell = paint_ground(stage, (66, 48, 34), (56, 40, 28), (78, 58, 42), 800 + stage)
    sprout_h = 4 + stage * 5
    leaf_col = [(88, 152, 72), (76, 170, 74), (178, 186, 76)][stage]
    for cx in (22, 32, 42):
        cy = 64 if cx != 32 else 60
        for yy in range(cy - sprout_h, cy):
            cell[yy, cx] = [leaf_col[0], leaf_col[1], leaf_col[2], 255]
            if stage >= 1 and yy < cy - 2:
                cell[yy, cx - 1] = [leaf_col[0], leaf_col[1], leaf_col[2], 255]
            if stage == 2 and yy < cy - 4:
                cell[yy, cx + 1] = [min(255, leaf_col[0] + 20), min(255, leaf_col[1] + 15), leaf_col[2], 255]
    return cell


def paint_ground_item(kind: str) -> np.ndarray:
    """Small isometric ground resource bundle."""
    cell = make_cell()
    if kind == "wood":
        for log_y in (58, 62):
            for x in range(22, 42):
                for yy in range(log_y, log_y + 4):
                    col = (138, 96, 54, 255) if yy == log_y else (102, 68, 36, 255)
                    if x in (22, 41):
                        col = (176, 138, 92, 255)
                    cell[yy, x] = col
    elif kind == "scrap":
        for y in range(56, 67):
            for x in range(24, 40):
                if hash2d(x, y, 902) % 3 != 0:
                    cell[y, x] = (128, 138, 146, 255) if (x + y) % 2 == 0 else (88, 96, 104, 255)
    elif kind == "food":
        for y in range(55, 66):
            for x in range(26, 38):
                is_border = x in (26, 37) or y in (55, 65)
                cell[y, x] = (62, 82, 46, 255) if is_border else (112, 144, 78, 255)
        for x in range(29, 35):
            cell[60, x] = [220, 198, 120, 255]
    return cell


def build_colony_atlas(out_dir: Path) -> None:
    """Generates a separate 512x160 (8x2 cells of 64x80) colony construction/item atlas."""
    c_cols = 8
    c_rows = 2
    atlas = np.zeros((c_rows * CELL_H, c_cols * CELL_W, 4), dtype=np.uint8)
    row0 = [
        paint_blueprint_frame(),                                                # 0: blueprint_frame
        paint_iso_box(30, (148, 108, 68), (118, 84, 50), (94, 66, 38), 701, 0), # 1: wood_wall
        paint_iso_box(32, (116, 126, 136), (86, 94, 104), (66, 74, 82), 702, 0),# 2: metal_wall
        paint_iso_box(30, (148, 108, 68), (118, 84, 50), (94, 66, 38), 703, 1), # 3: wood_door_closed
        paint_iso_box(30, (148, 108, 68), (118, 84, 50), (94, 66, 38), 704, 2), # 4: wood_door_open
        paint_ground(0, (124, 92, 58), (108, 78, 48), (138, 104, 68), 706),     # 5: wood_floor
        paint_sandbag(),                                                        # 6: sandbag
        paint_bed(),                                                            # 7: bed
    ]
    row1 = [
        paint_workbench(),                                                      # 0: workbench
        paint_crate(),                                                          # 1: storage_crate
        paint_crop(0),                                                          # 2: crop_0
        paint_crop(1),                                                          # 3: crop_1
        paint_crop(2),                                                          # 4: crop_2
        paint_ground_item("wood"),                                              # 5: item_wood
        paint_ground_item("scrap"),                                             # 6: item_scrap
        paint_ground_item("food"),                                              # 7: item_food
    ]
    for col_idx, tile_img in enumerate(row0):
        atlas[0:CELL_H, col_idx * CELL_W:(col_idx + 1) * CELL_W] = tile_img
    for col_idx, tile_img in enumerate(row1):
        atlas[CELL_H:2 * CELL_H, col_idx * CELL_W:(col_idx + 1) * CELL_W] = tile_img

    png_path = out_dir / "colony_iso_atlas.png"
    meta_path = out_dir / "colony_iso_atlas.json"
    Image.fromarray(atlas, mode="RGBA").save(png_path)
    meta = {
        "cell_w": CELL_W,
        "cell_h": CELL_H,
        "tiles": {
            "blueprint_frame": [0, 0], "wood_wall": [1, 0], "metal_wall": [2, 0],
            "wood_door_closed": [3, 0], "wood_door_open": [4, 0], "wood_floor": [5, 0],
            "sandbag": [6, 0], "bed": [7, 0],
            "workbench": [0, 1], "storage_crate": [1, 1], "crop_0": [2, 1], "crop_1": [3, 1],
            "crop_2": [4, 1], "item_wood": [5, 1], "item_scrap": [6, 1], "item_food": [7, 1],
        },
    }
    meta_path.write_text(json.dumps(meta, indent=2), encoding="utf-8")
    print(f"Generated {png_path} ({atlas.shape[1]}x{atlas.shape[0]})")


if __name__ == "__main__":
    root = Path(__file__).resolve().parents[1]
    source = root / "tools/aseprite_sources/world_iso_atlas_gritty.aseprite"
    if source.is_file():
        # The hand-authored source supersedes the legacy procedural building art.
        subprocess.run([
            str(root / "tools/aseprite/aseprite.exe"), "--batch", str(source),
            "--save-as", str(root / "assets/pixel/tiles/world_iso_atlas.png"),
        ], check=True)
    else:
        build_atlas(Path("assets/pixel/tiles"))
    build_colony_atlas(Path("assets/pixel/tiles"))
