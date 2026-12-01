extends RefCounted
## Web 作品集切片的「可下钻地区」描边（全 static，宿主渲染器第一参）。
##
## 导出包只带核心 L2/L1 包，其余地区点下去没有数据；用一层琥珀描边把可下钻的
## 地区直接画出来，不靠说明文字。颜色/线宽沿用 StickTokens 强调色，屏幕像素口径
## （÷zoom），与地图其余描边同规则。

const COLOR := StickTokens.ACCENT
const WIDTH := 3.5


## 在 renderer 的画布上描出 ids（形如 region_006）对应地区的陆地轮廓。
static func draw_supported(canvas: CanvasItem, data, ids: PackedStringArray, zoom: float) -> void:
	if data == null or ids.is_empty():
		return
	var w := WIDTH
	if zoom > 0.0001:
		w = WIDTH / zoom
	var col := Color(COLOR, 0.85)
	for r in data.regions:
		var rd: Dictionary = r
		var rid := "region_%03d" % int(rd.get("label", 0))
		if not ids.has(rid):
			continue
		var polys: Array = rd.get("land_polygons", [rd.get("land_polygon", [])])
		for poly in polys:
			var pts := PackedVector2Array()
			for pp in poly:
				pts.append(pp if pp is Vector2 else Vector2(pp[1], pp[0]))
			if pts.size() < 2:
				continue
			pts.append(pts[0])
			canvas.draw_polyline(pts, col, w, true)
