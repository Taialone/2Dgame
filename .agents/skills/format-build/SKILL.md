---
name: format-build
description: Zombie Apocalypse Don't Starve Together-inspired hand-inked 2D/isometric art style, color palette, cross-hatching linework, and modular shaping rules for generating or building turf tiles, props, and structures.
---

# Format Build — Zombie Apocalypse Hand-Inked Art Style

Use this skill whenever generating, editing, or styling 2D/isometric turf tiles, props, barricades, vehicles, or buildings in the **Zombie Apocalypse (Don't Starve Together-inspired)** theme.

## 1. Material Tileset Reference

Extracted transparent PNGs and metadata live in:
- Manifest: `assets/material_tileset/zombie_apocalypse/tileset_manifest.json`
- Turf tiles (`assets/material_tileset/zombie_apocalypse/turf/`):
  - `turf_blighted_grass.png` — overgrown blighted grass with cracked dry earth
  - `turf_cracked_asphalt.png` — cracked road asphalt with faded yellow lane stripe
  - `turf_stained_concrete.png` — stained/cracked concrete pavement
  - `turf_muddy_tracks.png` — muddy dirt with tire tracks
  - `turf_rusted_grating.png` — rusted industrial metal grating & broken tiles
- Props & structures (`assets/material_tileset/zombie_apocalypse/props/`):
  - `prop_dead_tree.png` — twisted dead tree with hazard tape & tattered cloth
  - `prop_wrecked_car.png` — rusted wrecked sedan
  - `prop_barbed_barricade.png` — wooden stake & barbed-wire barricade
  - `prop_sandbag_wall.png` — stacked sandbag & corrugated scrap-metal wall
  - `prop_boarded_shack.png` — boarded-up wooden shack with patched rusted tin roof

Extraction script: `tools/extract_zombie_material_tileset.gd`.

---

## 2. Color Palette (Desaturated Post-Apocalyptic)

Keep saturation low and values slightly moody/gritty. Avoid neon, pure white `#FFFFFF`, or overly clean saturated primaries.

| Role | Hex | Usage |
| :--- | :--- | :--- |
| **Ink Outline** | `#121312` | Primary hand-inked contours, cracks, cross-hatching, deep crevices |
| **Blighted Grass** | `#5d6145` | Dying olive-moss grass, faded cloth scraps |
| **Cracked Earth** | `#7c6d53` | Dry dirt, exposed soil patches, mud highlights |
| **Asphalt** | `#434544` | Cracked road surface, dark slate shadows |
| **Road Stripe Yellow** | `#a48f3d` | Faded hazard tape, worn lane markings, caution accents |
| **Concrete** | `#7a7974` | Sidewalks, rubble slabs, weathered stone/ashlar |
| **Rust Stain** | `#7a3f26` | Corrugated tin rust patches, car body corrosion, rebar |
| **Dark Stain / Blood** | `#4d231a` | Dried grime/bloodstains, deep rust, dark mud crevices |
| **Weathered Wood** | `#6c583e` | Boarded planks, barricade stakes, shack siding |
| **Rusted Tin** | `#5e6461` | Corrugated metal sheets, industrial grating, car metal |
| **Sandbag** | `#8b8165` | Burlap sandbags, dried straw, faded canvas |

---

## 3. Linework & Cross-Hatching Rules

1. **Thick-to-thin organic ink outlines (`#121312`):**
   - Outer silhouettes use bold, slightly irregular hand-drawn ink strokes (no sterile vector straight lines).
   - Interior seams, wood grain, metal ribs, and ground cracks use thinner tapered ink lines.
2. **Cross-hatching & stippling for shading:**
   - Do not use smooth airbrush gradients.
   - Represent shadow transitions with short parallel ink hatch marks along the underside of eaves, sandbag folds, tire treads, and tree bark.
3. **Surface wear & asymmetry:**
   - Break up flat surfaces with jagged cracks, peeling patches, nail heads, rivets, and overlapping scrap plates.

---

## 4. Shaping & Proportion Guidelines (DST-Inspired)

1. **Slightly crooked, storybook-gritty silhouettes:**
   - Roof ridges, plank boards, and fence stakes tilt slightly (`2°–6°`) rather than aligning to rigid 90° architectural grids.
   - Taper silhouettes subtly (wider bases on trees/shacks, uneven jagged grass tufts around turf borders).
2. **Modular 2.5D / Isometric-friendly readability:**
   - **Turf tiles:** Top-down/3-quarter view with organic jagged grass/crack edges so neighboring tiles blend naturally without harsh square seams.
   - **Props & Structures:** 3-quarter front-isometric angle showing top + two side planes (e.g., shack roof + front door + side window), anchored at the bottom-center footprint.
3. **Zombie Apocalypse Storytelling Details:**
   - Combine everyday urban/rural materials with improvised survival repairs: boarded-up windows, mismatched tin roof patches, yellow-black hazard tape, barbed wire coils, sandbag stacks, and rust/grime streaks.
4. **Background & Export:**
   - Render isolated assets on a flat dark charcoal (`#313131` / `RGB(49,49,49)`) or pure transparent background with zero drop-shadow bleed into the alpha channel.
   - Export final game-ready assets as clean transparent `.png` files.
