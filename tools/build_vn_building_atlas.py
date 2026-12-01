"""Assemble PixelLab Vietnamese building textures into assets/pixel/tiles/buildings_vn_atlas.png."""

from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "tools" / "art_sources" / "pixellab_vn"
OUT = ROOT / "assets" / "pixel" / "tiles" / "buildings_vn_atlas.png"


def _load_clean(name: str) -> Image.Image:
    return Image.open(SRC / name).convert("RGBA")


def main() -> None:
    atlas = Image.new("RGBA", (256, 128), (0, 0, 0, 0))

    # (0, 0): Vietnamese yellow-ochre weathered stucco wall
    stucco = _load_clean("wall_stucco_vn.png")
    atlas.paste(stucco, (0, 0))

    # (1, 0): Vietnamese exposed brick wall (replace dark right 8px edge with clean left tile strip)
    brick = _load_clean("wall_brick_vn.png")
    clean_strip = brick.crop((0, 0, 8, 64))
    brick.paste(clean_strip, (56, 0))
    atlas.paste(brick, (64, 0))

    # (2, 0): Vietnamese red terracotta roof tiles (ngoi do)
    terracotta = _load_clean("roof_terracotta_vn.png")
    atlas.paste(terracotta, (128, 0))

    # (3, 0): Vietnamese corrugated metal roof (mai ton)
    tin = _load_clean("roof_tin_vn.png")
    atlas.paste(tin, (192, 0))

    # (0, 1): Vietnamese wooden double door (crop out side wall strips x=10..54, y=2..62)
    door_raw = _load_clean("door_wood_vn.png").crop((10, 2, 54, 62))
    door = door_raw.resize((64, 64), Image.Resampling.NEAREST)
    atlas.paste(door, (0, 64))

    # (1, 1): Vietnamese green louvered shutter window (crop tightly around shutters x=6..58, y=6..56)
    win_raw = _load_clean("window_shutter_vn.png").crop((6, 6, 58, 56))
    win = win_raw.resize((64, 64), Image.Resampling.NEAREST)
    atlas.paste(win, (64, 64))

    # (2, 1): Isometric stainless steel rooftop water tank (bon nuoc inox)
    tank = _load_clean("rooftop_tank_vn.png")
    atlas.paste(tank, (128, 64))

    # (3, 1): Weathered Vietnamese flat concrete terrace + 1x1 white pixel at (255, 127)
    concrete = Image.new("RGBA", (64, 64), (126, 130, 124, 255))
    draw = ImageDraw.Draw(concrete)
    for y in range(0, 64, 16):
        draw.line([(0, y), (63, y)], fill=(104, 108, 102, 255), width=1)
    for x in range(0, 64, 16):
        draw.line([(x, 0), (x, 63)], fill=(104, 108, 102, 255), width=1)
    for y in range(64):
        for x in range(64):
            if ((x * 73 + y * 139) % 19) == 0:
                concrete.putpixel((x, y), (112, 116, 110, 255))
            elif ((x * 41 + y * 97) % 23) == 0:
                concrete.putpixel((x, y), (138, 141, 134, 255))
    # Pure white 2x2 pixel in bottom-right corner for untextured solid triangles
    for py in (62, 63):
        for px in (62, 63):
            concrete.putpixel((px, py), (255, 255, 255, 255))
    atlas.paste(concrete, (192, 64))

    OUT.parent.mkdir(parents=True, exist_ok=True)
    atlas.save(OUT)
    print(f"Saved {OUT} ({atlas.size[0]}x{atlas.size[1]})")


if __name__ == "__main__":
    main()
