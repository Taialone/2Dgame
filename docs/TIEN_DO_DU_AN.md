# Tiến độ Dự án & Kiến trúc Hệ thống — Open World Survival (Godot 4.7.2)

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
│   │   │   └── colony_combat_resolver.gd    # Bắn tầm xa LOS, cận chiến, cover sandbag, bẫy chông, phá tường
│   │   ├── director/
│   │   │   ├── apocalypse_storyteller.gd    # Chu kỳ Ngày/Đêm, sự kiện SOS, Wanderer & đợt Zombie Raid
│   │   │   └── faction_expedition_manager.gd# Phe phái lân cận, giao thương & cử đội thám hiểm rời căn cứ
│   │   ├── jobs/
│   │   │   ├── job_ticket.gd                # Đơn vị công việc & đặt chỗ (reservation)
│   │   │   ├── job_scheduler.gd             # Hàng đợi & phân việc theo Work Priorities + khoảng cách
│   │   │   ├── colony_job_scanner.gd        # Quét chặt cây, phá dỡ, khuân vác, cứu người, trồng/thu hoạch & bill
│   │   │   ├── colony_job_runner.gd         # Thực thi tiến độ công việc tự động của Colonist
│   │   │   └── production_bill_manager.gd   # Công thức nấu ăn/chế tạo & lệnh sản xuất lặp (Do X / Maintain / Forever)
│   │   ├── pawn/
│   │   │   ├── colonist_pawn.gd             # Dữ liệu Colonist (Needs, Skills, Injuries, Traits, FSM, Work Priorities)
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
├── tests/                           # 17 bộ kiểm thử tự động (m1..m7, vietnam, controls, navigation, crafting, medical, psychology, schedule, power, factions, wood_cycle)
└── tools/                           # Công cụ biên dịch GIS, sinh pixel/atlas/audio & chụp preview OpenGL
```

---

## 3. Bảng Điều khiển Hiện hành (`scenes/world_m3_map.tscn`)

| Thao tác / Phím | Chức năng |
|---|---|
| `WASD` / Phím mũi tên / Kéo chuột giữa | Di chuyển Camera RTS độc lập (`Shift` để lia nhanh) |
| `Cuộn chuột (Mouse Wheel)` | Phóng to / thu nhỏ mượt theo con trỏ: từ phố Isometric (`2.5 .. 0.35`) ra **Bản đồ Chiến lược Toàn Châu Á** (`0.35 .. 0.000003`) |
| `Chuột trái (Click / Kéo khung)` | Quét chọn 1 hoặc nhiều `ColonistPawn` (`Shift + Click` để chọn thêm); trên bản đồ toàn quốc: kéo để lia hoặc click để nhảy tới tỉnh/thành |
| `Chuột phải` | Lệnh di chuyển nhóm / tấn công mục tiêu (khi `Draft`), mở menu ưu tiên việc tại ô, hoặc thoát công cụ đang chọn |
| `Alt + Click chuột trái` | Soi thông tin ô địa lý OSM (`Tile`, `ChunkKey`, `Entity`, tỉnh/thành & tọa độ GPS) |
| `Space` / `1` / `2` / `3` | **Tactical Pause** (vẫn đặt bản vẽ, vẽ vùng & giao việc được khi dừng) / Tốc độ `1x`, `2x`, `3x` |
| `R` hoặc `F` | Bật / tắt chế độ chiến đấu **`Draft`** cho các colonist đang chọn |
| `Tab` | Bật / tắt bảng phân công **`WORK PRIORITIES`** (`1..4` hoặc tắt `-`) |
| `B` / Menu `Architect` | Chọn nhanh xây tường gỗ (`B`) hoặc mở các nhóm `Orders`, `Zones`, `Structure`, `Furniture` |
| `T` hoặc nút `GPS [T]` | Mở hộp thoại **GPS · Teleport** (nhận tọa độ thập phân, DMS hoặc link Google Maps để dịch chuyển camera & colonist) |
| `H` / `M` / `V` / `F3` | Đổi chế độ ẩn mái (`AUTO`/`HIDDEN`/`SHOWN`) / Đổi bản đồ Việt Nam ↔ Fixture / Isometric ↔ Top-Down / Ẩn hiện lưới chunk |
| `N` / `K` / `G` / `Z` | Phím test nhanh: Tín hiệu cầu cứu SOS (`N`), Đợt tấn công Zombie Raid (`K`), Sinh nhà (`G`), Gọi thêm zombie (`Z`) |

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
   - **Nấu ăn & Chế tạo lặp (`ProductionBillManager`)**: Click vào `Workbench` để đặt lệnh `Cook Meal`, `Craft Medkit`, `Smelt Scrap` theo chế độ `Maintain X`, `Do X` hoặc `Forever`; khi kho tụt dưới ngưỡng, đầu bếp tự lấy nguyên liệu và chế tạo bù.
   - **Y tế & Cứu thương**: Chấn thương (`injuries`, ví dụ vết thương ở chân làm chậm di chuyển) hồi dần theo ngày; đồng đội tự khiêng người gục về giường (`CARRY_TO_BED`) và bác sĩ mang `medkit` tới điều trị (`TEND_PATIENT`).
   - **Tính cách, Ký ức & Quan hệ (`ColonyPsychology`)**: 5 tính cách (`Optimist`, `Hard Worker`, `Night Owl`, `Compassionate`, `Nervous`), ký ức tâm trạng (`Slept outdoors`, `Ate cooked meal`, `Treated ally`), quan hệ bạn bè và hiển thị lý do thay đổi tâm trạng trên bảng **NEEDS**.
   - **Lịch sinh hoạt & Quy tắc Căn cứ (`ColonySchedule`, `ZoneManager`)**: Lịch 24h (`Work`/`Sleep`/`Recreation`), bộ lọc loại vật phẩm cho từng ô `Stockpile`, khu vực giới hạn và nút **Alert: ON/Off** đưa dân thường vào nhà trú ẩn trong khi đội phòng thủ (`is_defender` / `Draft`) vẫn tác chiến ngoài trời.
   - **Điện, Bảo quản & Nghiên cứu (`PowerResearchManager`)**: Nghiên cứu tại `Workbench` mở khóa `Generator` và `Fridge`; máy phát tiêu thụ gỗ (`REFUEL_GENERATOR`), tủ lạnh giữ thực phẩm tươi, mất điện khiến đồ ăn dần hỏng.
   - **Phe phái & Thám hiểm (`FactionExpeditionManager`)**: Bảng **Factions** cho phép giao thương với 3 nhóm sinh tồn lân cận và cử thành viên đi thám hiểm lấy thuốc/tài nguyên (tạm giảm người phòng thủ ở nhà cho đến khi đội quay về).
   - **Chu trình Khai thác Gỗ, Kho Dự trữ & Tiếp nhận Dân cư (`ColonyWoodCycle`)**:
     - Chặt cây trực tiếp bằng chuột qua hình chiếu isometric (`find_trees_near_screen_pos`), gắn huy hiệu rìu `T` và thanh tiến độ; hiển thị cảnh báo nếu chưa phân công thợ chặt.
     - Ván mới tạo sẵn kho khởi đầu 2×2 (dung lượng 100) gần người sáng lập; chuẩn hóa sức mang NPC (`25 units`) và dung lượng kho (`25 units/ô` cho vùng đất, `50 units` cho hòm `storage_crate`); tự chia nhỏ đống gỗ và đặt chỗ kho trước để chống tràn.
     - Hiển thị vị trí vật phẩm minh bạch (tiêu đề kho chỉ đếm hàng đã nhập kho, bảng Needs hiển thị tải trọng `Vác: [Item] (used/25)`, soi ô hiển thị chi tiết sức chứa/còn trống).
     - Quản lý dân số chặt chẽ: bắt đầu với duy nhất 1 người (`Alex`), người lang thang đến dưới dạng ứng viên chờ người chơi duyệt tiếp nhận qua Colonist Bar, giãn cách sự kiện tự nhiên (cooldown 180s - 240s sim time).
