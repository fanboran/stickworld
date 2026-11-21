extends RefCounted
## hd2d_interior_layout.gd —— 内景层落位数学（纯逻辑，无场景依赖）。
##
## 把内景 _back PNG 落进 HD-2D 卡组合：quad 尺寸/位置由**统一公式**从图幅与
## 卡元数据推导，零 per-def 魔法数字（验收口径）。推导规则（资产无 pivot
## 元数据，规则由烘端帧式反推，源码锚 `tools/blender_buildings/probe_interiors.py`）：
##
## 1. **比例**：内景烘于 yaw=0/tilt=20°、zoom=1 → **1 PNG px = 1 建模 px**，
##    1 格 = 32 建模 px（与 cards.json 的 zoom2/units=px/2 同一记账口径）。
##    内景 quad 世界尺寸 = 图幅 px ÷ 32 × scale（格）。
## 2. **水平**：烘端取景 = 内容 bbox + 固定 pad（侧 38 / 上 30 / 下 38），建筑
##    关于 x=0 对称 → **画幅中心 ≈ 建筑中心**（对齐台账 back_c_err ≤ 1.5px）。
##    内景画幅中心 x 直取卡位 x（卡画幅同为内容居中式）。
## 3. **垂直**：内容 bbox 底缘 = 内景地板前沿（最低内容），把它**钉在卡底贴地
##    基线** (x, ground, z_off) 上——内景地板前缘与卡墙脚线重合，读作"地板
##    抵到前墙切面"，且保证零内容悬到基线之下。
## 4. **缩放 scale = min(1, 卡格宽×32 ÷ 内容宽, 卡可见高 ÷ 内容高)**：
##    只缩不放——卡比基准档宽（warehouse_w16 等）时内景按基准档居中（规格
##    《建筑室内结构》§2.2"基准档居中+两侧补缝"），卡比基准档窄（house_w8
##    等宽檐窄墙卡）时按格宽缩入。20°（内景）vs 26°（卡）机位差带来的 ~4.4%
##    竖向比例差含在这条近似里（已知误差，HD-2D街景系统 §6.7 记档）。
## 5. **深度**：内景 quad 与卡同 cam basis（平行面），沿视轴法向后移
##    SEP_CELLS 防与卡共面 z-fighting；常驻于 bg 卡之前、街具/角色之后，
##    遮挡全交深度测试（内景 quad 不写影、卡淡出后不写深度，见域组件）。

const PX_PER_CELL := 32.0        # 内景烘焙记账口径：1 格 = 32 建模 px
const SEP_CELLS := 0.12          # 内景面与卡面的视轴退避（格，≈3px 防共面闪烁）
const MIN_SCALE := 0.05          # 缩放下限（极端不匹配兜底，防 0）
const WALK_BACK_Y := 516.0       # 行走带后界 px（墙脚线 z=0 映射，与 solids 同源）
const PX_PER_CELL_ENGINE := 24.0 # 引擎换轨口径：1 格 = 24 引擎单位（2D px 映射）

## alpha 内容包围盒（Godot 行序：y 向下）。阈值与烘端对齐门禁一致（alpha>0.06）。
static func alpha_bbox(img: Image, threshold: float = 0.06) -> Rect2i:
	var rect := Rect2i(0, 0, 0, 0)
	if img == null or img.is_empty():
		return rect
	if img.get_format() != Image.FORMAT_RGBA8:
		img = img.duplicate()
		img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	var data := img.get_data()
	var row_bytes := w * 4
	var x0 := w
	var x1 := -1
	var y0 := h
	var y1 := -1
	for y in h:
		var row0 := y * row_bytes
		for i in range(0, row_bytes, 4):
			if data[row0 + i + 3] > int(threshold * 255.0):
				var x := i / 4
				if x < x0:
					x0 = x
				if x > x1:
					x1 = x
				if y < y0:
					y0 = y
				if y > y1:
					y1 = y
	if x1 < 0:
		return rect
	return Rect2i(x0, y0, x1 - x0 + 1, y1 - y0 + 1)


## 落位求解：返回 {size: Vector2(格), pos: Vector3(世界), scale: float}。
## 入参：img_size 图幅 px / bbox 内容包围盒 px / card_cells 卡占位格宽 /
## card_visual_units 卡可见高（建模 px，units×(1−base_cut)）/ x,z_off,ground
## 卡落位三元组（hd2d_cards._spawn_card 同源）/ tilt_deg 卡机位俯角（26°）。
static func place(img_size: Vector2i, bbox: Rect2i, card_cells: float,
		card_visual_units: float, x: float, z_off: float, ground: float,
		tilt_deg: float) -> Dictionary:
	var content_w := float(bbox.size.x)
	var content_h := float(bbox.size.y)
	if content_w < 1.0 or content_h < 1.0:
		return {"size": Vector2.ZERO, "pos": Vector3.ZERO, "scale": 0.0,
			"ok": false}
	# 只缩不放：卡格宽与卡可见高双约束取小（规则 4）
	var scale: float = minf(1.0, card_cells * PX_PER_CELL / content_w)
	scale = minf(scale, card_visual_units / content_h)
	scale = clampf(scale, MIN_SCALE, 1.0)
	var size := Vector2(float(img_size.x), float(img_size.y)) / PX_PER_CELL * scale
	# 画幅中心 → 内容底缘的距离（格，正=底缘在中心下方）；规则 3 钉基线
	var d: float = (float(bbox.end.y) - float(img_size.y) * 0.5) / PX_PER_CELL * scale
	var t := deg_to_rad(tilt_deg)
	var pos := Vector3(x, ground + cos(t) * d, z_off - sin(t) * d)
	# 沿视轴法向（cam basis Z 列）后退 SEP_CELLS：与卡面平行不共面
	pos -= Vector3(0.0, sin(t), cos(t)) * SEP_CELLS
	return {"size": size, "pos": pos, "scale": scale, "ok": true}


## 交互区 2D 矩形（px）：x = 卡位 ± 半占位格宽；y = 墙脚基线 −BACK … +FRONT
## （玩家撞在建筑地基带前沿外，trigger 带 = 走近门脸的一段，口径同
## building_exterior InteractionZone"覆盖玩家能看到并想站的位置"）。
static func zone_rect(x: float, z_off: float, half_cells: float,
		back_px: float = 24.0, front_px: float = 200.0) -> Rect2:
	var baseline := WALK_BACK_Y + z_off * PX_PER_CELL_ENGINE
	var half_w := half_cells * PX_PER_CELL_ENGINE
	return Rect2(x * PX_PER_CELL_ENGINE - half_w, baseline - back_px,
		half_w * 2.0, back_px + front_px)
