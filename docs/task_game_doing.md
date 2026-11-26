# `task_game_doing` — Danh Sách Task & Kế Hoạch Phát Triển Game

> Tài liệu này **tách biệt hoàn toàn khỏi lộ trình Mốc 1–7 ban đầu** ([TIEN_DO_DU_AN.md](TIEN_DO_DU_AN.md) là mốc nền tảng đã chốt).
>
> **Quy ước đánh dấu đầu dòng cho mọi task:**
> - `[TODO]` — Chưa bắt đầu
> - `[DOING]` — Đang thực hiện
> - `[PASS]` — Đã hoàn thành & kiểm chứng (**tự động bỏ qua khi duyệt task tiếp theo**)

---

## Mục lục Task Nhanh

- `[PASS] TASK 0` · **Nền móng Thế giới**: Giữ nguyên Đường xá & Gen Công trình theo Khối Tương Đồng (Grid-Aligned Building Massing) — *(Hoàn thành cùng fix lỗi Cyclic Reference GDScript; đã test `world_global_osm_test.gd`, `world_m3_test.gd`, `world_vietnam_test.gd`)*
- `[PASS] TASK 1` · **Chặng A**: Thủ lĩnh (`is_leader`, tên tự chọn, Điều khiển kép, Command Aura, Renown & Bảo vệ Thủ lĩnh) — *(Đã test `colony_leader_test.gd` + hồi quy toàn bộ bộ test)*
- `[PASS] TASK 2` · **Chặng B**: Thu nhận Nhân vật phụ theo Ngành nghề Hiện đại, SOS Rescue, Thuyết phục, Loyalty & Công nghệ theo Chuyên gia — *(Đã test `colony_task2_test.gd` + hồi quy)*
- `[PASS] TASK 3` · **Chặng C**: Trang bị Thật (`weapon`, `armor`, `utility`), Đạn dược/Độ ồn & Điều quân RTS (`Ctrl + 1..5`, Thế đứng, Chòi canh, Cổng) — *(Đã test `colony_task3_test.gd` + hồi quy)*
- `[PASS] TASK 4` · **Chặng D**: Kinh tế & Chuỗi Chế tạo Hiện đại (10 tài nguyên, bỏ `smelt_scrap`, rã xe lấy `scrap`/`components`/`fuel`, lục soát công trình & máy phát ưu tiên `fuel`) — *(Đã test `colony_task4_test.gd` + hồi quy)*
- `[PASS] TASK 5` · **Chặng E**: Sương mù Chiến tranh (Fog of War), Cử Trinh sát mở đường, Nhặt Bản đồ Vùng & Đoàn xe Loot tòa nhà OSM 1:1 — *(Đã test `colony_task5_test.gd` + hồi quy toàn bộ 24 bộ test)*

---

## Danh Sách Task Chi Tiết

### `[PASS] TASK 0` · Nền móng Thế giới: Giữ nguyên Đường xá & Gen Công trình theo Khối Tương Đồng
**Bối cảnh & Mục tiêu:**
Hiện tại nền bản đồ đã có khung Châu Á và kết nối dữ liệu thực tế (`vietnam_world_reader.gd`, `osm_on_demand_streamer.gd`), sau này mở rộng ra Toàn Trái Đất (`global_land.bin`). Tuy nhiên, việc rasterize đa giác công trình OSM nghiêng/éo trực tiếp lên lưới `1m×1m` gây tường răng cưa (staircase), đặt cửa chéo bị kẹt và cắt vỡ công trình qua biên chunk. Vì đây là **nền móng của game**, cần chuyển sang kiến trúc **"Giữ nguyên Đường xá — Quy chuẩn Khối Công trình Tương đồng"**:

1. **Giữ nguyên 100% Đường xá, Cầu & Sông hồ thực tế (`ROAD`, `BRIDGE`, `WATER`)**:
   - Mạng lưới giao thông OSM (`motorway`, `primary`, `secondary`, `residential`, hẻm, cầu qua sông) giữ nguyên hình học thực tế để làm trục di chuyển cho nhân vật, đoàn xe và định hướng bản đồ.
   - Áp dụng **lớp đệm vỉa hè `1m` (Sidewalk Buffer)**: Tường và công trình tự động lùi khỏi mặt đường ít nhất 1 ô `GRASS`/`FLOOR`, đảm bảo không bao giờ tường nhà đè lên đường hoặc bít ngõ.
2. **Thuật toán "Khối Tương Đồng Chuẩn Hóa Lưới" (Coarse Grid Massing `4m×4m` / `6m×6m` + Bounding Box Approximation)**:
   - **Công trình nhỏ (`< 150 m²` — nhà dân, nhà ống, ki-ốt)**: Quy về khối chữ nhật chuẩn cùng tâm và diện tích tương đương, dóng thẳng cạnh theo trục lưới Isometric `1m×1m` và trừ lùi `1m` khỏi mép đường.
   - **Công trình lớn / phức tạp (`≥ 150 m²` — Trường học, Bệnh viện, Chung cư, Nhà máy hình chữ L, U, T, nhiều cánh)**: Voxel hóa đa giác OSM lên lưới thô **`4m×4m`** (hoặc `6m×6m`), hợp nhất các ô đặc thành **tổ hợp các khối chữ nhật vuông vức đồng dạng với hình dáng thật ngoài đời**.
   - **Lợi ích cốt lõi**: 100% tường thẳng hàng không răng cưa, va chạm (`ChunkColliderBuilder`) sạch gọn, tìm đường A* không bị kẹt góc chéo và mái nhà (`Auto Roof Cutaway`) phủ kín liền mạch từng khối.
3. **Mặt tiền hướng Đường & Nội thất Tự động**:
   - Tự động quét cạnh tiếp giáp gần tile `ROAD` nhất để mở **Cửa chính (Main Door)** luôn thông thoáng ra vỉa hè (thay cho kiểu lấy cạnh trên cùng `y == min_y` hiện tại).
   - Các khối nhà lớn tự động chia vách ngăn phòng nội thất (BSP/Subdivision) có hành lang nối thông giữa các phòng.
   - Lưu giữ tag OSM (`amenity`, `shop`, `building`, `name`) vào metadata công trình để phục vụ phân loại POI & loot ở Task 5.
4. **Tính sẵn sàng Toàn Trái Đất**:
   - Đảm bảo pipeline sinh công trình dùng chung cho cả dữ liệu OSM vector (`vietnam_world_reader.gd`, `osm_on_demand_streamer.gd`) lẫn vùng procedural (`procedural_house_generator.gd`), sẵn sàng mở rộng từ Châu Á ra Toàn Trái Đất (`global_land.bin`) ở giai đoạn sau.

- **Module liên quan**: `src/world/streaming/osm_on_demand_streamer.gd`, `src/world/streaming/vietnam_world_reader.gd`, `src/world/gameplay/procedural_house_generator.gd`, `src/world/gameplay/chunk_collider_builder.gd`, `src/world/render/world_iso_renderer.gd`.

---

### `[PASS] TASK 1` · Chặng A: Nhân vật Chính (Thủ lĩnh / Player Leader) & Điều khiển Kép
Thay đổi vai trò từ một `ColonistPawn` mặc định mang tên cứng `"Alex"` thành **Avatar đại diện cho người chơi**:
- **Tự đặt tên & Danh tính khởi đầu**: Hộp thoại nhập tên Thủ lĩnh khi bắt đầu ván mới (thay cho tên cứng `"Alex"` trong `colonist_pawn.gd`), hiển thị nổi bật với biểu tượng vương miện/viền vàng trên `Colonist Bar`.
- **Thuộc tính `is_leader` & Chế độ Điều khiển Kép (Direct Control + RTS)**:
  - Chuyển đổi linh hoạt giữa **Commander Mode** (điều khiển trực tiếp Thủ lĩnh chạy/nhắm bắn/tương tác chủ động) và **RTS vĩ mô** (giao việc tự động khi đang quản lý căn cứ).
- **Hào quang Thủ lĩnh (Command Aura)**:
  - Các nhân vật phụ đứng trong bán kính chỉ huy quanh Thủ lĩnh được tăng tốc độ làm việc/chiến đấu, giảm hoảng loạn và giữ vững tinh thần khi giao tranh.
- **Điểm Uy tín (Renown) & Giới hạn Thu quân (Command Cap)**:
  - Cây kỹ năng Thủ lĩnh và điểm Uy tín quyết định số lượng nhân vật phụ tối đa có thể chiêu mộ & điều hành cùng lúc.
- **Cơ chế Bảo vệ Thủ lĩnh**:
  - Khi Thủ lĩnh bị thương nặng hoặc gục (`downed`), nhân vật phụ ở gần tự động ưu tiên bọc lót và khiêng Thủ lĩnh về giường cứu chữa trước tiên.

- **Đã triển khai**:
  - `src/colony/pawn/colony_leadership.gd`, hộp thoại đặt tên Thủ lĩnh khi vào game (`F5`) & viền vàng/vương miện trên Colonist Bar.
  - Điều khiển kép `L` / nút `Commander [L]` (WASD di chuyển trực tiếp Thủ lĩnh, click chuột trái vào zombie để nhắm bắn tầm xa/cận chiến, tự thoát về RTS khi Thủ lĩnh gục).
  - Command Aura bán kính `8 m` (làm việc `×1.25`, cooldown tấn công `×0.8`, tinh thần `+8`, giảm một nửa tụt tinh thần khi trúng đòn).
  - Hệ thống `Renown` & `Command Cap` (mặc định tối đa `3` đàn em, `+1` mỗi `25` Renown tới tối đa `12`; nguồn Renown: `+10` giải cứu survivor, `+5`/ngày sinh tồn, `+1` hoặc `+2` khi hạ zombie).
  - Bảo vệ Thủ lĩnh khi gục (đồng đội gần `12 m` tự bắn bọc lót tầm `7.5 m`, đồng đội trong `30 m` ngắt việc khác để ưu tiên `CARRY_TO_BED` / `TEND_PATIENT` cho Thủ lĩnh bất kể `doctor` = 0).
- **Chưa làm / chuyển tiếp**: Cây kỹ năng Thủ lĩnh chuyển sang **TASK 2** (gắn cùng cây công nghệ chuyên gia).

- **Module liên quan**: `src/colony/pawn/colony_leadership.gd`, `src/colony/pawn/colonist_pawn.gd`, `src/colony/pawn/colonist_sim_stepper.gd`, `src/colony/ui/colony_input_controller.gd`, `scripts/ui/colony_hud.gd`.

---

### `[PASS] TASK 2` · Chặng B: Thu nhận Nhân vật phụ theo Ngành nghề Hiện đại & Công nghệ theo Chuyên gia
Loại bỏ cơ chế bấm nút `[Gia nhập]` tức thì; biến mỗi thành viên mới thành một chuyên gia có giá trị chiến lược:
- **Gắn Ngành nghề Hiện đại cho từng NPC phụ**: *Bác sĩ (Medic)*, *Kỹ sư Cơ khí/Điện (Engineer)*, *Quân nhân/Xạ thủ (Soldier)*, *Trinh sát (Scout)*, *Đầu bếp/Nông học (Botanist/Cook)*.
- **3 Con đường Thu nhận**:
  1. **Giải cứu thực địa (SOS Rescue)**: Tiếp cận khu vực phát tín hiệu cầu cứu, dọn zombie vây quanh, băng bó tại chỗ và hộ tống về căn cứ.
  2. **Thuyết phục theo Điều kiện (Conditional Recruit)**: Người lang thang hoặc nhóm nhỏ yêu cầu điều kiện cụ thể (đủ điểm Uy tín Thủ lĩnh, trao đổi `meal`, `medkit` hoặc cam kết bảo vệ).
  3. **Tù binh / Cảm hóa (Mở rộng)**: Bắt giữ kẻ thù (Raider) bị đánh gục và thuyết phục gia nhập dần theo thời gian.
- **Độ Trung thành (`loyalty`)**: Duy trì bằng thức ăn, chỗ ở, an toàn và uy tín Thủ lĩnh. `loyalty` tụt quá thấp dẫn đến đình công hoặc bỏ trốn (riêng Thủ lĩnh không bao giờ phản bội).
- **Cây Công nghệ Hiện đại theo Chuyên gia (Thay cho "Lên Đời" kiểu Đế Chế)**:
  - Không chia Thời kỳ cổ điển; mở khóa công nghệ dựa trên **Cây kỹ năng Thủ lĩnh** + **Ngành nghề của chuyên gia đang có trong khu định cư** (ví dụ: có *Bác sĩ* mới mở nhánh Y học/Dược phẩm; có *Kỹ sư* mới mở lưới Điện/Tủ lạnh/Độ xe; có *Quân nhân* mới mở chế tạo Súng/Đạn & Công sự).

- **Đã triển khai**:
  - 5 ngành nghề hiện đại trong `ApocalypseStoryteller` (`medic`, `engineer`, `soldier`, `scout`, `botanist_cook`), SOS có zombie canh giữ (`trigger_storyteller_distress(true)` chặn cứu tới khi dọn zombie), thuyết phục theo điều kiện `Renown` + vật phẩm (`persuade_wanderer`) và bắt giữ / cảm hóa tù binh (`capture_prisoner` / `step_prisoners`).
  - Hệ thống trung thành `loyalty` trong `ColonyPsychology.step_loyalty`: `< 30` đình công (`is_on_strike`), `<= 10` bỏ trốn (`deserted`), riêng Thủ lĩnh luôn `100%`.
  - Cây kỹ năng Thủ lĩnh (`charisma`, `tactician`, `quartermaster`, `field_medic` tại `15` Renown/điểm) kết hợp 5 công nghệ chuyên gia (`field_pharma`, `engineering_forts`, `ballistics_arms`, `recon_logistics`, `modern_agronomy`) trong `PowerResearchManager` & bảng **Tech** trên `ColonyHud`.

- **Module liên quan**: `src/colony/director/apocalypse_storyteller.gd`, `src/colony/building/power_research_manager.gd`, `src/colony/pawn/colony_psychology.gd`, `src/colony/pawn/colony_leadership.gd`, `scripts/ui/colony_hud.gd`.

---

### `[PASS] TASK 3` · Chặng C: Trang bị Thật & Điều quân Chiến thuật (RTS)
Nâng cấp từ chiến đấu giả lập sang cơ chế trang bị và điều binh mang chiều sâu chiến thuật kiểu AoE:
- **Hiện thực hóa 3 khe `equipment` (`weapon`, `armor`, `utility`)**:
  - `weapon`: Cận chiến (dao rựa, gậy, giáo đẩy lùi zombie, không tốn đạn), vũ khí im lặng (cung/nỏ), súng dùng đạn `ammo` (súng lục, shotgun, súng trường — sát thương cao nhưng tạo **độ ồn** thu hút zombie quanh vùng).
  - `armor`: Giáp vải, giáp chống cắn, giáp chiến thuật giảm sát thương & tỷ lệ dính chấn thương.
  - `utility`: Balo tăng sức mang (`MAX_CARRY_CAPACITY`), bộ đồ nghề tăng tốc xây/sửa, ống nhòm tăng tầm nhìn cho Trinh sát.
- **Điều quân RTS kiểu AoE**:
  - Lập đạo quân nhanh bằng `Ctrl + 1..5` (nhấn `1..5` chọn nhóm, nhấn đúp để nhảy camera).
  - Lệnh chiến thuật: `Attack-Move`, `Patrol`, `Hold Position`.
  - **3 Thế đứng (Combat Stances)**: *Aggressive* (tự truy đuổi), *Defensive* (đánh trả trong phạm vi gần), *Stand Ground* (giữ chặt vị trí sau bao cát `sandbag`).
  - **Đội hình (Formations)**: Xếp hàng ngang/dọc hoặc đội hình hộ tống Thủ lĩnh, không đứng chồng lên cùng một ô.
- **Công trình Phòng thủ Mới**:
  - **Chòi canh (Watchtower)**: Tăng tầm nhìn & tầm bắn cho xạ thủ trên cao, zombie phải phá chân chòi mới chạm tới người.
  - **Cổng Căn cứ (Gate)**: Phe mình và đoàn xe đi qua bình thường, chặn zombie như tường kiên cố.

- **Đã triển khai**:
  - `src/colony/combat/colony_equipment.gd` (`machete`, `spear`, `bow`, `pistol`, `shotgun`, `rifle`; `cloth_vest`, `bite_guard`, `tactical_armor`; `backpack`, `toolkit`, `binoculars`), tiêu thụ `ammo`, fallback đánh gần khi hết đạn và truyền độ ồn `alert_noise` thu hút zombie ở xa.
  - `src/colony/combat/colony_tactics.gd`: Nhóm `Ctrl + 1..5` (nhấn đúp nhảy camera), 3 thế đứng (`Aggressive`, `Defensive`, `Stand Ground`), lệnh `Attack-Move` (`Z`), `Patrol` (`Y`), `Hold Position` (`G`) và 3 đội hình (`Line`, `Column`, `Escort`) không trùng ô.
  - Công trình `Watchtower` (+5 m tầm bắn, hấp thụ sát thương zombie thay cho người đứng trên chòi) & `Base Gate` (quân ta đi qua bình thường, chặn zombie & khép kín phòng) trong `BlueprintManager`, `EnclosedRoomDetector`, `ColonyCombatResolver` & `WorldZombieManager`.

- **Module liên quan**: `src/colony/combat/colony_equipment.gd`, `src/colony/combat/colony_tactics.gd`, `src/colony/combat/colony_combat_resolver.gd`, `src/colony/building/blueprint_manager.gd`, `src/colony/ui/colony_input_controller.gd`, `src/world/gameplay/world_zombie_manager.gd`.

---

### `[PASS] TASK 4` · Chặng D: Kinh tế & Chuỗi Chế tạo Hiện đại
Định hướng cốt lõi:
- Chuyển sang bộ tài nguyên hiện đại: Gỗ (`wood`), Sắt vụn (`scrap`), Linh kiện điện tử (`components`), Nhiên liệu (`fuel`), Đạn dược (`ammo`), Thuốc/Hóa chất (`medkit`), Vải (`cloth`), Lương thực (`food` / `meal`) và Bản đồ khu vực (`area_map`).
- Bỏ công thức phi logic (như đốt gỗ ra sắt); nguồn `scrap`, `components`, `fuel` đến từ **tháo dỡ xe hỏng trên phố** và **lục soát công trình đô thị**.

- **Đã triển khai**:
  - Mở rộng `WorldSimulation.get_colony_resource_ledger` & `spawn_modern_loot` hỗ trợ đủ 10 loại tài nguyên hiện đại; hiển thị bảng **COLONY STOCKPILE** 2 cột trên `ColonyHud`.
  - Xóa bỏ công thức phi logic `smelt_scrap` khỏi `ProductionBillManager`, giữ `cook_meal` / `craft_medkit` và bổ sung 6 công thức hiện đại trên `Workbench` (`craft_medkit_pro`, `craft_ammo`, `craft_bow`, `craft_cloth_vest`, `craft_toolkit`, `craft_backpack`).
  - Thêm việc `SALVAGE_VEHICLE` (`[V]` / `Shift + Chuột phải` vào xe phố -> rơi `scrap`, `components`, `fuel`, `cloth` & `ammo` cho xe cảnh sát, xóa xe và lưu delta `veh:<id>`), việc `SCAVENGE_BUILDING` (lục soát công trình lấy loot theo loại & lưu delta `bldg:<id>`), và ưu tiên tiếp `fuel` (`+240s`, dự phòng `wood` `+120s`) cho `Generator`.

- **Module liên quan**: `src/colony/jobs/production_bill_manager.gd`, `src/colony/jobs/colony_job_scanner.gd`, `src/colony/jobs/colony_job_runner.gd`, `src/world/gameplay/world_simulation.gd`, `src/world/render/world_vehicle_renderer.gd`.

---

### `[PASS] TASK 5` · Chặng E: Sương mù Chiến tranh, Trinh sát mở đường, Bản đồ Vùng & Đoàn xe Loot đồ
Tận dụng tối đa bản đồ thực tế 1:1 và công trình đã chuẩn hóa từ Task 0:
- **Sương mù Chiến tranh (Fog of War)**:
  - Lúc đầu chỉ thấy khu vực quanh trại; vùng chưa khám phá bị che mờ tối; vùng đã qua nhưng không có quân đứng chỉ hiển thị địa hình tĩnh (không thấy zombie di chuyển).
- **Cơ chế Mở Map 2 Tầng**:
  1. **Cử Trinh sát (Scout) đi thám thính theo hướng**: Thủ lĩnh chỉ định 1 hướng/tọa độ mục tiêu để Trinh sát di chuyển thực tế đi dò đường, vén sương mù dọc lộ trình và phát hiện cụm nhà/mối nguy phía trước.
  2. **Vật phẩm "Bản đồ Khu vực" (Area Map Items)**: Tìm thấy khi lục soát các tòa nhà trên đường đi; khi dùng sẽ mở sáng và đánh dấu toàn bộ điểm POI quan trọng của cả một khu vực rộng.
- **Đoàn xe & Tiểu đội Thám hiểm Thực tế**:
  - Sau khi Trinh sát đã mở đường, Thủ lĩnh điều **Đoàn xe (Caravan)** cùng tiểu đội hộ tống lái xe dọc đường phố thực tế về hướng đó để loot các tòa nhà OSM theo phân loại:
    - *Bệnh viện / Nhà thuốc* → `medkit`, `cloth`, `components`.
    - *Siêu thị / Chợ* → `food`, `meal`, `cloth`.
    - *Cây xăng / Gara* → `fuel`, `scrap`, `components`.
    - *Trường Đại học / Thư viện* → Tài liệu nghiên cứu (`+15` research points), `area_map`, `components`.
    - *Đồn Công an / Khu quân sự* → Vũ khí (`pistol`), `ammo`, `scrap`, `components` (kèm zombie gác `poi_guard_*`).

- **Đã triển khai**:
  - Tạo module `src/colony/director/colony_exploration.gd` (`ColonyExploration`): lưới sương mù `4m×4m` (`UNEXPLORED` / `EXPLORED` / `VISIBLE`), tầm nhìn động (`16m` cơ bản + `8m` Scout + `8m` Binoculars + `4m` xe + `22m` Watchtower), lọc ẩn zombie ở ô không `VISIBLE` trên Isometric & Top-Down (`WorldIsoRenderer`, `WorldStrategicMapRenderer`, `ColonyInputController`).
  - Triển khai Mở Map 2 tầng: (1) `dispatch_scout_recon` (`[O]` / công cụ `Scout Recon`) tự di chuyển theo chặng dọc địa hình mở sương; (2) `use_area_map` (`[M]` / nút `Use [M]`) tiêu thụ `area_map` mở sáng bán kính `128 m` và ghi nhận POI.
  - Chuẩn hóa 5 nhóm POI OSM (`medical`, `market`, `industrial`, `education`, `security`) cùng đoàn xe đường bộ `start_poi_caravan` / `step_caravans` trong `FactionExpeditionManager` (tiêu thụ `fuel` chạy xe `10 m/s`, gọi zombie gác tại `security`, cộng nghiên cứu tại `education`, chở hàng về căn cứ) và huy hiệu POI trên bản đồ Isometric lẫn Strategic Map.

- **Module liên quan**: `src/colony/director/colony_exploration.gd`, `src/world/render/world_iso_renderer.gd`, `src/world/render/world_strategic_map_renderer.gd`, `src/world/render/world_vehicle_renderer.gd`, `src/world/streaming/osm_on_demand_streamer.gd`, `src/colony/director/faction_expedition_manager.gd`.

---

## Chất Riêng của Game (Core Identity / USP)

1. **Thủ lĩnh + Đội ngũ Chuyên gia Hiện đại**: Công nghệ không mở bằng "lên đời cổ điển" mà mở bằng **Cây kỹ năng Thủ lĩnh** + **Chuyên môn của cư dân thu nhận được**.
2. **Khám phá Thế giới 1:1 theo Vết dầu loang**: *Trại nhỏ mù sương* → *Cử trinh sát dò hướng* → *Nhặt bản đồ vùng mở sáng POI* → *Đoàn xe đi khai thác các khối công trình thực tế trên mạng đường thật*.
3. **Hai Tầng Nhịp độ Liên tục**: Quản lý căn cứ chi tiết kiểu RimWorld ở nhà + Điều quân, hộ tống đoàn xe kiểu AoE ngoài đường phố.
