extends RefCounted
## hd2d_street_placer.gd —— HD-2D 摆街域组件（hd2d_world 职责拆分）。
##
## 职责：把"什么卡摆在哪"一次算清并落到 3D 场景——前排意图表与摆位求解器
## （_resolve_front_row 画面宽推挤+整格吸附）、街具道具与自然物卡摆放（手摆表 /
## 布局 plan / 战场分支）、建造系统补背景楼入口（spawn_bg_for_front）与布局查询
## （get_layout_props / get_layout_width）。背景三层（专用池选卡/高度带/补缝/基线）
## 归子域 hd2d_backdrop_layout.gd；碰撞区间账本（_prop_solids/_clutter_occ）归门面
## solids 域，本组件只写账。
##
## 约定：w = 宿主门面（hd2d_world）回引，_ready 时注入；组件间经 w 互访成员属
## 模块内部自由域，模块对外契约仍只有 modules/hd2d/api.gd 的 duck 面。

var w: Node3D = null   # 门面回引（_ready 注入；禁循环 preload 故不标门面类型）
const FrontRowScript := preload("res://modules/hd2d/scripts/placer/hd2d_front_row.gd")
## 后层露空补位规划（纯函数子域：目标看前层墙体露空、落位看本层画面槽）
const GapFill := preload("res://modules/hd2d/scripts/placer/hd2d_gap_fill.gd")
const Hd2dStageModel := preload("res://modules/hd2d/scripts/depth/hd2d_stage_model.gd")
const BackdropLayout := preload("res://modules/hd2d/scripts/placer/hd2d_backdrop_layout.gd")
const Hd2dAtmosphere := preload("res://modules/hd2d/scripts/depth/hd2d_atmosphere.gd")
var _front_row_inst = null
var _backdrop_inst = null

## 手摆主街/战场卡表与摆位意图表（纯数据域，随 hd2d_street_tables.gd；
## 本文件只留求解/摆放逻辑；别名保持既有引用名不变）
const Tables := preload("res://modules/hd2d/scripts/placer/hd2d_street_tables.gd")
const PROPS: Array = Tables.PROPS
const BF_PROPS: Array = Tables.BF_PROPS
const FRONT_ROW: Array = Tables.FRONT_ROW


## 当前层各卡卡底 z 的采样（层结束取中位数写进 w._bg_base_z）
var _bg_base_samples: Array = []

## 前排摆位求解器（原型兜底路径；游戏内前排来自 CityGen 整格吸附）：
##   1. 意图表的锚点只是"想要的位置"，占位/间隙一律用**画面宽**（cards.json
##      units 的数据包围盒）计算——重叠在求解阶段就不可能出现；
##   2. 中心吸附整格 + 左→右整格步进推挤（创始人 2026-09-15：位置必须整格
##      摆放；保底间隙 0.6 格由整格步距 ≥1 格兑现，间隙承诺不破）。
func _resolve_front_row(intent: Array) -> Array:
	var MIN_GAP := 0.6
	var out: Array = []
	var prev_right := -INF
	for e: Variant in intent:
		var card: String = str(e["card"])
		var cw: float = w.cards._cw(card)
		if cw < 1.0:
			cw = 8.0   # 卡元数据缺失兜底（_cw 同口径）
		var x: float = roundf(float(e["x"]))
		# 推挤保底：不小于"前栋右缘 + 间隙 + 本栋半宽"的最小整格
		x = maxf(x, prev_right + MIN_GAP + cw * 0.5)
		x = ceilf(x)
		prev_right = x + cw * 0.5
		out.append({"card": card, "x": x, "z": e.get("z", 0.6),
			"door": bool(e.get("door", false))})
	return out


func _median(arr: Array) -> float:
	if arr.is_empty():
		return 0.0
	var a := arr.duplicate()
	a.sort()
	return float(a[a.size() / 2])


## 从 list[ci] 起顺位找第一张**画面宽 ≤ room** 的卡（放得下才用）；找不到返回 ""。
## 背景"缝"按卡画面宽算（含出檐），cottage_w6 画面 ~9.1 格、townhouse_w12 ~15.9 格。
func _pick_card(list: Array, ci: int, room: float) -> String:
	for k in list.size():
		var c: String = str(list[(ci + k) % list.size()])
		var cw: float = w.cards._cw(c)
		if cw < 1.0 or cw <= room:
			return c
	return ""


## 已占用区间 [x0,x1] 的补集（在 [lo,hi] 内）——用于"后层插前层缝"
func _gaps(occ: Array, lo: float = -40.0, hi: float = 40.0) -> Array:
	var s := occ.duplicate()
	s.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	var out := []
	var cur := lo
	for iv in s:
		if float(iv[0]) > cur + 0.5:
			out.append([cur, float(iv[0])])
		cur = maxf(cur, float(iv[1]))
	if cur < hi - 0.5:
		out.append([cur, hi])
	return out


## 前排摆位子域懒初始化（组件持有宿主回引，_ready 前不构造）
func _front_row():
	if _front_row_inst == null:
		_front_row_inst = FrontRowScript.new()
		_front_row_inst.setup(self)
	return _front_row_inst


func _backdrop():
	if _backdrop_inst == null:
		_backdrop_inst = BackdropLayout.new()
		_backdrop_inst.setup(self)
	return _backdrop_inst


func _place_rows() -> void:
	_front_row().place()   # 前排摆位子域（意图表/布局 row0 → 落卡 + 占用账）
	_backdrop().place()     # 后景三层子域（专用池/高度带/补缝/基线）


## 背景卡 = skyline 卡 + 按层距离染色；同时**实测卡底世界 z**（供层基线辅助线与
## 底衬远端对齐）。卡底贴地落位后底边 z = 层 z 本身；ground=台面标高——
## 后景楼站在城内地面上（与建筑带同高，创始人 2026-09-15）。
## 背景横向跨度账（_bg_span_x：草地条远端覆盖依据）在此统一记账——三路
## 供卡（布局 row1/row2、补缝、手摆自由铺）都经本函数，不再各分支自记。
func _spawn_bg_card(card: String, x: float, lz: float, tint: Color) -> void:
	# 墙前留白硬闸（debug 断言）：背景卡的**完整画面**不得压进墙体。
	# 所有落卡路径（布局 row1/row2、补缝、手摆自由铺、加建补楼）都经本函数，
	# 任何一条绕过夹紧都会在这里当场炸出来。
	assert(BackdropLayout.card_clears_wall(w._wall_x(), w.WALL_T, x, w.cards._cw(card)),
			"[hd2d] 背景卡穿墙: %s x=%.2f w=%.2f wall_x=%.2f" % [
				card, x, w.cards._cw(card), w._wall_x()])
	var mi: MeshInstance3D = w.cards._spawn_card(card, x, lz, true, w.PLAT_H)
	if mi == null:
		return
	(mi.material_override as ShaderMaterial).set_shader_parameter("tint", tint)
	_bg_base_samples.append(lz)
	w._bg_span_x = maxf(w._bg_span_x, absf(x) + w.cards._cw(card) * 0.5)


## 前排加建时补背景楼（建造系统事件接线入口；初始生成走 _place_rows）：
## 只补 bg1 主天际线——bg2 是地平线补缝位，由遮挡关系自然成立，不随加建补
func spawn_bg_for_front(front_card: String, fx: float) -> void:
	_backdrop().spawn_for_front(fx)   # 只补 bg1 一张，仍走专用池

func _place_props() -> void:
	if w.battlefield and not w.resource_field:
		for e in BF_PROPS:
			_spawn_prop(str(e["card"]), float(e["x"]), float(e.get("z", 5.0)), false)
		return
	if not w._layout.is_empty():
		for e: Variant in w._layout.get("props", []):
			_spawn_prop(str(e["card"]), float(e["x"]), float(e.get("z", 5.0)),
					bool(e.get("plat", false)))
			# 占格件（CityGen 杂物）：并进 F3 建筑辅助线——左右边界双黄线 +
			# 紫占地带，与建筑同口径；碰撞仍走 _prop_solids 点障碍
			if float(e.get("occ_cells", 0.0)) > 0.0:
				var oc_y: float = Hd2dPlacement.ground_y(float(e.get("z", 5.0)))
				var oc_x0: float = float(e["x"]) - float(e["occ_cells"]) * 0.5
				w._clutter_occ.append([oc_x0, oc_x0 + float(e["occ_cells"]),
						oc_y - 26.0, oc_y + 26.0])
		return
	for e in PROPS:
		_spawn_prop(str(e["card"]), float(e["x"]), float(e["z"]), bool(e.get("plat", true)))


## 道具卡：与建筑卡同一套 anchor 落位（基座落 z_off 平面；plat 版再加台面高）。
func _spawn_prop(card: String, x: float, z_off: float, plat: bool) -> MeshInstance3D:
	var meta: Dictionary = w._props.get(card, {})
	if meta.is_empty():
		push_warning("[hd2d] 无此道具卡: " + card)
		return null
	var units: Array = meta["units"]
	var q := QuadMesh.new()
	q.size = Vector2(float(units[0]) * w.S, float(units[1]) * w.S)
	var mi := MeshInstance3D.new()
	mi.mesh = q
	# 卡底贴地落位（创始人 2026-09-14 修穿模）：道具卡的 anchor 是"画面中心对应点"，
	# 沿用建筑卡公式会让卡底按半高入地。地面高 = 台面(0.65) 或 路面(0)。
	# 台面只认台面带（z<2.0）：台面带外（路面）的 plat 在此强制回路面。
	if z_off >= 2.0:
		plat = false
	var ground: float = w.PLAT_H if plat else 0.0
	var half: float = float(units[1]) * w.S * 0.5
	var t: float = deg_to_rad(w.TILT_DEG)
	# 卡底留白下沉（创始人 2026-09-15：浮空摆件）——alpha 扫描卡底透明行，
	# 卡内容实际落到地面（留白比例每卡只扫一次，缓存）
	mi.position = Vector3(x, ground + cos(t) * half
			- w.cards._card_bottom_pad(card, w._props, w.PROP_DIR),
			z_off - sin(t) * half)
	mi.basis = w.cards._cam_basis()
	var m := ShaderMaterial.new()
	m.shader = w.CARD_SHADER
	m.set_shader_parameter("albedo_tex", w._tex_abs(w._temp + w.PROP_DIR + card + ".png"))
	# 夜版道具卡缺失回退日版（街边小物件夜里的月光来自 Blender 烘的夜版贴图）
	var prop_night: Texture2D = w._tex_abs_soft(w._temp + w.PROP_DIR + card + "_night.png")
	if prop_night == null:
		prop_night = w._tex_abs(w._temp + w.PROP_DIR + card + ".png")
	m.set_shader_parameter("albedo_night_tex", prop_night)
	m.set_shader_parameter("glow_tex", w._tex_abs(w._temp + w.PROP_DIR + card + "_glow.png"))
	var px: Array = meta.get("px", [128, 128])
	m.set_shader_parameter("tex_px", Vector2(float(px[0]), float(px[1])))
	m.set_shader_parameter("relief", 4.5)
	m.set_shader_parameter("alpha_cut", 0.4)
	m.set_shader_parameter("glow_energy", 0.0)
	m.set_shader_parameter("tint", Color(1, 1, 1))
	w.cards._card_mats.append(m)
	mi.material_override = m
	mi.name = "Prop_" + card
	w._prop_root.add_child(mi)
	# 实心区间（格）：卡宽收窄 15%；细杆件（灯笼）不挡人。
	# 道具是台面/路面上的点障碍——碰撞只在其纵深带附近（z→y 窄带），
	# 不挡整条行走带（玩家/NPC 从前景绕过去）。
	# 纵深带=卡底贴地基线向街心延伸 [y_c−52, y_c]（2026-09-16：此前基线前后
	# 各跨 26，前缘伸到基线前方，角色在基线前 ~38px（26+脚框半宽 12）就被
	# 挡住——观感"碰撞箱向下偏移 ~32px"（38·ez@113% 档），创始人指认）。
	if card != "lantern":
		var half_w: float = float(units[0]) * w.S * 0.5 * 0.85
		var y_c: float = Hd2dPlacement.ground_y(z_off)
		w._prop_solids.append([x - half_w, x + half_w, y_c - 52.0, y_c])
	return mi


## 露天工位点（宿主转发给 TownLife 露天工位 duck）：台面上的铁砧=铁匠工位。
## 返回 2D 行走带坐标（z → y 近似映射同摆街落位）。
func get_open_work_sites() -> Array:
	var out: Array = []
	for e in PROPS:
		if str(e["card"]) == "anvil":
			out.append({
				"pos": Vector2(float(e["x"]) * 24.0, Hd2dPlacement.ground_y(float(e["z"]))),
				"work_site_def": "smithy_lv1",
			})
	return out


## 布局道具表（宿主工位/NPC 出生点推导用；手摆模式返回空）
func get_layout_props() -> Array:
	return w._layout.get("props", []) if not w._layout.is_empty() else []


## 布局驱动模式的街宽（格）；手摆主街返回 0（宿主用 tscn 边界）
func get_layout_width() -> float:
	if not w._layout.is_empty():
		return float(w._layout.get("width_cells", 96.0))
	return 0.0
