# Bảng Màu Chủ Đề Hậu Tận Thế (Apocalypse Palettes)

Tài liệu quy chuẩn 3 bảng màu chủ đề **cũ kỹ, ẩm mốc, hậu tận thế** dùng chung cho nội thất, tường/sàn bên trong công trình (`floor_id = 1`), prop và item trong **Open World Survival**.

---

## 1. Bảng màu 1 · Bê Tông Ẩm Mốc & Rỉ Sét (`damp_concrete_rust`)
*Cân bằng, dễ nhìn nhân vật; hợp siêu thị, nhà xưởng, kho bãi.*
- Ảnh mẫu: ![palette_1_damp_concrete_rust](palettes/palette_1_damp_concrete_rust.jpg)

| Vai trò | Hex | Mô tả |
|---|---|---|
| Outline | `#23211e` | Viền pixel nâu đen ấm |
| Sàn & Tường | `#8a8d86`, `#6c7068`, `#4d524c` | Bê tông xỉn, vệt ẩm, khe nứt/bóng |
| Kim loại & Gỉ | `#939a96`, `#7a523e`, `#5a4236` | Thép tróc sơn, sắt gỉ vừa, gỉ đậm |
| Gỗ mục & Carton | `#7d6447`, `#584530` | Gỗ/carton ẩm, mục tối |
| Rêu & Ẩm mốc | `#4e6346`, `#6a7856` | Rêu mốc xanh rêu, vết ố xanh xám |
| Điểm nhấn cũ | `#b35c44`, `#b89448`, `#567d7c` | Đỏ gạch phai, vàng úa, xanh ngọc cũ |

```json
["#23211e", "#8a8d86", "#6c7068", "#4d524c", "#939a96", "#7a523e", "#5a4236", "#7d6447", "#584530", "#4e6346", "#6a7856", "#b35c44", "#b89448", "#567d7c"]
```

---

## 2. Bảng màu 2 · Nhiệt Đới Mục Nát (`tropical_monsoon_decay`)
*Đậm chất Việt Nam mùa mưa bão; tường vôi ngả vàng ố, rêu bám dày.*
- Ảnh mẫu: ![palette_2_tropical_monsoon_decay](palettes/palette_2_tropical_monsoon_decay.jpg)

| Vai trò | Hex | Mô tả |
|---|---|---|
| Outline | `#1f221b` | Viền pixel tối ấm ngả rêu |
| Sàn & Tường | `#8c8572`, `#6b6654`, `#4b4a3d` | Vôi/gạch ố vàng, vệt nước mưa, góc tối |
| Kim loại & Gỉ | `#696f6b`, `#784b36` | Tôn/sắt xỉn, gỉ đỏ nâu |
| Gỗ ẩm mục | `#6b4f35`, `#473322` | Gỗ ngấm nước, mục sẫm |
| Rêu & Mốc dày | `#3f5e3b`, `#5f7a4a` | Rêu xanh đậm, mốc vàng xanh |
| Điểm nhấn cũ | `#a86843`, `#9e8c4c`, `#4d6d78` | Cam đất cũ, vàng nghệ xỉn, xanh lam bạc |

```json
["#1f221b", "#8c8572", "#6b6654", "#4b4a3d", "#696f6b", "#784b36", "#6b4f35", "#473322", "#3f5e3b", "#5f7a4a", "#a86843", "#9e8c4c", "#4d6d78"]
```

---

## 3. Bảng màu 3 · Lạnh Lẽo Bỏ Hoang (`cold_overcast_ruin`)
*U ám, tông xanh xám lạnh, kính đục bụi, nấm mốc tối — hợp khu bỏ hoang lâu năm / bệnh viện.*
- Ảnh mẫu: ![palette_3_cold_overcast_ruin](palettes/palette_3_cold_overcast_ruin.jpg)

| Vai trò | Hex | Mô tả |
|---|---|---|
| Outline | `#181d1f` | Viền pixel xanh đen lạnh |
| Sàn & Tường | `#707a7c`, `#535c5e`, `#394042` | Xi măng lạnh, vệt ẩm, bóng sâu |
| Kim loại & Kính | `#5e6a6e`, `#6b483d`, `#527285` | Thép lạnh, gỉ trầm, kính tủ mờ bụi |
| Gỗ & Carton | `#635547`, `#453b31` | Gỗ xỉn, carton cũ |
| Mốc lạnh | `#3e574d`, `#536e5d` | Mốc xanh rêu tối, nấm mốc |
| Điểm nhấn cũ | `#945450`, `#8c8056` | Đỏ bầm phai, vàng xám |

```json
["#181d1f", "#707a7c", "#535c5e", "#394042", "#5e6a6e", "#6b483d", "#527285", "#635547", "#453b31", "#3e574d", "#536e5d", "#945450", "#8c8056"]
```

---

## Hướng dẫn gọi nhanh khi tạo asset (PixelLab / Godot)
- **Khi vẽ prop/item bằng PixelLab**: truyền thẳng mảng JSON hex của bảng màu đã chọn vào tham số `palette` (và `palette_name`) kèm mô tả góc nhìn `isometric 2:1, 1px dark outline, transparent background`.
- **Khi đồng bộ sàn/tường trong Godot**: lấy các cặp màu `Sàn & Tường` của bảng tương ứng để tô gạch checkerboard trong `world_iso_renderer.gd`.
