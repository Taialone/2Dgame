extends RefCounted

const WGS84_A := 6378137.0
const WGS84_E2 := 0.0066943799901413165
const WGS84_EP2 := WGS84_E2 / (1.0 - WGS84_E2)
const UTM_K0 := 0.9996
const UTM48_LON0_DEG := 105.0
const M0 := 1.0 - WGS84_E2 / 4.0 - 3.0 * WGS84_E2 * WGS84_E2 / 64.0 - 5.0 * WGS84_E2 * WGS84_E2 * WGS84_E2 / 256.0
const M2 := 3.0 * WGS84_E2 / 8.0 + 3.0 * WGS84_E2 * WGS84_E2 / 32.0 + 45.0 * WGS84_E2 * WGS84_E2 * WGS84_E2 / 1024.0
const M4 := 15.0 * WGS84_E2 * WGS84_E2 / 256.0 + 45.0 * WGS84_E2 * WGS84_E2 * WGS84_E2 / 1024.0
const M6 := 35.0 * WGS84_E2 * WGS84_E2 * WGS84_E2 / 3072.0

const DEFAULT_ASIA_ORIGIN_LON := 106.78777320710797
const DEFAULT_ASIA_MERC_R := 6263973.854835822
const DEFAULT_ASIA_ORIGIN_MERC_Y := 0.19070728219225397

const PROVINCES := [
	[21.0285, 105.8542, "Hà Nội"], [10.7758, 106.7010, "TP. Hồ Chí Minh"], [20.8449, 106.6881, "Hải Phòng"],
	[20.7278, 107.0481, "Hải Phòng"], [16.0677, 108.2208, "Đà Nẵng"], [10.0452, 105.7469, "Cần Thơ"],
	[10.5216, 105.1259, "An Giang"], [10.4114, 107.1362, "Bà Rịa - Vũng Tàu"], [8.6833, 106.6083, "Bà Rịa - Vũng Tàu"],
	[21.2731, 106.1946, "Bắc Giang"], [22.1470, 105.8348, "Bắc Kạn"], [9.2940, 105.7216, "Bạc Liêu"],
	[21.1861, 106.0763, "Bắc Ninh"], [10.2434, 106.3756, "Bến Tre"], [13.7820, 109.2197, "Bình Định"],
	[10.9804, 106.6519, "Bình Dương"], [11.5350, 106.8832, "Bình Phước"], [10.9289, 108.1021, "Bình Thuận"],
	[9.1769, 105.1524, "Cà Mau"], [22.6657, 106.2579, "Cao Bằng"], [12.6667, 108.0500, "Đắk Lắk"],
	[12.0033, 107.6907, "Đắk Nông"], [21.3860, 103.0230, "Điện Biên"], [10.9465, 106.8427, "Đồng Nai"],
	[10.4552, 105.6363, "Đồng Tháp"], [13.9833, 108.0000, "Gia Lai"], [22.8233, 104.9836, "Hà Giang"],
	[20.5411, 105.9229, "Hà Nam"], [18.3428, 105.9057, "Hà Tĩnh"], [20.9373, 106.3146, "Hải Dương"],
	[9.7845, 105.4701, "Hậu Giang"], [20.8172, 105.3376, "Hòa Bình"], [20.6464, 106.0511, "Hưng Yên"],
	[12.2388, 109.1967, "Khánh Hòa"], [10.0125, 105.0809, "Kiên Giang"], [10.2250, 103.9670, "Kiên Giang"],
	[14.3497, 108.0005, "Kon Tum"], [22.3964, 103.4582, "Lai Châu"], [11.9404, 108.4583, "Lâm Đồng"],
	[21.8537, 106.7615, "Lạng Sơn"], [22.4856, 103.9707, "Lào Cai"], [10.5330, 106.4053, "Long An"],
	[20.4388, 106.1621, "Nam Định"], [18.6796, 105.6813, "Nghệ An"], [20.2506, 105.9745, "Ninh Bình"],
	[11.5646, 108.9886, "Ninh Thuận"], [21.3227, 105.4020, "Phú Thọ"], [13.0955, 109.3209, "Phú Yên"],
	[17.4689, 106.6223, "Quảng Bình"], [15.5736, 108.4740, "Quảng Nam"], [15.1214, 108.8044, "Quảng Ngãi"],
	[20.9599, 107.0425, "Quảng Ninh"], [16.8163, 107.1003, "Quảng Trị"], [9.6025, 105.9739, "Sóc Trăng"],
	[21.3256, 103.9188, "Sơn La"], [11.3100, 106.0983, "Tây Ninh"], [20.4463, 106.3366, "Thái Bình"],
	[21.5942, 105.8482, "Thái Nguyên"], [19.8067, 105.7852, "Thanh Hóa"], [16.4637, 107.5909, "Thừa Thiên Huế"],
	[10.3600, 106.3600, "Tiền Giang"], [9.9347, 106.3453, "Trà Vinh"], [21.8236, 105.2142, "Tuyên Quang"],
	[10.2537, 105.9722, "Vĩnh Long"], [21.3089, 105.6049, "Vĩnh Phúc"], [21.7168, 104.8986, "Yên Bái"],
]

const ASIA_CITIES := [
	[13.7563, 100.5018, "Bangkok", "Thái Lan", 1],
	[18.7883, 98.9853, "Chiang Mai", "Thái Lan", 2],
	[17.9757, 102.6331, "Viêng Chăn", "Lào", 1],
	[11.5564, 104.9282, "Phnôm Pênh", "Campuchia", 1],
	[16.8409, 96.1735, "Yangon", "Myanmar", 1],
	[19.7633, 96.0785, "Naypyidaw", "Myanmar", 2],
	[3.1390, 101.6869, "Kuala Lumpur", "Malaysia", 1],
	[1.3521, 103.8198, "Singapore", "Singapore", 1],
	[-6.2088, 106.8456, "Jakarta", "Indonesia", 1],
	[-7.2575, 112.7521, "Surabaya", "Indonesia", 2],
	[3.5952, 98.6722, "Medan", "Indonesia", 2],
	[14.5995, 120.9842, "Manila", "Philippines", 1],
	[10.3157, 123.8854, "Cebu", "Philippines", 2],
	[4.9031, 114.9398, "Bandar Seri Begawan", "Brunei", 2],
	[-8.5569, 125.5603, "Dili", "Đông Timor", 2],
	[39.9042, 116.4074, "Bắc Kinh", "Trung Quốc", 1],
	[31.2304, 121.4737, "Thượng Hải", "Trung Quốc", 1],
	[23.1291, 113.2644, "Quảng Châu", "Trung Quốc", 1],
	[22.5431, 114.0579, "Thâm Quyến", "Trung Quốc", 2],
	[30.5728, 104.0668, "Thành Đô", "Trung Quốc", 1],
	[29.5630, 106.5516, "Trùng Khánh", "Trung Quốc", 2],
	[34.3416, 108.9398, "Tây An", "Trung Quốc", 2],
	[30.5928, 114.3055, "Vũ Hán", "Trung Quốc", 2],
	[45.8038, 126.5350, "Cáp Nhĩ Tân", "Trung Quốc", 2],
	[43.8256, 87.6168, "Urumqi", "Trung Quốc", 2],
	[29.6525, 91.1721, "Lhasa", "Trung Quốc", 2],
	[22.3193, 114.1694, "Hồng Kông", "Hồng Kông", 1],
	[25.0330, 121.5654, "Đài Bắc", "Đài Loan", 1],
	[35.6762, 139.6503, "Tokyo", "Nhật Bản", 1],
	[34.6937, 135.5023, "Osaka", "Nhật Bản", 1],
	[43.0618, 141.3545, "Sapporo", "Nhật Bản", 2],
	[33.5904, 130.4017, "Fukuoka", "Nhật Bản", 2],
	[37.5665, 126.9780, "Seoul", "Hàn Quốc", 1],
	[35.1796, 129.0756, "Busan", "Hàn Quốc", 2],
	[39.0392, 125.7625, "Bình Nhưỡng", "Triều Tiên", 1],
	[47.8864, 106.9057, "Ulaanbaatar", "Mông Cổ", 1],
	[28.6139, 77.2090, "New Delhi", "Ấn Độ", 1],
	[19.0760, 72.8777, "Mumbai", "Ấn Độ", 1],
	[12.9716, 77.5946, "Bengaluru", "Ấn Độ", 1],
	[22.5726, 88.3639, "Kolkata", "Ấn Độ", 1],
	[13.0827, 80.2707, "Chennai", "Ấn Độ", 2],
	[33.6844, 73.0479, "Islamabad", "Pakistan", 1],
	[24.8607, 67.0011, "Karachi", "Pakistan", 1],
	[31.5204, 74.3587, "Lahore", "Pakistan", 2],
	[23.8103, 90.4125, "Dhaka", "Bangladesh", 1],
	[27.7172, 85.3240, "Kathmandu", "Nepal", 1],
	[27.4728, 89.6393, "Thimphu", "Bhutan", 2],
	[6.9271, 79.8612, "Colombo", "Sri Lanka", 1],
	[34.5553, 69.2075, "Kabul", "Afghanistan", 1],
	[35.6892, 51.3890, "Tehran", "Iran", 1],
	[33.3152, 44.3661, "Baghdad", "Iraq", 1],
	[24.7136, 46.6753, "Riyadh", "Ả Rập Xê Út", 1],
	[21.4858, 39.1925, "Jeddah", "Ả Rập Xê Út", 2],
	[25.2048, 55.2708, "Dubai", "UAE", 1],
	[25.2854, 51.5310, "Doha", "Qatar", 2],
	[29.3759, 47.9774, "Kuwait City", "Kuwait", 2],
	[23.5880, 58.3829, "Muscat", "Oman", 2],
	[15.3694, 44.1910, "Sana'a", "Yemen", 2],
	[31.9454, 35.9284, "Amman", "Jordan", 2],
	[32.0853, 34.7818, "Tel Aviv", "Israel", 1],
	[33.8938, 35.5018, "Beirut", "Lebanon", 2],
	[33.5138, 36.2765, "Damascus", "Syria", 2],
	[39.9334, 32.8597, "Ankara", "Thổ Nhĩ Kỳ", 1],
	[41.0082, 28.9784, "Istanbul", "Thổ Nhĩ Kỳ", 1],
	[41.7151, 44.8271, "Tbilisi", "Gruzia", 2],
	[40.1872, 44.5152, "Yerevan", "Armenia", 2],
	[40.4093, 49.8671, "Baku", "Azerbaijan", 1],
	[51.1694, 71.4491, "Astana", "Kazakhstan", 1],
	[43.2220, 76.8512, "Almaty", "Kazakhstan", 2],
	[41.2995, 69.2401, "Tashkent", "Uzbekistan", 1],
	[37.9601, 58.3261, "Ashgabat", "Turkmenistan", 2],
	[42.8746, 74.5698, "Bishkek", "Kyrgyzstan", 2],
	[38.5598, 68.7870, "Dushanbe", "Tajikistan", 2],
	[55.0084, 82.9357, "Novosibirsk", "Nga (Siberia)", 1],
	[56.8389, 60.6057, "Yekaterinburg", "Nga (Siberia)", 2],
	[56.0153, 92.8932, "Krasnoyarsk", "Nga (Siberia)", 2],
	[52.2869, 104.3050, "Irkutsk", "Nga (Siberia)", 2],
	[62.0355, 129.6755, "Yakutsk", "Nga (Siberia)", 2],
	[43.1155, 131.8855, "Vladivostok", "Nga (Siberia)", 1],
	[53.0452, 158.6503, "Petropavlovsk", "Nga (Siberia)", 2],
]


static func from_google_maps(input: String, meta: Dictionary) -> WorldPosition:
	var parsed := parse_google_maps(input, meta)
	return parsed["pos"] as WorldPosition if bool(parsed.get("ok", false)) else null


static func parse_google_maps(input: String, meta: Dictionary) -> Dictionary:
	var crs := String(meta.get("crs", ""))
	if crs != "EPSG:32648" and crs != "ASIA_MERCATOR" and crs != "GLOBAL_MERCATOR":
		return {"ok": false, "error": "Unsupported map projection."}
	var text := input.strip_edges()
	if text == "":
		return {"ok": false, "error": "Paste coordinates or a Google Maps URL."}
	var lower := text.to_lower()
	if lower.contains("maps.app.goo.gl") or lower.contains("goo.gl/maps"):
		return {"ok": false, "error": "Short Google Maps links (goo.gl) lack coordinates offline. Right-click the pin to copy lat, lon or paste the full URL."}
	var ll := _extract_lat_lon(text)
	if ll.is_empty():
		return {"ok": false, "error": "Invalid format. Use lat, lon (35.6762, 139.6503), DMS, or a Google Maps URL."}
	var lat := float(ll["lat"])
	var lon := float(ll["lon"])
	if crs == "ASIA_MERCATOR" or crs == "GLOBAL_MERCATOR":
		if not is_finite(lat) or not is_finite(lon) or lat < -12.0 or lat > 79.0 or lon < 24.0 or lon > 180.0:
			return {"ok": false, "error": "Coordinates are outside Asia bounds (lat -12..79, lon 24..180)."}
	else:
		if not is_finite(lat) or not is_finite(lon) or lat < 5.0 or lat > 25.0 or lon < 100.0 or lon > 118.0:
			return {"ok": false, "error": "Coordinates are outside domain bounds (lat 5..25, lon 100..118)."}
	var pos := _project_wgs84_to_world(lat, lon, meta)
	if pos == null:
		return {"ok": false, "error": "Coordinates are outside this map pack domain."}
	return {"ok": true, "pos": pos, "lat": lat, "lon": lon, "error": ""}


static func _extract_lat_lon(text: String) -> Dictionary:
	for pat: String in [
		"!3d([-+]?\\d+(?:\\.\\d+)?)!4d([-+]?\\d+(?:\\.\\d+)?)",
		"@([-+]?\\d+(?:\\.\\d+)?),\\s*([-+]?\\d+(?:\\.\\d+)?)",
		"[?&](?:q|query|ll)=([-+]?\\d+(?:\\.\\d+)?)[,+\\s]+([-+]?\\d+(?:\\.\\d+)?)",
	]:
		var re := RegEx.new()
		if re.compile(pat) == OK:
			var m := re.search(text)
			if m != null:
				return {"lat": m.get_string(1).to_float(), "lon": m.get_string(2).to_float()}
	var dms := RegEx.new()
	if dms.compile("(\\d+(?:\\.\\d+)?)\\s*[°º]\\s*(?:(\\d+(?:\\.\\d+)?)\\s*['′’]\\s*)?(?:(\\d+(?:\\.\\d+)?)\\s*(?:\"|″|”|'')\\s*)?([NSEWnsew])") == OK:
		var matches := dms.search_all(text)
		if matches.size() == 2:
			var lat_v := NAN
			var lon_v := NAN
			for dm: RegExMatch in matches:
				var mins := dm.get_string(2).to_float() if dm.get_string(2) != "" else 0.0
				var secs := dm.get_string(3).to_float() if dm.get_string(3) != "" else 0.0
				var val := dm.get_string(1).to_float() + mins / 60.0 + secs / 3600.0
				var hemi := dm.get_string(4).to_upper()
				if hemi == "S" or hemi == "W":
					val = -val
				if hemi == "N" or hemi == "S":
					lat_v = val
				else:
					lon_v = val
			if is_finite(lat_v) and is_finite(lon_v):
				return {"lat": lat_v, "lon": lon_v}
	var pair := RegEx.new()
	if pair.compile("^\\s*([-+]?\\d+(?:\\.\\d+)?)\\s*([NSns])?\\s*[,;\\s]+\\s*([-+]?\\d+(?:\\.\\d+)?)\\s*([EWew])?\\s*$") == OK:
		var pm := pair.search(text)
		if pm != null:
			var lat := pm.get_string(1).to_float()
			var lon := pm.get_string(3).to_float()
			return {
				"lat": -absf(lat) if pm.get_string(2).to_upper() == "S" else lat,
				"lon": -absf(lon) if pm.get_string(4).to_upper() == "W" else lon,
			}
	return {}


static func _project_wgs84_to_world(lat: float, lon: float, meta: Dictionary) -> WorldPosition:
	var crs := String(meta.get("crs", ""))
	if crs == "ASIA_MERCATOR" or crs == "GLOBAL_MERCATOR":
		var origin_lon := float(meta.get("origin_lon", DEFAULT_ASIA_ORIGIN_LON))
		var merc_r := float(meta.get("merc_r", DEFAULT_ASIA_MERC_R))
		var origin_my := float(meta.get("origin_merc_y", DEFAULT_ASIA_ORIGIN_MERC_Y))
		var phi_m := deg_to_rad(clampf(lat, -80.0, 80.0))
		var east_m := merc_r * deg_to_rad(lon - origin_lon)
		var north_m := merc_r * (log(tan(PI * 0.25 + phi_m * 0.5)) - origin_my)
		return WorldPosition.from_meters(String(meta["region_id"]), east_m, north_m, 0)

	var utm_en := wgs84_to_utm48_rel(lat, lon, float(meta["origin_easting"]), float(meta["origin_northing"]))
	var pos := WorldPosition.from_meters(String(meta["region_id"]), utm_en.x, utm_en.y, 0)
	if meta.has("domain_meters"):
		var limit := int(meta["domain_meters"]) * 1000
		if pos.east_mm < 0 or pos.north_mm < 0 or pos.east_mm >= limit or pos.north_mm >= limit:
			return null
	return pos


static func wgs84_to_utm48_rel(lat: float, lon: float, origin_e: float = 0.0, origin_n: float = 0.0) -> Vector2:
	var phi := deg_to_rad(lat)
	var sin_p := sin(phi)
	var cos_p := cos(phi)
	var tan_p := tan(phi)
	var n := WGS84_A / sqrt(1.0 - WGS84_E2 * sin_p * sin_p)
	var t := tan_p * tan_p
	var c := WGS84_EP2 * cos_p * cos_p
	var a := cos_p * deg_to_rad(lon - UTM48_LON0_DEG)
	var arc := WGS84_A * (M0 * phi - M2 * sin(2.0 * phi) + M4 * sin(4.0 * phi) - M6 * sin(6.0 * phi))
	var east := 500000.0 + UTM_K0 * n * (a + (1.0 - t + c) * pow(a, 3) / 6.0 + (5.0 - 18.0 * t + t * t + 72.0 * c - 58.0 * WGS84_EP2) * pow(a, 5) / 120.0)
	var north := UTM_K0 * (arc + n * tan_p * (a * a / 2.0 + (5.0 - t + 9.0 * c + 4.0 * c * c) * pow(a, 4) / 24.0 + (61.0 - 58.0 * t + t * t + 600.0 * c - 330.0 * WGS84_EP2) * pow(a, 6) / 720.0))
	return Vector2(east - origin_e, north - origin_n)


static func to_google_maps(pos: WorldPosition, meta: Dictionary) -> Dictionary:
	if pos == null:
		return {}
	var crs := String(meta.get("crs", ""))
	if crs == "ASIA_MERCATOR" or crs == "GLOBAL_MERCATOR":
		var origin_lon := float(meta.get("origin_lon", DEFAULT_ASIA_ORIGIN_LON))
		var merc_r := float(meta.get("merc_r", DEFAULT_ASIA_MERC_R))
		var origin_my := float(meta.get("origin_merc_y", DEFAULT_ASIA_ORIGIN_MERC_Y))
		var east_m := float(pos.east_mm) / 1000.0
		var north_m := float(pos.north_mm) / 1000.0
		var lon := origin_lon + rad_to_deg(east_m / merc_r)
		var my := origin_my + (north_m / merc_r)
		var lat := rad_to_deg(2.0 * atan(exp(my)) - PI * 0.5)
		return {"lat": lat, "lon": lon}
	if crs != "EPSG:32648":
		return {}
	var x := float(pos.east_mm) / 1000.0 + float(meta.get("origin_easting", 0.0)) - 500000.0
	var y := float(pos.north_mm) / 1000.0 + float(meta.get("origin_northing", 0.0))
	var sqrt_e := sqrt(1.0 - WGS84_E2)
	var e1 := (1.0 - sqrt_e) / (1.0 + sqrt_e)
	var mu := (y / UTM_K0) / (WGS84_A * M0)
	var phi1 := mu + (1.5 * e1 - 27.0 * pow(e1, 3) / 32.0) * sin(2.0 * mu) + (21.0 * e1 * e1 / 16.0 - 55.0 * pow(e1, 4) / 32.0) * sin(4.0 * mu) + (151.0 * pow(e1, 3) / 96.0) * sin(6.0 * mu) + (1097.0 * pow(e1, 4) / 512.0) * sin(8.0 * mu)
	var sin_p1 := sin(phi1)
	var cos_p1 := cos(phi1)
	var tan_p1 := tan(phi1)
	var c1 := WGS84_EP2 * cos_p1 * cos_p1
	var t1 := tan_p1 * tan_p1
	var denom := 1.0 - WGS84_E2 * sin_p1 * sin_p1
	var n1 := WGS84_A / sqrt(denom)
	var r1 := WGS84_A * (1.0 - WGS84_E2) / pow(denom, 1.5)
	var d := x / (n1 * UTM_K0)
	var phi := phi1 - (n1 * tan_p1 / r1) * (d * d * 0.5 - (5.0 + 3.0 * t1 + 10.0 * c1 - 4.0 * c1 * c1 - 9.0 * WGS84_EP2) * pow(d, 4) / 24.0 + (61.0 + 90.0 * t1 + 298.0 * c1 + 45.0 * t1 * t1 - 252.0 * WGS84_EP2 - 3.0 * c1 * c1) * pow(d, 6) / 720.0)
	var lam := deg_to_rad(UTM48_LON0_DEG) + (d - (1.0 + 2.0 * t1 + c1) * pow(d, 3) / 6.0 + (5.0 - 2.0 * c1 + 28.0 * t1 - 3.0 * c1 * c1 + 8.0 * WGS84_EP2 + 24.0 * t1 * t1) * pow(d, 5) / 120.0) / cos_p1
	return {"lat": rad_to_deg(phi), "lon": rad_to_deg(lam)}


static func format_google_maps(pos: WorldPosition, meta: Dictionary) -> String:
	var ll := to_google_maps(pos, meta)
	return "%.6f, %.6f" % [float(ll["lat"]), float(ll["lon"])] if not ll.is_empty() else ""


static func get_province_name(pos: WorldPosition, meta: Dictionary) -> String:
	var ll := to_google_maps(pos, meta)
	if ll.is_empty():
		return ""
	var lat := float(ll["lat"])
	var lon := float(ll["lon"])
	var best_vn := ""
	var best_vn_d2 := INF
	for entry: Array in PROVINCES:
		var dlat := lat - float(entry[0])
		var dlon := (lon - float(entry[1])) * 0.95
		var d2 := dlat * dlat + dlon * dlon
		if d2 < best_vn_d2:
			best_vn_d2 = d2
			best_vn = String(entry[2])

	var best_asia := ""
	var best_asia_d2 := INF
	for entry: Array in ASIA_CITIES:
		var dlat := lat - float(entry[0])
		var dlon := (lon - float(entry[1])) * cos(deg_to_rad(clampf(lat, -70.0, 70.0)))
		var d2 := dlat * dlat + dlon * dlon
		if d2 < best_asia_d2:
			best_asia_d2 = d2
			best_asia = "%s · %s" % [String(entry[2]), String(entry[3])]

	# Keep exact VN province resolution when inside/near Vietnam
	if best_vn_d2 <= 1.6 and best_vn_d2 <= best_asia_d2 * 1.15:
		return best_vn
	return best_asia if best_asia != "" else best_vn


static func format_location(pos: WorldPosition, meta: Dictionary) -> String:
	var gps := format_google_maps(pos, meta)
	if gps == "":
		return ""
	var prov := get_province_name(pos, meta)
	return "%s (%s)" % [prov, gps] if prov != "" else gps
