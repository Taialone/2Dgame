# Hướng dẫn cho AI làm việc trong project

Đọc `docs/AI_INTEGRATION.md` và `docs/TIEN_DO_DU_AN.md` trước khi bắt đầu. Hai file đó ghi các tích hợp,
phiên bản, cấu hình máy hiện tại, kết quả kiểm chứng thực tế Mốc 1–3 và **bản thiết kế chuyển đổi
sang Quản lý Căn cứ kiểu RimWorld (Mốc 4 → Mốc 7)**.

## 1. Định hướng & Kiến trúc cốt lõi

- Đây là project Godot 4.7.2 (`Open World Survival`), theo hướng **Surviving the Aftermath + 1 Nhân vật chính + Các khu người sống sót (Global English base)** trên bản đồ thế giới 1:1 (có gói OSM Việt Nam & kiến trúc nhà theo quốc gia qua `CountryBuildingStyle`):
  - Người chơi điều khiển **1 nhân vật chính (Leader)** làm trung tâm (khám phá, vào nhà 2 lớp `[E]`, tương tác các khu người sống sót khác, dẫn theo đội hộ tống `Follow Me`), đồng thời đưa ra các chỉ đạo cấp cao cho căn cứ (xây nhà mẫu, phá dỡ công trình lấy tài nguyên, cải tạo nhà có sẵn).
  - **NPC tự vận hành theo Nghề (Soft Specialization)**: mỗi nghề (`engineer`, `medic`, `soldier`, `scout`, `botanist_cook`) làm việc chuyên môn ở tốc độ `1.4x`, trong khi các việc phổ thông (chặt cây, phá dỡ công trình, khuân vác) mọi NPC đều có thể làm dự phòng ở tốc độ `0.75x`; `ColonyRoleDirector` tự duy trì ngưỡng kho mà không bắt người chơi giao việc tay liên tục.
  - **Chuẩn ngôn ngữ Global**: Toàn bộ tên nhân vật, tên phe phái, thông báo gameplay và UI trong game dùng **tiếng Anh chuẩn Global** (chỉ giữ tên địa danh địa lý thật khi tra cứu GPS và kiến trúc bản địa theo vùng trong `CountryBuildingStyle`).
- **Giữ nguyên 90% nền tảng kỹ thuật Mốc 1–3**:
  - `WorldPosition` (số nguyên milimét theo vùng) & `FloatingOrigin` (`src/world/core/`).
  - `RegionPackReader`, `ChunkStreamer`, `AsyncChunkStreamer`, `WorldSpawnFinder` (`src/world/streaming/`).
  - `ChunkColliderBuilder`, `ProceduralHouseGenerator`, `WorldZombieManager`, `WorldSimulation` (`src/world/gameplay/`).
  - Atlas Isometric `64×80` (`assets/pixel/tiles/world_iso_atlas.png`), `WorldIsoRenderer` (`src/world/render/world_iso_renderer.gd`), `WorldVehicleRenderer` (`src/world/render/world_vehicle_renderer.gd`), `WorldStrategicMapRenderer` (`src/world/render/world_strategic_map_renderer.gd`) & Auto Roof Cutaway (`scripts/world/world_m3_map.gd`).
- **Khung thư mục Quản lý Căn cứ (`src/colony/` & `scripts/ui/`)**:
  - `src/colony/pawn/colonist_pawn.gd` (`ColonistPawn`), `src/colony/pawn/colony_needs.gd` (`ColonyNeeds`) & `src/colony/pawn/colonist_sim_stepper.gd` (`ColonistSimStepper`): Needs (Đói, Ngủ, Tinh thần, Máu), Kỹ năng, `is_drafted`, `work_priorities`, FSM (`IDLE`, `MOVING`, `WORKING`, `FIGHTING`, `SLEEPING`) và vòng bước hành vi/di chuyển theo frame.
  - `src/colony/jobs/job_ticket.gd` (`JobTicket`), `src/colony/jobs/job_scheduler.gd` (`ColonyJobScheduler`), `src/colony/jobs/colony_job_scanner.gd` (`ColonyJobScanner`), `src/colony/jobs/colony_job_runner.gd` (`ColonyJobRunner`), `src/colony/jobs/colony_role_director.gd` (`ColonyRoleDirector`) & `src/colony/jobs/abstract_colony_sim.gd` (`AbstractColonySim`): Hàng đợi, auto-quota (`Wood/Scrap/Meal/Medkit`), tuần tra `soldier` và mô phỏng 2 tầng khi đi xa `> 160m` hoặc vào `floor_id = 1`.
  - `src/colony/pawn/leader_squad_controller.gd` (`LeaderSquadController`) & `src/colony/building/workplace_manager.gd` (`WorkplaceManager`): Đội hộ tống `Follow Me` (`[Shift+F]` / `[Q]` stance) tự đồng bộ `floor_id`, và slot nhân sự `0/2` trong nhà đã cải tạo (`floor_id = 1`).
  - `src/colony/director/settlement_manager.gd`, `src/world/gameplay/settlement_generator.gd` & `src/colony/ui/settlement_dialog.gd`: Sinh 4 khu người sống sót vật lý thật trên bản đồ (`Red Cross Field Clinic`, `Harvest Exchange`, `Ironworks Salvage`, `Ironjaw Raiders`), cụm tường/nhà/lính gác, thương nhân lưu động, sự kiện cầu cứu và hộp thoại `[E]`.
  - `src/colony/ui/colony_input_controller.gd`, `scripts/ui/colony_hud.gd`, `scripts/ui/commander_bar_hud.gd`, `scripts/ui/start_menu_overlay.gd` & `src/colony/ui/game_i18n.gd`: Menu bắt đầu / Tạm dừng `[Esc]`, cài đặt ngôn ngữ `EN/VI` (`user://game_settings.json`), Field Mode mặc định khi chạy `F5` (không vẽ vùng sáng tầm nhìn trước nhân vật), chuyển mượt sang Commander Overlay `[B]`/`[Tab]` (`Build`, `Furniture`, `Claim / Adapt`, `Demolish Bld`, `People`) không còn nút vi mô `Advanced RTS`; khóa chặt xung đột điều khiển Người chơi ↔ NPC (`is_modal_ui_open`, `commander_mode` không nhận lệnh chuột phải RTS, `toggle_escort` / `assign_worker` loại trừ lẫn nhau).
  - `src/colony/combat/colony_combat_resolver.gd` (`ColonyCombatResolver`): Tách riêng xử lý bắn tầm xa/cận chiến LOS, cover bao cát `sandbag`, dẫm bẫy chông `spike_trap` và phá cửa/tường của Zombie.
  - `src/colony/building/blueprint_manager.gd` (`BlueprintManager`): Đặt Ghost Blueprint trên lưới tile Isometric `1m×1m`, trừ nguyên liệu và chuyển thành tile/công trình thật trong `WorldSimulation`.
  - `src/colony/building/zone_manager.gd` (`ZoneManager`): Quản lý `STOCKPILE`, `GROWING`, `HOME` zone và danh sách chunk neo giữ (`get_anchored_chunk_keys()`).
  - `src/colony/director/apocalypse_storyteller.gd` (`ApocalypseStoryteller`): Sự kiện ngẫu nhiên, cứu người sống sót và đợt càn quét Zombie (`ZOMBIE_RAID`) theo `survival_days` & `colony_wealth`.
  - `src/colony/ui/colony_input_controller.gd` (`ColonyInputController`) & `scripts/ui/colony_hud.gd` (`ColonyHud`): Xử lý input RTS Camera/Selection/Orders/Menu chuột phải, Thanh Colonist Bar cạnh trên, Kho dự trữ chung góc trái (Colony Resource Ledger), bảng Work Priorities, bảng Needs và menu Architect góc dưới.

## 2. Lộ trình triển khai 4 chặng (Mốc 4 → Mốc 7)

1. **Mốc 4 · Tách Camera RTS, Colonist Pawn đầu tiên & Tìm đường `AStarGrid2D`** (`tests/world_m4_test.gd`):
   - Tách `WASD` / phím mũi tên / Middle Mouse Drag sang điều khiển `camera_focus_world_pos` (`WorldPosition`) độc lập.
   - Bổ sung **Colony Anchor Pinning** trong `AsyncChunkStreamer` (luôn nạp các chunk thuộc Home Zone hoặc có `ColonistPawn` đang đứng song song với các chunk quanh camera).
   - Biến nhân vật hiện tại thành `ColonistPawn` đầu tiên hiển thị trên `ColonyHud` (Colonist Bar).
   - Chuột trái quét chọn (Selection Box) Pawn / xem thông tin (`Alt + Left Click` giữ tính năng soi tile OSM); chuột phải ra lệnh di chuyển/tấn công khi `Draft` (`R`/`F`) hoặc mở menu ưu tiên việc khi bình thường.
   - Phím `Space` đổi sang **Tactical Pause** (vẫn đặt bản vẽ, vẽ zone và giao việc được khi Pause); phím `1`/`2`/`3` chỉnh `sim_time_scale` (`1x`/`2x`/`3x`).
   - Tích hợp `AStarGrid2D` đọc walkability từ `ChunkData + ChunkDelta` để Pawn tự tìm đường vòng qua tường và mở cửa bước vào phòng UIT.
2. **Mốc 5 · Hệ thống Bản vẽ (Blueprints), Khai thác & Tự động Xây dựng** (`tests/world_m5_test.gd`):
   - Mở rộng `ChunkDelta` trong `WorldSimulation`: `tile_overrides` (chặt cây, phá tường, xây tường/sàn/cửa mới), `placed_structures` (giường, bàn chế tạo, hòm kho, bao cát, bẫy chông, đèn) và `ground_items` (Gỗ, Sắt vụn, Thức ăn, Vũ khí).
   - Thêm `rebuild_chunk_collider_and_nav(chunk_key)` trong `ChunkColliderBuilder` và bộ phát hiện **Phòng kín (Enclosed Room Detector - Flood Fill)** để tự sinh mái che + Auto Roof Cutaway cho phòng người chơi tự xây.
   - Menu Architect quét chặt cây/phá dỡ, vẽ `Stockpile Zone` để Pawn tự khuân đồ (`HAUL_ITEM`) và đặt `Blueprint` để Pawn tự mang nguyên liệu ra xây (`CONSTRUCT_BLUEPRINT`).
3. **Mốc 6 · Xác nhập thêm người sống sót & Bảng phân công việc (Work Tab)** (`tests/world_m6_test.gd`):
   - Mở rộng `ProceduralHouseGenerator` và `ApocalypseStoryteller` để sinh **Survivor Encounters** (người sống sót kẹt trong nhà tự sinh hoặc tòa nhà OSM chờ giải cứu/gia nhập).
   - Tách biến thể màu trang phục/mũ/tóc cho sprite `64×88`, thêm avatar vào Colonist Bar (1 → N người) và bật bảng **Work Priorities** (`1..4`).
4. **Mốc 7 · Nhu cầu sinh tồn (Needs), Phòng thủ căn cứ & Đợt càn quét (Zombie Raids)** (`tests/world_m7_test.gd`):
   - Kích hoạt Needs (Đói, Ngủ, Tinh thần, Vết thương): Pawn tự tìm thức ăn trong kho và về giường ngủ ban đêm.
   - Nâng cấp `WorldZombieManager` săn đuổi danh sách `colonists` gần nhất hoặc đập phá cửa/tường cản đường, kết hợp `ApocalypseStoryteller` sinh các đợt tấn công (`Raid / Horde Director`) và chế độ `Draft` chiến đấu sau bao cát/tường rào.

## 3. Quy tắc bất biến khi lập trình & kiểm thử

- **Nguyên tắc tọa độ**: Giữ nguyên tọa độ số nguyên milimét (`WorldPosition`) hoặc tọa độ ô nguyên (`Vector2i`) cho mọi `ColonistPawn`, `Blueprint`, `Zone` và `GroundItem` để không lệch vị trí khi `FloatingOrigin` dịch chuyển.
- Main scene (`F5` / `run/main_scene`): `scenes/world_m3_map.tscn` dùng `scripts/world/world_m3_map.gd`.
- F5 dùng `VietnamReader` (Toàn cầu 1:1 với `global_land.bin` + `OsmOnDemandStreamer`) và chọn điểm xuất hiện mới trên đất có thể đi. Giữ nguyên fixture M1. Kiểm tra vùng phủ, spawn và OSM on-demand bằng `tests/world_vietnam_test.gd` và `tests/world_global_osm_test.gd`.
- Cảnh kiểm thử kiến trúc M1/M2: `scenes/world_m1_debug.tscn` (`scripts/world/world_m1_debug.gd`).
  Các helper độc lập có sẵn: `scripts/atmosphere.gd` (không dùng `TIME` toàn cục), `scripts/survival_audio.gd`.
- Chạy bộ kiểm thử thế giới:
  - `Godot --headless --path . --script tests/world_m1_test.gd`
  - `Godot --headless --path . --script tests/world_m2_test.gd`
  - `Godot --headless --path . --script tests/world_m3_test.gd`
  - (Và `tests/world_m4_test.gd` .. `tests/world_m7_test.gd` tương ứng khi hoàn thành từng mốc mới).
- Kiểm chứng hình ảnh qua `tools/capture_m3_preview.gd` bằng renderer OpenGL thật; headless không chứng minh ảnh render đúng.
- Khi có MCP, liệt kê session, xác nhận đúng project rồi đọc `editor_state` trước khi thao tác.
- Bộ 22 Godot skills có sẵn cho Codex và OpenCode ở cấp người dùng; đọc skill phù hợp trước khi làm hệ thống lớn.
- Không sửa mã vendor `addons/godot_ai/` để triển khai gameplay.
- Không ghi API key, bearer token hoặc capability record vào tài liệu/source control.
- Không tuyên bố một mốc hoặc hệ thống đã hoàn thành khi chưa có mã thực thi và vượt qua bộ test tương ứng.
- Cập nhật `docs/AI_INTEGRATION.md` và `docs/TIEN_DO_DU_AN.md` khi hoàn thành từng mốc hoặc thay đổi cấu hình.
- **Quy tắc kích thước file & tách module**: Giữ mỗi file `.gd` gọn quanh **≤ 500 dòng**. Khi thêm tính năng hoặc hệ thống mới, **ưu tiên tạo file/module mới** (đặt đúng thư mục `src/` hoặc `scripts/` theo chức năng và ủy quyền từ lớp điều phối) thay vì nhồi thêm code vào các file hiện có để tránh loạn code và giúp AI dễ đọc/quản lý.
