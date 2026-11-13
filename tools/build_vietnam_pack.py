"""Build the offline country layer. Inputs: Geofabrik Vietnam PBF and Natural Earth 10m countries ZIP.
Usage: python tools/build_vietnam_pack.py vietnam.osm.pbf ne_10m_admin_0_countries.zip
Requires osmium, pyproj, pyshp, shapely and Pillow. All world coordinates use the UIT origin.
"""
import argparse
import base64
import itertools
import json
import sqlite3
import struct
import tempfile
import zlib
from pathlib import Path

import osmium
import shapefile
from PIL import Image, ImageDraw
from pyproj import Transformer
from shapely.geometry import box, shape
from shapely.ops import transform
from shapely.prepared import prep

OUT = Path(__file__).resolve().parents[1] / "data" / "packs"
PROJECT = Transformer.from_crs(4326, 32648, always_xy=True)
ORIGIN = (695424, 1201152)
BLOCK = 1024
LAND_BLOCK = 16384
LINE_WIDTH = {"motorway": 14, "trunk": 12, "primary": 9, "secondary": 7, "tertiary": 6,
              "residential": 5, "service": 3, "path": 1, "footway": 2, "track": 3}


def build_boundary(archive):
    with shapefile.Reader(str(archive)) as reader:
        for rec in reader.iterShapeRecords(fields=["ADM0_A3"]):
            if rec.record[0] == "VNM":
                boundary = transform(PROJECT.transform, shape(rec.shape.__geo_interface__))
                break
        else:
            raise ValueError("Vietnam geometry missing")
    from shapely.affinity import translate
    boundary = translate(boundary, -ORIGIN[0], -ORIGIN[1])
    prepared = prep(boundary)
    xmin, ymin, xmax, ymax = boundary.bounds
    full, coast = [], {}
    for by in range(int(ymin // LAND_BLOCK), int(ymax // LAND_BLOCK) + 1):
        for bx in range(int(xmin // LAND_BLOCK), int(xmax // LAND_BLOCK) + 1):
            x, y = bx * LAND_BLOCK, by * LAND_BLOCK
            cell = box(x, y, x + LAND_BLOCK, y + LAND_BLOCK)
            key = f"{bx},{by}"
            if prepared.contains(cell):
                full.append(key)
            elif prepared.intersects(cell):
                mask = Image.new("1", (256, 256))
                draw = ImageDraw.Draw(mask)
                clipped = boundary.intersection(cell)
                for poly in getattr(clipped, "geoms", [clipped]):
                    if poly.geom_type != "Polygon":
                        continue
                    for ring, value in [(poly.exterior, 1), *((r, 0) for r in poly.interiors)]:
                        draw.polygon([((a-x)/64, (b-y)/64) for a, b in ring.coords], fill=value)
                # Raw row-major bytes, high bit first.
                coast[key] = base64.b64encode(zlib.compress(mask.tobytes())).decode()
    (OUT / "vietnam_land.json").write_text(json.dumps({"full": full, "coast": coast,
        "bounds": [int(v) for v in boundary.bounds]}, separators=(",", ":")), encoding="utf-8")


class Extract(osmium.SimpleHandler):
    def __init__(self, db):
        super().__init__()
        self.db = db
        self.rows = []
        self.count = 0

    def flush(self):
        self.db.executemany("insert into features values(?, ?, ?)", self.rows)
        self.rows.clear()

    def way(self, way):
        tags = way.tags
        highway = tags.get("highway")
        if highway and highway not in ("proposed", "construction"):
            kind = 3 if tags.get("bridge") not in (None, "no") else 1
            width = LINE_WIDTH.get(highway.removesuffix("_link"), 4)
        elif tags.get("building") not in (None, "no") and way.is_closed():
            kind, width = 4, 1
        elif tags.get("natural") == "water" and way.is_closed():
            kind, width = 5, 1
        elif tags.get("waterway") in ("river", "canal", "stream", "ditch", "drain"):
            kind, width = 2, 14 if tags.get("waterway") == "river" else 4
        else:
            return
        try:
            ll = [(n.lon, n.lat) for n in way.nodes]
        except osmium.InvalidLocationError:
            return
        if len(ll) < 2:
            return
        xs, ys = PROJECT.transform(*zip(*ll))
        projected = ((round(x - ORIGIN[0]), round(y - ORIGIN[1])) for x, y in zip(xs, ys))
        pts = [point for point, _ in itertools.groupby(projected)]
        if len(pts) < (4 if kind >= 4 else 2):
            return
        self.count += 1
        if kind < 4:
            for i in range(0, len(pts)-1, 16):
                self.add(way.id, kind, width, pts[i:i+17])
        else:
            self.add(way.id, kind, width, pts)
        if len(self.rows) >= 20000:
            self.flush()

    def add(self, osm_id, kind, width, pts):
        xs, ys = zip(*pts)
        x0, y0, x1, y1 = min(xs)-width, min(ys)-width, max(xs)+width, max(ys)+width
        # Split very long polylines; clip large polygons to spatial blocks.
        nx, ny = x1//BLOCK - x0//BLOCK + 1, y1//BLOCK - y0//BLOCK + 1
        if nx*ny > 24 and kind < 4 and len(pts) > 2:
            mid = len(pts)//2
            self.add(osm_id, kind, width, pts[:mid+1])
            self.add(osm_id, kind, width, pts[mid:])
            return
        if nx*ny > 24 and kind >= 4:
            from shapely.geometry import Polygon
            geom = Polygon(pts).buffer(0)
            for bx in range(x0//BLOCK, x1//BLOCK+1):
                for by in range(y0//BLOCK, y1//BLOCK+1):
                    piece = geom.intersection(box(bx*BLOCK-2,by*BLOCK-2,(bx+1)*BLOCK+2,(by+1)*BLOCK+2))
                    for poly in getattr(piece, "geoms", [piece]):
                        if poly.geom_type == "Polygon" and not poly.is_empty:
                            coords = [(round(x),round(y)) for x,y in poly.exterior.coords]
                            self.rows.append((bx,by,record(osm_id,kind,width,coords)))
            return
        payload = record(osm_id,kind,width,pts)
        for bx in range(x0//BLOCK, x1//BLOCK+1):
            for by in range(y0//BLOCK, y1//BLOCK+1):
                self.rows.append((bx,by,payload))


def record(osm_id,kind,width,pts):
    xs,ys = zip(*pts)
    header = struct.pack("<BBHIq4i",kind,width,0,len(pts),osm_id,min(xs)-width,min(ys)-width,max(xs)+width,max(ys)+width)
    return header + struct.pack(f"<{2*len(pts)}i", *itertools.chain.from_iterable(pts))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pbf", type=Path)
    parser.add_argument("boundary_zip", type=Path)
    args = parser.parse_args()
    build_boundary(args.boundary_zip)
    with tempfile.TemporaryDirectory(dir=args.pbf.parent) as temp:
        db = sqlite3.connect(Path(temp)/"features.db")
        db.execute("pragma journal_mode=off")
        db.execute("pragma synchronous=off")
        db.execute("create table features(x integer,y integer,data blob)")
        handler = Extract(db)
        handler.apply_file(str(args.pbf), locations=True, idx="sparse_mem_array")
        handler.flush()
        db.commit()
        print(f"Indexed {handler.count:,} OSM ways", flush=True)
        db.execute("create index spatial on features(x,y)")
        index = bytearray()
        payload_path = Path(temp)/"vietnam_vectors.bin"
        with payload_path.open("wb") as payload:
            cursor = db.execute("select x,y,data from features order by x,y")
            for (x,y), group in itertools.groupby(cursor, key=lambda row: row[:2]):
                raw = b"".join(row[2] for row in group)
                block = zlib.compress(raw, 3)
                index.extend(struct.pack("<iiQII", x,y,payload.tell(),len(block),len(raw)))
                payload.write(block)
        db.close()
        payload_path.replace(OUT/"vietnam_vectors.bin")
        (OUT/"vietnam_vectors.idx").write_bytes(index)
        print(f"{len(index)//24:,} vector blocks", flush=True)


if __name__ == "__main__":
    main()
