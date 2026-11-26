"""Generate unified 2x-pixel-grid isometric world, scenery, and colony atlases.

Every sprite is authored on a strict half-resolution logical grid (32x40 per 64x80 cell,
32x128 per 64x256 scenery column) and upscaled 2x with NEAREST sampling so ground,
water, trees, buildings, and structures share the exact 2x pixel density, #151c20 ink
outlines, and muted survival palette of the pixel-art survivors.

Preserves exact atlas dimensions expected by tests/world_m5_test.gd:
- world_iso_atlas.png:        640x160 (10x2 cells of 64x80)
- world_scenery.png:          384x256 (6x1 cells of 64x256)
- colony_iso_atlas.png:       512x160 (8x2 cells of 64x80)
- colony_structures_extra.png: 384x80  (6x1 cells of 64x80)
"""

from __future__ import annotations

from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
OUT_DIR = ROOT / "assets" / "pixel" / "tiles"

# Shared survival pixel-art palette (matches draw_pixel_style_sample.mjs)
INK = (21, 28, 32, 255)          # #151c20
SHADOW = (10, 16, 18, 128)
CLEAR = (0, 0, 0, 0)

GRASS_BASE = (42, 57, 46, 255)
GRASS_DARK = (33, 46, 38, 255)
GRASS_LIGHT = (56, 74, 55, 255)
GRASS_TIP = (74, 94, 66, 255)
DIRT_SPECK = (68, 60, 48, 255)
STONE_SPECK = (88, 94, 88, 255)

ASPHALT = (47, 54, 58, 255)
ASPHALT_DARK = (36, 42, 46, 255)
ASPHALT_LIGHT = (60, 68, 72, 255)
ROAD_DASH = (155, 148, 120, 255)

WATER_DEEP = (27, 54, 68, 255)
WATER_MID = (37, 74, 91, 255)
WATER_GLINT = (76, 122, 134, 255)

WOOD_LIGHT = (156, 109, 73, 255)
WOOD_MID = (124, 86, 57, 255)
WOOD_DARK = (92, 62, 40, 255)
WOOD_EDGE = (62, 42, 28, 255)

STUCCO_TOP = (176, 170, 146, 255)
STUCCO_LEFT = (158, 154, 133, 255)
STUCCO_RIGHT = (116, 115, 100, 255)
STUCCO_DARK = (84, 86, 75, 255)

METAL_TOP = (132, 148, 158, 255)
METAL_LEFT = (106, 122, 132, 255)
METAL_RIGHT = (74, 86, 94, 255)
METAL_DARK = (48, 56, 62, 255)

ROOF_TILE = (150, 92, 69, 255)
ROOF_TILE_DARK = (118, 69, 53, 255)
ROOF_TILE_HI = (178, 118, 88, 255)

LEAF_OUT = (21, 28, 32, 255)
LEAF_DEEP = (29, 47, 41, 255)
LEAF_DARK = (40, 65, 52, 255)
LEAF_MID = (57, 89, 65, 255)
LEAF_LIGHT = (82, 115, 77, 255)
LEAF_HI = (114, 143, 92, 255)

TRUNK_DARK = (54, 40, 31, 255)
TRUNK_MID = (78, 58, 44, 255)
TRUNK_LIGHT = (102, 77, 57, 255)

GLASS_DARK = (38, 60, 66, 255)
GLASS_HI = (95, 130, 133, 255)
AMBER = (224, 180, 93, 255)
RED_CAP = (174, 78, 59, 255)
CREAM = (212, 203, 180, 255)
MINT = (168, 192, 178, 255)
SANDBAG_TOP = (166, 152, 116, 255)
SANDBAG_LEFT = (142, 128, 96, 255)
SANDBAG_RIGHT = (106, 94, 70, 255)


def upscale_2x(img: Image.Image) -> Image.Image:
    return img.resize((img.width * 2, img.height * 2), Image.Resampling.NEAREST)


def iso_diamond_mask(lx: int, ly: int, w: int = 32, h: int = 40, cy: int = 32) -> bool:
    """Logical 32x40 diamond centered at (16, 32) with half-axes (16, 8)."""
    dx = abs(lx + 0.5 - (w * 0.5))
    dy = abs(ly + 0.5 - cy)
    return (dx / 16.0 + dy / 8.0) <= 1.0


def fill_diamond(img: Image.Image, ox: int, oy: int, base_col: tuple[int, int, int, int]) -> None:
    px = img.load()
    for y in range(40):
        for x in range(32):
            if iso_diamond_mask(x, y):
                px[ox + x, oy + y] = base_col


def put_px(img: Image.Image, x: int, y: int, col: tuple[int, int, int, int], bounds: tuple[int, int, int, int] | None = None) -> None:
    if bounds is not None:
        bx, by, bw, bh = bounds
        if not (bx <= x < bx + bw and by <= y < by + bh):
            return
    if 0 <= x < img.width and 0 <= y < img.height:
        img.putpixel((x, y), col)


def draw_iso_box_logical(
    img: Image.Image,
    ox: int,
    oy: int,
    cx: float,
    cy: float,
    rx: float,
    ry: float,
    h: int,
    c_top: tuple[int, int, int, int],
    c_left: tuple[int, int, int, int],
    c_right: tuple[int, int, int, int],
    outline: tuple[int, int, int, int] = INK,
) -> None:
    """Draw a crisp pixel-art isometric box on the 32x40 logical canvas."""
    draw = ImageDraw.Draw(img)
    # 4 base vertices in iso space: top, right, bottom, left
    b_top = (ox + round(cx), oy + round(cy - (rx + ry) * 0.5))
    b_right = (ox + round(cx + rx * 2.0), oy + round(cy + (rx - ry) * 0.5))
    b_bot = (ox + round(cx), oy + round(cy + (rx + ry) * 0.5))
    b_left = (ox + round(cx - ry * 2.0), oy + round(cy + (ry - rx) * 0.5))

    t_top = (b_top[0], b_top[1] - h)
    t_right = (b_right[0], b_right[1] - h)
    t_bot = (b_bot[0], b_bot[1] - h)
    t_left = (b_left[0], b_left[1] - h)

    draw.polygon([b_left, b_bot, t_bot, t_left], fill=c_left)
    draw.polygon([b_bot, b_right, t_right, t_bot], fill=c_right)
    draw.polygon([t_top, t_right, t_bot, t_left], fill=c_top)

    # Crisp 1-logical-px outline
    draw.line([t_top, t_right, b_right, b_bot, b_left, t_left, t_top], fill=outline, width=1)
    draw.line([t_left, t_bot, t_right], fill=outline, width=1)
    draw.line([t_bot, b_bot], fill=outline, width=1)


def draw_leaf_cluster(img: Image.Image, cx: int, cy: int, rx: int, ry: int, seed: int) -> None:
    """Paint a stepped pixel-art foliage cluster with dark outline & directional highlight."""
    px = img.load()
    pts: set[tuple[int, int]] = set()
    for dy in range(-ry, ry + 1):
        for dx in range(-rx, rx + 1):
            nx = dx / max(1.0, float(rx))
            ny = dy / max(1.0, float(ry))
            # Slight pixel organic jitter
            jit = 0.14 if ((abs(dx * 7 + dy * 11 + seed)) % 5 == 0) else 0.0
            if nx * nx + ny * ny <= 1.0 + jit:
                pts.add((cx + dx, cy + dy))

    # Outline ring first
    for (x, y) in pts:
        for ox, oy in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            if (x + ox, y + oy) not in pts and 0 <= x + ox < img.width and 0 <= y + oy < img.height:
                px[x + ox, y + oy] = LEAF_OUT

    # Stepped shading from upper-left light to lower-right shadow
    for (x, y) in pts:
        if not (0 <= x < img.width and 0 <= y < img.height):
            continue
        nx = (x - cx) / max(1.0, float(rx))
        ny = (y - cy) / max(1.0, float(ry))
        val = -0.55 * nx - 0.75 * ny
        dither = ((x + y + seed) & 1) * 0.12
        if val + dither > 0.62:
            col = LEAF_HI
        elif val + dither > 0.25:
            col = LEAF_LIGHT
        elif val > -0.15:
            col = LEAF_MID
        elif val > -0.52:
            col = LEAF_DARK
        else:
            col = LEAF_DEEP
        px[x, y] = col


def draw_tree_logical(img: Image.Image, ox: int, oy: int, w: int, h: int, variant: int) -> None:
    """Draw a 2x-ready pixel tree centered on base (ox + w//2, oy + h - 8)."""
    draw = ImageDraw.Draw(img)
    cx = ox + w // 2
    base_y = oy + h - 8

    # Ground contact shadow
    draw.ellipse([cx - 7, base_y - 2, cx + 7, base_y + 3], fill=SHADOW)

    if variant == 0:
        # Compact 32x40 atlas shade tree (base at y=32 inside 32x40)
        # Trunk
        draw.rectangle([cx - 2, base_y - 11, cx + 2, base_y], fill=TRUNK_MID)
        draw.line([(cx - 2, base_y - 11), (cx - 2, base_y)], fill=INK)
        draw.line([(cx + 2, base_y - 11), (cx + 2, base_y)], fill=INK)
        draw.line([(cx - 1, base_y - 10), (cx - 1, base_y - 1)], fill=TRUNK_LIGHT)
        draw.point([(cx - 3, base_y), (cx + 3, base_y)], fill=INK)
        # Canopy clusters
        draw_leaf_cluster(img, cx - 4, base_y - 13, 6, 5, 11)
        draw_leaf_cluster(img, cx + 4, base_y - 14, 6, 5, 23)
        draw_leaf_cluster(img, cx, base_y - 20, 7, 6, 37)
    elif variant == 1:
        # Tall Vietnamese street broadleaf (64x256 -> 32x128 logical, ~52 logical px tall)
        # Roots + trunk
        draw.rectangle([cx - 3, base_y - 24, cx + 2, base_y], fill=TRUNK_MID)
        draw.line([(cx - 3, base_y - 24), (cx - 3, base_y)], fill=INK)
        draw.line([(cx + 3, base_y - 24), (cx + 3, base_y)], fill=INK)
        draw.line([(cx - 1, base_y - 22), (cx - 1, base_y - 1)], fill=TRUNK_LIGHT)
        draw.line([(cx + 1, base_y - 20), (cx + 1, base_y - 1)], fill=TRUNK_DARK)
        draw.point([(cx - 4, base_y), (cx + 4, base_y)], fill=INK)
        # Broad tiered canopy
        draw_leaf_cluster(img, cx - 6, base_y - 28, 7, 6, 41)
        draw_leaf_cluster(img, cx + 6, base_y - 27, 7, 6, 53)
        draw_leaf_cluster(img, cx, base_y - 34, 9, 7, 67)
        draw_leaf_cluster(img, cx - 3, base_y - 42, 7, 6, 79)
        draw_leaf_cluster(img, cx + 4, base_y - 40, 6, 5, 83)
    else:
        # Slender tall tree (32x128 logical, ~56 logical px tall)
        draw.rectangle([cx - 2, base_y - 28, cx + 2, base_y], fill=TRUNK_MID)
        draw.line([(cx - 2, base_y - 28), (cx - 2, base_y)], fill=INK)
        draw.line([(cx + 2, base_y - 28), (cx + 2, base_y)], fill=INK)
        draw.line([(cx - 1, base_y - 26), (cx - 1, base_y - 1)], fill=TRUNK_LIGHT)
        draw.point([(cx - 3, base_y), (cx + 3, base_y)], fill=INK)
        draw_leaf_cluster(img, cx - 4, base_y - 26, 6, 5, 97)
        draw_leaf_cluster(img, cx + 4, base_y - 32, 6, 5, 103)
        draw_leaf_cluster(img, cx - 2, base_y - 39, 7, 6, 113)
        draw_leaf_cluster(img, cx + 1, base_y - 47, 5, 5, 127)


def generate_world_iso_atlas() -> None:
    # Logical 320x80 (10x2 cells of 32x40) -> 640x160
    img = Image.new("RGBA", (320, 80), CLEAR)
    px = img.load()

    # Row 0: Ground tiles 0..9
    # 0..3: Grass variants
    for v in range(4):
        ox = v * 32
        fill_diamond(img, ox, 0, GRASS_BASE)
        for y in range(40):
            for x in range(32):
                if not iso_diamond_mask(x, y):
                    continue
                h = ((x + v * 13) * 73856093 ^ (y + v * 7) * 19349663) & 0xFF
                if h < 22:
                    px[ox + x, y] = GRASS_DARK
                elif h > 234:
                    px[ox + x, y] = GRASS_LIGHT
        # Hand-placed pixel details inside interior (avoid diamond border)
        if v == 1:
            for bx, by in ((11, 31), (19, 34), (15, 29)):
                px[ox + bx, by] = GRASS_TIP
                px[ox + bx + 1, by - 1] = GRASS_TIP
                px[ox + bx, by + 1] = GRASS_DARK
        elif v == 2:
            for bx, by in ((13, 33), (20, 31), (16, 35)):
                px[ox + bx, by] = DIRT_SPECK
                px[ox + bx + 1, by] = STONE_SPECK
        elif v == 3:
            for bx, by in ((10, 32), (17, 30), (21, 33)):
                px[ox + bx, by] = GRASS_TIP
                px[ox + bx - 1, by - 1] = GRASS_LIGHT
                px[ox + bx + 1, by - 1] = GRASS_LIGHT

    # 4: Asphalt road
    fill_diamond(img, 4 * 32, 0, ASPHALT)
    for y in range(40):
        for x in range(32):
            if not iso_diamond_mask(x, y):
                continue
            h = (x * 92821 ^ y * 68917) & 0xFF
            if h < 26:
                px[4 * 32 + x, y] = ASPHALT_DARK
            elif h > 236:
                px[4 * 32 + x, y] = ASPHALT_LIGHT
    # Hairline asphalt crack
    for dx, dy in ((12, 31), (13, 31), (14, 32), (15, 32), (16, 33)):
        px[4 * 32 + dx, dy] = ASPHALT_DARK

    # 5: Asphalt with faded dash
    fill_diamond(img, 5 * 32, 0, ASPHALT)
    for y in range(40):
        for x in range(32):
            if not iso_diamond_mask(x, y):
                continue
            h = ((x + 5) * 92821 ^ y * 68917) & 0xFF
            if h < 24:
                px[5 * 32 + x, y] = ASPHALT_DARK
            elif h > 236:
                px[5 * 32 + x, y] = ASPHALT_LIGHT
    for i in range(-2, 3):
        px[5 * 32 + 16 + i * 2, 32 - i] = ROAD_DASH
        px[5 * 32 + 17 + i * 2, 32 - i] = ROAD_DASH

    # 6 & 9: Water frame 0 and frame 1
    for col_idx, phase in ((6, 0), (9, 2)):
        ox = col_idx * 32
        fill_diamond(img, ox, 0, WATER_DEEP)
        for y in range(40):
            for x in range(32):
                if not iso_diamond_mask(x, y):
                    continue
                if ((x + y * 2 + phase) % 7) == 0:
                    px[ox + x, y] = WATER_MID
        for wx, wy in ((11 + phase, 30), (17 - phase, 33), (14, 35)):
            if iso_diamond_mask(wx, wy) and iso_diamond_mask(wx + 2, wy):
                px[ox + wx, wy] = WATER_GLINT
                px[ox + wx + 1, wy] = WATER_GLINT

    # 7: Bridge planks
    fill_diamond(img, 7 * 32, 0, WOOD_MID)
    for y in range(40):
        for x in range(32):
            if not iso_diamond_mask(x, y):
                continue
            if ((x + y * 2) % 4) == 0:
                px[7 * 32 + x, y] = WOOD_EDGE
            elif ((x - y) % 9) == 0:
                px[7 * 32 + x, y] = WOOD_LIGHT

    # 8: Interior wood floor
    fill_diamond(img, 8 * 32, 0, WOOD_MID)
    for y in range(40):
        for x in range(32):
            if not iso_diamond_mask(x, y):
                continue
            if ((x - y * 2) % 6) == 0:
                px[8 * 32 + x, y] = WOOD_DARK
            elif ((x + y) % 11) == 0:
                px[8 * 32 + x, y] = WOOD_LIGHT

    # Row 1 (oy = 40): OBJ_RECTS[0..7]
    # 0: Stucco wall block
    draw_iso_box_logical(img, 0, 40, 16, 32, 8, 8, 16, STUCCO_TOP, STUCCO_LEFT, STUCCO_RIGHT)
    # 1: Closed door block
    draw_iso_box_logical(img, 32, 40, 16, 32, 8, 8, 16, STUCCO_TOP, STUCCO_LEFT, STUCCO_RIGHT)
    ImageDraw.Draw(img).rectangle([32 + 10, 40 + 21, 32 + 15, 40 + 32], fill=WOOD_MID, outline=INK)
    # 2: Open door block
    draw_iso_box_logical(img, 64, 40, 16, 32, 8, 8, 16, STUCCO_TOP, STUCCO_LEFT, STUCCO_RIGHT)
    ImageDraw.Draw(img).rectangle([64 + 10, 40 + 21, 64 + 15, 40 + 32], fill=INK, outline=INK)
    # 3: Wooden supply crate (matches street_house_sample.png)
    draw = ImageDraw.Draw(img)
    draw.ellipse([96 + 9, 40 + 30, 96 + 23, 40 + 35], fill=SHADOW)
    draw_iso_box_logical(img, 96, 40, 16, 31, 5, 5, 9, WOOD_LIGHT, WOOD_MID, WOOD_DARK)
    draw.line([(96 + 11, 40 + 23), (96 + 15, 40 + 31)], fill=WOOD_EDGE)
    draw.line([(96 + 17, 40 + 31), (96 + 21, 40 + 23)], fill=WOOD_EDGE)
    # 4: Terracotta roof diamond
    fill_diamond(img, 4 * 32, 40, ROOF_TILE)
    for y in range(40):
        for x in range(32):
            if iso_diamond_mask(x, y) and ((x + y * 2) % 5 == 0):
                px[4 * 32 + x, 40 + y] = ROOF_TILE_DARK
    # 5: Tree species 0 (clean 2x logical tree inside 32x40)
    draw_tree_logical(img, 5 * 32, 40, 32, 40, 0)
    # 6: Cut tree stump
    ox = 6 * 32
    draw.ellipse([ox + 10, 40 + 29, ox + 22, 40 + 34], fill=SHADOW)
    draw.rectangle([ox + 13, 40 + 26, ox + 19, 40 + 32], fill=TRUNK_MID, outline=INK)
    draw.ellipse([ox + 13, 40 + 24, ox + 19, 40 + 28], fill=CREAM, outline=INK)
    px[ox + 16, 40 + 26] = TRUNK_MID
    # 7: Small wild pixel bush
    ox = 7 * 32
    draw.ellipse([ox + 10, 40 + 29, ox + 22, 40 + 34], fill=SHADOW)
    draw_leaf_cluster(img, ox + 13, 40 + 28, 3, 3, 211)
    draw_leaf_cluster(img, ox + 19, 40 + 28, 3, 3, 223)
    draw_leaf_cluster(img, ox + 16, 40 + 26, 4, 3, 239)

    upscale_2x(img).save(OUT_DIR / "world_iso_atlas.png", optimize=True)


def generate_world_scenery() -> None:
    # Logical 192x128 (6 cols of 32x128) -> 384x256
    img = Image.new("RGBA", (192, 128), CLEAR)
    draw = ImageDraw.Draw(img)

    # Cols 0..3: 1-4 story weathered stucco facades
    for stories in range(1, 5):
        ox = (stories - 1) * 32
        base_y = 120
        sh = 16
        # Roof cap + story stack
        top_y = base_y - stories * sh
        draw_iso_box_logical(img, ox, 0, 16, base_y, 7, 7, stories * sh, ROOF_TILE_DARK, STUCCO_LEFT, STUCCO_RIGHT)
        for st in range(stories):
            wy = base_y - st * sh - 10
            # Left & right windows with dark teal glass + sill
            draw.rectangle([ox + 5, wy, ox + 11, wy + 6], fill=GLASS_DARK, outline=INK)
            draw.point([(ox + 6, wy + 1), (ox + 7, wy + 1)], fill=GLASS_HI)
            draw.line([(ox + 5, wy + 6), (ox + 11, wy + 6)], fill=CREAM)
            draw.rectangle([ox + 20, wy, ox + 26, wy + 6], fill=GLASS_DARK, outline=INK)
            draw.point([(ox + 21, wy + 1), (ox + 22, wy + 1)], fill=GLASS_HI)
            if st > 0:
                draw.line([(ox + 2, base_y - st * sh), (ox + 16, base_y - st * sh + 7)], fill=STUCCO_DARK)
                draw.line([(ox + 16, base_y - st * sh + 7), (ox + 30, base_y - st * sh)], fill=INK)
        # Keep top_y crisp
        _ = top_y

    # Col 4 & 5: Tree species 1 & 2 (strict 2x pixel clusters, 1.0x scale in renderer)
    draw.rectangle([128, 0, 191, 127], fill=CLEAR)
    draw_tree_logical(img, 4 * 32, 0, 32, 128, 1)
    draw_tree_logical(img, 5 * 32, 0, 32, 128, 2)

    upscale_2x(img).save(OUT_DIR / "world_scenery.png", optimize=True)


def generate_colony_iso_atlas() -> None:
    # Logical 256x80 (8x2 cells of 32x40) -> 512x160
    img = Image.new("RGBA", (256, 80), CLEAR)
    draw = ImageDraw.Draw(img)

    # Row 0
    # 0: blueprint_frame
    ox = 0
    pts = [(ox + 16, 24), (ox + 30, 32), (ox + 16, 39), (ox + 2, 32)]
    draw.polygon(pts, outline=(110, 210, 245, 235))
    for cx, cy in ((16, 24), (30, 32), (16, 39), (2, 32)):
        draw.line([(ox + cx, cy), (ox + cx, cy - 8)], fill=(110, 210, 245, 200))

    # 1: wood_wall
    draw_iso_box_logical(img, 32, 0, 16, 32, 8, 8, 16, WOOD_LIGHT, WOOD_MID, WOOD_DARK)
    for dy in (20, 24, 28):
        draw.line([(32 + 2, dy), (32 + 15, dy + 6)], fill=WOOD_EDGE)
        draw.line([(32 + 16, dy + 6), (32 + 29, dy)], fill=INK)

    # 2: metal_wall
    draw_iso_box_logical(img, 64, 0, 16, 32, 8, 8, 16, METAL_TOP, METAL_LEFT, METAL_RIGHT)
    for dx in (6, 11, 20, 25):
        draw.line([(64 + dx, 18), (64 + dx, 31)], fill=METAL_DARK)

    # 3: wood_door_closed
    draw_iso_box_logical(img, 96, 0, 16, 32, 8, 8, 16, WOOD_LIGHT, WOOD_MID, WOOD_DARK)
    draw.rectangle([96 + 10, 20, 96 + 15, 32], fill=WOOD_DARK, outline=INK)
    img.putpixel((96 + 14, 26), AMBER)

    # 4: wood_door_open
    draw_iso_box_logical(img, 128, 0, 16, 32, 8, 8, 16, WOOD_LIGHT, WOOD_MID, WOOD_DARK)
    draw.rectangle([128 + 10, 20, 128 + 15, 32], fill=INK, outline=INK)

    # 5: wood_floor
    fill_diamond(img, 5 * 32, 0, WOOD_MID)
    for y in range(40):
        for x in range(32):
            if iso_diamond_mask(x, y):
                if ((x - y * 2) % 6) == 0:
                    img.putpixel((5 * 32 + x, y), WOOD_DARK)
                elif ((x + y) % 9) == 0:
                    img.putpixel((5 * 32 + x, y), WOOD_LIGHT)

    # 6: sandbag
    draw.ellipse([6 * 32 + 6, 29, 6 * 32 + 26, 36], fill=SHADOW)
    draw_iso_box_logical(img, 6 * 32, 0, 16, 32, 6, 6, 7, SANDBAG_TOP, SANDBAG_LEFT, SANDBAG_RIGHT)
    draw.line([(6 * 32 + 8, 28), (6 * 32 + 15, 31)], fill=INK)
    draw.line([(6 * 32 + 17, 31), (6 * 32 + 24, 28)], fill=INK)

    # 7: bed
    ox = 7 * 32
    draw.ellipse([ox + 7, 29, ox + 25, 36], fill=SHADOW)
    draw_iso_box_logical(img, ox, 0, 16, 32, 6, 4, 4, RED_CAP, WOOD_MID, WOOD_DARK)
    draw_iso_box_logical(img, ox, 0, 12, 29, 2, 3, 5, WOOD_LIGHT, WOOD_MID, WOOD_DARK)
    draw.polygon([(ox + 13, 25), (ox + 17, 27), (ox + 15, 29), (ox + 11, 27)], fill=CREAM)

    # Row 1 (oy = 40)
    # 0: workbench
    ox = 0
    draw.ellipse([ox + 6, 40 + 29, ox + 26, 40 + 36], fill=SHADOW)
    for lx, ly in ((9, 31), (22, 31), (16, 34)):
        draw.line([(ox + lx, 40 + ly), (ox + lx, 40 + ly - 5)], fill=INK, width=2)
    draw_iso_box_logical(img, ox, 40, 16, 28, 6, 5, 3, WOOD_LIGHT, WOOD_MID, WOOD_DARK)
    draw.line([(ox + 12, 40 + 23), (ox + 15, 40 + 25)], fill=METAL_TOP)

    # 1: storage_crate
    ox = 32
    draw.ellipse([ox + 8, 40 + 30, ox + 24, 40 + 36], fill=SHADOW)
    draw_iso_box_logical(img, ox, 40, 16, 31, 5, 5, 10, WOOD_LIGHT, WOOD_MID, WOOD_DARK)
    draw.line([(ox + 11, 40 + 22), (ox + 15, 40 + 31)], fill=WOOD_EDGE)
    draw.line([(ox + 17, 40 + 31), (ox + 21, 40 + 22)], fill=WOOD_EDGE)

    # 2..4: crop_0, crop_1, crop_2
    for st in range(3):
        ox = (2 + st) * 32
        fill_diamond(img, ox, 40, (54, 42, 32, 255))
        for cx_off in (-4, 0, 4):
            sx = ox + 16 + cx_off
            sy = 40 + 31 + (cx_off // 2)
            h_stem = 2 + st * 3
            col_c = LEAF_LIGHT if st < 2 else (178, 168, 86, 255)
            draw.line([(sx, sy), (sx, sy - h_stem)], fill=col_c)
            if st >= 1:
                img.putpixel((sx - 1, sy - h_stem + 1), LEAF_HI)
                img.putpixel((sx + 1, sy - h_stem), LEAF_HI)

    # 5: item_wood
    ox = 5 * 32
    draw.rectangle([ox + 11, 40 + 28, ox + 21, 40 + 32], fill=WOOD_MID, outline=INK)
    draw.line([(ox + 12, 40 + 29), (ox + 20, 40 + 29)], fill=WOOD_LIGHT)

    # 6: item_scrap
    ox = 6 * 32
    draw.rectangle([ox + 12, 40 + 27, ox + 20, 40 + 33], fill=METAL_LEFT, outline=INK)
    draw.point([(ox + 14, 40 + 29), (ox + 18, 40 + 31)], fill=METAL_TOP)

    # 7: item_food
    ox = 7 * 32
    draw.rectangle([ox + 12, 40 + 27, ox + 20, 40 + 33], fill=LEAF_MID, outline=INK)
    draw.line([(ox + 14, 40 + 30), (ox + 18, 40 + 30)], fill=AMBER)

    upscale_2x(img).save(OUT_DIR / "colony_iso_atlas.png", optimize=True)


def generate_colony_structures_extra() -> None:
    # Logical 192x40 (6x1 cells of 32x40) -> 384x80
    img = Image.new("RGBA", (192, 40), CLEAR)
    draw = ImageDraw.Draw(img)

    # 0: generator (diesel unit with yellow-olive housing, exhaust & red cap)
    ox = 0
    draw.ellipse([ox + 7, 29, ox + 25, 36], fill=SHADOW)
    draw_iso_box_logical(img, ox, 0, 16, 32, 6, 5, 10, (186, 148, 72, 255), (154, 120, 56, 255), (112, 86, 42, 255))
    draw.line([(ox + 13, 18), (ox + 13, 13), (ox + 11, 12)], fill=INK, width=1)
    draw.point([(ox + 18, 19), (ox + 19, 19)], fill=RED_CAP)
    draw.rectangle([ox + 18, 25, ox + 21, 28], fill=METAL_DARK, outline=INK)

    # 1: fridge (tall upright mint-cream refrigerator)
    ox = 32
    draw.ellipse([ox + 8, 30, ox + 24, 36], fill=SHADOW)
    draw_iso_box_logical(img, ox, 0, 16, 32, 4, 4, 17, CREAM, MINT, (124, 144, 132, 255))
    draw.line([(ox + 9, 20), (ox + 15, 23)], fill=INK)
    draw.line([(ox + 14, 17), (ox + 14, 19)], fill=METAL_TOP)
    draw.line([(ox + 14, 24), (ox + 14, 28)], fill=METAL_TOP)

    # 2: watchtower (elevated timber guard platform on 4 posts)
    ox = 64
    draw.ellipse([ox + 6, 29, ox + 26, 36], fill=SHADOW)
    for px_x, px_y in ((9, 31), (23, 31), (16, 35), (16, 27)):
        draw.line([(ox + px_x, px_y), (ox + px_x, px_y - 14)], fill=INK, width=2)
        draw.line([(ox + px_x, px_y - 1), (ox + px_x, px_y - 13)], fill=WOOD_DARK, width=1)
    draw_iso_box_logical(img, ox, 0, 16, 20, 6, 6, 4, WOOD_LIGHT, WOOD_MID, WOOD_DARK)
    draw_iso_box_logical(img, ox, 0, 16, 16, 6, 6, 3, WOOD_DARK, WOOD_MID, WOOD_DARK)

    # 3: gate (reinforced riveted steel gate with X-bracing)
    ox = 96
    draw_iso_box_logical(img, ox, 0, 16, 32, 8, 8, 17, METAL_TOP, METAL_LEFT, METAL_RIGHT)
    draw.rectangle([ox + 9, 19, ox + 15, 32], fill=METAL_DARK, outline=INK)
    draw.line([(ox + 9, 19), (ox + 15, 32)], fill=METAL_TOP)
    draw.line([(ox + 15, 19), (ox + 9, 32)], fill=METAL_TOP)

    # 4: spike_trap (angled sharpened wooden stakes in dark frame)
    ox = 128
    fill_diamond(img, ox, 0, (48, 40, 32, 255))
    for sx, sy in ((11, 31), (16, 29), (20, 32), (14, 34)):
        draw.line([(ox + sx, sy), (ox + sx + 2, sy - 6)], fill=INK, width=2)
        draw.line([(ox + sx, sy), (ox + sx + 2, sy - 5)], fill=WOOD_LIGHT, width=1)
        img.putpixel((ox + sx + 2, sy - 6), CREAM)

    # 5: lamp (tall dark iron lamp post with warm amber lantern)
    ox = 160
    draw.ellipse([ox + 12, 30, ox + 20, 35], fill=SHADOW)
    draw.line([(ox + 16, 32), (ox + 16, 11)], fill=INK, width=2)
    draw.line([(ox + 16, 31), (ox + 16, 12)], fill=METAL_DARK, width=1)
    draw.rectangle([ox + 14, 7, ox + 18, 11], fill=AMBER, outline=INK)
    draw.line([(ox + 13, 7), (ox + 19, 7)], fill=INK)

    upscale_2x(img).save(OUT_DIR / "colony_structures_extra.png", optimize=True)


def generate_interior_props_2x() -> None:
    # Logical 192x40 (6x1 cells of 32x40) -> 384x80
    img = Image.new("RGBA", (192, 40), CLEAR)
    draw = ImageDraw.Draw(img)

    # 0: table (wooden dining/office table with 4 legs & mug/notebook)
    ox = 0
    draw.ellipse([ox + 6, 29, ox + 26, 36], fill=SHADOW)
    for lx, ly in ((9, 31), (23, 31), (16, 34)):
        draw.line([(ox + lx, ly), (ox + lx, ly - 5)], fill=INK, width=2)
    draw_iso_box_logical(img, ox, 0, 16, 28, 6, 5, 2, WOOD_LIGHT, WOOD_MID, WOOD_DARK)
    draw.rectangle([ox + 13, 21, ox + 16, 23], fill=CREAM)
    img.putpixel((ox + 19, 22), RED_CAP)

    # 1: shelf (supermarket/storage shelving rack stocked with colorful cans/boxes)
    ox = 32
    draw.ellipse([ox + 7, 29, ox + 25, 36], fill=SHADOW)
    draw_iso_box_logical(img, ox, 0, 16, 32, 6, 4, 16, METAL_TOP, METAL_LEFT, METAL_RIGHT)
    for sy in (21, 25, 29):
        draw.line([(ox + 7, sy), (ox + 15, sy + 4)], fill=INK)
        draw.line([(ox + 17, sy + 4), (ox + 25, sy)], fill=INK)
        img.putpixel((ox + 9, sy - 1), RED_CAP)
        img.putpixel((ox + 11, sy), AMBER)
        img.putpixel((ox + 13, sy + 1), LEAF_LIGHT)
        img.putpixel((ox + 19, sy + 1), CREAM)
        img.putpixel((ox + 22, sy), METAL_TOP)

    # 2: med_cabinet (white-mint medical cabinet with red cross + emblem)
    ox = 64
    draw.ellipse([ox + 8, 30, ox + 24, 36], fill=SHADOW)
    draw_iso_box_logical(img, ox, 0, 16, 32, 4, 4, 15, CREAM, MINT, (124, 144, 132, 255))
    draw.line([(ox + 11, 21), (ox + 11, 25)], fill=RED_CAP)
    draw.line([(ox + 10, 23), (ox + 12, 23)], fill=RED_CAP)
    draw.rectangle([ox + 18, 20, ox + 22, 26], fill=GLASS_DARK, outline=INK)

    # 3: stove (kitchen stove/counter with dark burners & oven door)
    ox = 96
    draw.ellipse([ox + 7, 29, ox + 25, 36], fill=SHADOW)
    draw_iso_box_logical(img, ox, 0, 16, 32, 5, 5, 10, CREAM, METAL_LEFT, METAL_RIGHT)
    draw.point([(ox + 14, 19), (ox + 18, 21), (ox + 13, 21), (ox + 17, 19)], fill=INK)
    draw.rectangle([ox + 9, 25, ox + 14, 30], fill=GLASS_DARK, outline=INK)

    # 4: sofa (olive-brown living room sofa with cushions & armrests)
    ox = 128
    draw.ellipse([ox + 6, 29, ox + 26, 36], fill=SHADOW)
    draw_iso_box_logical(img, ox, 0, 16, 32, 6, 4, 5, (116, 98, 72, 255), (94, 78, 56, 255), (72, 58, 42, 255))
    draw_iso_box_logical(img, ox, 0, 14, 29, 5, 2, 9, (132, 112, 82, 255), (104, 86, 62, 255), (78, 63, 45, 255))

    # 5: counter (shop checkout/kitchen counter with cash register)
    ox = 160
    draw.ellipse([ox + 6, 29, ox + 26, 36], fill=SHADOW)
    draw_iso_box_logical(img, ox, 0, 16, 32, 6, 5, 9, CREAM, WOOD_MID, WOOD_DARK)
    draw_iso_box_logical(img, ox, 0, 15, 22, 2, 2, 3, METAL_TOP, METAL_LEFT, METAL_RIGHT)

    upscale_2x(img).save(OUT_DIR / "interior_props_2x.png", optimize=True)


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    generate_world_iso_atlas()
    generate_world_scenery()
    generate_colony_iso_atlas()
    generate_colony_structures_extra()
    generate_interior_props_2x()
    print("Generated 2x pixel-art atlases in", OUT_DIR)


if __name__ == "__main__":
    main()
