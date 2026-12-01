# Tiến độ Dự án & Kiến trúc Hệ thống — Open World Survival (Godot 4.7.2)

**Định hướng Global Aftermath, 5 Trụ cột Toàn diện (Auto-Director, Field ↔ Commander Overlay, Workplace 2 lớp, Khu Người sống sót thật & Abstracted Tick) (2026-12-01):**
- **Chuẩn hóa Global English & Kiến trúc theo Quốc gia:** Loại bỏ tên nhân vật/phe phái tiếng Việt trong gameplay sang tiếng Anh chuẩn Global; giữ bản địa hóa kiến trúc theo quốc gia qua `CountryBuildingStyle` (bắt đầu với bộ pixel-art Việt Nam từ PixelLab).
- **Trụ cột A · Auto-Director theo Nghề & Ngưỡng kho (`ColonyRoleDirector` + `BuildingDemolisher`):** Chuyên gia đúng nghề đạt tốc độ `1.4x`; các việc phổ thông (`CHOP_TREE`, `DECONSTRUCT`, `HAUL_ITEM`) mọi NPC đều có thể hỗ trợ ở `0.75x` (riêng `leader` giữ `1.0x`). Tự động duy trì ngưỡng kho `Wood < 50`, `Scrap < 30` (salvage xe), `Meal = 3x dân số`, `Medkit >= 4`, kèm `soldier` tự tuần tra/đánh zombie chu vi `10m`; `BuildingDemolisher` hỗ trợ click cả **tường** lẫn **sàn** để tháo dỡ cả căn nhà và gỡ mái.
- **Trụ cột B · Thống nhất Nhà 2 lớp với Workplace Slot (`WorkplaceManager` + `WorldPortalManager`):** Cho phép gắn `0/2` nhân sự vào nhà đã Adapt (`Clinic`/`Workshop`/`Warehouse`/`Shelter`); khi Thủ lĩnh nhấn `[E]` vào `floor_id = 1`, phòng dựng đúng nội thất vai trò cùng NPC đang làm việc bên trong và tự tạo sản lượng/hồi máu.
- **Trụ cột C · Hai lớp điều khiển mượt, Menu Bắt đầu & Cài đặt Ngôn ngữ (`CommanderBarHud` + `StartMenuOverlay` + `GameI18n` + `LeaderSquadController`):** Khi mở game (`F5`) hiện **Start Menu** (nhập tên Thủ lĩnh, `Continue`, `New Game`, `Settings` đổi ngôn ngữ `English (Global)` / `Tiếng Việt` lưu vào `user://game_settings.json`), mặc định vào **Field Mode** điều khiển thẳng Thủ lĩnh (đã bỏ vùng sáng tầm nhìn trước nhân vật). `[Q]` đổi nhanh stance đội hộ tống (`Follow / Hold / Engage`), `[Shift+F]` bật/tắt hộ tống, `[F]`/`[Shift+Q]` xoay camera, `[B]`/`[Tab]` mở **Commander Overlay** gọn (`Build`, `Furniture`, `Claim / Adapt`, `Demolish Bld`, `People` — đã bỏ nút vi mô `Advanced RTS`), `[Esc]` mở **Pause Menu**. Đã khóa chặt các xung đột điều khiển Người chơi ↔ NPC (chuột phải Field Mode, đánh thức pawn khi chiếm quyền, tách biệt `is_escort` / `is_drafted` / `workplace`, khóa input khi mở modal UI).
- **Trụ cột D · Khu Người sống sót thật (`SettlementManager` + `SettlementGenerator` + `SettlementDialog`):** Sinh 4 khu định cư vật lý thật (`Red Cross Field Clinic`, `Harvest Exchange`, `Ironworks Salvage`, `Ironjaw Raiders`) với tường rào, cổng, 2 chòi nội khu, lính gác, chấm màu trên Minimap, thương nhân lưu động, sự kiện cầu cứu và hộp thoại `[E]` (Giao thương / Giao nhiệm vụ / Tuyển chuyên gia / Đột kích).
- **Trụ cột E · Mô phỏng 2 tầng khi đi xa (`AbstractColonySim`):** Khi Thủ lĩnh đi xa căn cứ `> 160m` hoặc đang ở `floor_id = 1`, căn cứ chuyển sang **Abstracted Production Tick** mỗi `5.0s` để cập nhật sản lượng gỗ/sắt/thức ăn, tiến độ blueprint và hồi máu mà không cần chạy A* từng frame.

**Tối ưu Tải Save cũ & Hiệu năng Khung hình (2026-11-30):**
- **Sửa tải Save & Streaming:** Khử double `wait_for_all_pending()`, chuẩn hóa khóa `int` cho `tile_overrides`/`cleared_trees`, giải phóng `chunk_render_cache` khi nạp save, đồng bộ `floating_origin` theo `camera_focus_world_pos`, gom nhóm `recompute_rooms_around` theo ô `24×24`, bỏ rebuild collider thừa trên main thread ở [async_chunk_streamer.gd](src/world/streaming/async_chunk_streamer.gd) và khóa đọc cache OSM trên đĩa trong [osm_on_demand_streamer.gd](src/world/streaming/osm_on_demand_streamer.gd).
- **Chặn vòng lặp AI/Tìm đường & Quét thừa:** Giới hạn tầm A* trong [colony_navigation.gd](src/colony/pawn/colony_navigation.gd) (`MAX_SEARCH_DIST_TILES = 512`, `FALLBACK_GROW_TILES = 48`), kiểm tra đường tới kho trước khi nhặt đồ trong [colony_job_runner.gd](src/colony/jobs/colony_job_runner.gd), gom chỉ mục vật phẩm $O(G+S)$ trong [zone_manager.gd](src/colony/building/zone_manager.gd), giảm tần suất auto-scan ở [job_scheduler.gd](src/colony/jobs/job_scheduler.gd) (`0.4s`) và bỏ quét trùng lặp trong [colony_exploration.gd](src/colony/director/colony_exploration.gd).
- **Loại bỏ Copy-On-Write $O(N^2)$ & Cache `ArrayMesh` GPU (60 FPS):** Thay `Dictionary` chứa `PackedVector2Array` bằng `DrawBatch` trong [world_building_renderer.gd](src/world/render/world_building_renderer.gd); pre-bake đỉnh mái nhà 1 lần theo chunk và cache `ArrayMesh` cho mái nhà & sương mù chiến tranh trong [world_iso_renderer.gd](src/world/render/world_iso_renderer.gd) & [world_overlay_renderer.gd](src/world/render/world_overlay_renderer.gd) (áp dụng ngân sách bake 1 chunk/6ms khi lia/zoom); gộp batch đồ nội thất & POI badges; tối ưu minimap qua lưới `PackedByteArray` ở [colony_minimap.gd](src/colony/ui/colony_minimap.gd), cache tên tỉnh HUD ở [world_strategic_map_renderer.gd](src/world/render/world_strategic_map_renderer.gd) và khóa đọc block vector/coastline tránh tranh chấp đa luồng khi Teleport ở [vietnam_world_reader.gd](src/world/streaming/vietnam_world_reader.gd).
- Kiểm chứng: `tests/colony_save_load_perf_test.gd`, **32/32** bộ test `--headless`, `tools/benchmark_vietnam.gd -- --uit` (`active 11.09 ms`), `-- --hanoi` (`active 9.43 ms`, `pan 12.66 ms`), và `tools/capture_colony_controls.gd` PASS.

**Chia lô Nhà OSM, Bảng Lục soát Container & Mốc Phát triển Căn cứ (2026-11-26):**
- **Sửa lỗi đường kẻ đen trên cây & chia nhỏ khối nhà OSM Việt Nam:** Sửa tràn biên cột 3→4 trong [world_scenery.png](assets/pixel/tiles/world_scenery.png); bổ sung `_parcelize_residential_block` trong [osm_on_demand_streamer.gd](src/world/streaming/osm_on_demand_streamer.gd) để tự động chia các khối `building=yes` dân cư lớn thành nhiều nhà phố/nhà cấp 4 gọn `6–8m` kèm nội thất (thỉnh thoảng sinh 1 siêu thị khu phố), đồng thời bịt kín biên tường và loại bỏ cột tường `1×1` lạc.
- **Lục soát Container kiểu Project Zomboid & Mốc Phát triển Căn cứ:** Thêm [container_inspector.gd](src/colony/loot/container_inspector.gd) hiển thị danh sách đồ bên trong tủ/kệ/tủ thuốc (`[UNLOOTED]`/`[EMPTY]`), nâng cấp `_step_scavenge_building` đánh dấu vét tủ + báo động siêu thị, và thêm [colony_progression.gd](src/colony/director/colony_progression.gd) với 3 mốc phát triển căn cứ (`Tier 1..3`) thưởng Renown/Morale/Tốc độ làm việc và lưu qua [colony_save_manager.gd](src/colony/save/colony_save_manager.gd).
- **Tách module code:** Tách phần vẽ HUD, Fog of War, POI/Adapted badges và Vision/Noise khỏi `world_iso_renderer.gd` sang [world_overlay_renderer.gd](src/world/render/world_overlay_renderer.gd).
- Kiểm chứng: `tests/colony_scavenge_progression_test.gd` và **31/31** bộ test `--headless` PASS.

**Cải thiện Đa dạng Nhà cửa, Mái OSM & Nội thất Project Zomboid (2026-11-26):**
- Sửa lỗi mái hình chữ nhật bay lơ lửng trên tòa nhà OSM chữ L/chéo bằng phân rã `roof_rects` trong [osm_on_demand_streamer.gd](src/world/streaming/osm_on_demand_streamer.gd); chỉ các khối thương mại lớn mới phân loại thành `supermarket_vn` (cửa kính mái + dàn lạnh + biển mặt tiền), còn nhà dân tập trung ở quy mô 1–2 tầng hợp lý.
- Bổ sung 6 mẫu kiến trúc Việt Nam (`cottage_vn`, `townhouse_vn`, `minimart_vn`, `clinic_vn`, `workshop_vn`, `supermarket_vn`) trong [procedural_house_generator.gd](src/world/gameplay/procedural_house_generator.gd) & [world_building_renderer.gd](src/world/render/world_building_renderer.gd), kèm bộ sprite nội thất 2× [interior_props_2x.png](assets/pixel/tiles/interior_props_2x.png) (`table`, `shelf`, `med_cabinet`, `stove`, `sofa`, `counter`) có thể lục soát bằng `[E]`.
- Kiểm chứng: `tests/building_variety_interior_test.gd` và **30/30** bộ test `--headless` PASS.

**Đồng bộ Mỹ thuật Pixel 2× & Sửa lỗi Nhà cửa — Gói A, B, C (2026-11-26):**
- **Gói A (Sửa lỗi hình học nhà, Cutaway & Sương mù):** Sửa đảo bit `has_n`/`has_s` trong [world_building_renderer.gd](src/world/render/world_building_renderer.gd) (hết hẳn mẩu tường lòi ở góc nhà), bỏ nhân đôi `grow(1)` ở mái phòng người chơi tự xây, nâng cấp Auto Roof Cutaway kiểm tra toàn bộ `colonists` đang hoạt động và vẽ `draw_fog_of_war_iso` trước `_draw_unified_roofs_detail` (hết lỗi sương mù cắt chéo mái nhà).
- **Gói B (Mặt đất, Đường phố, Nước & Cây cối Pixel 2×):** Thêm [generate_pixel_world_2x.py](tools/generate_pixel_world_2x.py) sinh lại `world_iso_atlas.png` (`640×160`), `world_scenery.png` (`384×256`), `colony_iso_atlas.png` (`512×160`) và atlas mới `colony_structures_extra.png` (`384×80`) trên lưới pixel 2× với viền `#151c20` đồng nhất với nhân vật; đưa tỷ lệ cây về `1.0×`, thêm gốc cây sau khi chặt, bụi cỏ, bó vỉa đường phố, bờ nước nhiều lớp và gợn sóng nước động.
- **Gói C (Nhà & Công trình Pixel 2×):** Vẽ sprite riêng cho `generator`, `fridge`, `watchtower`, `gate`, `spike_trap`, `lamp`; nâng cấp `WorldBuildingRenderer` với bảng màu vữa cũ, bóng AO chân tường, cửa sổ kính tối/ván đóng chắn, bậc thềm cửa và mái ngói/mái tôn có hàng ngói & lỗ thông gió đầu hồi.
Kiểm chứng: **29/29** bộ test `--headless` PASS; capture OpenGL `tools/capture_art_preview.gd` và `tools/capture_colony_controls.gd` PASS.

**Bổ sung 4 trụ cột gameplay (2026-11-26):**
1. **Chiếm dụng & Cải tạo Nhà có sẵn (`BuildingAdapter`, cảm hứng Infection Free Zone):** Công cụ `Adapt Building` trong `Orders [C]` (hoặc menu chuột phải lên tòa nhà) chuyển hóa nhà OSM/procedural thành `Warehouse`, `Shelter`, `Clinic` hoặc `Workshop`, tự động tiêu thụ tài nguyên từ kho/túi, vẽ `HOME` + `STOCKPILE`/đặt giường/bàn chế tạo/hòm, lưu `adapted_role`/`adapted_badge` vào `entity_deltas` và hiển thị nhãn `[WAREHOUSE]`/`[SHELTER]`/`[CLINIC]`/`[WORKSHOP]`.
2. **Tầm nhìn trực tiếp, Vòng sóng Tiếng động & Chặn cửa (`Shift+E` / `Barricade`, cảm hứng Project Zomboid):** Chế độ Điều khiển Trực tiếp (`L`) vẽ nón tầm nhìn `10m ±35°` phía trước nhân vật; tiếng súng và hành động gia cố cửa phát vòng sóng `noise_ripples`; `Shift+E` hoặc công cụ `Barricade (2W)` tiêu tốn `2 wood` để đóng và gia cố cửa (`+180 HP`).
3. **Nhãn trạng thái trên đầu Pawn & Lệnh Quét sạch khu vực (`Clear Area`, cảm hứng RimWorld):** `ColonistPawn.status_hint` hiển thị `[! Need ...]` / `[! Stockpile full]` / `[! No path]` hoặc `[WORK]`/`[ZZZ]`/`[FIGHT]`/`[BAG]` trên đầu nhân vật; công cụ `Clear Area` trong `Orders [C]` tự động draft thành viên và ra lệnh `ATTACK_MOVE`.
4. **Đổi người Điều khiển Trực tiếp & Tự động cất đồ vào kho (cảm hứng State of Decay 2):** Nhấn `]` hoặc click thẻ thành viên khi đang ở chế độ `Direct [L]` để chuyển quyền điều khiển sang người sống sót khỏe mạnh khác và bàn giao người cũ về AI; bước vào ô `STOCKPILE` hoặc `storage_crate` sẽ tự động cất vật phẩm trong `inventory` qua `try_auto_dropoff_inventory`.
Kiểm chứng: `tests/colony_four_pillars_test.gd` và toàn bộ **29/29** bộ test `--headless` đều PASS, kèm capture OpenGL thật `tools/capture_colony_controls.gd` PASS.

**Đã tích hợp nhân vật pixel (2026-11-26):** thay 81 PNG runtime bằng bộ vẽ qua `aseprite-ai-artist`: 6 màu survivor, 3 màu zombie, ba hướng nhìn, idle/hai tư thế đi bộ theo hợp đồng renderer. Giữ `64×88` và chân `y=80`; 9 nguồn Aseprite có frames/tags ở `tools/aseprite_sources/pixel_direction/runtime/`. Godot import, M3, M6 và kiểm thử điều khiển chuột đạt; tái tạo qua generator giữ nguyên hash cả 81 PNG. Đã chụp OpenGL trên GTX 1650 bốn góc quay, hai tư thế đi bộ và zoom lẻ; xem `previews/pixel_direction/art-colony-rotation-0.png`. Chi tiết lệnh và giới hạn ở `docs/AI_INTEGRATION.md`. Đây là thay mỹ thuật nhân vật, không phải hoàn thành mốc gameplay mới.

**Mẫu pixel art theo tham chiếu người dùng (2026-11-26, bước trước khi tích hợp):** hướng mới là nhân vật đầu hơi lớn, viền tối, mảng màu giới hạn và nhà cùng phong cách pixel. Đã vẽ mẫu trực tiếp bằng `aseprite-ai-artist`: ba hướng survivor, biến thể áo tím/zombie và một nhà mái dốc isometric. Xem `previews/pixel_direction/survivor_lineup.png`, `street_house_sample.png`; nguồn chỉnh sửa ở `tools/aseprite_sources/pixel_direction/`. Cả 5 nguồn vượt kiểm tra layer/xuất và đã xem ảnh. Nhân vật đã được đưa vào game ở bước tiếp theo ghi trên; **nhà mái dốc trong mẫu chưa tích hợp vào game**.

**Chỉnh phong cách nhà sau phản hồi (2026-11-22):** thay các mặt phẳng đơn giản bằng vật liệu cùng phong cách survivor: vữa bong lộ gạch, cửa/kính có chiều sâu và tôn cũ, sắc đất/olive với bóng đổ rõ giữa hai mặt nhà. Nguồn ảnh dùng chính sprite nhân vật làm tham chiếu, chiếu vào atlas bằng Aseprite. M3/M5 và capture OpenGL 4 hướng + zoom lẻ đạt; xem `previews/building-style-v2-comparison.png`. Đây là sửa vật liệu, chưa thay hình học mái phẳng/tường mô-đun.

**Mỹ thuật 2026-11-22 — hướng u tối, thực tế theo yêu cầu người dùng:** đã thay 81 sprite nhân vật bằng bộ có tỷ lệ cơ thể tự nhiên, áo khoác/ba lô và zombie xuống cấp; giữ `64×88`, ba góc nhìn, sáu màu survivor và ba màu zombie. Nhà dùng vữa cũ/kính tối, mái liền mạch để bỏ cảm giác bàn cờ do lặp đồ trang trí mỗi tile. Giữ layout atlas, tọa độ, va chạm và gameplay. M1–M7 đã chạy lại đạt; kiểm chứng OpenGL bốn góc quay/ẩn mái tại `previews/art-colony-rotation-0.png` và ảnh so sánh nhà `previews/building-art-comparison.png`. Nguồn Aseprite có layer và script tái tạo được lưu trong `tools/`; quy trình/prompt và giới hạn được ghi ở `docs/AI_INTEGRATION.md`, `tools/art_sources/prompts.json`. Gait vẫn hai frame; các màu survivor chưa có vóc dáng riêng.

Dự án đã hoàn thành và kiểm chứng đầy đủ từ **Mốc 1 đến Mốc 7** cùng **Bản đồ Toàn Cầu 1:1 + On-Demand OSM Streaming (Multi-LOD)** trên cảnh chính `scenes/world_m3_map.tscn` (`F5`, độ phân giải mặc định `1920×1080`).

---

## 1. Kiến trúc Tổng thể & Sơ đồ Điều phối

```mermaid
flowchart TD
    Player["Người chơi (RTS Input: WASD Camera, Smooth Wheel Zoom, Selection, Pause Space/1/2/3)"]
    Input["ColonyInputController & ColonyHud (Colonist Bar, Resource Ledger, Architect, Work Tab, GPS [T])"]
    Cam["Camera & Multi-LOD Zoom (Isometric 2.5..0.35 <-> Bản đồ Chiến lược Toàn cầu 0.35..0.0000015)"]
    Zones["ZoneManager (Stockpile, Growing, Home Zone)"]
    Blueprints["BlueprintManager & EnclosedRoomDetector (Ghost Blueprints, Phòng kín & Mái che)"]
    Scheduler["ColonyJobScheduler, ColonyJobScanner & ColonyJobRunner"]
    Stepper["ColonistSimStepper, ColonistPawn & ColonyNeeds (Đói, Ngủ, Tinh thần, FSM, Draft)"]
    Combat["ColonyCombatResolver, ApocalypseStoryteller & WorldZombieManager (Raids, Traps, Cover)"]
    Nav["ColonyNavigation (AStar 8 hướng + Làm mượt tuyến thẳng 250mm)"]
    Sim["WorldSimulation, ChunkDelta & ProceduralHouseGenerator (Nhà phố VN, Tòa nhà OSM)"]
    Streamer["AsyncChunkStreamer, VietnamWorldReader, OsmOnDemandStreamer & WorldSpawnFinder"]
    Render["WorldIsoRenderer, WorldVehicleRenderer & WorldStrategicMapRenderer"]

    Player --> Input
    Input --> Cam
    Input --> Zones
    Input --> Blueprints
    Input --> Scheduler
    Cam --> Streamer
    Zones -->|Home Zone Chunks| Streamer
    Stepper -->|Colonist & Path Chunks| Streamer
    Scheduler --> Stepper
    Stepper --> Nav
    Stepper --> Sim
    Combat --> Stepper
    Combat --> Sim
    Sim --> Render
    Streamer --> Render
```

---

## 2. Cấu trúc Thư mục & Vai trò Từng Module

```text
Game/
├── README.md                        # Tổng quan dự án, cấu trúc thư mục & chỉ mục tài liệu
├── AGENTS.md                        # Quy tắc bất biến & định hướng kiến trúc cho AI
├── project.godot                    # Cấu hình Godot 4.7.2 (main_scene: scenes/world_m3_map.tscn, 1920x1080)
├── docs/
│   ├── AI_INTEGRATION.md            # Cấu hình MCP, môi trường & kết quả kiểm chứng M1..M7
│   ├── TIEN_DO_DU_AN.md             # Tài liệu kiến trúc, cấu trúc module & bảng điều khiển hiện hành
│   └── VIETNAM_MAP_DATA.md          # Mô tả gói dữ liệu bản đồ Việt Nam & Châu Á
├── assets/
│   ├── audio/                       # 6 hiệu ứng âm thanh WAV (rain, wind, creak, wet_step_0..2)
│   └── pixel/
│       ├── actors/                  # 81 sprite colonist (v0..v5) & 3 loại zombie (64x88)
│       ├── props/                   # Sprite ô tô (car_rust/tan/teal) & cảnh vật
│       └── tiles/                   # world_iso_atlas.png, colony_iso_atlas.png, world_scenery.png
├── data/
│   ├── gis/raw/                     # Dữ liệu GIS thô (đã gỡ bỏ uit_snapshot.osm)
│   └── packs/                       # Gói Toàn cầu (global_land.bin, global_map.png, global_metadata.json) & Việt Nam (vietnam_*)
├── scenes/
│   ├── world_m1_debug.tscn          # Cảnh chẩn đoán M1/M2
│   └── world_m3_map.tscn            # Cảnh chơi chính (F5)
├── scripts/
│   ├── atmosphere.gd                # Hiệu ứng mưa/ánh sáng độc lập
│   ├── survival_audio.gd            # Điều khiển âm thanh môi trường WAV
│   ├── ui/colony_hud.gd             # HUD: Colonist Bar, Resource Ledger, Needs, Work Tab, Architect Bar
│   └── world/
│       ├── world_m1_debug.gd        # Controller cảnh chẩn đoán M1/M2
│       └── world_m3_map.gd          # Điều phối viên cảnh chính (camera, smooth zoom, vòng lặp mô phỏng)
├── src/
│   ├── colony/
│   │   ├── building/
│   │   │   ├── blueprint_manager.gd         # Đặt/hủy Ghost Blueprint, kiểm tra ô & trừ nguyên liệu
│   │   │   ├── power_research_manager.gd    # Lưới điện (Generator/Fridge), bảo quản chống hỏng & nghiên cứu
│   │   │   ├── room_detector.gd             # EnclosedRoomDetector (Flood Fill phòng kín & mái tự động)
│   │   │   └── zone_manager.gd              # Quản lý Stockpile, Growing, Home Zone & vòng đời cây trồng
│   │   ├── combat/
│   │   │   ├── colony_combat_resolver.gd    # Bắn tầm xa LOS, cận chiến, vũ khí/đạn, cover sandbag, chòi canh & phá cổng
│   │   │   ├── colony_equipment.gd          # Danh mục trang bị 3 khe (weapon, armor, utility) & thông số sát thương/độ ồn
│   │   │   └── colony_tactics.gd            # Nhóm Ctrl+1..5, Thế đứng (Aggressive/Defensive/Stand Ground), Đội hình & Lệnh RTS
│   │   ├── director/
│   │   │   ├── apocalypse_storyteller.gd    # Chu kỳ Ngày/Đêm, sự kiện SOS, Wanderer & đợt Zombie Raid
│   │   │   ├── colony_exploration.gd        # Sương mù Chiến tranh (4m×4m), Scout Recon [O], Area Map [M] & phân loại POI OSM
│   │   │   └── faction_expedition_manager.gd# Phe phái lân cận, giao thương, thám hiểm & Đoàn xe Loot POI theo mạng đường thật
│   │   ├── jobs/
│   │   │   ├── job_ticket.gd                # Đơn vị công việc & đặt chỗ (reservation)
│   │   │   ├── job_scheduler.gd             # Hàng đợi & phân việc theo Work Priorities + khoảng cách
│   │   │   ├── colony_job_scanner.gd        # Quét chặt cây, phá dỡ, khuân vác, cứu người, trồng/thu hoạch & bill
│   │   │   ├── colony_job_runner.gd         # Thực thi tiến độ công việc tự động của Colonist
│   │   │   └── production_bill_manager.gd   # Công thức nấu ăn/chế tạo & lệnh sản xuất lặp (Do X / Maintain / Forever)
│   │   ├── pawn/
│   │   │   ├── colonist_pawn.gd             # Dữ liệu Colonist (Needs, Skills, Injuries, Traits, FSM, Work Priorities)
│   │   │   ├── colony_leadership.gd         # Thủ lĩnh (is_leader), Command Aura, Renown/Cap & bảo vệ khi gục
│   │   │   ├── colony_needs.gd              # Giảm/hồi Đói, Ngủ, Tinh thần, Máu & tự tìm đồ ăn/giường
│   │   │   ├── colony_psychology.gd         # Tính cách, ký ức tâm trạng, quan hệ xã hội & lý do vui/buồn
│   │   │   ├── colony_schedule.gd           # Lịch 24h (Work/Sleep/Rec), khu vực cho phép & báo động trú ẩn
│   │   │   ├── colony_navigation.gd         # Tìm đường A* 8 hướng, mở rộng ngoài vùng & làm mượt đường đi
│   │   │   └── colonist_sim_stepper.gd      # Bước di chuyển, chiến đấu, mở cửa & hành vi mỗi frame
│   │   └── ui/
│   │       └── colony_input_controller.gd   # Xử lý chuột/phím RTS, vẽ tường/vùng, menu chuột phải, hộp thoại GPS
│   └── world/
│       ├── core/                            # WorldPosition (mm nguyên), ChunkKey, FloatingOrigin, ChunkData
│       ├── gameplay/
│       │   ├── chunk_collider_builder.gd    # Greedy merge collider 2D & cập nhật khi xây/phá
│       │   ├── procedural_house_generator.gd# Sinh nhà tự động, nhà ống mặt đường VN (vn_rowhouse_) & survivor
│       │   ├── world_simulation.gd          # Trạng thái thế giới, ChunkDelta v2, vật phẩm rơi & Save/Load
│       │   └── world_zombie_manager.gd      # Sinh zombie theo chunk, tuần tra/săn đuổi & điều phối đợt Raid
│       ├── render/
│       │   ├── world_iso_renderer.gd        # Vẽ Isometric 64x80, GPU zoom cache, Y-sort, Roof Cutaway
│       │   ├── world_vehicle_renderer.gd    # Sprite nhân vật/xe (ô tô, xe máy) & rải xe trên trục đường
│       │   └── world_strategic_map_renderer.gd # Bản đồ Chiến lược Toàn Việt Nam, Top-Down Debug & HUD
│       └── streaming/
│           ├── chunk_fixture_reader.gd      # Dữ liệu mẫu kiểm thử 128x128m
│           ├── region_pack_reader.gd        # Đọc gói nhị phân .dair (UIT)
│           ├── vietnam_world_reader.gd      # Đọc gói vector toàn Việt Nam + biên đất/đảo
│           ├── chunk_streamer.gd            # Cửa sổ nạp chunk & lưu trữ ChunkDelta
│           ├── async_chunk_streamer.gd      # Streaming đa luồng WorkerThreadPool + Colony Anchor Pinning
│           └── world_spawn_finder.gd        # Khởi tạo thế giới, đồng bộ StaticBody2D & dịch chuyển GPS
├── tests/                           # 24 bộ kiểm thử tự động (m1..m7, vietnam, global_osm, controls, navigation, crafting, medical, psychology, schedule, power, factions, wood_cycle, rimworld_aoe, leader, task2..task5)
└── tools/                           # Công cụ biên dịch GIS, sinh pixel/atlas/audio & chụp preview OpenGL
```

---

## 3. Bảng Điều khiển Hiện hành (`scenes/world_m3_map.tscn`)

| Thao tác / Phím | Chức năng |
|---|---|
| `WASD` / Phím mũi tên / Kéo chuột giữa | Di chuyển Camera RTS độc lập (`Shift` để lia nhanh) |
| `Cuộn chuột (Mouse Wheel)` | Phóng to / thu nhỏ mượt theo con trỏ: từ phố Isometric (`2.5 .. 0.35`) ra **Bản đồ Chiến lược Toàn Châu Á** (`0.35 .. 0.000003`) |
| `Chuột trái (Click / Kéo khung)` | Quét chọn 1 hoặc nhiều `ColonistPawn` (`Shift + Click` để chọn thêm); trên bản đồ toàn quốc: kéo để lia hoặc click để nhảy tới tỉnh/thành |
| `Chuột phải` | Lệnh di chuyển / làm việc tại ô / tấn công zombie (tự bật chiến đấu). Khi chọn riêng Thủ lĩnh, nhận quyền điều khiển bằng chuột; các dân khác tiếp tục tự làm việc. Di chuyển cả nhóm giữ trạng thái Draft của nhóm. |
| `Alt + Click chuột trái` | Soi thông tin ô địa lý OSM (`Tile`, `ChunkKey`, `Entity`, tỉnh/thành & tọa độ GPS) |
| `Space` / `Alt + 1..3` | **Tactical Pause** (vẫn đặt bản vẽ, vẽ vùng & giao việc được khi dừng) / Tốc độ `1x`, `2x`, `3x` (hoặc `1..3` khi nhóm chưa gán) |
| `Ctrl + 1..5` / `1..5` | Gán nhóm đạo quân (`Ctrl + 1..5`), chọn nhóm (`1..5`, nhấn đúp để nhảy camera) |
| `R` hoặc `F` | Bật / tắt chế độ chiến đấu **`Draft`** cho các colonist đang chọn |
| `L` / nút `Leader [L]` / `Auto Work [L]` | Chọn Thủ lĩnh để điều khiển bằng chuột / trả Thủ lĩnh về tự làm việc. WASD luôn lia camera; chuột trái chọn, chuột phải giao lệnh kiểu Đế Chế. |
| `Z` / `Y` / `G` / `N` / `K` | Lệnh chiến thuật (khi không giữ `Ctrl`): `Attack-Move` (`Z`), `Patrol` (`Y`), `Hold Position` (`G`), Đổi thế đứng (`N`), Đổi đội hình (`K`) |
| `Tab` / nút `Tech` | Bật / tắt bảng phân công **`WORK PRIORITIES`** (`1..4` hoặc `-`) / Bảng **Leader Skills & Specialist Tech** |
| `B` / Menu `Architect` | Chọn nhanh xây tường gỗ (`B`) hoặc mở các nhóm `Orders`, `Zones`, `Structure` (gồm `Base Gate`, `Watchtower`), `Furniture` |
| `T` hoặc nút `GPS [T]` | Mở hộp thoại **GPS · Teleport** (nhận tọa độ thập phân, DMS hoặc link Google Maps để dịch chuyển camera & colonist) |
| `H` / `V` / `O` / `M` / `F3` | Đổi chế độ ẩn mái (`AUTO`/`HIDDEN`/`SHOWN`) / Rã xe trên phố (`V`, `Shift+V` Top-Down) / Trinh sát mở đường (`O`, `Ctrl+O` dịch origin) / Dùng Bản đồ Khu vực (`M`, `Shift+M` đổi world) / Lưới chunk (`F3`) |
| `Ctrl + N / K / G / Z` | Phím test nhanh: Tín hiệu SOS có zombie canh (`Ctrl+N`), Zombie Raid (`Ctrl+K`), Sinh nhà (`Ctrl+G`), Gọi thêm zombie (`Ctrl+Z`) |

Kiểm chứng 2026-11-22: `colony_mouse_control_test.gd` PASS trên headless và OpenGL thật; 10 bộ hồi quy liên quan (M4–M7, Leader, Controls, Wood Cycle, Task 3, Schedule, RimWorld/AoE) PASS. Thủ lĩnh nhận lệnh bằng chuột sẽ chờ lệnh tiếp theo; nhu cầu vẫn giảm, `L` trả về tự làm việc và tự đáp ứng nhu cầu. Đổi lệnh khi đang khuân hàng thả hàng tại vị trí hiện tại và giải phóng chỗ giữ trong kho.

---

## 4. Tóm tắt Các Hệ thống Đã Hoàn thành

1. **Thế giới Mở 1:1 & Bản đồ Toàn Châu Á + Việt Nam OSM (Mốc 1 → Mốc 3+)**:
   - Hệ tọa độ số nguyên milimét (`WorldPosition`) + `FloatingOrigin` không lệch vị trí; streaming đa luồng `AsyncChunkStreamer` kèm `Colony Anchor Pinning`.
   - Bản đồ toàn Châu Á (`asia_land.bin` 60 quốc gia/vùng lãnh thổ, hệ chiếu `ASIA_MERCATOR`, random spawn rải khắp lục địa, tự sinh đô thị/cao tốc/nhà ở ngoài Việt Nam) giữ nguyên OSM Việt Nam (`252,845` block vector) và lớp chi tiết UIT; **Multi-LOD Strategic Map** hiển thị biên giới quốc gia, 80+ thành phố Châu Á, 63 tỉnh thành Việt Nam + Hoàng Sa & Trường Sa, nhà ống mặt đường (`vn_rowhouse_` 1..4 tầng), nhà cao tầng `2..5` tầng và xe cộ bỏ lại (`Ô tô`, `Xe máy`).
2. **Điều khiển RTS, Tìm đường A* & Dịch chuyển GPS (Mốc 4)**:
   - Tìm đường `ColonyNavigation` mở rộng toàn lưới chunk đã nạp khi cần, làm mượt đường thẳng không cắt góc tường (`250 mm`), tự mở cửa khi đi qua và chọn phía làm việc có quãng đường thực ngắn nhất.
   - Dịch chuyển GPS offline chuẩn Google Maps (`src/world/core/uit_coordinates.gd`) kèm hiển thị tên tỉnh/thành thời gian thực.
3. **Bản vẽ, Khai thác, Đa nhân vật, Chế tạo & Nhu cầu Sinh tồn (Mốc 5 → Mốc 7+)**:
   - Lưu bền vững `ChunkDelta` v2, tự động chặt cây (`CHOP_TREE`), khuân vác (`HAUL_ITEM` về `Stockpile`), xây dựng (`CONSTRUCT_BLUEPRINT`), phát hiện phòng kín (`EnclosedRoomDetector`) và trồng trọt (`GROWING` zone).
   - Giải cứu người sống sót (`RESCUE_SURVIVOR`), thanh `Colonist Bar` đa nhân vật với 6 bảng màu trang phục, bảng `WORK PRIORITIES` (thêm `Cook` & `Craft`), chu trình Đói/Ngủ/Tinh thần, chu kỳ Ngày/Đêm và phòng thủ căn cứ trước các đợt `ZOMBIE_RAID`.
   - **Nấu ăn & Chế tạo hiện đại (`ProductionBillManager`)**: Click vào `Workbench` để đặt lệnh `Cook Meal`, `Craft Medkit`, `Field Medkit`, `Craft Ammo`, `Craft Bow`, `Cloth Vest`, `Craft Toolkit`, `Craft Backpack` theo chế độ `Maintain X`, `Do X` hoặc `Forever`; khi kho tụt dưới ngưỡng, thợ tự lấy nguyên liệu và chế tạo bù.
   - **Y tế & Cứu thương**: Chấn thương (`injuries`, ví dụ vết thương ở chân làm chậm di chuyển) hồi dần theo ngày; đồng đội tự khiêng người gục về giường (`CARRY_TO_BED`) và bác sĩ mang `medkit` tới điều trị (`TEND_PATIENT`).
   - **Tính cách, Ký ức & Quan hệ (`ColonyPsychology`)**: 5 tính cách (`Optimist`, `Hard Worker`, `Night Owl`, `Compassionate`, `Nervous`), ký ức tâm trạng (`Slept outdoors`, `Ate cooked meal`, `Treated ally`), quan hệ bạn bè và hiển thị lý do thay đổi tâm trạng trên bảng **NEEDS**.
   - **Lịch sinh hoạt & Quy tắc Căn cứ (`ColonySchedule`, `ZoneManager`)**: Lịch 24h (`Work`/`Sleep`/`Recreation`), bộ lọc loại vật phẩm cho từng ô `Stockpile`, khu vực giới hạn và nút **Alert: ON/Off** đưa dân thường vào nhà trú ẩn trong khi đội phòng thủ (`is_defender` / `Draft`) vẫn tác chiến ngoài trời.
   - **Điện, Bảo quản & Nghiên cứu (`PowerResearchManager`)**: Nghiên cứu tại `Workbench` mở khóa `Generator` và `Fridge`; máy phát tiêu thụ gỗ (`REFUEL_GENERATOR`), tủ lạnh giữ thực phẩm tươi, mất điện khiến đồ ăn dần hỏng.
   - **Phe phái & Thám hiểm (`FactionExpeditionManager`)**: Bảng **Factions** cho phép giao thương với 3 nhóm sinh tồn lân cận và cử thành viên đi thám hiểm lấy thuốc/tài nguyên (tạm giảm người phòng thủ ở nhà cho đến khi đội quay về).
   - **Chu trình Khai thác Gỗ, Kho Dự trữ & Tiếp nhận Dân cư (`ColonyWoodCycle`)**:
     - Chặt cây trực tiếp bằng chuột qua hình chiếu isometric (`find_trees_near_screen_pos`), gắn huy hiệu rìu `T` và thanh tiến độ; hiển thị cảnh báo nếu chưa phân công thợ chặt.
     - Ván mới tạo sẵn kho khởi đầu 2×2 (dung lượng 100) gần người sáng lập; chuẩn hóa sức mang NPC (`25 units`) và dung lượng kho (`25 units/ô` cho vùng đất, `50 units` cho hòm `storage_crate`); tự chia nhỏ đống gỗ và đặt chỗ kho trước để chống tràn.
     - Hiển thị vị trí vật phẩm minh bạch (tiêu đề kho chỉ đếm hàng đã nhập kho, bảng Needs hiển thị tải trọng `Vác: [Item] (used/25)`, soi ô hiển thị chi tiết sức chứa/còn trống).
     - Quản lý dân số chặt chẽ: bắt đầu với duy nhất 1 Thủ lĩnh do người chơi đặt tên, người lang thang đến dưới dạng ứng viên chờ người chơi duyệt tiếp nhận qua Colonist Bar, giãn cách sự kiện tự nhiên (cooldown 180s - 240s sim time).
4. **Thủ lĩnh (Player Leader) & Điều khiển Kép (TASK 1)**:
   - Hộp thoại đặt tên Thủ lĩnh khi bắt đầu ván mới (`F5`), viền vàng + vương miện trên Colonist Bar. Mặc định quản lý căn cứ; chuột trái chọn Thủ lĩnh, chuột phải giao lệnh di chuyển/làm việc/tấn công. Thủ lĩnh chờ lệnh tiếp theo, dân khác vẫn tự làm việc; `L` trả Thủ lĩnh về tự động. WASD luôn lia camera.
   - **Command Aura (`8 m`)** tăng tốc làm việc (`×1.25`), giảm cooldown tấn công (`×0.8`), cộng tinh thần (`+8`) và giảm một nửa mất tinh thần khi bị thương; **Renown / Command Cap** giới hạn quân số theo uy tín (`3` mặc định, tối đa `12`) và cơ chế tự bọc lót / ưu tiên cứu Thủ lĩnh khi gục.
5. **Chuyên gia Hiện đại, Trung thành & Công nghệ Chuyên môn (TASK 2)**:
   - 5 ngành nghề chuyên gia (`medic`, `engineer`, `soldier`, `scout`, `botanist_cook`), 3 con đường thu phục (SOS Rescue có zombie canh, Thuyết phục theo `Renown` + vật phẩm, Bắt giữ & cảm hóa Raider).
   - Hệ thống **Loyalty** (`<30%` đình công, `<=10%` bỏ trốn, Thủ lĩnh miễn nhiễm `100%`) cùng **Cây kỹ năng Thủ lĩnh** (`charisma`, `tactician`, `quartermaster`, `field_medic`) & **5 nhánh Công nghệ Chuyên gia** trên bảng **Tech**.
6. **Trang bị Thật & Điều quân Chiến thuật RTS (TASK 3)**:
   - 3 khe `equipment` (`weapon` cận chiến đẩy lùi / cung im lặng / súng dùng `ammo` gây độ ồn thu hút zombie; `armor` giảm sát thương & chấn thương; `utility` balo/đồ nghề/ống nhòm).
   - Điều quân RTS (`Ctrl+1..5`, `Attack-Move`, `Patrol`, `Hold Position`, 3 thế đứng, 3 đội hình không chồng ô) kèm 2 công trình phòng thủ mới **Watchtower** & **Base Gate**.
7. **Kinh tế & Chuỗi Chế tạo Hiện đại (TASK 4)**:
   - Bộ 10 tài nguyên hiện đại (`wood`, `scrap`, `components`, `fuel`, `ammo`, `medkit`, `cloth`, `food`, `meal`, `area_map`) hiển thị trên bảng **COLONY STOCKPILE** 2 cột; gỡ bỏ `smelt_scrap` phi logic và thêm 6 công thức hiện đại trên `Workbench`.
   - Rã xe bỏ lại trên phố (`SALVAGE_VEHICLE`, `[V]` / `Shift + Chuột phải`), lục soát công trình đô thị (`SCAVENGE_BUILDING`), lưu delta bền vững và tiếp `fuel` (`+240s`, dự phòng `wood`) cho `Generator`.
8. **Sương mù Chiến tranh, Mở Map 2 Tầng & Đoàn xe Loot POI OSM (TASK 5)**:
   - `ColonyExploration` phủ lưới sương mù `4m×4m` (`UNEXPLORED` / `EXPLORED` / `VISIBLE`) trên cả Isometric và Top-Down, ẩn zombie ngoài tầm nhìn sống, cộng tầm nhìn theo Scout / Binoculars / Watchtower / xe.
   - Mở map 2 tầng: (1) cử Trinh sát (`[O]`) đi mở đường thực tế; (2) dùng `area_map` (`[M]`) mở rộng `128 m` & ghi nhận POI theo 5 nhóm (`medical`, `market`, `industrial`, `education`, `security`); (3) điều Đoàn xe (`FactionExpeditionManager.start_poi_caravan`) chạy đường bộ tới POI loot hàng về căn cứ.
9. **6 Hạng mục Cải tiến Ưu tiên (AoE Bar, Tối ưu Zoom, Mẫu nhà Prefab, Tường liền mạch, Tạm bỏ xe, Tỷ lệ & Kiến trúc Việt Nam)**:
   - **Thanh Tài nguyên Kiểu Đế Chế (`ColonyHud`)**: Thanh ngang ở cạnh trên màn hình hiển thị biểu tượng & số lượng tài nguyên đã nhập kho (`Stockpile` / `storage_crate`); tài nguyên trên đất hoặc đang vác không tính cho đến khi cất vào kho, và tự động trừ khi xây dựng/chế tạo.
   - **Tối ưu Thu phóng & Lia Camera (`WorldIsoRenderer`)**: Khi `zoom_level < 0.65`, kích hoạt chế độ Overview GPU Cache gộp toàn bộ địa hình, cây, tường, cửa và mái nhà vào `ground_layer` (`obj_pos` rỗng), tăng ngưỡng rebuild khi zoom mượt (`0.40`) và gộp ngang ô sương mù (`draw_fog_of_war_iso`).
   - **Xây dựng bằng Mẫu nhà Có sẵn (`BuildingTemplates`)**: Thay menu Structure bằng 6 mẫu công trình (`Small House 4x4`, `Storage 4x3`, `Workshop 5x4`, `VN House 5x5`, `Watchpost 3x3`, `Gatehouse 5x1`), hỗ trợ xoay `[U]`, xem trước khung/cửa/diện tích/chi phí và tự động đặt toàn bộ blueprint để colonist khuân đồ và thi công.
   - **Tường Liền mạch & Kiến trúc Nhà Việt Nam (`WorldBuildingRenderer`, `ProceduralHouseGenerator`)**: Tường mảnh liền mạch (`0.28m`) tự nối góc theo bitmask 4 hướng, cửa căn khớp mặt tường, mái ngói đỏ / tôn sóng / sân thượng có bồn nước inox, nhà phố `4..6m × 5..7m` cao `1..3` tầng và nâng tỷ lệ nhân vật `ACTOR_SCALE = 0.64`.
   - **Tạm ngừng Xe cộ (`WorldVehicleRenderer.VEHICLES_ENABLED = false`)**: Tắt sinh xe trên đường, tắt lên/lái xe và ẩn lệnh rã xe trên HUD để tập trung vào quản lý căn cứ.
10. **Chặng 1 — Lưu/Tải Toàn ván, Hai Chế độ Điều khiển & Thống nhất Kho (Stage 1)**:
    - **Lưu/Tải Toàn bộ Ván chơi (`ColonySaveManager`)**: Lưu nguyên tử (`user://colony_save.json`), tự lưu định kỳ 120s và xoay vòng bản dự phòng (`user://colony_save.bak.json`, tự phục hồi nếu file chính lỗi); hỗ trợ nút `Save`/`Load`, phím `F5`/`F9` (`Ctrl+S`/`Ctrl+L`) và nút `Continue Saved Game [F9]` ngay tại hộp thoại đầu ván. Bảo toàn đầy đủ NPC, hàng đang vác, thương tích, blueprint, job ticket, bill chế tạo, nghiên cứu, storyteller, fog of war và zombie.
    - **Hai Chế độ Điều khiển Rõ ràng (`L`)**: `Management Mode` (mặc định: WASD lia camera, chuột trái chọn nhóm, chuột phải giao lệnh) và `Direct Control` (`[L]` bật/tắt: WASD điều khiển Thủ lĩnh trực tiếp, camera bám theo, chuột trái ngắm/đánh, `[E]` tương tác mở cửa/nhặt đồ/cứu người/cấp cứu; bàn giao vật phẩm & công việc an toàn khi chuyển chế độ trong khi đồng đội vẫn tự làm việc).
11. **Tối ưu Render Per-Chunk GPU & Minimap Góc Phải Dưới**:
    - **Per-Chunk GPU RID Cache & Triangle-Array Batching (`WorldIsoRenderer`, `WorldBuildingRenderer`)**: Mỗi chunk `64×64` được bake 1 lần thành `ground_rid` + `obj_rid` trong `chunk_render_cache` (không rebake khi zoom/pan); tường, cửa, mái nhà và sương mù gộp vào `canvas_item_add_triangle_array`, giảm draw call trên OpenGL thật (GTX 1650) từ `2,756–2,988` xuống `134–149` và `paused` xuống `~3.2 ms`.
    - **Giới hạn Zoom `[0.50, 2.50]` & Minimap (`ColonyMinimap`)**: Bỏ chế độ thu nhỏ toàn Trái Đất gây lag (`is_strategic_zoom() = false`, `MIN_LOCAL_ZOOM = 0.50`) và thêm bản đồ nhỏ `210×170` ở góc phải dưới (ảnh đệm `96×96`, hiển thị vị trí dân/zombie/POI/khung nhìn, hỗ trợ click/kéo để lia camera nhanh).
12. **Hành trang 100/loại, Spawn Thành phố lớn, Vùng Chặt cây & Thông báo Gia nhập khi Khám phá**:
    - **Hành trang đa tài nguyên (`ColonistPawn.inventory`)**: Mỗi nhân vật lưu tối đa `100` đơn vị cho từng loại tài nguyên (`add_inventory_item` / `remove_inventory_item`), hiển thị dòng `Bag:` trên bảng Needs, lưu trong save game và nhấn `[E]` gần `Stockpile` / `storage_crate` để cất toàn bộ về kho.
    - **Spawn Thành phố lớn (`VietnamReader.spawn_in_major_city`)**: Ván mới tự động sinh trong các đô thị lớn của Việt Nam (TP.HCM, Hà Nội, Đà Nẵng, Hải Phòng, Cần Thơ) gần đường và nhà thật.
    - **Vùng Chặt cây (`ZoneType.FORESTRY` — `Logging Zone`)**: Quét vùng đất màu cam trong menu `Zones [P]`, colonist có ưu tiên `Chop` tự động nhận việc chặt toàn bộ cây trong vùng.
    - **Thông báo Người sống sót xin gia nhập (`draw_join_request_notification`)**: Khi khám phá mở rộng bản đồ (`24` ô mới), xuất hiện thẻ thông báo ở góc phải với 2 nút **`Accept`** / **`Decline`**.
