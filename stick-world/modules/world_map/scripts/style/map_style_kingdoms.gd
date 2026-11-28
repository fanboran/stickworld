extends Node2D
## L3「王国标注层」（风格化地表的同目录件）：十大王国/势力的旗帜 + 名牌，画在世界坐标上、
## **屏幕尺寸恒定**（随相机缩放反向缩放）——拉远时一眼认出十家，拉近时让位给城市标注。
##
## 真相源 = modules/world_map/data/kingdoms.json（主辅色 / 旗形 / 徽记 / 王国 ↔ 地块）与它指向的
## 旗帜图集（tools/worldgen/style/flag_bake.py 按表绘制）。本文件不持任何色值，颜色全部读表
## （名牌墨底 = 表里的 ink，与旗面描边同一个色）。表 / 图集缺失时本层空转（不画、不报错）。
##
## 王国归属对任何调用方开放（static）：政权按**都城所在地块**归王国（世界观 §六的地块表）。
##
## 挂载：MapStyleBase.on_style_state 在 L3 宿主上挂一次（宿主文件行数在棘轮上，不在宿主里加行）；
## 作为宿主的子节点，画在宿主自绘内容之上。不写 class_name（与 map_style_base.gd 同款，防全局类循环引用）。
##
## 版位：旗在锚点右上（底边离锚点四分之一个旗高），名牌在锚点下方——锚点处的城市 / 都城标记
## 不被压住；旗 / 名牌的屏幕矩形经 screen_reserve_rects 交给地图标注层，政权名同屏让位。

const TABLE_PATH := "res://modules/world_map/data/kingdoms.json"
const NODE_NAME := "KingdomLayer"

## 旗面屏幕宽（像素）；高按图集格的宽高比
const FLAG_W := 44.0
## 旗位（屏幕像素）：锚点右上——底边离锚点四分之一个旗高，左边离锚点 FLAG_SIDE_GAP。
## 两级偏移一起让开锚点本身（锚点处的城市 / 都城标记不被旗压住）
const FLAG_DROP := 0.25
const FLAG_SIDE_GAP := 12.0
## 名牌字号 / 内边距 / 与锚点的间距（屏幕像素；绘制时 × 缩放倒数换世界单位）
const NAME_SIZE := 15
const PLATE_PAD := Vector2(7.0, 4.0)
const PLATE_GAP := 4.0
## 相机缩放（屏幕像素 / 世界像素）超过此值不再画旗 / 名牌——L3 整图适配约 0.13
const FLAG_MAX_SCALE := 0.9
const NAME_MAX_SCALE := 0.32
const PLATE_ALPHA := 0.86
const PLATE_BORDER := 2.0

## ── 静态持有（进程级只读缓存）：王国表 + 一张图集贴图。
## 全局唯一、内容与磁盘资源同源、无清理出口（清了只触发重读盘）。
static var _table: Dictionary = {}
static var _atlas: Texture2D = null
static var _by_region: Dictionary = {}
static var _loaded := false

## [{kingdom: Dictionary, pos: Vector2, cell: Rect2}]
var _entries: Array = []


## 王国表（缺失返回空字典）
static func table() -> Dictionary:
	_ensure_loaded()
	return _table


static func kingdoms() -> Array:
	return table().get("kingdoms", [])


## 地块所在的王国（表里的 regions；无归属返回空字典）
static func kingdom_of_region(label: int) -> Dictionary:
	_ensure_loaded()
	return _by_region.get(label, {})


## 政权所属的王国：都城城块所在的地块 → 王国（都城不在 l3 数据里 / 无归属返回空字典）
static func kingdom_of_state(l3, state: Dictionary) -> Dictionary:
	var capital := str(state.get("capital", ""))
	if capital.is_empty() or l3 == null:
		return {}
	var tile: Dictionary = l3.get_city_tile(int(capital.rsplit("_", true, 1)[1]))
	return kingdom_of_region(int(tile.get("region", 0)))


## 第 index 面旗在图集里的矩形
static func atlas_region(index: int) -> Rect2:
	var atlas: Dictionary = table().get("atlas", {})
	var cell: Array = atlas.get("cell", [1, 1])
	var size := Vector2(float(cell[0]), float(cell[1]))
	return Rect2(size * Vector2(float(index % int(atlas.get("columns", 1))), float(index / int(atlas.get("columns", 1)))), size)


static func atlas() -> Texture2D:
	_ensure_loaded()
	return _atlas


## 按表与 L3 世界数据装配标注点：有领地的王国落在**最大地块**的质心（多地块王国的面积加权
## 平均会掉进海里），无领地的行会落在表里的派生锚点。2048 级坐标 → 世界坐标。
func setup(l3) -> void:
	_entries.clear()
	var by_label := {}
	for r in (l3.regions as Array):
		by_label[int((r as Dictionary).get("label", 0))] = r
	var k := float(l3.size) / 2048.0
	var ks := kingdoms()
	for i in ks.size():
		var kd: Dictionary = ks[i]
		var pos := Vector2.ZERO
		var anchor: Variant = kd.get("anchor_2048")
		if anchor is Array and (anchor as Array).size() >= 2:
			pos = Vector2(float(anchor[0]), float(anchor[1])) * k
		else:
			var best: Dictionary = {}
			for label in (kd.get("regions", []) as Array):
				var r: Dictionary = by_label.get(int(label), {})
				if not r.is_empty() and int(r.get("area_px", 0)) > int(best.get("area_px", 0)):
					best = r
			if best.is_empty():
				continue
			var c: Array = best.get("centroid", [0, 0])
			pos = Vector2(float(c[0]), float(c[1])) * k
		_entries.append({"kingdom": kd, "pos": pos, "cell": atlas_region(i)})
	set_process(not _entries.is_empty())
	visible = not _entries.is_empty()
	queue_redraw()


## 相机缩放（屏幕像素 / 世界像素）。与 world_map 其余代码同一条读法：经宿主的 camera.get_zoom()
## （MapLabelLayer / WarMarkerLayer 同款）。MapCamera 把缩放写在宿主节点的 scale / position 上，
## 视口画布变换恒为单位阵——读视口变换恒得 1，层会把自己永久藏起来。宿主没挂相机按 1.0（不显示）
func _zoom() -> float:
	var host := get_parent()
	if host == null:
		return 1.0
	var cam: Variant = host.get("_camera")
	if cam != null and cam.has_method("get_zoom"):
		return float(cam.get_zoom())
	return 1.0


## 相机一直在动、缩放决定显隐——每帧重绘（十个条目量级）
func _process(_delta: float) -> void:
	visible = _zoom() <= FLAG_MAX_SCALE
	queue_redraw()


func _draw() -> void:
	var tex := atlas()
	var z := _zoom()
	if tex == null or z <= 0.0 or z > FLAG_MAX_SCALE or _entries.is_empty():
		return
	var inv := 1.0 / z
	var ink := Color.html(str(table().get("ink", "#1F3347")))
	var show_names := z <= NAME_MAX_SCALE
	var font := SketchFonts.hand()
	for i in _entries.size():
		var kd: Dictionary = (_entries[i] as Dictionary).kingdom
		var primary := Color.html(str(kd.get("primary", "#808080")))
		var secondary := Color.html(str(kd.get("secondary", "#808080")))
		# 旗：锚点右上（几何见 flag_rect）
		draw_texture_rect_region(tex, flag_rect(i, z), (_entries[i] as Dictionary).cell)
		if not show_names or font == null:
			continue
		# 名牌：锚点下方，墨底 + 王国主色描边 + 辅色字；尺寸全按屏幕像素口径（矩形 /
		# 字号 / 描边 / 内边距一律 ÷zoom）——不换算是世界单位尺寸，适配档下只剩十来像素
		var text := str(kd.get("name", ""))
		var plate := name_plate_rect(i, z)
		draw_rect(plate, Color(ink, PLATE_ALPHA), true)
		draw_rect(plate, primary, false, PLATE_BORDER * inv)
		var origin := plate.position + (PLATE_PAD + Vector2(0.0, font.get_ascent(NAME_SIZE))) * inv
		draw_string(font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_SIZE * inv, secondary)


## 旗在屏幕上的尺寸（像素）：宽 = FLAG_W，高按图集格的宽高比
func _flag_screen_size() -> Vector2:
	var cell: Rect2 = (_entries[0] as Dictionary).cell
	return Vector2(FLAG_W, FLAG_W * cell.size.y / cell.size.x)


## 旗矩形（世界坐标；z = 屏幕像素 / 世界像素）。锚点右上：底边离锚点四分之一个旗高、
## 左边离锚点 FLAG_SIDE_GAP 像素——锚点处的城市 / 都城标记留在旗外
func flag_rect(index: int, z: float) -> Rect2:
	if index < 0 or index >= _entries.size() or z <= 0.0:
		return Rect2()
	var size := _flag_screen_size()
	var pos: Vector2 = (_entries[index] as Dictionary).pos
	var off := Vector2(FLAG_SIDE_GAP, -size.y * (1.0 + FLAG_DROP))
	return Rect2(pos + off / z, size / z)


## 名牌矩形（世界坐标）：锚点下方水平居中的文字盒 + 内边距，屏幕像素恒定的尺寸。
## 名字越长板越宽；字体缺失时只剩内边距（绘制侧同时按 font == null 跳过画字）
func name_plate_rect(index: int, z: float) -> Rect2:
	if index < 0 or index >= _entries.size() or z <= 0.0:
		return Rect2()
	var text := str(((_entries[index] as Dictionary).kingdom as Dictionary).get("name", ""))
	var font := SketchFonts.hand()
	var text_size := Vector2.ZERO
	if font != null:
		text_size = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_SIZE)
	var size := text_size + PLATE_PAD * 2.0
	var pos: Vector2 = (_entries[index] as Dictionary).pos
	return Rect2(pos + Vector2(-size.x * 0.5, PLATE_GAP) / z, size / z)


## 本层当前在屏幕上占的位置（旗 + 名牌，屏幕矩形；z / off 与标注层同口径）。
## 由地图标注层在贪心避让前排进占位集：王国旗 / 名牌是比政权名更高一层的标注，同屏相撞时
## 让位的是政权名。z 超过 FLAG_MAX_SCALE（本层整个隐藏）→ 空表；名牌未显示 → 只让旗。
func screen_reserve_rects(z: float, off: Vector2) -> Array[Rect2]:
	var out: Array[Rect2] = []
	if z <= 0.0 or z > FLAG_MAX_SCALE or _entries.is_empty():
		return out
	var show_names := z <= NAME_MAX_SCALE
	for i in _entries.size():
		var fr := flag_rect(i, z)
		out.append(Rect2(fr.position * z + off, fr.size * z))
		if show_names:
			var pr := name_plate_rect(i, z)
			out.append(Rect2(pr.position * z + off, pr.size * z))
	return out


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	if not FileAccess.file_exists(TABLE_PATH):
		push_warning("MapStyleKingdoms 王国表缺失 " + TABLE_PATH)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(TABLE_PATH))
	if not parsed is Dictionary:
		push_warning("MapStyleKingdoms 王国表不是 JSON 对象 " + TABLE_PATH)
		return
	_table = parsed
	for kd in kingdoms():
		if not (kd is Dictionary):
			continue
		for label in ((kd as Dictionary).get("regions", []) as Array):
			_by_region[int(label)] = kd
	var atlas_path := str((table().get("atlas", {}) as Dictionary).get("file", ""))
	if ResourceLoader.exists(atlas_path):
		_atlas = load(atlas_path)
	else:
		push_warning("MapStyleKingdoms 旗帜图集缺失 " + atlas_path)
