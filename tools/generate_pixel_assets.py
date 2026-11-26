"""Generate original raster pixel art used by the survival screen.

The game only needs the generated PNG files. Pillow is required only when the
art is regenerated. Every shape is drawn on a low-resolution canvas and scaled
with nearest-neighbor sampling, so no anti-aliased vector edges enter runtime.
"""

from __future__ import annotations

from pathlib import Path
import math
import random
import subprocess

from PIL import Image, ImageDraw


ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "assets" / "pixel"
SCALE = 2
GROUND_ORIGIN = (-1400.0, -700.0)

PALETTE = {
    "transparent": (0, 0, 0, 0),
    "ink": (14, 24, 28, 255),
    "deep": (22, 35, 38, 255),
    "asphalt": (42, 55, 58, 255),
    "asphalt_light": (51, 66, 68, 255),
    "grass": (47, 65, 54, 255),
    "grass_dark": (39, 55, 48, 255),
    "grass_light": (59, 78, 59, 255),
    "concrete": (104, 112, 105, 255),
    "concrete_dark": (72, 82, 79, 255),
    "concrete_light": (128, 135, 122, 255),
    "cream": (190, 185, 151, 255),
    "tan": (163, 139, 92, 255),
    "wood": (111, 81, 52, 255),
    "wood_light": (145, 111, 69, 255),
    "rust": (139, 70, 50, 255),
    "rust_dark": (91, 51, 42, 255),
    "teal": (54, 100, 96, 255),
    "teal_light": (83, 126, 117, 255),
    "glass": (43, 72, 78, 255),
    "glass_light": (91, 128, 127, 255),
    "foliage": (48, 78, 60, 255),
    "foliage_light": (67, 96, 66, 255),
    "foliage_dark": (31, 57, 49, 255),
    "amber": (224, 180, 93, 255),
    "skin": (180, 153, 119, 255),
    "zombie_skin": (126, 145, 116, 255),
    "blood": (91, 42, 38, 255),
    "shadow": (8, 17, 20, 150),
}

PUDDLES = [
    (14.0, 4.0, 28.0),
    (15.5, 7.2, 22.0),
    (13.4, 10.5, 26.0),
    (18.5, 14.4, 24.0),
    (21.4, 15.6, 30.0),
    (15.8, 19.4, 27.0),
    (14.2, 23.0, 23.0),
    (8.5, 14.5, 25.0),
    (4.0, 15.8, 21.0),
]


def shade(color: tuple[int, int, int, int], amount: int) -> tuple[int, int, int, int]:
    return tuple(max(0, min(255, channel + amount)) for channel in color[:3]) + (color[3],)


def nearest(image: Image.Image) -> Image.Image:
    return image.resize((image.width * SCALE, image.height * SCALE), Image.Resampling.NEAREST)


def save_sprite(name: str, image: Image.Image) -> None:
    subdir = "actors" if name.startswith(("player_", "zombie_")) else "props"
    target = OUTPUT / subdir / name
    target.parent.mkdir(parents=True, exist_ok=True)
    nearest(image).save(target, optimize=True)


def ground_iso(x: float, y: float, height: float = 0.0) -> tuple[int, int]:
    world_x = 730.0 + (x - y) * 32.0
    world_y = 60.0 + (x + y) * 16.0 - height
    return (round((world_x - GROUND_ORIGIN[0]) / 2.0), round((world_y - GROUND_ORIGIN[1]) / 2.0))


def ground_tile(draw: ImageDraw.ImageDraw, x: float, y: float, width: float, depth: float, color: tuple[int, int, int, int]) -> None:
    draw.polygon(
        [ground_iso(x, y), ground_iso(x + width, y), ground_iso(x + width, y + depth), ground_iso(x, y + depth)],
        fill=color,
    )


def stable_variation(x: int, y: int, spread: int) -> int:
    value = ((x + 79) * 92821) ^ ((y - 43) * 68917) ^ 0x45D9F3B
    return abs(value) % (spread * 2 + 1) - spread


def draw_ground() -> None:
    image = Image.new("RGBA", (2048, 1280), PALETTE["deep"])
    draw = ImageDraw.Draw(image)
    for x in range(-40, 66):
        for y in range(-40, 66):
            variation = stable_variation(x, y, 5)
            on_road = 12 <= x < 17 or 13 <= y < 17
            on_walk = x in (11, 17) or y in (12, 17)
            if on_road:
                color = shade(PALETTE["asphalt"], variation // 2)
            elif on_walk:
                color = shade(PALETTE["concrete"], variation)
            else:
                color = shade(PALETTE["grass"], variation)
            ground_tile(draw, x, y, 1.01, 1.01, color)
            if on_walk and (x + y) % 2 == 0:
                a = ground_iso(x, y)
                b = ground_iso(x + 1, y)
                draw.line((a, b), fill=(51, 63, 61, 180), width=1)

    for lane in range(-36, 65, 4):
        if lane < 11 or lane > 18:
            ground_tile(draw, 14.45, lane, 0.10, 1.55, shade(PALETTE["tan"], -25))
            ground_tile(draw, lane, 14.82, 1.55, 0.10, shade(PALETTE["tan"], -25))

    for offset in range(5):
        ground_tile(draw, 12.12 + offset * 0.94, 11.82, 0.52, 0.68, PALETTE["concrete_light"])
        ground_tile(draw, 10.92, 13.28 + offset * 0.74, 0.68, 0.40, PALETTE["concrete_light"])

    for x in (11.92, 17.02):
        ground_tile(draw, x, -40, 0.10, 106, PALETTE["ink"])
    for y in (12.92, 17.02):
        ground_tile(draw, -40, y, 106, 0.10, PALETTE["ink"])

    for x in range(6, 21):
        for y in range(6, 21):
            ground_tile(
                draw,
                x * 0.5,
                y * 0.5,
                0.49,
                0.49,
                PALETTE["concrete"] if (x + y) % 2 == 0 else PALETTE["concrete_dark"],
            )

    rng = random.Random(41709)
    for _ in range(1250):
        x = rng.uniform(-8.0, 34.0)
        y = rng.uniform(-8.0, 34.0)
        px, py = ground_iso(x, y)
        if 12 <= x < 17 or 13 <= y < 17:
            color = (106, 119, 113, rng.randint(35, 75))
        else:
            color = (93, 111, 70, rng.randint(55, 105))
        draw.point((px, py), fill=color)

    for x, y, radius in PUDDLES:
        px, py = ground_iso(x, y)
        rx = round(radius / 2.0)
        ry = max(2, round(radius / 5.0))
        draw.ellipse((px - rx, py - ry, px + rx, py + ry), fill=(62, 88, 94, 210))
        draw.line((px - rx + 3, py - 1, px + rx - 2, py - 1), fill=(111, 141, 142, 145), width=1)
        draw.point((px + rx // 3, py + 1), fill=(151, 166, 153, 150))

    for index in range(38):
        x = 12.2 + ((index * 1.73) % 4.6)
        y = -3.0 + index * 0.93
        px, py = ground_iso(x, y)
        draw.line((px, py, px + 4, py + 3, px + 1, py + 7, px + 8, py + 10), fill=PALETTE["ink"], width=1)

    manhole = ground_iso(15.4, 14.0)
    draw.ellipse((manhole[0] - 8, manhole[1] - 4, manhole[0] + 8, manhole[1] + 4), fill=PALETTE["ink"])
    draw.ellipse((manhole[0] - 6, manhole[1] - 3, manhole[0] + 6, manhole[1] + 3), fill=PALETTE["concrete_dark"])
    for dy in (-2, 0, 2):
        draw.line((manhole[0] - 4, manhole[1] + dy, manhole[0] + 4, manhole[1] + dy), fill=PALETTE["deep"], width=1)

    blood = ground_iso(16.3, 13.1)
    for ox, oy, size in ((0, 0, 4), (5, 2, 2), (-4, 2, 2), (8, -1, 1), (-7, -2, 1)):
        draw.ellipse((blood[0] + ox - size, blood[1] + oy - max(1, size // 2), blood[0] + ox + size, blood[1] + oy + max(1, size // 2)), fill=PALETTE["blood"])

    tiles_dir = OUTPUT / "tiles"
    tiles_dir.mkdir(parents=True, exist_ok=True)
    image.save(tiles_dir / "world_ground.png", optimize=True)


PIXEL_FONT = {
    "A": ("010", "101", "111", "101", "101"),
    "C": ("111", "100", "100", "100", "111"),
    "E": ("111", "100", "110", "100", "111"),
    "H": ("101", "101", "111", "101", "101"),
    "K": ("101", "110", "100", "110", "101"),
    "L": ("100", "100", "100", "100", "111"),
    "M": ("10001", "11011", "10101", "10101", "10101"),
    "O": ("111", "101", "101", "101", "111"),
    "R": ("110", "101", "110", "101", "101"),
    "T": ("111", "010", "010", "010", "010"),
    "W": ("10101", "10101", "10101", "11011", "10001"),
    " ": ("0", "0", "0", "0", "0"),
}


def pixel_text(draw: ImageDraw.ImageDraw, at: tuple[int, int], text: str, color: tuple[int, int, int, int], scale: int = 1) -> None:
    cursor_x, cursor_y = at
    for char in text.upper():
        glyph = PIXEL_FONT.get(char, PIXEL_FONT[" "])
        width = len(glyph[0])
        for row, bits in enumerate(glyph):
            for column, bit in enumerate(bits):
                if bit == "1":
                    draw.rectangle(
                        (
                            cursor_x + column * scale,
                            cursor_y + row * scale,
                            cursor_x + (column + 1) * scale - 1,
                            cursor_y + (row + 1) * scale - 1,
                        ),
                        fill=color,
                    )
        cursor_x += (width + 1) * scale


def draw_store() -> None:
    image = Image.new("RGBA", (280, 150), PALETTE["transparent"])
    draw = ImageDraw.Draw(image)
    draw.ellipse((26, 125, 254, 148), fill=PALETTE["shadow"])
    left_wall = [(140, 24), (30, 79), (30, 126), (140, 72)]
    right_wall = [(140, 24), (250, 79), (250, 126), (140, 72)]
    draw.polygon(left_wall, fill=(130, 132, 112, 255))
    draw.polygon(right_wall, fill=(91, 104, 96, 255))
    draw.line((140, 24, 30, 79, 30, 126), fill=PALETTE["concrete_light"], width=3)
    draw.line((140, 24, 250, 79, 250, 126), fill=PALETTE["concrete"], width=3)
    draw.polygon([(134, 30), (36, 79), (36, 93), (134, 44)], fill=PALETTE["teal"])
    draw.polygon([(146, 30), (244, 79), (244, 93), (146, 44)], fill=shade(PALETTE["teal"], -15))
    pixel_text(draw, (55, 76), "HOLLOW CREEK", PALETTE["cream"])
    pixel_text(draw, (171, 76), "MARKET", PALETTE["cream"])
    for offset in (0, 38, 76):
        x = 52 + offset
        draw.polygon([(x, 96), (x + 24, 84), (x + 24, 105), (x, 117)], fill=PALETTE["glass"])
        draw.line((x + 3, 96, x + 22, 87), fill=PALETTE["glass_light"], width=1)
    for offset in (0, 38):
        x = 164 + offset
        draw.polygon([(x, 84), (x + 26, 97), (x + 26, 117), (x, 104)], fill=shade(PALETTE["glass"], -7))
        draw.line((x + 2, 86, x + 24, 97), fill=PALETTE["glass_light"], width=1)
    for x in (46, 84, 178, 216):
        draw.line((x, 91, x + 27, 105), fill=PALETTE["wood"], width=3)
        draw.line((x + 4, 111, x + 25, 100), fill=PALETTE["wood_light"], width=2)
    for index in range(30):
        px = 38 + (index * 31) % 198
        py = 48 + (index * 17) % 72
        draw.point((px, py), fill=(66, 77, 70, 170))
    save_sprite("store_shell.png", image)


def draw_house() -> None:
    image = Image.new("RGBA", (190, 135), PALETTE["transparent"])
    draw = ImageDraw.Draw(image)
    draw.ellipse((17, 113, 175, 134), fill=PALETTE["shadow"])
    draw.polygon([(95, 41), (23, 77), (23, 116), (95, 80)], fill=(128, 128, 110, 255))
    draw.polygon([(95, 41), (167, 77), (167, 116), (95, 80)], fill=(81, 94, 89, 255))
    draw.polygon([(95, 8), (16, 49), (94, 88), (95, 39)], fill=(60, 79, 76, 255))
    draw.polygon([(95, 8), (174, 49), (96, 88), (95, 39)], fill=(39, 61, 64, 255))
    for row in range(5):
        y = 20 + row * 10
        draw.line((95, y - 12, 21 + row * 2, y + 25), fill=(87, 102, 93, 255), width=1)
        draw.line((95, y - 12, 169 - row * 2, y + 25), fill=(55, 75, 74, 255), width=1)
    for x, y, side in ((38, 82, "left"), (67, 68, "left"), (116, 68, "right"), (145, 82, "right")):
        if side == "left":
            window = [(x, y), (x + 19, y - 10), (x + 19, y + 10), (x, y + 20)]
        else:
            window = [(x, y - 10), (x + 19, y), (x + 19, y + 20), (x, y + 10)]
        draw.polygon(window, fill=PALETTE["glass"])
        draw.line((*window[0], *window[2]), fill=PALETTE["wood_light"], width=3)
        draw.line((*window[1], *window[3]), fill=PALETTE["wood"], width=2)
    draw.polygon([(103, 91), (121, 100), (121, 123), (103, 114)], fill=shade(PALETTE["teal"], -18))
    draw.rectangle((145, 27, 158, 49), fill=(101, 94, 72, 255))
    draw.line((145, 32, 158, 32), fill=PALETTE["ink"], width=1)
    save_sprite("house.png", image)


def draw_car(name: str, body: tuple[int, int, int, int]) -> None:
    image = Image.new("RGBA", (78, 52), PALETTE["transparent"])
    draw = ImageDraw.Draw(image)
    draw.ellipse((5, 39, 73, 51), fill=PALETTE["shadow"])
    draw.ellipse((13, 35, 25, 47), fill=PALETTE["ink"])
    draw.ellipse((54, 35, 66, 47), fill=PALETTE["ink"])
    draw.polygon([(7, 28), (31, 16), (69, 28), (47, 41)], fill=shade(body, -22))
    draw.polygon([(7, 28), (47, 41), (47, 47), (7, 34)], fill=body)
    draw.polygon([(47, 41), (69, 28), (69, 34), (47, 47)], fill=shade(body, -42))
    draw.polygon([(25, 19), (34, 10), (57, 18), (47, 29)], fill=shade(body, 10))
    draw.polygon([(29, 19), (36, 13), (45, 16), (40, 23)], fill=PALETTE["glass"])
    draw.polygon([(47, 17), (55, 20), (47, 27), (42, 24)], fill=shade(PALETTE["glass"], -8))
    draw.line((12, 29, 44, 40), fill=shade(body, 28), width=1)
    draw.rectangle((10, 31, 14, 33), fill=PALETTE["cream"])
    draw.rectangle((61, 29, 66, 31), fill=PALETTE["rust"])
    for px, py in ((21, 27), (37, 34), (55, 28), (45, 18)):
        draw.rectangle((px, py, px + 2, py + 1), fill=PALETTE["rust_dark"])
    save_sprite(name, image)


def draw_tree() -> None:
    image = Image.new("RGBA", (64, 90), PALETTE["transparent"])
    draw = ImageDraw.Draw(image)
    draw.ellipse((15, 80, 50, 89), fill=PALETTE["shadow"])
    draw.rectangle((29, 37, 34, 83), fill=PALETTE["wood"])
    draw.rectangle((31, 39, 33, 82), fill=PALETTE["wood_light"])
    layers = [(10, 35, 29), (20, 30, 27), (31, 27, 24), (41, 23, 21), (51, 19, 18)]
    for index, (top, half_width, height) in enumerate(layers):
        color = PALETTE["foliage"] if index % 2 == 0 else PALETTE["foliage_dark"]
        draw.polygon([(32, top), (32 - half_width, top + height), (25, top + height - 3), (32, top + height + 3), (39, top + height - 3), (32 + half_width, top + height)], fill=color)
        draw.line((32, top + 2, 32 + half_width - 5, top + height - 1), fill=PALETTE["foliage_light"], width=1)
    for px, py in ((18, 37), (43, 31), (12, 50), (48, 53), (27, 21)):
        draw.point((px, py), fill=(110, 126, 83, 255))
    save_sprite("pine_tree.png", image)


def draw_lamp() -> None:
    image = Image.new("RGBA", (52, 82), PALETTE["transparent"])
    draw = ImageDraw.Draw(image)
    draw.ellipse((13, 75, 39, 81), fill=PALETTE["shadow"])
    draw.rectangle((24, 17, 28, 77), fill=PALETTE["ink"])
    draw.rectangle((26, 18, 27, 76), fill=PALETTE["concrete_dark"])
    draw.line((26, 18, 42, 11), fill=PALETTE["ink"], width=3)
    draw.polygon([(37, 9), (47, 10), (50, 14), (40, 16), (34, 13)], fill=PALETTE["teal"])
    draw.rectangle((40, 15, 46, 17), fill=PALETTE["amber"])
    draw.rectangle((22, 76, 30, 79), fill=PALETTE["deep"])
    save_sprite("street_lamp.png", image)


def draw_shelf() -> None:
    image = Image.new("RGBA", (70, 44), PALETTE["transparent"])
    draw = ImageDraw.Draw(image)
    draw.ellipse((5, 36, 66, 43), fill=PALETTE["shadow"])
    for y in (15, 25, 35):
        draw.polygon([(8, y), (31, y - 11), (62, y), (39, y + 11)], fill=PALETTE["concrete"])
        draw.line((8, y, 39, y + 11, 62, y), fill=PALETTE["ink"], width=1)
    for index in range(8):
        x = 15 + index * 5
        y = 12 + (index % 2) * 9
        color = (PALETTE["tan"], PALETTE["teal_light"], PALETTE["rust"])[index % 3]
        draw.rectangle((x, y, x + 3, y + 5), fill=color)
    draw.line((10, 13, 10, 37), fill=PALETTE["ink"], width=2)
    draw.line((60, 13, 60, 37), fill=PALETTE["ink"], width=2)
    save_sprite("store_shelf.png", image)


def draw_counter() -> None:
    image = Image.new("RGBA", (82, 43), PALETTE["transparent"])
    draw = ImageDraw.Draw(image)
    draw.ellipse((5, 35, 76, 42), fill=PALETTE["shadow"])
    draw.polygon([(8, 18), (34, 6), (74, 19), (47, 33)], fill=PALETTE["wood_light"])
    draw.polygon([(8, 18), (47, 33), (47, 40), (8, 25)], fill=PALETTE["wood"])
    draw.polygon([(47, 33), (74, 19), (74, 27), (47, 40)], fill=shade(PALETTE["wood"], -25))
    draw.rectangle((45, 12, 59, 21), fill=PALETTE["deep"])
    draw.rectangle((47, 10, 57, 13), fill=PALETTE["glass_light"])
    draw.rectangle((20, 18, 29, 22), fill=PALETTE["cream"])
    save_sprite("store_counter.png", image)


def draw_freezer() -> None:
    image = Image.new("RGBA", (48, 62), PALETTE["transparent"])
    draw = ImageDraw.Draw(image)
    draw.ellipse((8, 54, 42, 61), fill=PALETTE["shadow"])
    draw.polygon([(9, 16), (25, 8), (42, 16), (25, 25)], fill=PALETTE["concrete_light"])
    draw.polygon([(9, 16), (25, 25), (25, 57), (9, 48)], fill=PALETTE["concrete"])
    draw.polygon([(25, 25), (42, 16), (42, 49), (25, 57)], fill=PALETTE["concrete_dark"])
    draw.polygon([(12, 22), (23, 28), (23, 43), (12, 37)], fill=PALETTE["glass"])
    draw.polygon([(28, 26), (39, 20), (39, 35), (28, 41)], fill=shade(PALETTE["glass"], -8))
    draw.line((17, 25, 17, 39), fill=PALETTE["glass_light"], width=1)
    draw.line((34, 23, 34, 37), fill=PALETTE["glass_light"], width=1)
    save_sprite("store_freezer.png", image)


def draw_sign() -> None:
    image = Image.new("RGBA", (68, 62), PALETTE["transparent"])
    draw = ImageDraw.Draw(image)
    draw.ellipse((20, 55, 47, 61), fill=PALETTE["shadow"])
    draw.rectangle((32, 19, 35, 57), fill=PALETTE["concrete_dark"])
    draw.polygon([(5, 14), (58, 20), (63, 31), (10, 25)], fill=PALETTE["teal"])
    draw.line((7, 15, 58, 21), fill=PALETTE["teal_light"], width=1)
    pixel_text(draw, (16, 19), "CREEK", PALETTE["cream"])
    save_sprite("street_sign.png", image)


def draw_barricade() -> None:
    image = Image.new("RGBA", (68, 40), PALETTE["transparent"])
    draw = ImageDraw.Draw(image)
    draw.ellipse((4, 33, 64, 39), fill=PALETTE["shadow"])
    draw.line((17, 17, 11, 36), fill=PALETTE["wood"], width=3)
    draw.line((51, 17, 58, 36), fill=PALETTE["wood"], width=3)
    draw.rectangle((5, 10, 63, 22), fill=PALETTE["cream"])
    for index in range(5):
        x = 7 + index * 13
        draw.polygon([(x, 10), (x + 7, 10), (x + 1, 22), (x - 6, 22)], fill=PALETTE["rust_dark"])
    draw.rectangle((31, 5, 36, 9), fill=PALETTE["amber"])
    save_sprite("road_barricade.png", image)


def draw_fence() -> None:
    image = Image.new("RGBA", (44, 38), PALETTE["transparent"])
    draw = ImageDraw.Draw(image)
    draw.line((3, 7, 3, 36), fill=PALETTE["concrete_light"], width=2)
    draw.line((40, 7, 40, 36), fill=PALETTE["concrete_light"], width=2)
    draw.line((3, 9, 40, 9), fill=PALETTE["concrete_dark"], width=2)
    draw.line((3, 31, 40, 31), fill=PALETTE["concrete_dark"], width=2)
    for x in range(-15, 51, 7):
        draw.line((x, 9, x + 22, 31), fill=(112, 129, 113, 190), width=1)
        draw.line((x + 22, 9, x, 31), fill=(91, 111, 101, 150), width=1)
    save_sprite("chain_fence.png", image)


def draw_crate() -> None:
    image = Image.new("RGBA", (36, 32), PALETTE["transparent"])
    draw = ImageDraw.Draw(image)
    draw.ellipse((4, 25, 32, 31), fill=PALETTE["shadow"])
    draw.polygon([(5, 11), (18, 4), (31, 11), (18, 18)], fill=PALETTE["wood_light"])
    draw.polygon([(5, 11), (18, 18), (18, 29), (5, 22)], fill=PALETTE["wood"])
    draw.polygon([(18, 18), (31, 11), (31, 22), (18, 29)], fill=shade(PALETTE["wood"], -18))
    draw.line((7, 14, 17, 20, 7, 20, 17, 26), fill=PALETTE["ink"], width=1)
    draw.line((29, 14, 20, 20, 29, 20, 20, 26), fill=PALETTE["ink"], width=1)
    save_sprite("wood_crate.png", image)


def draw_dumpster() -> None:
    image = Image.new("RGBA", (62, 46), PALETTE["transparent"])
    draw = ImageDraw.Draw(image)
    draw.ellipse((5, 38, 57, 45), fill=PALETTE["shadow"])
    draw.polygon([(8, 16), (28, 6), (55, 16), (34, 27)], fill=PALETTE["teal_light"])
    draw.polygon([(8, 16), (34, 27), (34, 41), (8, 30)], fill=PALETTE["teal"])
    draw.polygon([(34, 27), (55, 16), (55, 31), (34, 41)], fill=shade(PALETTE["teal"], -22))
    draw.line((12, 20, 31, 28), fill=PALETTE["rust_dark"], width=2)
    draw.rectangle((14, 28, 18, 31), fill=PALETTE["cream"])
    draw.rectangle((11, 38, 17, 43), fill=PALETTE["ink"])
    draw.rectangle((46, 34, 52, 40), fill=PALETTE["ink"])
    save_sprite("dumpster.png", image)


def _add_pixel_outline(img: Image.Image, outline_rgba: tuple[int, int, int, int]) -> Image.Image:
    """Adds a crisp 4-neighbor 1px dark outline around non-shadow opaque pixels."""
    w, h = img.size
    src = img.load()
    out = img.copy()
    dst = out.load()
    for y in range(h):
        for x in range(w):
            if src[x, y][3] != 0:
                continue
            for nx, ny in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)):
                if 0 <= nx < w and 0 <= ny < h and src[nx, ny][3] > 200:
                    dst[x, y] = outline_rgba
                    break
    return out


SURVIVOR_PALETTES = [
    {   # 0: Alex - Tan field jacket, olive cap & pack
        "coat": (158, 134, 88, 255), "pants": (40, 56, 64, 255),
        "pack": (56, 86, 66, 255), "cap": (52, 68, 62, 255), "hair": (44, 34, 28, 255),
    },
    {   # 1: Linh - Cobalt medic jacket, white/teal cap, dark hair
        "coat": (58, 108, 148, 255), "pants": (34, 44, 58, 255),
        "pack": (152, 68, 62, 255), "cap": (196, 208, 204, 255), "hair": (26, 22, 24, 255),
    },
    {   # 2: Minh - Rust builder coat, amber hardhat, warm brown hair
        "coat": (164, 86, 52, 255), "pants": (52, 48, 44, 255),
        "pack": (88, 72, 54, 255), "cap": (222, 174, 62, 255), "hair": (76, 48, 30, 255),
    },
    {   # 3: Khoa - Crimson scout vest, charcoal beret, dark hair
        "coat": (144, 52, 58, 255), "pants": (42, 46, 54, 255),
        "pack": (66, 60, 48, 255), "cap": (56, 44, 52, 255), "hair": (32, 26, 24, 255),
    },
    {   # 4: Thao - Forest botanist coat, straw sun-hat, chestnut hair
        "coat": (76, 128, 82, 255), "pants": (58, 52, 40, 255),
        "pack": (122, 96, 60, 255), "cap": (198, 168, 96, 255), "hair": (96, 54, 34, 255),
    },
    {   # 5: Dung - Teal engineer suit, steel-blue helmet, silver-gray hair
        "coat": (62, 128, 132, 255), "pants": (38, 48, 56, 255),
        "pack": (96, 104, 112, 255), "cap": (88, 116, 138, 255), "hair": (136, 140, 146, 255),
    },
]


def draw_actor(name: str, survivor: bool, direction: str, frame: int, variant: int = 0) -> None:
    """Renders crisp 32x44 (scaled 2x -> 64x88) pixel-art colonists and 3 zombie archetypes."""
    w, h = 32, 44
    body = Image.new("RGBA", (w, h), PALETTE["transparent"])
    d = ImageDraw.Draw(body)

    bob = -1 if frame >= 0 else 0
    step = 0 if frame < 0 else (-2 if frame == 0 else 2)
    pal = SURVIVOR_PALETTES[variant % len(SURVIVOR_PALETTES)] if survivor else None

    skin = PALETTE["skin"] if survivor else (
        (128, 146, 114, 255),
        (138, 134, 102, 255),
        (148, 136, 142, 255),
    )[variant % 3]
    skin_dark = shade(skin, -24)
    coat = pal["coat"] if survivor else (
        (72, 92, 82, 255),
        (142, 106, 56, 255),
        (104, 58, 56, 255),
    )[variant % 3]
    coat_light = shade(coat, 16)
    coat_dark = shade(coat, -22)
    pants = pal["pants"] if survivor else (48, 52, 50, 255)
    pants_dark = shade(pants, -14)
    boots = (28, 30, 34, 255)
    pack = pal["pack"] if survivor else (56, 86, 66, 255)
    pack_light = shade(pack, 18)
    cap_col = pal["cap"] if survivor else (52, 68, 62, 255)
    hair_col = pal["hair"] if survivor else (58, 62, 52, 255)
    belt_col = (68, 46, 32, 255)
    blood_col = (128, 36, 34, 255)

    # Legs & boots
    if direction == "side":
        l_x = 14 + step
        r_x = 15 - step
        # Back leg
        d.rectangle((r_x, 28, r_x + 3, 35), fill=pants_dark)
        d.rectangle((r_x, 36, r_x + 4, 38), fill=boots)
        # Front leg
        d.rectangle((l_x, 28, l_x + 3, 35 - (1 if frame == 0 else 0)), fill=pants)
        d.rectangle((l_x, 36 - (1 if frame == 0 else 0), l_x + 4, 38 - (1 if frame == 0 else 0)), fill=boots)
    else:
        l_y = 37 - (2 if frame == 0 else 0)
        r_y = 37 - (2 if frame == 1 else 0)
        d.rectangle((11, 28, 14, l_y - 2), fill=pants)
        d.rectangle((10, l_y - 1, 14, l_y), fill=boots)
        d.rectangle((17, 28, 20, r_y - 2), fill=pants_dark)
        d.rectangle((17, r_y - 1, 21, r_y), fill=boots)

    # Torso & jacket / vest
    ty = 16 + bob
    if direction == "side":
        d.rectangle((11, ty, 20, ty + 11), fill=coat)
        d.rectangle((12, ty + 1, 19, ty + 3), fill=coat_light)
        d.rectangle((11, ty + 9, 20, ty + 10), fill=belt_col)
        if survivor:
            d.rectangle((17, ty + 9, 18, ty + 10), fill=PALETTE["amber"])
            # Backpack on back
            d.rectangle((7, ty + 1, 11, ty + 10), fill=pack)
            d.rectangle((8, ty + 2, 10, ty + 5), fill=pack_light)
            d.rectangle((7, ty, 11, ty + 1), fill=PALETTE["cream"]) # bedroll
        # Arm
        if survivor:
            ax = 16 - (step // 2)
            d.rectangle((ax, ty + 2, ax + 3, ty + 8), fill=coat_dark)
            d.rectangle((ax + 1, ty + 8, ax + 3, ty + 10), fill=skin)
        else:
            # Zombie outstretched grabbing arm
            d.rectangle((18, ty + 2, 24, ty + 4), fill=coat_dark)
            d.rectangle((24, ty + 2, 26, ty + 4), fill=skin)
    else:
        d.rectangle((10, ty, 21, ty + 11), fill=coat)
        d.rectangle((11, ty + 1, 20, ty + 3), fill=coat_light)
        d.rectangle((10, ty + 9, 21, ty + 10), fill=belt_col)
        if direction == "front":
            # Collar, zipper, pocket details
            d.rectangle((14, ty, 17, ty + 2), fill=coat_dark)
            d.line((15, ty + 2, 15, ty + 9), fill=coat_dark, width=1)
            if survivor:
                d.rectangle((15, ty + 9, 16, ty + 10), fill=PALETTE["amber"])
                # Backpack shoulder straps
                d.rectangle((11, ty + 1, 12, ty + 8), fill=pack)
                d.rectangle((19, ty + 1, 20, ty + 8), fill=pack)
                # Side arms
                la_y = ty + 2 + (step // 2)
                ra_y = ty + 2 - (step // 2)
                d.rectangle((7, la_y, 9, la_y + 6), fill=coat_dark)
                d.rectangle((7, la_y + 7, 9, la_y + 8), fill=skin)
                d.rectangle((22, ra_y, 24, ra_y + 6), fill=coat_dark)
                d.rectangle((22, ra_y + 7, 24, ra_y + 8), fill=skin)
            else:
                # Outstretched / staggered zombie arms + chest blood/ribs
                la_y = ty + 1 + (step // 2)
                ra_y = ty + 3 - (step // 2)
                d.rectangle((6, la_y, 9, la_y + 4), fill=coat_dark)
                d.rectangle((6, la_y + 5, 8, la_y + 7), fill=skin)
                d.rectangle((22, ra_y, 25, ra_y + 4), fill=coat_dark)
                d.rectangle((23, ra_y + 5, 25, ra_y + 7), fill=skin)
                d.rectangle((12 + variant, ty + 4, 15 + variant, ty + 7), fill=blood_col)
        else:
            # Back view
            if survivor:
                d.rectangle((10, ty, 21, ty + 2), fill=PALETTE["cream"]) # bedroll
                d.rectangle((10, ty + 2, 21, ty + 11), fill=pack)
                d.rectangle((12, ty + 3, 19, ty + 6), fill=pack_light)
                d.rectangle((12, ty + 7, 19, ty + 9), fill=coat_dark)
            else:
                d.rectangle((11, ty + 3, 20, ty + 8), fill=coat_dark)
                d.rectangle((13, ty + 4, 17, ty + 6), fill=blood_col)
            la_y = ty + 2 + (step // 2)
            ra_y = ty + 2 - (step // 2)
            d.rectangle((7, la_y, 9, la_y + 6), fill=coat_dark)
            d.rectangle((7, la_y + 7, 9, la_y + 8), fill=skin)
            d.rectangle((22, ra_y, 24, ra_y + 6), fill=coat_dark)
            d.rectangle((22, ra_y + 7, 24, ra_y + 8), fill=skin)

    # Head, hair/cap & facial features
    hy = 6 + bob + (1 if (not survivor and variant == 1) else 0)
    hx0 = 11 if direction == "side" else 11
    hx1 = 20 if direction == "side" else 20
    d.rectangle((hx0, hy + 1, hx1, hy + 9), fill=skin)
    d.rectangle((hx0 + 1, hy, hx1 - 1, hy + 1), fill=skin)
    d.rectangle((hx0 + 1, hy + 8, hx1 - 1, hy + 9), fill=skin_dark)

    if survivor:
        if direction == "side":
            d.rectangle((10, hy, 21, hy + 3), fill=cap_col)
            d.rectangle((19, hy + 2, 23, hy + 3), fill=shade(cap_col, 16)) # cap visor
            d.rectangle((10, hy + 3, 12, hy + 6), fill=hair_col)
            d.point((19, hy + 5), fill=PALETTE["ink"])
            d.point((18, hy + 5), fill=PALETTE["cream"])
        elif direction == "front":
            d.rectangle((10, hy, 21, hy + 3), fill=cap_col)
            d.rectangle((11, hy + 3, 20, hy + 4), fill=shade(cap_col, -16)) # brim shadow
            d.point((13, hy + 6), fill=PALETTE["ink"])
            d.point((18, hy + 6), fill=PALETTE["ink"])
            d.point((14, hy + 6), fill=PALETTE["cream"])
            d.point((17, hy + 6), fill=PALETTE["cream"])
        else:
            d.rectangle((10, hy, 21, hy + 4), fill=cap_col)
            d.rectangle((11, hy + 4, 20, hy + 8), fill=hair_col)
    else:
        eye_col = (210, 74, 62, 255) if variant == 2 else (24, 26, 22, 255)
        if direction == "side":
            d.rectangle((11, hy, 18, hy + 2), fill=hair_col)
            d.rectangle((18, hy + 4, 19, hy + 5), fill=eye_col)
            d.point((19, hy + 7), fill=blood_col)
        elif direction == "front":
            d.rectangle((11, hy, 19, hy + 2), fill=hair_col)
            d.rectangle((12, hy + 4, 13, hy + 5), fill=eye_col)
            d.rectangle((18, hy + 4, 19, hy + 5), fill=eye_col)
            d.rectangle((14, hy + 7, 17, hy + 8), fill=blood_col)
        else:
            d.rectangle((11, hy, 20, hy + 5), fill=hair_col)

    outlined = _add_pixel_outline(body, PALETTE["ink"])
    # Composite soft contact shadow underneath outlined sprite
    final_img = Image.new("RGBA", (w, h), PALETTE["transparent"])
    sdraw = ImageDraw.Draw(final_img)
    sdraw.ellipse((6, 36, 25, 42), fill=PALETTE["shadow"])
    final_img.alpha_composite(outlined)
    save_sprite(name, final_img)


def generate_actors() -> None:
    pixel_script = ROOT / "tools/aseprite/draw_pixel_style_sample.mjs"
    if pixel_script.is_file():
        subprocess.run(["node", str(pixel_script), "--export-actors"], cwd=ROOT, check=True)
        return
    master = ROOT / "tools/art_sources/survivor_gritty_master.png"
    if master.is_file():
        # Keep the authored sprite sheets when regenerating the legacy asset set.
        subprocess.run([
            str(ROOT / "tools/aseprite/aseprite.exe"), "--batch",
            "--script", str(ROOT / "tools/aseprite/import_gritty_actors.lua"),
        ], cwd=ROOT, check=True)
        return
    for direction in ("front", "back", "side"):
        draw_actor(f"player_{direction}_idle.png", True, direction, -1, 0)
        draw_actor(f"player_{direction}_walk_0.png", True, direction, 0, 0)
        draw_actor(f"player_{direction}_walk_1.png", True, direction, 1, 0)
        for pvar in range(len(SURVIVOR_PALETTES)):
            draw_actor(f"player_v{pvar}_{direction}_idle.png", True, direction, -1, pvar)
            draw_actor(f"player_v{pvar}_{direction}_walk_0.png", True, direction, 0, pvar)
            draw_actor(f"player_v{pvar}_{direction}_walk_1.png", True, direction, 1, pvar)
        for variant in range(3):
            draw_actor(f"zombie_{variant}_{direction}_0.png", False, direction, 0, variant)
            draw_actor(f"zombie_{variant}_{direction}_1.png", False, direction, 1, variant)


def main() -> None:
    import sys
    OUTPUT.mkdir(parents=True, exist_ok=True)
    if "--actors-only" in sys.argv:
        generate_actors()
        actor_count = len(list((OUTPUT / "actors").glob("*.png")))
        print(f"Generated {actor_count} actor sprites in {OUTPUT / 'actors'}")
        return
    draw_ground()
    draw_store()
    draw_house()
    draw_car("car_rust.png", (139, 72, 51, 255))
    draw_car("car_tan.png", (155, 132, 87, 255))
    draw_car("car_teal.png", (58, 105, 108, 255))
    draw_tree()
    draw_lamp()
    draw_shelf()
    draw_counter()
    draw_freezer()
    draw_sign()
    draw_barricade()
    draw_fence()
    draw_crate()
    draw_dumpster()
    generate_actors()
    generated = sorted(path.name for path in OUTPUT.glob("*.png"))
    print(f"Generated {len(generated)} pixel-art textures in {OUTPUT}")


if __name__ == "__main__":
    main()
