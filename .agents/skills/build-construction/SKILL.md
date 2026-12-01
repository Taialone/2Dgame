---
name: build-construction
description: >-
  Use this skill when the user wants to build, integrate, or package a custom
  2-layer isometric building/landmark (such as a Supermarket, Hospital, Police
  Station, Mall, or Gas Station) into the Godot 4.7.2 project from two matching
  PNG layers (a walkable exterior yard ground layer and a solid, Y-sorted
  transparent building layer) with a single [E] entrance portal to an isolated
  interior room.
---

# Build Construction (2-Layer Isometric Landmark Skill)

This skill packages the exact workflow for integrating custom 2-layer isometric
buildings into `Open World Survival` (Godot 4.7.2) so that:
- The exterior **yard/parking lot** is walkable (`GRASS`), tree-free, and drawn under actors.
- The **building block** is solid `ChunkData.TileType.WALL` (impassable to colonists, zombies, and A* pathfinding), Y-sorted with actors, and turns semi-transparent (`alpha = 0.36`) when a colonist walks behind it (matching trees).
- **1 front-door `[E]` portal tile** transitions the player/camera to an isolated empty interior room (`floor_id = 1`, fixed size and locked zoom defined per construction, e.g. `20x28 m` at `zoom = 0.90` for `supermarket_vn`) with `[E] Exit` to return outside.

---

## 1. Prepare the 2 Matching PNG Layers (`assets/pixel/buildings/`)

Both PNGs **must share the exact same canvas dimensions (`W x H`)** so they align `1:1` when drawn at the same `canon_dst`:

1. **`assets/pixel/buildings/<name>_yard.png`** (Layer 1 — Ground):
   - Contains ONLY the walkable exterior yard/parking lot/fence/sidewalk.
   - Must **not** contain a duplicate opaque building in the center (otherwise translucent occlusion when walking behind the building will reveal the duplicate building).
   - Strip only the outer background outside the diamond fence to alpha (`#00000000`) **without cropping** using [clean_outer_bg.ps1](./scripts/clean_outer_bg.ps1):
     ```powershell
     powershell -ExecutionPolicy Bypass -File ".agents/skills/build-construction/scripts/clean_outer_bg.ps1" `
       -SrcPath "<raw_yard.png>" -DstPath "assets/pixel/buildings/<name>_yard.png" -Tolerance 52
     ```
2. **`assets/pixel/buildings/<name>_building.png`** (Layer 2 — Building):
   - Contains ONLY the standalone building sprite on a fully transparent background, at the exact same `W x H` canvas as `<name>_yard.png`.
3. Import into Godot:
   ```powershell
   Godot_v4.7.2-stable_win64_console.exe --headless --path . --import
   ```

---

## 2. Coordinate System Math (`FloatingOrigin.meters_to_iso`)

Never guess tile coordinates by eye. This project's `FloatingOrigin.meters_to_iso(Vector2(x, y))` uses:
- `screen.x = (x + y) * 32.0`
- `screen.y = (x - y) * 16.0`

Therefore, for a `campus_w x campus_h` diamond (`x in 0..W, y in 0..H`):
- `(0, 0)` is the **LEFT** tip.
- `(0, H)` is the **TOP** tip.
- `(W, 0)` is the **BOTTOM** tip.
- `(W, H)` is the **RIGHT** tip.
- `+x` moves **down-right**; `+y` moves **up-right**; `-y` moves **down-left**.

To map any pixel `(px, py)` in a `W_px x H_px` PNG to tile `(lx, ly)`:
```powershell
$iso_w = ($campus_w + $campus_h) * 32.0
$draw_w = $iso_w * 1.04
$draw_h = $draw_w * ($H_px / $W_px)
$x0 = ($iso_w - $draw_w) * 0.5
$y0 = ($iso_w * 0.5 - $draw_h) * 0.5 - 10.0
$ix = $x0 + ($px / $W_px) * $draw_w
$iy = $y0 + ($py / $H_px) * $draw_h - ($campus_h * 16.0)
$lx = (($ix / 32.0) + ($iy / 16.0)) * 0.5
$ly = (($ix / 32.0) - ($iy / 16.0)) * 0.5
```
Use the 4 building base corners to set `bld_lx`, `bld_ly`, `bld_w`, `bld_h`, and place `entrance_tile` **1 tile outside the wall** (`bld_lx + bld_w + 1` if needed to clear the sidewalk threshold) centered on the front door.

---

## 3. Gameplay & Collision (`src/world/gameplay/procedural_house_generator.gd`)

1. **Clear procedural trees** in `streamer.cleared_trees[cid]` across `campus_bounds` **plus a 3-tile border** (`lx0 - 3 .. lx0 + campus_w + 3`, `ly0 - 3 .. ly0 + campus_h + 3`) so tall `256 px` tree canopies never poke into the yard.
2. **Fill the building footprint with solid `ChunkData.TileType.WALL`** so colonists, zombies, and A* pathfinding cannot walk onto or through the building.
3. **Require spawn clearance** of `>= 2` grass tiles and `>= 4` entity-margin tiles around `campus_bounds` so neighboring `[BLDG]` roofs never overlap the landmark.
4. **Store building metadata** (`archetype`, `campus_bounds`, `entrance_tile`, `interior_size` e.g. `Vector2i(20, 28)`, `interior_zoom` e.g. `0.90`, `solid_exterior: true`, `empty_interior: true`).

---

## 4. Isolated Interior Room, Fixed Space/Zoom & Orientation (`scripts/world/world_m3_map.gd`, `src/colony/ui/colony_input_controller.gd`)

1. **Match exterior orientation (crucial):**
   - When the exterior front facade faces **+X (down-right)** and spans along **Y (bottom-left ↔ top-right)**, set `interior_size = Vector2i(depth_x, width_y)` with `width_y > depth_x` (e.g. `Vector2i(20, 28)`).
   - Place the interior door on the **+X wall** at `door_tile = Vector2i(sz.x - 1, floori(sz.y * 0.5))` and `exit_tile = Vector2i(sz.x - 2, floori(sz.y * 0.5))`.
   - Set pawn `facing_metric = Vector2(-1.0, 0.0)` (facing into the room) on enter, and `Vector2(1.0, 0.0)` (facing out to the yard) on exit.
2. **Fixed space & locked zoom per construction:**
   - Read `interior_size` and `interior_zoom` from building `meta`.
   - Save `prev_zoom` and `return_pos`, lock `zoom_level = interior_zoom`, `target_zoom_level = interior_zoom`, and pin `camera_focus_world_pos` to the room center `WorldPosition.from_meters(region_id, sz.x * 0.5, sz.y * 0.5, 1)`.
   - While `is_in_supermarket_interior()` is `true`, block mouse wheel zoom (`colony_input_controller.gd`), `set_zoom_target`, `_step_smooth_zoom`, `_pan_camera`, and `_focus_camera` drift; restore `prev_zoom` and `return_pos` on `[E]` exit.
3. **Sync `floor_id = 1`:**
   - Build/activate `ChunkKey.new(region_id, 0, 0, 1)` (`WALL` border, `FLOOR` interior, `DOOR_OPEN` at `door_tile`).
   - Update both `pawn_ref.pos` and `sim.player_pos` on enter and exit, and skip `AsyncChunkStreamer.update_center` (`_refresh_window`) while inside.

---

## 5. 2-Layer Rendering & Tree-Style Occlusion (`src/world/render/world_iso_renderer.gd`)

1. **Skip procedural walls/occluders** in `_bake_chunk_gpu_cache` for custom landmark archetypes (`if b_arch != "<archetype>":`) so no ghost grey walls render over the roof.
2. **Draw Layer 1 (`_yard.png`)** before `actors`, plus the `[E]` portal designation tile.
3. **Y-Sort Layer 2 (`_building.png`) with `actors`:**
   - Actors with `a_rot.x < rot_max_x and a_rot.y > rot_min_y` are **behind** the building -> draw them **before** `_building.png`.
   - If any colonist is behind and within `4.5 m` of the building (`a_rot.x >= rot_min_x - 4.5 and a_rot.y <= rot_max_y + 4.5`), draw `_building.png` at **`alpha = 0.36`** (matching trees).
   - Draw all remaining front-actors **after** `_building.png`.
4. **When inside (`floor_id = 1`):**
   - Tham chiếu 3 bảng màu chuẩn (`damp_concrete_rust`, `tropical_monsoon_decay`, `cold_overcast_ruin`) trong [APOCALYPSE_PALETTES.md](../../../docs/APOCALYPSE_PALETTES.md) để đồng bộ sàn, tường, nội thất và item.
   - Read `floor_id` from `supermarket_interior` at the start of `draw_isometric_atlas`.
   - Keep `unrescued_surv` strictly typed (`var unrescued_surv: Array[Dictionary] = []`, then `if not in_supermarket_interior:` assign) — never use an untyped `[] if ... else ...` ternary, which throws a GDScript runtime error in `_draw()` and aborts actor rendering.
   - Hide exterior `ground_rid`/`obj_rid`, fill `#080b0e`, draw bright interior floor tiles (`#e4e9ee` / `#d6dde4`) + perimeter walls + `[E] Exit` + interior actors, and skip `draw_fog_of_war_iso` and the `is_night()` dark overlay.

---

## 6. Verification Checklist

1. Run asset import:
   `Godot_v4.7.2-stable_win64_console.exe --headless --path . --import`
2. Run headless tests (must all exit `0` with zero GDScript errors):
   - `tests/building_variety_interior_test.gd`
   - `tests/world_m3_test.gd`
   - `tests/colony_scavenge_progression_test.gd`
3. Run a real OpenGL frame check (`Godot_v4.7.2-stable_win64_console.exe --path . --audio-driver Dummy --script ...`) entering the interior to confirm zero `_draw()` script errors (headless mode does not execute `_draw()`).
4. In Godot (`F5`), spawn the landmark and visually verify:
   - Walkable yard with zero procedural trees inside.
   - Solid building block (cannot walk onto roof/walls).
   - Translucent `0.36` building fade when walking behind it.
   - `[E]` tile centered cleanly on the front sidewalk, entering/exiting the bright, properly-oriented interior room with visible character, centered camera, and locked zoom.
