# Tích hợp AI & Môi trường Kiểm chứng (Godot 4.7.2)

Cập nhật: 2026-12-02 (Asia/Saigon).

### Định hướng Global Aftermath, 5 Trụ cột & Menu/Ngôn ngữ — 2026-12-02

- Chuyển định hướng gameplay sang **Surviving the Aftermath + 1 Nhân vật chính + Các khu người sống sót** với nền Global English và hỗ trợ chuyển đổi ngôn ngữ `EN/VI` qua `GameI18n` (`user://game_settings.json`).
- Tách module tuân thủ quy tắc `<= 500 dòng / file`: `ColonyRoleDirector` (auto-quota Wood/Scrap/Meal/Medkit + soldier patrol), `BuildingDemolisher` (click tường/sàn phá dỡ cả nhà), `LeaderSquadController` (`Follow/Hold/Engage`), `CommanderBarHud` (Field Mode mặc định trên `F5` + Commander Overlay `[B]`/`[Tab]`, bỏ `Advanced RTS`), `StartMenuOverlay` (Start / Pause `[Esc]` / Settings), `WorkplaceManager` (`0/2` slot trong `floor_id = 1`), `SettlementManager` / `SettlementGenerator` / `SettlementDialog` (4 trại vật lý + thương nhân lưu động + cầu cứu), và `AbstractColonySim` (mô phỏng 2 tầng khi đi xa `> 160m`).
- Khóa xung đột điều khiển Người chơi ↔ NPC, bỏ vùng sáng tầm nhìn trước nhân vật điều khiển, và kiểm chứng **33/33** bộ test `--headless` (`tests/colony_aftermath_direction_test.gd` + toàn bộ suite) cùng OpenGL previews `capture_m3_preview.gd` / `capture_art_preview.gd`.

### Tối ưu Tải Save cũ & Renderer DrawBatch — 2026-11-30

- Thêm `tests/colony_save_load_perf_test.gd` kiểm chứng bảo toàn khóa `int` sau JSON save/load, tái tạo phòng kín, short-circuit `ColonyExploration.refresh_visibility`, và không kẹt vòng lặp nhặt/thả khi có stockpile/ticket ở xa sau teleport.
- Thay batch `Dictionary` bằng `WorldBuildingRenderer.DrawBatch` và cache `ArrayMesh` GPU cho mái nhà (`_roof_mesh_*`) + sương mù (`_fog_mesh`) kèm ngân sách bake chunk, gộp batch nội thất/POI, tối ưu minimap grid và khóa nạp vector/coastline khi Teleport (`VietnamReader`).
- Kết quả OpenGL trên GTX 1650: `benchmark_vietnam.gd -- --uit` đạt `active median 11.09 ms`, `paused 5.09 ms`; `-- --hanoi` đạt `active median 9.43 ms`, `pan 12.66 ms`, `paused 4.20 ms`; `user://colony_save.json` giảm draw calls `419 -> 194`, `Steady median 18.55 ms`, `SmoothZoom median 18.11 ms`, `Teleport(Hanoi) 147 ms` (`post_median 15.04 ms`).
- Chạy **32/32** bộ test `--headless` (`TOTAL=32 FAILED=0`), `tools/capture_art_preview.gd` và `tools/capture_colony_controls.gd` PASS.

### Chia lô OSM, Lục soát Container & Mốc Phát triển — 2026-11-26

- Thêm `tests/colony_scavenge_progression_test.gd` kiểm chứng chia lô khối dân cư OSM lớn thành nhiều nhà `<=10m` có nội thất, `ContainerInspector`, lục soát `[E]` và `ColonyProgression` Tier 1→2 + Save/Load.
- Chạy **31/31** bộ test `--headless` (`TOTAL=31 FAILED=0`), `tools/capture_art_preview.gd` và `tools/capture_colony_controls.gd`.

### Cải thiện Đa dạng Nhà cửa & Nội thất — 2026-11-26

- Sinh thêm `assets/pixel/tiles/interior_props_2x.png` (`384×80`) qua `tools/generate_pixel_world_2x.py`.
- Thêm `tests/building_variety_interior_test.gd` kiểm chứng phân rã `roof_rects` cho nhà OSM chữ L, phân loại `supermarket_vn`, 6 mẫu nhà 1–2 tầng và nội thất không chặn cửa.
- Chạy **30/30** bộ test `--headless` (`TOTAL=30 FAILED=0`) và capture OpenGL `tools/capture_art_preview.gd` + `tools/capture_colony_controls.gd`.

### Đồng bộ Mỹ thuật Pixel 2× (Gói A + B + C) — 2026-11-26

- Sinh bộ atlas pixel 2× thống nhất bằng `.venv/Scripts/python.exe tools/generate_pixel_world_2x.py`: `world_iso_atlas.png` (`640×160`), `world_scenery.png` (`384×256`), `colony_iso_atlas.png` (`512×160`) và `colony_structures_extra.png` (`384×80`).
- Kiểm chứng: **29/29** bộ test `--headless` (`TOTAL=29 FAILED=0`), `tools/capture_art_preview.gd` (`PASS: art OpenGL captures: 6 colonists, 4 rotations, auto cutaway, closed roof and fractional zoom`) và `tools/capture_colony_controls.gd` (`Controls OpenGL PASS: five walls built through normal jobs`). Đã xem ảnh OpenGL `previews/art-colony-roof.png`, `art-colony-rotation-0.png`, `art-colony-rotation-2.png` và `.integration/controls_built_and_route.png`.

### Kiểm chứng 4 trụ cột gameplay mới — 2026-11-26

- Thêm `tests/colony_four_pillars_test.gd` kiểm chứng trọn vẹn 4 trụ cột: cải tạo tòa nhà bằng `BuildingAdapter` + lưu/tải `entity_deltas`, gia cố cửa `barricade_door_at` (`+180 HP`, đóng cửa, phát `noise_ripples`), nhãn `status_hint` khi thiếu vật liệu + lệnh `clear_area`, và chuyển người điều khiển trực tiếp (`]` / `cycle_direct_control_pawn`) + tự động cất đồ vào kho (`try_auto_dropoff_inventory`).
- Chạy toàn bộ **29 bộ test `--headless`** (`tests/*_test.gd`): `TOTAL=29 FAILED=0`, exit code `0`.
- Chạy capture OpenGL thật trên GTX 1650: `tools/capture_colony_controls.gd` → `Controls OpenGL PASS: five walls built through normal jobs`; kiểm tra ảnh `.integration/controls_built_and_route.png` hiển thị HUD, minimap và công trình sạch.

### Đã tích hợp nhân vật pixel vào game — 2026-11-26

- Thay đủ 81 PNG runtime tại `assets/pixel/actors/`: 54 ảnh cho 6 bảng màu survivor, 9 tên fallback `player_*`, 18 ảnh cho 3 bảng màu zombie. Giữ canvas `64×88`, chân tại `y=80`, ba hướng `front/back/side` và hợp đồng tên file của renderer. Survivor có idle + hai tư thế đi bộ; zombie có hai tư thế đi bộ. Không sửa logic điều khiển hoặc renderer gameplay trong lần thay nhân vật này.
- Dùng `aseprite-ai-artist 0.8.3` để vẽ grid và xuất toàn bộ ảnh; 9 nguồn có frames/tags lưu tại `tools/aseprite_sources/pixel_direction/runtime/`. Tái tạo bằng `node tools/aseprite/draw_pixel_style_sample.mjs --export-actors` hoặc `.venv/Scripts/python.exe tools/generate_pixel_assets.py --actors-only`. Generator ưu tiên bộ pixel mới. Các nguồn `*_gritty_*.aseprite` là lịch sử; chạy riêng `import_gritty_actors.lua` sẽ thay lại ảnh runtime bằng phong cách cũ.
- Kiểm chứng: Godot import exit 0; `world_m3_test.gd`, `world_m6_test.gd`, `colony_mouse_control_test.gd` đều exit 0. Chạy lại generator qua lệnh Python: cả 81 PNG giữ nguyên SHA-256. Aseprite `layers/animation/export_readiness` không có error/warning; chỉ note thời lượng frame đồng đều, phù hợp chu kỳ hai khung hiện có. Báo cáo: `previews/pixel_direction/runtime-validation.json`.
- Capture OpenGL thật trên GTX 1650: `tools/capture_art_preview.gd -- --pixel-actors`, 6 survivor + 3 zombie ở đường trống, bốn góc quay, hai tư thế đi bộ và zoom `0.75/1.25/2.5`. Đã xem ảnh và xác nhận hai ảnh walk khác nhau. Ảnh: `previews/pixel_direction/art-colony-rotation-0.png`, `art-walk-0.png`, `art-walk-1.png`; log `.integration/pixel-actors-*.log`. Capture báo lỗi đọc certificate store Windows nhưng hoàn tất; không dùng ảnh headless để kết luận render.
- Bản sao ảnh trước khi thay ở `.integration/actors-before-pixel-20261126/`. Mẫu nhà `street_house_sample.png` vẫn chỉ là mẫu độc lập; lần này chỉ đưa nhân vật mới vào game. Các màu dùng cùng vóc dáng; hoạt ảnh vẫn hai khung theo renderer hiện có.

### Mẫu định hướng pixel art theo ảnh tham chiếu — 2026-11-26

- Người dùng yêu cầu nhân vật và nhà có nét pixel rõ, tham chiếu nhân vật áo xanh/tím; sử dụng `aseprite-ai-artist` để vẽ. Đây là hướng mỹ thuật mới, thay cho định hướng texture bán hiện thực của lượt 2026-11-22.
- Mẫu được vẽ trực tiếp bằng `@pebbly/aseprite-ai-artist 0.8.3` qua `HeadlessClient`, `draw.batch`, grid compiler và Aseprite portable; không dùng ảnh sinh AI cho mẫu này. Tái tạo: `node tools/aseprite/draw_pixel_style_sample.mjs`. Package mặc định lấy từ `%APPDATA%/npm/node_modules/@pebbly/aseprite-ai-artist`; có thể chỉ định `ASEPRITE_ARTIST_ROOT`.
- Nguồn: `tools/aseprite_sources/pixel_direction/` (5 file `.aseprite`); ảnh xem trước: `previews/pixel_direction/survivor_lineup.png`, `street_house_sample.png`. Ba sprite người xuất `64×88`, vẽ từ lưới pixel phóng nguyên 2×; ảnh minh họa nhà có layer tường, mái và người/đạo cụ riêng.
- Đã kiểm tra trực quan hai ảnh và chạy `validate.run` (`layers`, `export_readiness`) trên 5 nguồn, không có findings; kết quả tại `previews/pixel_direction/validation.json`. Khi tạo lần đầu, đây là mẫu tĩnh chưa tích hợp; nhân vật đã được tích hợp ở bước tiếp theo ghi phía trên. Mái dốc trong ảnh mẫu không đồng nghĩa game đã hỗ trợ mái dốc.

### Kiểm chứng mỹ thuật u tối / thực tế — 2026-11-22

- **Chỉnh lại nhà theo phản hồi về lệch phong cách:** bỏ các mảng tô phẳng của lượt đầu, dùng ảnh vật liệu do Imagegen tạo với `survivor_gritty_master.png` làm tham chiếu. Nguồn/prompt: `tools/art_sources/building_materials_master.png`, `building_prompt.json`; Lua chiếu vật liệu vữa bong/gạch lộ, cửa gỗ/kính có hốc tối và tôn cũ lên các mặt isometric, giữ hướng gân tôn song song khi ghép tile. Hai mặt nhà có độ sáng khác nhau; xuất cùng tên PNG và nguồn Aseprite như trước. Không đổi renderer/gameplay hay sprite nhân vật. Lượt này chạy lại **M3 + M5: exit 0**, xuất lặp lại **0 pixel thay đổi**, kiểm chứng OpenGL 4 góc quay, ẩn mái, mái kín và zoom `0.75/1.25/2.0`. So sánh lượt đầu/lượt sửa: `previews/building-style-v2-comparison.png`; log `.integration/building-v2-*.log`. Hình học vẫn là nhà mô-đun mái phẳng; vật liệu tôn không đồng nghĩa đã thêm mái dốc.

- Nguồn nhân vật mới được tạo bằng **Imagegen tích hợp**, sau đó chuẩn hóa/xuất bằng Aseprite `1.3.18.6`: 63 PNG survivor (6 bảng màu + tên dự phòng), 18 PNG zombie, tất cả `64×88`, chân tại `y=80`. Giữ nguyên tên file và hợp đồng renderer. Ảnh gốc/prompt ở `tools/art_sources/`, nguồn có layer bóng riêng và animation tag ở `tools/aseprite_sources/*_gritty_v*.aseprite`.
- Nhà: `world_iso_atlas.png` vẫn `640×160`, `world_scenery.png` vẫn `384×256`. Tường vữa cũ, cửa/kính tối và mái liền mạch; bỏ đồ trang trí lặp trên mỗi ô mái. Cây, nền và các ô atlas không liên quan được giữ nguyên. Nguồn chỉnh sửa: `world_iso_atlas_gritty.aseprite`, `world_scenery_gritty.aseprite`.
- Tái tạo từ thư mục project: `tools/aseprite/aseprite.exe --batch --script tools/aseprite/import_gritty_actors.lua` và `tools/aseprite/aseprite.exe --batch --script tools/aseprite/improve_buildings.lua`. Các generator cũ đã ưu tiên nguồn mới. Tái chạy nhân vật cho kết quả byte-identical cả 81 PNG; nhà cho kết quả pixel-identical và có assertion bảo vệ ô không liên quan.
- [Aseprite AI Artist](https://github.com/with-pebbly/aseprite-ai-artist) `0.8.3` đã có cục bộ; kiểm tra qua `HeadlessClient`, readiness thành công, đọc 4 nguồn đại diện và chạy `layers`, `animation`, `export_readiness`. Không có lỗi/warning cản xuất; chỉ note thời lượng frame đều và layer tham chiếu nhà ẩn. Báo cáo tại `.integration/art-aseprite-validation.json`. Không thay cấu hình MCP toàn máy.
- **M1–M7 đều exit 0** sau thay ảnh. Đã chụp renderer OpenGL thật trên GTX 1650 bằng `tools/capture_m3_preview.gd` và `tools/capture_art_preview.gd`: sáu colonist, bốn góc quay, Auto Roof Cutaway và mái đóng. Ảnh: `previews/art-colony-rotation-0.png`, `previews/art-colony-roof.png`, `previews/building-art-comparison.png`. Log trong `.integration/art-*.log`.
- Giới hạn: giữ gait hai frame, các survivor dùng chung vóc dáng/đồ đeo với màu khác nhau; chưa thêm mái dốc/đạo cụ riêng cho từng tòa nhà. Sandbox báo không đọc được certificate store Windows và không ghi được editor settings/log mặc định; các test, import tài nguyên và capture vẫn hoàn tất. Đây là cập nhật mỹ thuật, không phải mốc gameplay mới.

## 1. Cấu hình Công cụ, Plugin & Môi trường

| Thành phần | Phiên bản / Vị trí | Trạng thái |
|---|---|---|
| Godot Engine | `4.7.2-stable` official (`gl_compatibility`) | Đã chạy editor & headless test |
| Godot AI plugin | `4.4.1`, `addons/godot_ai/` (SHA-256 `aa101a3e...`, commit `643c64f3...`) | Đã bật trong `project.godot`, giữ nguyên mã upstream |
| Godot AI Python server | `godot-ai==4.4.1` (qua `uv 0.13.7`) | HTTP `8000`, WebSocket `9500` (localhost) |
| Python `.venv` | Python `3.14.0` (`numpy 2.5.4`, `pillow 12.3.0`, `sprite-gen 4.3.0`) | Dùng cho script sinh pixel-art, atlas & audio |
| GIS build tools | `osmium 4.3.2`, `pyproj 3.8.0`, `shapely 2.2.0`, `pyshp 3.1.8` | Dùng cho pipeline offline OSM → `.sqlite` / `.dair` / `vietnam_*` |
| Codex MCP | `mcp_servers.godot-ai` trong `D:\OpenAI\CodexHome\config.toml` | Đã cấu hình (`47 tools`) |
| OpenCode MCP | `mcp.godot-ai` trong `C:\Users\Administrator\.config\opencode\opencode.json` | Đã cấu hình (`47 tools`), model mặc định `opencode/deepseek-v4.1-flash-free` |
| Godot Skills (22 skills) | `D:\OpenAI\CodexHome\skills\` & `C:\Users\Administrator\.config\opencode\skills\` | Commit `1ae280d3...` từ `vl4dt/godot-skills` |
| AgentRouter (Codex CLI) | `D:\OpenAI\CodexHome\agentrouter.config.toml` (`tools/Start-AgentRouter.ps1`) | Provider `AgentRouter`, mặc định `gpt-5.6-sol` (`CODEX_GATEWAY_API_KEY` theo phiên) |

- Chỉ dùng `hi-godot/godot-ai`; không sửa trực tiếp `addons/godot_ai/` cho gameplay và không lưu API key/token vào repo.
- Thư mục `.integration/` chứa log/ảnh kiểm chứng tạm thời (có `.gdignore` để Godot bỏ qua).

---

## 2. Quy trình Phiên làm việc MCP & Bảo trì

1. Mở `project.godot` bằng Godot 4.7.2 và chờ dock **Godot AI** kết nối.
2. Gọi `session_manage(op="list")` để xác nhận đúng thư mục `Game`, sau đó gọi `session_activate` (nếu có nhiều editor) và `editor_state` trước khi sửa scene/chạy game.
3. Khi chạy bằng `--headless`, plugin chủ động tắt MCP; dùng Godot CLI để chạy bộ test tự động và dùng tiến trình OpenGL thật (`tools/capture_m3_preview.gd`, `tools/capture_m7_preview.gd`, `tools/benchmark_vietnam.gd`) để kiểm chứng hình ảnh.
4. **Bảo trì / Gỡ cài đặt**: Cập nhật qua nút **Update** trên dock Godot AI (không giải nén đè). Khi gỡ, dùng **Remove** cạnh client trong dock, tắt plugin trong Project Settings và kiểm tra autoload `_mcp_game_helper` trước khi xóa `addons/godot_ai/`.

---

## 3. Tổng hợp Kết quả Kiểm chứng Kỹ thuật (Mốc 1 → Mốc 7 & Bản đồ Việt Nam)

### 3.1. Nền tảng Thế giới 1:1 & Bản đồ Việt Nam (Mốc 1 → Mốc 3+)
- **Mốc 1 (`src/world/core/`, `src/world/streaming/`)**: Tọa độ số nguyên milimét (`WorldPosition`), `FloatingOrigin` (dịch gốc khi lệch `> 256 m`, sai số màn hình `< 0.01 px` sau 100 lần đổi gốc), `ChunkData` (`64×64`), `ChunkFixtureReader` (`128×128 m`) và `ChunkStreamer`.
- **Mốc 2 (`tools/build_region_pack.py`, `region_pack_reader.gd`)**: Pipeline đọc/kiểm chứng gói `.dair` & fixture; các file mẫu UIT (`asia_uit_sample.*`, `uit_snapshot.osm`) đã được gỡ bỏ khỏi `data/` khi chuyển sang kiến trúc Toàn cầu 1:1.
- **Mốc 3 (`async_chunk_streamer.gd`, `chunk_collider_builder.gd`, `world_iso_renderer.gd`)**:
  - Streaming đa luồng trên `WorkerThreadPool` (ngân sách commit `2 ms/frame`), gộp collider 2D (`StaticBody2D`) và tự động ẩn mái xuyên chunk (`Auto Roof Cutaway`).
  - Tối ưu vẽ Isometric 1-pass theo viewport + GPU cache `ground_layer` (`CACHE_MARGIN_PX = 160.0`), đạt trung vị `2.72 ms/frame` khi mô phỏng và `3.49 ms/frame` khi lia camera trên GTX 1650 (`tools/benchmark_vietnam.gd -- --uit`).
- **Bản đồ Toàn Cầu 1:1, On-Demand OSM Streaming & Việt Nam (`vietnam_world_reader.gd`, `osm_on_demand_streamer.gd`, `world_strategic_map_renderer.gd`, `uit_coordinates.gd`, `world_vehicle_renderer.gd`, `procedural_house_generator.gd`)**:
  - Gói dữ liệu toàn cầu (`data/packs/global_land.bin` 23.57 MB + `global_map.png` 3284×1897 + `global_metadata.json` biên dịch bằng `tools/build_global_pack.py` từ `.integration/archives/country-boundaries.zip` cho 248 quốc gia/vùng lãnh thổ và 120+ thành phố lớn) kết hợp hệ chiếu `GLOBAL_MERCATOR` (chuẩn Google Maps khứ hồi < 1 m trên toàn Trái Đất).
  - **On-Demand OSM Streaming (`OsmOnDemandStreamer`)**: Tải vector OpenStreetMap thực tế qua Overpass API theo block `512m×512m` (`8×8` chunks) và lưu cache cục bộ `user://osm_cache/`, tự động nạp lại chunk/collider/nav khi tải xong trong khi vẫn rơi về địa hình Procedural 1:1 tức thời nếu ngoại tuyến. Tại Việt Nam vẫn dùng thêm 415 MB `vietnam_vectors.bin`/`.idx`.
  - **Multi-LOD Strategic Map**: Cuộn chuột thu nhỏ mượt (`_step_smooth_zoom()`) từ phố Isometric (`zoom 2.5 .. 0.35`) ra **Bản đồ Chiến lược Toàn Cầu** (`0.35 .. 0.0000015`) hiển thị 248 quốc gia/vùng lãnh thổ, 120+ thành phố thế giới, 63 tỉnh thành Việt Nam + Hoàng Sa & Trường Sa, thanh tỷ lệ tối đa 2000 km.
  - Tự sinh dãy nhà ống/nhà phố Việt Nam (`vn_rowhouse_`, `1..4` tầng quay mặt ra đường), mặt tiền nhà cao tầng `2..5` tầng (`world_scenery.png`), xe bỏ lại trên đường (`Ô tô`, `Xe máy`) hỗ trợ lên/xuống xe (`mount_pawn_to_vehicle` / `dismount_pawn`), và hoạt ảnh bia mộ (`grave_tombstone`) khi colonist chết.

### 3.2. Quản lý Căn cứ kiểu RimWorld (Mốc 4 → Mốc 7)
- **Mốc 4 (RTS Camera, GPS Teleport & Tìm đường A*)**:
  - Tách camera RTS độc lập (`camera_focus_world_pos`), `Colony Anchor Pinning` ghim chunk căn cứ/colonist/đường đi, `Tactical Pause` (`Space`, `1x/2x/3x`).
  - Hộp thoại **GPS · Teleport** (`T` / `GPS [T]`) nhận tọa độ thập phân, DMS và link Google Maps offline (`uit_coordinates.gd`), hiển thị tỉnh/thành + tọa độ GPS trên HUD (cửa sổ `1920×1080`).
  - `ColonyNavigation` (`colony_navigation.gd`): Tìm đường 8 hướng mở rộng toàn bộ chunk đã nạp khi cần (`_could_improve_outside`), làm mượt đường thẳng có kiểm tra thân vuông `250 mm` (`can_travel_straight`), chọn phía làm việc theo độ dài đường thật.
- **Mốc 5 (Blueprints, Zones & Tự động Xây dựng)**:
  - Mở rộng `ChunkDelta` & Save/Load v2 (`tile_overrides`, `placed_structures`, `ground_items`, `cleared_trees`, `built_doors`), `EnclosedRoomDetector` (flood fill tự sinh mái cho phòng người chơi xây), menu `Architect` và `ColonyJobRunner` (`CHOP_TREE`, `HAUL_ITEM`, `CONSTRUCT_BLUEPRINT`, `DECONSTRUCT`).
- **Mốc 6 (Đa Colonist, Giải cứu Survivor & Work Tab)**:
  - `81` sprite nhân vật (`player_v0..5_<dir>_<state>.png`, `64×88`), sự kiện `RADIO_DISTRESS` (`N`) / `WANDERER_JOINS`, việc `RESCUE_SURVIVOR` và bảng `WORK PRIORITIES` (`Tab`, mức `1..4`).
- **Mốc 7 (Needs, Trồng trọt, Phòng thủ & Zombie Raids)**:
  - Chu trình Đói/Ngủ/Tinh thần/Máu (`colony_needs.gd`), vùng trồng trọt `GROWING` (`PLANT_CROP` / `HARVEST_CROP`), chu kỳ Ngày/Đêm + đèn `lamp`, sự kiện `ZOMBIE_RAID` (`K`), bẫy `spike_trap`, cover `sandbag`, zombie phá cửa/tường và chiến đấu tầm xa/cận chiến (`colony_combat_resolver.gd`).

- **Mốc 7+ · Ưu tiên 1–6 (Hoàn tất 6 hệ thống Colony nâng cao)**:
  - `ProductionBillManager` (`production_bill_manager.gd`): Công thức chế tạo hiện đại trên `workbench` (`cook_meal`, `craft_medkit`, `craft_medkit_pro`, `craft_ammo`, `craft_bow`, `craft_cloth_vest`, `craft_toolkit`, `craft_backpack` — đã bỏ `smelt_scrap`) với 3 chế độ lệnh (`Do X`, `Maintain`, `Forever`), tự động lấy nguyên liệu khi kho thiếu so với ngưỡng và ưu tiên ăn `meal` (+50 Đói, +12 Tinh thần) trong `ColonyNeeds`.
  - **Y tế & Cứu thương**: Chấn thương chân/thân (`injuries` làm chậm tốc độ di chuyển/khuân vác và hồi theo ngày), đồng đội tự khiêng người gục về giường (`CARRY_TO_BED`), bác sĩ lấy `medkit` điều trị (`TEND_PATIENT`), hồi máu và đánh thức người gục.
  - `ColonyPsychology` (`colony_psychology.gd`): Tính cách (`Optimist`, `Hard Worker`, `Night Owl`, `Compassionate`, `Nervous`), ký ức tâm trạng (`Slept outdoors`, `Ate cooked meal`, `Treated ally`), quan hệ giữa các thành viên (`Friend / Close Friend`) và giải thích lý do vui/buồn ngay trên bảng **NEEDS**.
  - `ColonySchedule` (`colony_schedule.gd`): Lịch 24 giờ (`WORK`, `SLEEP`, `RECREATION`), vùng giới hạn (`UNRESTRICTED`, `HOME_ONLY`, `INDOORS_ONLY`), bộ lọc vật phẩm từng ô `Stockpile` (`ZoneManager.set_stockpile_filter`) và chế độ báo động **Alert: ON** giữ dân thường trú ẩn trong nhà trong khi đội phòng thủ (`is_defender` / `Draft`) vẫn hoạt động ngoài trời.
  - `PowerResearchManager` (`power_research_manager.gd`): Nghiên cứu tại `Workbench` (`RESEARCH`) mở khóa `Generator` và `Fridge`, máy phát chạy nhiên liệu gỗ (`REFUEL_GENERATOR`), tủ lạnh bảo quản thực phẩm chống hỏng và cảnh báo mất điện khi hết nhiên liệu.
  - `FactionExpeditionManager` (`faction_expedition_manager.gd`): 3 phe phái lân cận (`Trạm Y Tế Thủ Đức`, `Chợ Nông Sản ĐHQG`, `Xưởng Cơ Khí`), giao thương đổi vật phẩm và cử đội thám hiểm (`medical_run`, `supply_scavenge`, `trade_caravan`) làm giảm tạm thời lực lượng phòng thủ căn cứ cho đến khi trở về.

### 3.3. Bộ Test Tự động (Headless CLI — 28/28 đạt `exit code 0`)

Chạy bằng `Godot_v4.7.2-stable_win64_console.exe --headless --path . --script <test_path>`:
1. `tests/world_m1_test.gd` — `WorldPosition`, `FloatingOrigin`, va chạm & lưu delta `128×128 m`.
2. `tests/world_m2_test.gd` — Kiểm tra `global_land.bin`, `global_metadata.json` & mở cửa/va chạm trên fixture M2.
3. `tests/world_m3_test.gd` — Atlas Isometric, greedy collider, async streaming & Auto Roof Cutaway.
4. `tests/world_m4_test.gd` — Camera RTS, ghim chunk, AStar qua cửa & dịch chuyển GPS Admin.
5. `tests/world_m5_test.gd` — `ChunkDelta` v2, Architect UI, chặt cây/khuân vác/xây phòng kín & cập nhật mái/collider.
6. `tests/world_m6_test.gd` — Biến thể sprite, giải cứu Survivor, thanh Colonist Bar đa nhân vật & bảng Work Priorities.
7. `tests/world_m7_test.gd` — Needs (ăn/ngủ), trồng trọt, Zombie Raid, bẫy chông, phá tường & phòng thủ Draft.
8. `tests/world_vietnam_test.gd` — 80 điểm spawn toàn cầu, GPS Google Maps, giới hạn zoom `[0.50, 2.50]`, minimap góc phải dưới, nhà phố `vn_rowhouse_` & tắt xe cộ.
9. `tests/world_global_osm_test.gd` — Gói `global_land.bin`, hệ chiếu `GLOBAL_MERCATOR`, parse/cache/rasterize OSM theo yêu cầu (`OsmOnDemandStreamer`) & xác nhận đã gỡ bỏ gói UIT.
10. `tests/colony_controls_test.gd` — Ưu tiên việc, chọn nguyên liệu có đường tới, tránh kẹt công trình, hủy hoàn gỗ, kéo vẽ tường/sàn & tránh góc tường.
11. `tests/colony_navigation_test.gd` — Tối ưu đường đi ngắn nhất, làm mượt tuyến thẳng, chọn phía làm việc & DDA ghim chunk.
12. `tests/colony_crafting_test.gd` — Nấu ăn & chế tạo lặp (`Maintain 10 meals`, nấu bù khi còn 9, `Do X` medkit, dinh dưỡng `meal` & serialize bill).
13. `tests/colony_medical_test.gd` — Khiêng người gục về giường (`CARRY_TO_BED`), bác sĩ dùng `medkit` điều trị (`TEND_PATIENT`), làm chậm do vết thương ở chân & hồi phục theo ngày.
14. `tests/colony_psychology_test.gd` — Tính cách, quan hệ xã hội, ký ức tâm trạng (`Slept outdoors`, `Friend injured`) & serialize.
15. `tests/colony_schedule_test.gd` — Bộ lọc từng kho `Stockpile`, lịch 24h (`SLEEP`/`RECREATION`), chế độ báo động giữ dân thường trong nhà & đội phòng thủ.
16. `tests/colony_power_test.gd` — Nghiên cứu mở khóa thiết bị, lưới điện `Generator`/`Fridge`, hỏng thực phẩm khi mất điện & tiếp nhiên liệu gỗ.
17. `tests/colony_factions_test.gd` — Phe phái lân cận, giao thương, cử đội thám hiểm giảm quân số phòng thủ & nhận chiến lợi phẩm khi trở về.
18. `tests/colony_wood_cycle_test.gd` — Chu trình Chặt cây UI → Gỗ rơi → Khuân vác tải trọng 25 → Kho khởi đầu 100 & Hòm chứa 50 → Duyệt người lang thang & cooldown Storyteller.
19. `tests/colony_rimworld_aoe_test.gd` — Khôi phục hành vi RTS RimWorld/AoE & phản hồi lý do không có đường đi hợp lệ.
20. `tests/colony_leader_test.gd` — Đặt tên Thủ lĩnh, Command Aura (`8 m`), Renown & Command Cap (`3..12`), ưu tiên cứu Thủ lĩnh khi gục và chuyển điều khiển chuột / tự làm việc (`L`).
21. `tests/colony_task2_test.gd` — 5 ngành nghề hiện đại, 3 con đường thu nhận (SOS/Persuade/Prisoner), Loyalty đình công/bỏ trốn, Cây kỹ năng Thủ lĩnh & Cây công nghệ chuyên gia.
22. `tests/colony_task3_test.gd` — 3 khe trang bị (vũ khí/đạn/độ ồn, giáp, utility), nhóm `Ctrl+1..5`, Thế đứng/Đội hình/Lệnh chiến thuật RTS, `Base Gate` & `Watchtower`.
23. `tests/colony_task4_test.gd` — Bộ 10 tài nguyên hiện đại, bỏ `smelt_scrap`, bill chế tạo mới, rã xe phố (`SALVAGE_VEHICLE`), lục soát công trình (`SCAVENGE_BUILDING`) & máy phát ưu tiên `fuel` dự phòng `wood`.
24. `tests/colony_task5_test.gd` — Sương mù Chiến tranh (`UNEXPLORED`/`EXPLORED`/`VISIBLE`), ẩn zombie ngoài tầm nhìn, Scout Recon `[O]`, Bản đồ Khu vực `[M]`, phân loại 5 POI OSM & Đoàn xe lộ trình thực tế (`start_poi_caravan`).
25. `tests/colony_mouse_control_test.gd` — Điều khiển Thủ lĩnh kiểu Đế Chế bằng chuột, dân tự khuân vác/ăn/ngủ, đổi lệnh không mất hàng hoặc giữ chỗ kho, tấn công có sát thương, camera độc lập, Pause và trả về tự làm việc. Đã PASS headless và OpenGL thật (GTX 1650); ảnh `previews/colony-mouse-control.png`.
26. `tests/colony_improvements_test.gd` — Kiểm chứng 6 hạng mục cải tiến ưu tiên + Per-Chunk GPU RID cache (zoom `0.50..1.60` không rebake chunk) & click Minimap lia camera.
27. `tests/colony_stage1_test.gd` — Kiểm chứng Chặng 1: tiêu thụ tài nguyên chỉ từ `Stockpile`, Thủ lĩnh đi xa dùng đạn cá nhân, `Direct Control [L]` (`WASD` di chuyển + camera bám, `LMB` đánh, `E` mở cửa/nhặt đồ, đồng đội vẫn tự làm việc, thoát `[L]` không mất/nhân đôi đồ) và lưu/tải toàn ván + tự phục hồi bản dự phòng khi file chính hỏng.
28. `tests/colony_gameplay_pack_test.gd` — Kiểm chứng hành trang `100/loại`, spawn thành phố lớn Việt Nam (`spawn_in_major_city`), `Logging Zone` (`ZoneType.FORESTRY`) tự giao `CHOP_TREE`, và thông báo người sống sót xin gia nhập khi khám phá (`Accept`/`Decline`).

Kiểm chứng điều khiển chuột ngày 2026-11-22: 11 bộ PASS gồm `colony_mouse_control`, `colony_leader`, `colony_controls`, `world_m4`–`world_m7`, `colony_wood_cycle`, `colony_task3`, `colony_schedule`, `colony_rimworld_aoe` (các tên tương ứng `tests/*_test.gd`). `player_controlled` là trạng thái phiên chơi, không lưu; ván nạp lại mặc định quản lý căn cứ. Nhu cầu Thủ lĩnh vẫn giảm khi chờ lệnh; `L` cho phép tự tìm việc/đáp ứng nhu cầu trở lại.

### 3.4. Chu trình Khai thác Gỗ, Kho Dự trữ & Quản lý Dân số Căn cứ
- **Lệnh Chặt cây UI (`ColonyJobScanner`, `ColonyInputController`, `WorldIsoRenderer`)**: Nhận diện tán lá và gốc cây chính xác theo bounding box isometric `find_trees_near_screen_pos` / `find_trees_in_screen_box`, hiển thị huy hiệu rìu `T` cùng thanh tiến độ chặt trên màn hình. Nếu không có ai được phân công `Chop`, UI cảnh báo rõ ràng bằng tiếng Việt.
- **Kho Khởi đầu & Dung lượng Cân bằng (`ZoneManager`, `ColonistPawn`)**:
  - Khi bắt đầu ván mới, tự động sơn vùng `HOME` và tạo sẵn một khu `STOCKPILE` 2×2 (4 ô, dung lượng 100) trên bãi cỏ gần Founder Pawn.
  - Sức mang colonist chuẩn hóa ở `25 units` (`MAX_CARRY_CAPACITY = 25`); tự động chia nhỏ đống gỗ trên đất nếu vượt quá sức mang.
  - Sức chứa kho: `25 units/ô` cho vùng `STOCKPILE` đất, `50 units` cho hòm chứa đồ (`storage_crate`, tốn 6 Gỗ).
  - Cơ chế đặt chỗ trước (`reserve_stockpile_space`) chống tràn kho khi nhiều colonist cùng vận chuyển về một ô kho.
- **Hiển thị Minh bạch Vị trí Tài nguyên (`ColonyHud`, `WorldStrategicMapRenderer`)**:
  - Tiêu đề kho: `COLONY STOCKPILE · [used]/[capacity]` chỉ tính tài nguyên thực sự nằm trong kho/hòm.
  - Bảng Needs hiển thị món đồ và tải trọng đang vác: `Vác: Wood (25/25)`.
  - Soi ô kho/hòm hiển thị chi tiết số lượng từng món, dung lượng đã dùng/tổng dung lượng và phần còn trống.
- **Kiểm soát Tăng Dân số & Tuyển dụng (`ApocalypseStoryteller`, `WorldM3Map`)**:
  - Ván mới bắt đầu với duy nhất 1 Thủ lĩnh (`is_leader`), cho phép nhập tên qua hộp thoại khởi đầu khi vào cảnh chính (`F5`).
  - Phân tách rõ ràng giữa "Xuất hiện trên bản đồ" và "Gia nhập căn cứ": Người lang thang (`Wanderer`) đến với vai trò ứng viên (`pending_wanderers`), hiện nút `+ [Tên] [Gia nhập]` trên Colonist Bar và hỗ trợ click chuột để người chơi chủ động tiếp nhận.
  - Giãn cách sự kiện tăng dân số: `FIRST_EVENT_DELAY_SEC = 180s`, `EVENT_INTERVAL_SEC = 240s` trong thời gian mô phỏng (tương đương chuẩn 1x lẫn 3x).
