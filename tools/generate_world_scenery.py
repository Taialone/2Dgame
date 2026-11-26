"""Build isometric upper-storey tiles and broadleaf trees for the world renderer."""
from pathlib import Path
from random import Random
import subprocess

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "tools/aseprite_sources/world_scenery_gritty.aseprite"
if __name__ == "__main__" and SOURCE.is_file():
    # Preserve the authored facades instead of replacing them with the old prototype.
    subprocess.run([
        str(ROOT / "tools/aseprite/aseprite.exe"), "--batch", str(SOURCE),
        "--save-as", str(ROOT / "assets/pixel/tiles/world_scenery.png"),
    ], check=True)
    raise SystemExit(0)

W, H = 64, 256
atlas = Image.new("RGBA", (W * 6, H))


def building(levels, style):
    im = Image.new("RGBA", (W, H))
    pen = ImageDraw.Draw(im)
    top = H - 32 - levels * 34
    for x in range(W):
        left = x < 32
        step = x // 2 if left else (63 - x) // 2
        y = top + 16 + step
        wall = (154, 146, 123) if left else (104, 105, 96)
        glass = (68, 107, 113) if left else (47, 77, 87)
        pen.line((x, y, x, y + levels * 34 - 1), fill=wall)
        for level in range(levels):
            base = y + level * 34
            if 3 <= x % 32 <= 28:
                pen.line((x, base + 5, x, base + 23), fill=glass)
                if x % 16 in (4, 5, 6):
                    pen.line((x, base + 6, x, base + 20), fill=(110, 147, 145))
                if x % 16 == 0:
                    pen.line((x, base + 5, x, base + 23), fill=(48, 62, 63))
                pen.point((x, base + 15), fill=(57, 78, 81))
            pen.line((x, base + 25, x, base + 27), fill=(182, 173, 149) if left else (135, 135, 120))
            pen.line((x, base + 29, x, base + 32), fill=(113, 82, 65) if style else (74, 90, 87))
    pen.polygon([(0, top+16), (32, top), (63, top+15), (32, top+31)], fill=(120, 130, 124))
    pen.line([(0, top+16), (32, top+31), (63, top+15)], fill=(156, 160, 145))
    return im


def broadleaf(seed):
    rng = Random(seed)
    im = Image.new("RGBA", (W, H))
    d = ImageDraw.Draw(im)
    y = H - 18
    d.ellipse((11,y-4,53,y+4),fill=(17,29,24,92))
    d.polygon([(28,y),(31,y-47),(35,y-48),(35,y),(33,y-2)], fill="#544031")
    d.line([(31,y-18),(23,y-31),(17,y-34)], fill="#75553c",width=3)
    for cx,cy,r in [(29,-48,17),(45,-43,14),(16,-39,13),(31,-36,14),(28,-54,13)]:
        d.ellipse((cx-r,y+cy-r,cx+r,y+cy+r),fill="#264638")
        d.ellipse((cx-r,y+cy-r,cx+r-3,y+cy+r-5),fill="#3d6949")
        for _ in range(24):
            dx,dy=rng.randint(-r,r),rng.randint(-r,r)
            if dx*dx+dy*dy < (r-2)**2:
                px,py=cx+dx,y+cy+dy
                d.rectangle((px,py,px+2,py+1),fill=rng.choice(["#688650","#527b4b","#355b40"]))
    return im


for slot, levels in enumerate([2,3,4,5]):
    atlas.paste(building(levels,slot%2),(slot*W,0))
for slot in range(2):
    atlas.paste(broadleaf(173+slot),(W*(4+slot),0))
atlas.save(Path(__file__).resolve().parents[1] / "assets/pixel/tiles/world_scenery.png")
