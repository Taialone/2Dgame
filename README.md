# Open World Survival — Global Aftermath & Colony Management (Godot 4.7.2)

Game sinh tồn & quản lý căn cứ hậu tận thế theo hướng **Surviving the Aftermath + 1 Nhân vật chính** (Global English base, hỗ trợ **Cài đặt Ngôn ngữ `English / Tiếng Việt`**) trên bản đồ Toàn Cầu tỷ lệ 1:1 (Natural Earth + On-Demand OpenStreetMap Overpass API + kiến trúc bản địa theo quốc gia), với **Start/Pause Menu (`Esc`)**, **Field Mode mặc định (`F5`)**, **Commander Overlay (`[B]`/`[Tab]`)**, **Auto-Director theo Nghề (`1.4x`/`0.75x`)**, **Nhà 2 lớp kèm Workplace (`0/2`)** và **4 Khu người sống sót vật lý thật trên bản đồ**.

---

## Ảnh chụp trong game (Screenshots)

| Tổng quan căn cứ & mái nhà (OpenGL) | Nội thất & Auto Roof Cutaway (Góc 0) |
|---|---|
| ![Tổng quan căn cứ](previews/art-colony-roof.png) | ![Nội thất và Cutaway góc 0](previews/art-colony-rotation-0.png) |

| Xoay camera Isometric (Góc 2) | Định hướng mỹ thuật nhà & nhân vật Pixel 2× |
|---|---|
| ![Xoay camera góc 2](previews/art-colony-rotation-2.png) | ![Mẫu nhà và nhân vật Pixel 2x](previews/pixel_direction/street_house_sample.png) |

![Đội hình nhân vật Pixel 2x](previews/pixel_direction/survivor_lineup.png)

---

## 1. Người mới tải về cần chuẩn bị gì?

### A. Chạy game & chỉnh sửa cơ bản
1. **Godot Engine `4.7.2-stable`** (renderer `gl_compatibility`, độ phân giải mặc định `1920×1080`).
   - Mở `project.godot` bằng Godot 4.7.2, nhấn **F5** để chạy cảnh chính `scenes/world_m3_map.tscn`.
2. **Aseprite `1.3.18.6` (Đã đóng gói sẵn trong repo)**:
   - Không cần cài đặt ngoài: mở trực tiếp `tools/aseprite/aseprite.exe` để xem/sửa các file nguồn `.aseprite` trong `tools/aseprite_sources/`.
3. **Python `3.14+` (Tùy chọn — chỉ cần khi chạy script build bản đồ GIS / sinh asset)**:
   - Tạo `.venv` và cài các thư viện: `numpy`, `pillow`, `sprite-gen`, `osmium`, `pyproj`, `shapely`, `pyshp`.

---

## 2. Plugin & MCP Server dành cho AI

Dự án sử dụng 2 hệ thống plugin/MCP chính để AI có thể **tương tác với Godot** và **vẽ pixel-art trực tiếp trên Aseprite**:

### A. AI tương tác & lập trình Godot (`godot-ai` `4.4.1`)
- **Godot Addon**: Đã tích hợp sẵn tại `addons/godot_ai/` và bật sẵn trong `project.godot` (không sửa mã nguồn vendor trong `addons/godot_ai/`).
- **MCP Server**: Cài `godot-ai==4.4.1` qua `uv` (chạy local trên HTTP `8000` / WebSocket `9500`), cung cấp **47 MCP tools** (`editor_state`, `scene_manage`, `node_manage`, `script_manage`, `project_run`, `test_run`, `editor_screenshot`, v.v.) cho Antigravity / Codex / OpenCode.
- *Lưu ý*: Khi chạy test bằng `--headless`, plugin tự động tắt MCP.

### B. AI vẽ Pixel Art trên Aseprite (`aseprite-ai-artist` `0.8.3`)
- **Phần mềm Aseprite**: Dùng bản portable có sẵn tại `tools/aseprite/aseprite.exe`.
- **Aseprite Extension**: Đã sao chép sẵn bộ extension `ai-artist.lua` tại `tools/aseprite/extensions/aseprite-ai-artist/`.
  - Trên máy mới, copy thư mục `tools/aseprite/extensions/aseprite-ai-artist` vào `%APPDATA%\Aseprite\extensions\aseprite-ai-artist` (hoặc cài qua *Edit → Preferences → Extensions* trong Aseprite), sau đó mở Aseprite để extension kết nối ở port `9931`.
- **MCP Server**: Cấu hình `aseprite-ai-artist` trong IDE/Agent để AI gọi các tool `preflight`, `draw`, `layer`, `frame`, `palette`, `export`, v.v. trực tiếp trên cửa sổ Aseprite đang mở.

### C. Hỗ trợ phân tích mã nguồn (`graphify` MCP — tùy chọn)
- Hỗ trợ AI truy vấn đồ thị phụ thuộc, hàm/class và đường dẫn ngắn nhất giữa các module (`query_graph`, `get_neighbors`, `shortest_path`).

---

## 3. Các Agent Skills đang sử dụng

Khi làm việc với dự án bằng AI Agent (Antigravity / Codex / OpenCode), hệ thống sử dụng các bộ skill sau:

### Bộ 22 Godot Skills (`vl4dt/godot-skills`)
Cài ở cấp người dùng (ví dụ `D:\OpenAI\CodexHome\skills\` hoặc `~/.config/opencode/skills/`):
- **Kiến trúc & Quy trình**: `godot-project-setup`, `godot-architecture`, `godot-47-migration`, `godot-gdscript-patterns`, `godot-csharp-patterns`, `godot-headless-workflow`, `godot-code-review`, `godot-debugging`, `godot-performance`, `godot-brainstorming`
- **Gameplay & Hệ thống**: `godot-state-management`, `godot-save-systems`, `godot-inventory-economy`, `godot-input`, `godot-physics`, `godot-networking`, `godot-dialog-systems`, `godot-i18n`
- **Hình ảnh & Âm thanh**: `godot-ui`, `godot-animation`, `godot-shaders-vfx`, `godot-audio`

### Antigravity Built-in Skills
- `agy-customizations`, `antigravity-guide`, `plugin`, `swarm`, `generative_ui`, `automation`

---

## 4. Chạy Kiểm thử Tự động (Headless)

Chạy kiểm thử không cần mở giao diện bằng `Godot_v4.7.2-stable_win64_console.exe`:

```powershell
# Kiểm tra chu trình chặt cây, khuân vác, kho bãi & dân số
..\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script tests/colony_wood_cycle_test.gd

# Kiểm tra các mốc M1..M7, bản đồ Toàn cầu 1:1 & On-Demand OSM
..\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script tests/world_m1_test.gd
..\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script tests/world_vietnam_test.gd
..\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script tests/world_global_osm_test.gd
```

---

## 5. Tài liệu & Cấu trúc Thư mục

### Tài liệu chi tiết (`docs/`)
- [Danh sách Task & Kế hoạch Phát triển Mới (`task_game_doing.md`)](docs/task_game_doing.md) — Lộ trình nâng cấp tách biệt khỏi Mốc 1–7 (`[TODO]`/`[DOING]`/`[PASS]`: Nền móng Thế giới 1:1, Thủ lĩnh, Thu phục theo Ngành nghề, Chiến thuật RTS/Trang bị & Sương mù).
- [Tiến độ Dự án & Kiến trúc Hệ thống](docs/TIEN_DO_DU_AN.md) — Kiến trúc tổng thể, bảng phím điều khiển F5 và các tính năng đã hoàn thành (Mốc 1 → Mốc 7+).
- [Tích hợp AI & Kết quả Kiểm chứng](docs/AI_INTEGRATION.md) — Cấu hình môi trường Godot/Python/MCP và danh sách 31 bộ test tự động.
- [Dữ liệu Bản đồ Toàn Cầu & Việt Nam](docs/VIETNAM_MAP_DATA.md) — Cấu trúc gói `global_land.bin`, `global_metadata.json`, `vietnam_*` và `OsmOnDemandStreamer`.
- [Hướng dẫn AI (`AGENTS.md`)](AGENTS.md) — Quy tắc lập trình bất biến khi AI chỉnh sửa mã nguồn.

### Cấu trúc Thư mục Chính

| Thư mục | Vai trò |
|---|---|
| `scenes/` | Cảnh chính (`world_m3_map.tscn` cho F5) và cảnh chẩn đoán (`world_m1_debug.tscn`) |
| `scripts/` | Script điều phối cảnh chính, HUD (`colony_hud.gd`), âm thanh & thời tiết |
| `src/colony/` | Logic quản lý căn cứ (`pawn`, `jobs`, `building`, `combat`, `director`, `ui`) |
| `src/world/` | Nền tảng thế giới 1:1 (`WorldPosition`, `FloatingOrigin`), streaming, gameplay & renderer |
| `assets/` | Sprite pixel-art (`pixel/`) và hiệu ứng âm thanh (`audio/`) |
| `data/` | Dữ liệu GIS thô và các gói bản đồ đã biên dịch (`packs/`) |
| `tests/` | 31 bộ kiểm thử tự động chạy bằng Godot `--headless` |
| `tools/` | Script biên dịch bản đồ, sinh asset, benchmark, `aseprite/` (portable) & `aseprite_sources/` |
| `previews/` | Ảnh chụp kiểm chứng render mới nhất (`archive/` chứa ảnh các mốc cũ) |
| `docs/` | Toàn bộ tài liệu markdown của dự án |
| `.integration/` | Thư mục tạm cho log/archive/script tích hợp (được `.gitignore` & `.gdignore` bỏ qua) |
