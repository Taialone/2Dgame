# Vietnam offline map

The national layers use the same projected meter grid and origin as the UIT pack. The original UIT DAIR takes precedence inside its 32 × 32 chunks.

## Inputs and attribution

- Roads, buildings and water features © OpenStreetMap contributors. The vector database (`vietnam_vectors.bin` and `vietnam_vectors.idx`) is available under the [Open Database License 1.0](https://opendatacommons.org/licenses/odbl/1-0/). [OpenStreetMap copyright](https://www.openstreetmap.org/copyright)
- The build used the Geofabrik Vietnam extract with OSM replication timestamp 2026-11-11T21:22:47Z. Its PBF SHA-256 is `5eb2bce83b0e93d43119de637311066ecc8815e045539514cc528a686731c7a8`. [Geofabrik Vietnam downloads](https://download.geofabrik.de/asia/vietnam.html)
- The land mask uses the Vietnam geometry in Natural Earth's public-domain 1:10m Admin 0 Countries dataset. Input ZIP SHA-256 is `ce1ac7036499a0edd641fbc093cd209a98f96a49d2eca8480aacad35138a7f6`. The game samples the generalized boundary on a 64 m grid. [Natural Earth dataset](https://www.naturalearthdata.com/downloads/10m-cultural-vectors/10m-admin-0-countries/)

## Rebuild

From the project directory, with osmium, pyproj, pyshp, shapely and Pillow installed, run:

```powershell
.venv/Scripts/python.exe tools/build_vietnam_pack.py .integration/vietnam.osm.pbf .integration/country-boundaries.zip
```

The builder projects ways into EPSG:32648, subtracts the UIT origin, and groups them into compressed 1,024 m blocks with a sorted binary index. It uses temporary disk space beside the PBF. A rebuild from a newer OSM snapshot will produce different data. Include the national BIN, IDX and JSON plus the UIT DAIR as non-resource files when exporting a playable build.

The game generates tiles and collision for active chunks. Road widths, doors and procedural shelters are gameplay approximations. The national layer supports road and waterway lines and closed building and water ways. OSM multipolygon relations, detailed terrain elevation and building heights are outside this layer.
