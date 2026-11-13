# Tích hợp AI & Môi trường Kiểm chứng (Godot 4.7.2)

Cập nhật: 2026-11-13 (Asia/Saigon).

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
  - `ProductionBillManager` (`production_bill_manager.gd`): Công thức chế tạo trên `workbench` (`cook_meal`, `craft_medkit`, `smelt_scrap`) với 3 chế độ lệnh (`Do X`, `Maintain`, `Forever`), tự động lấy nguyên liệu khi kho thiếu so với ngưỡng (ví dụ duy trì 10 suất `meal`), ưu tiên ăn `meal` (+50 Đói, +12 Tinh thần) trong `ColonyNeeds` và bảng **Workbench Bills** trên `ColonyHud`.
  - **Y tế & Cứu thương**: Chấn thương chân/thân (`injuries` làm chậm tốc độ di chuyển/khuân vác và hồi theo ngày), đồng đội tự khiêng người gục về giường (`CARRY_TO_BED`), bác sĩ lấy `medkit` điều trị (`TEND_PATIENT`), hồi máu và đánh thức người gục.
  - `ColonyPsychology` (`colony_psychology.gd`): Tính cách (`Optimist`, `Hard Worker`, `Night Owl`, `Compassionate`, `Nervous`), ký ức tâm trạng (`Slept outdoors`, `Ate cooked meal`, `Treated ally`), quan hệ giữa các thành viên (`Friend / Close Friend`) và giải thích lý do vui/buồn ngay trên bảng **NEEDS**.
  - `ColonySchedule` (`colony_schedule.gd`): Lịch 24 giờ (`WORK`, `SLEEP`, `RECREATION`), vùng giới hạn (`UNRESTRICTED`, `HOME_ONLY`, `INDOORS_ONLY`), bộ lọc vật phẩm từng ô `Stockpile` (`ZoneManager.set_stockpile_filter`) và chế độ báo động **Alert: ON** giữ dân thường trú ẩn trong nhà trong khi đội phòng thủ (`is_defender` / `Draft`) vẫn hoạt động ngoài trời.
  - `PowerResearchManager` (`power_research_manager.gd`): Nghiên cứu tại `Workbench` (`RESEARCH`) mở khóa `Generator` và `Fridge`, máy phát chạy nhiên liệu gỗ (`REFUEL_GENERATOR`), tủ lạnh bảo quản thực phẩm chống hỏng và cảnh báo mất điện khi hết nhiên liệu.
  - `FactionExpeditionManager` (`faction_expedition_manager.gd`): 3 phe phái lân cận (`Trạm Y Tế Thủ Đức`, `Chợ Nông Sản ĐHQG`, `Xưởng Cơ Khí`), giao thương đổi vật phẩm và cử đội thám hiểm (`medical_run`, `supply_scavenge`, `trade_caravan`) làm giảm tạm thời lực lượng phòng thủ căn cứ cho đến khi trở về.

### 3.3. Bộ Test Tự động (Headless CLI — Tất cả đạt `exit code 0`)

Chạy bằng `Godot_v4.7.2-stable_win64_console.exe --headless --path . --script <test_path>`:
1. `tests/world_m1_test.gd` — `WorldPosition`, `FloatingOrigin`, va chạm & lưu delta `128×128 m`.
2. `tests/world_m2_test.gd` — Kiểm tra `global_land.bin`, `global_metadata.json` & mở cửa/va chạm trên fixture M2.
3. `tests/world_m3_test.gd` — Atlas Isometric, greedy collider, async streaming & Auto Roof Cutaway.
4. `tests/world_m4_test.gd` — Camera RTS, ghim chunk, AStar qua cửa & dịch chuyển GPS Admin.
5. `tests/world_m5_test.gd` — `ChunkDelta` v2, Architect UI, chặt cây/khuân vác/xây phòng kín & cập nhật mái/collider.
6. `tests/world_m6_test.gd` — Biến thể sprite, giải cứu Survivor, thanh Colonist Bar đa nhân vật & bảng Work Priorities.
7. `tests/world_m7_test.gd` — Needs (ăn/ngủ), trồng trọt, Zombie Raid, bẫy chông, phá tường & phòng thủ Draft.
8. `tests/world_vietnam_test.gd` — 80 điểm spawn toàn cầu, GPS Google Maps, zoom bản đồ chiến lược, nhà phố `vn_rowhouse_` & xe cộ.
9. `tests/world_global_osm_test.gd` — Gói `global_land.bin`, hệ chiếu `GLOBAL_MERCATOR`, parse/cache/rasterize OSM theo yêu cầu (`OsmOnDemandStreamer`) & xác nhận đã gỡ bỏ gói UIT.
9. `tests/colony_controls_test.gd` — Ưu tiên việc, chọn nguyên liệu có đường tới, tránh kẹt công trình, hủy hoàn gỗ, kéo vẽ tường/sàn & tránh góc tường.
10. `tests/colony_navigation_test.gd` — Tối ưu đường đi ngắn nhất, làm mượt tuyến thẳng, chọn phía làm việc & DDA ghim chunk.
11. `tests/colony_crafting_test.gd` — Nấu ăn & chế tạo lặp (`Maintain 10 meals`, nấu bù khi còn 9, `Do X` medkit, dinh dưỡng `meal` & serialize bill).
12. `tests/colony_medical_test.gd` — Khiêng người gục về giường (`CARRY_TO_BED`), bác sĩ dùng `medkit` điều trị (`TEND_PATIENT`), làm chậm do vết thương ở chân & hồi phục theo ngày.
13. `tests/colony_psychology_test.gd` — Tính cách, quan hệ xã hội, ký ức tâm trạng (`Slept outdoors`, `Friend injured`) & serialize.
14. `tests/colony_schedule_test.gd` — Bộ lọc từng kho `Stockpile`, lịch 24h (`SLEEP`/`RECREATION`), chế độ báo động giữ dân thường trong nhà & đội phòng thủ.
15. `tests/colony_power_test.gd` — Nghiên cứu mở khóa thiết bị, lưới điện `Generator`/`Fridge`, hỏng thực phẩm khi mất điện & tiếp nhiên liệu gỗ.
16. `tests/colony_factions_test.gd` — Phe phái lân cận, giao thương, cử đội thám hiểm giảm quân số phòng thủ & nhận chiến lợi phẩm khi trở về.
17. `tests/colony_wood_cycle_test.gd` — Chu trình Chặt cây UI → Gỗ rơi → Khuân vác tải trọng 25 → Kho khởi đầu 100 & Hòm chứa 50 → Duyệt người lang thang & cooldown Storyteller.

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
  - Ván mới bắt đầu với duy nhất 1 thành viên sáng lập (`Alex`).
  - Phân tách rõ ràng giữa "Xuất hiện trên bản đồ" và "Gia nhập căn cứ": Người lang thang (`Wanderer`) đến với vai trò ứng viên (`pending_wanderers`), hiện nút `+ [Tên] [Gia nhập]` trên Colonist Bar và hỗ trợ click chuột để người chơi chủ động tiếp nhận.
  - Giãn cách sự kiện tăng dân số: `FIRST_EVENT_DELAY_SEC = 180s`, `EVENT_INTERVAL_SEC = 240s` trong thời gian mô phỏng (tương đương chuẩn 1x lẫn 3x).
