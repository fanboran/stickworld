class_name SiegeStructure
extends Node2D
## 攻城结构体 —— 城墙/城门/云梯/攻城塔/冲车/投石车/巷战房屋的战斗侧基座。
##
## 双层表达（逻辑面 + 视觉面）：
##   逻辑面（本节点 2D）：HP/阵营/阻挡 x 带/攀登通道/器械动线——攻城机制的
##   单一真相源，全部走 DamagePipeline 单入口；结构不入 BattleInstance 的
##   faction 单位列表（胜负清点只数士兵）。阻挡带与攀登通道都只在结构自身的
##   纵深带（z_span）内生效。
##   视觉面：墙段/城门/房屋 = HD-2D 3D 侧实体（生产同款石盒墙 run +
##   gatehouse/民居烘卡，经地图 `_hd` duck 落卡，见 Hd2dAPI.spawn_card_at /
##   spawn_wall_run）；器械（云梯/塔/冲车/投石车）= 2D 木构件拼装
##   （siege_visuals.gd，TextureGenAPI 木纹 CPU 贴图——building_kit 构件词汇）。
##   损毁表现 = 就地 dressing（碎块/破门洞/尘土），不做整屏染色。
##
## kind      阻挡  可破坏  阵营  语义
## wall      ✓     ✓(×0.3)  守方  城墙段：z 向石盒 run，破段即洞
## gate      ✓     ✓(×0.3)  守方  城门：守城战胜利目标（02-战斗 §八-A），破门=巷战
## house     ✓     ✓(×0.3)  守方  巷战房屋：掩体+可破坏（城内民居/商铺卡）
## ladder    ✗     ✓        攻方  云梯：贴墙架设=该处开出攀登通道
## tower     ✓(行进中) ✓    攻方  攻城塔：推到墙边展开=攀登通道（行进中挡道）
## ram       ✗     ✓        攻方  冲车：对城门重击（破门主力）
## catapult  ✗     ✓        攻方  投石车：远程抛石压制（落点 AOE+器械伤）

## 结构种类
const KIND_WALL := "wall"
const KIND_GATE := "gate"
const KIND_HOUSE := "house"
const KIND_LADDER := "ladder"
const KIND_TOWER := "tower"
const KIND_RAM := "ram"
const KIND_CATAPULT := "catapult"

## 阻挡通行的种类（存续期=障碍物；死亡即移出）
const BLOCKING_KINDS: Array = [KIND_WALL, KIND_GATE, KIND_HOUSE, KIND_TOWER,
		"wall_end"]
## 建筑（吃 ×0.3 钝化的种类——入 group "building"）
const BUILDING_KINDS: Array = [KIND_WALL, KIND_GATE, KIND_HOUSE, "wall_end"]
## 登城通道提供者（架设/展开后在所属墙段开攀登点）
const PASSAGE_KINDS: Array = [KIND_LADDER, KIND_TOWER]
## 攀登通道纵深余量（px）：通道放行时在自身 z_span 两侧再外扩的量
const PASSAGE_DEPTH_PAD: float = 12.0
## 攀登通道 x 余量（px）：通道 x 带在自身 half_w 两侧再外扩的量
const PASSAGE_X_PAD: float = 30.0
## 城门视觉卡（gatehouse 烘卡——城门楼）
const GATE_CARD := "gatehouse_w8"
## 视觉件装配库（器械木构件/碎块/破门洞；同模块 preload）
const SiegeVis := preload("res://modules/combat/scripts/siege/siege_visuals.gd")
## 民居卡池（巷战房屋默认轮换；deploy 可逐屋点名）
const HOUSE_POOL: Array = ["house_w8", "shop_w8", "townhouse_w12", "rowhouse_w12", "cottage_w6"]

## 结构种类（setup 注入）
var kind: String = KIND_WALL
## 参战阵营（FACTION_ATTACKER=1 / FACTION_DEFENDER=2，对齐 BattleInstance 常量）
var faction_id: int = 2
## x 跨度半宽（px；障碍钳边/通道判定用）
var half_w: float = 40.0
## 视觉高（px；2D dressing/器械装配参考）
var body_h: float = 160.0
## 行走带顶/底（世界 y；setup 注入）
var band_top: float = 0.0
var band_bottom: float = 0.0
## 攻城塔专用：已展开（贴墙）= 该处开攀登通道；行进中 = 移动障碍
var deployed: bool = false
## 器械动线子域（ram/tower/catapult 的推进/重击/抛石；非器械为 null）
var engine_ai: RefCounted = null
## 所属战斗实例（死亡回调/登城通道登记用；add_child 进战斗地图时注入）
var battle: Node = null

# ── 视觉面参数（deploy 注入；缺省就地推导。除墙段纵深跨度兼作运动链钳边的
#    纵深口径外，均不影响逻辑判定）──
## 所属地图（落卡经 map._hd duck；null = 退化 2D 剪影）
var map_ref: Node = null
## 城墙档（1 夯土矮墙 / 2 标准石墙 / 3 大型石墙——spawn_wall_run 选高）
var wall_tier: int = 2
## 城墙段 z 向跨度（画布 px；0 = 未给，按锚点 ±72 兜底）——落墙 run 与运动链
## 钳边的纵深带（z_span）共用这一取值
var vis_z0_px: float = 0.0
var vis_z1_px: float = 0.0
## 房屋卡名（空 = HOUSE_POOL 按锚点 x 稳定轮换）
var house_card: String = ""

## 结构被毁（kind 参数；battle/演练场驱动订阅——破门=切巷战阶段）
signal structure_destroyed(structure: Node)

## 3D 视觉实体（墙 run / 烘卡；null = 未落或退化 2D）
var _vis3d: Node3D = null
## 损毁 dressing（碎块/破门洞；3D 侧挂 _hd）
var _dressing: Node = null
## 中度损毁已 dressing（<55% 一次性小碎块）
var _dressed_light: bool = false


## 注入结构参数（须在 add_child 前调用）：
## p_kind/p_faction/p_half_w/p_body_h/p_band_top/p_band_bottom/p_battle
func setup(p_kind: String, p_faction: int, p_half_w: float, p_body_h: float,
		p_band_top: float, p_band_bottom: float, p_battle: Node = null) -> void:
	kind = p_kind
	faction_id = p_faction
	half_w = p_half_w
	body_h = p_body_h
	band_top = p_band_top
	band_bottom = p_band_bottom
	battle = p_battle
	# 建筑/器械的 HP（资产数值口径：小位数——战斗平衡表 §攻城）
	var hp: float = 120.0
	match kind:
		KIND_WALL: hp = 200.0
		KIND_GATE: hp = 120.0
		KIND_HOUSE: hp = 40.0
		KIND_LADDER: hp = 15.0
		KIND_TOWER: hp = 60.0
		KIND_RAM: hp = 80.0
		KIND_CATAPULT: hp = 50.0
	var health := HealthComponent.new()
	health.name = "HealthComponent"
	health.max_hp = hp
	health.hp = hp
	add_child(health)
	health.died.connect(_on_died)
	# 建筑入 group（DamagePipeline._is_building_like → ×0.3 钝化）
	if kind in BUILDING_KINDS:
		add_to_group("building")
	# 器械动线（冲车/攻城塔/投石车各有推进-作业循环；云梯/墙/门/房为静物）
	if kind in [KIND_RAM, KIND_TOWER, KIND_CATAPULT]:
		engine_ai = preload("res://modules/combat/scripts/siege/siege_engine_ai.gd").new(self)


func _ready() -> void:
	# 建筑层 z=2（BuildingHost 同层约定）：单位(EntityHost z=3)行进在结构前景
	z_index = 2
	_attach_visual.call_deferred()


## 视觉装配（deferred：global_position 已就位）：
## 墙/门/房 → 3D 侧（生产石盒墙 run / 烘卡）；器械 → 2D 木构件拼装子节点。
## 无地图/_hd（单测桩、非 HD-2D 图）→ 退化 2D 剪影（_draw 兜底），零逻辑影响。
func _attach_visual() -> void:
	var pos := global_position
	match kind:
		KIND_LADDER, KIND_TOWER, KIND_RAM, KIND_CATAPULT:
			# 器械 3D 化（与单位/墙同层同地面——canvas 拼装会悬空，已退役）
			var hd: Node = _map_hd()
			if hd != null:
				_vis3d = SiegeVis.build_engine(kind, hd, pos.x, pos.y,
						half_w * 2.0 / 24.0, body_h / 24.0)
		_:
			var hd: Node = _map_hd()
			if hd == null:
				return  # 退化剪影（_draw 兜底）
			if kind == KIND_WALL:
				# 纵深跨度走 z_span（与运动链钳边同一取值——墙上画的和挡人的同一段）
				var zs: Vector2 = z_span()
				_vis3d = hd.spawn_wall_run(pos.x, zs.x, zs.y, wall_tier)
			elif kind == KIND_GATE:
				_vis3d = hd.spawn_card_at(GATE_CARD, pos.x, pos.y, {})
			elif kind == KIND_HOUSE:
				var card: String = house_card
				if card.is_empty():
					card = str(HOUSE_POOL[int(absf(pos.x)) % HOUSE_POOL.size()])
				_vis3d = hd.spawn_card_at(card, pos.x, pos.y, {})


## 地图的 HD-2D 世界（duck 探查：map_ref._hd；null = 非 HD-2D 语境）
func _map_hd() -> Node:
	if map_ref == null or not is_instance_valid(map_ref):
		return null
	return map_ref.get("_hd") if "_hd" in map_ref else null


func _draw() -> void:
	# 退化剪影（无 3D 视觉实体的场合——单测桩/非 HD-2D 图）：细描边占位
	if _vis3d != null:
		return
	var band_h: float = clampf(band_bottom - global_position.y, 40.0, 400.0)
	draw_rect(Rect2(-half_w, -body_h, half_w * 2.0, body_h + band_h),
			Color(0.5, 0.5, 0.52, 0.35), false, 2.0)


func _process(_delta: float) -> void:
	# 器械动线（冲车/攻城塔/投石车推进-作业循环；引擎暂停门由宿主树承担）
	if engine_ai != null and not is_dead():
		engine_ai.tick(_delta)
	# 攻城塔展开表现：前桥 pivot 放平（搭上墙垛；3D/2D 通吃）
	if deployed and _bridge_pending:
		_bridge_pending = false
		var vis: Node = get_node_or_null("Engine_" + kind)
		if vis == null:
			vis = get_node_or_null("EngineVisual")
		if vis != null and vis.has_meta("bridge"):
			var bp: Node = vis.get_meta("bridge")
			if bp is Node3D:
				(bp as Node3D).rotation = Vector3(0, 0, 0)
			elif bp is Node2D:
				(bp as Node2D).rotation = -0.12
	# 中度损毁 dressing（<55% 一次性小碎块；重损可读但不糊屏）
	if not _dressed_light and not is_dead():
		var health: Node = get_node_or_null("HealthComponent")
		if health != null and "hp" in health:
			var r: float = float(health.get("hp")) / maxf(float(health.get("max_hp")), 1.0)
			if r < 0.55:
				_dressed_light = true
				_spawn_dressing("light")


var _bridge_pending: bool = true


# ─────────────────────────────── 查询 API（运动链/目标选举消费）────────────────────────────────

func get_faction() -> int:
	return faction_id


func is_dead() -> bool:
	var health: Node = get_node_or_null("HealthComponent")
	return health == null or health.is_dead()


## 是否建筑（DamagePipeline 钝化判定面；group 注册同口径双保险）
func is_building() -> bool:
	return kind in BUILDING_KINDS


## 是否阻挡通行（存续的墙/门/房/行进中塔）
func blocks_movement() -> bool:
	if is_dead():
		return false
	if kind == KIND_TOWER:
		return not deployed
	return kind in BLOCKING_KINDS


## 本结构在画布域纵深（y）上的跨度 [z0, z1]（px；y 大 = 近）——运动链钳边与
## 攀登通道的纵深口径，墙段落 run 的可视跨度同取此值：vis_z0_px/vis_z1_px
## 大于 0 用它们（deploy 按战形注入的墙段 z 向跨度），缺省锚点
## global_position.y ± 72（= ±3 格）兜底。
func z_span() -> Vector2:
	var z0: float = vis_z0_px if vis_z0_px > 0.0 else global_position.y - 72.0
	var z1: float = vis_z1_px if vis_z1_px > 0.0 else global_position.y + 72.0
	return Vector2(minf(z0, z1), maxf(z0, z1))


## 纵深 y 是否落在本结构纵深带内（pad = 两侧外扩量 px）
func _in_z_span(y: float, pad: float = 0.0) -> bool:
	var zs: Vector2 = z_span()
	return y >= zs.x - pad and y <= zs.y + pad


## 本结构在纵深 y 上是不是一个开着的攀登通道（存活云梯/已展开攻城塔，且 y 落在
## 本结构纵深带外扩 PASSAGE_DEPTH_PAD 内）。y 缺省 NAN = 不看纵深。
## 通道只在自己的纵深带内放行——别处纵深的墙不因场上有活云梯而开门。运动链
## 钳边按它找「被挡障碍那一纵深上的通道器械」，has_passage_at 也以它为前提。
func is_passage_at_depth(y: float = NAN) -> bool:
	if is_dead():
		return false
	if not (kind in PASSAGE_KINDS):
		return false
	if kind == KIND_TOWER and not deployed:
		return false
	return is_nan(y) or _in_z_span(y, PASSAGE_DEPTH_PAD)


## 攀登通道的 x 半宽（px）：结构中心两侧这么宽是它的通道 x 带。
## 通道 x 带的算法只此一处——has_passage_at 量「x 是否落在通道带内」，运动链
## 钳边量「通道带与被挡障碍的障碍带是否相接」，都从这里取。
func passage_half_span() -> float:
	return half_w + PASSAGE_X_PAD


## 该 (x, y) 处是否有攀登通道（云梯/已展开的攻城塔开点；墙段死亡=墙本体移出
## 障碍表）：该纵深上本结构是开着的通道（is_passage_at_depth），且 x 落在本结构
## 的通道 x 带内。y 缺省 NAN = 不看纵深，只量 x。
func has_passage_at(x: float, y: float = NAN) -> bool:
	return is_passage_at_depth(y) and absf(global_position.x - x) <= passage_half_span()


func _on_died() -> void:
	structure_destroyed.emit(self)
	# 损毁表现（就地 dressing，不整屏染色）：
	# 城门 = 门楼石壳保留（烘卡不藏）+ 破门洞 + 碎块；其余 = 藏 3D 实体 +
	# 碎块 + 就地瓦砾卡（rubble 烘卡）；器械 = 木料散落 + 脱落轮
	if _vis3d != null and kind != KIND_GATE:
		_vis3d.visible = false
	_spawn_dressing("full")
	_spawn_rubble_card()
	_dust_burst()


## 地面线位置（画布 px → 视觉域：贴 3D 地面投影，尘土/反馈共用）
func _ground_fx_pos() -> Vector2:
	return FxLibrary.remap_pos(get_tree(), global_position)


## 满级/中度 dressing（siege_visuals 装配；挂本节点随动）
func _spawn_dressing(level: String) -> void:
	if _dressing != null:
		_dressing.queue_free()
	var hd: Node = _map_hd()
	if hd == null:
		return
	var pos := _ground_px()
	if level == "full":
		if kind == KIND_GATE:
			SiegeVis.build_breach(half_w * 2.0 / 24.0, hd, pos.x, pos.y)
		_dressing = SiegeVis.build_debris(kind, hd, pos.x, pos.y,
				half_w * 2.0 / 24.0)
	else:
		_dressing = SiegeVis.build_debris(kind, hd, pos.x + half_w * 0.4,
				pos.y + 20.0, half_w * 2.2 / 24.0)


## 结构逻辑锚点（画布 px；dressing/落卡共用）
func _ground_px() -> Vector2:
	return global_position


## 瓦砾烘卡（wall/house/gate 毁后：rubble 自然物卡散落 2 张——3D 侧残迹）
func _spawn_rubble_card() -> void:
	if kind in [KIND_RAM, KIND_CATAPULT, KIND_LADDER, KIND_TOWER]:
		return
	var hd: Node = _map_hd()
	if hd == null:
		return
	var pos := global_position
	hd.spawn_card_at("rubble", pos.x - half_w * 0.4, pos.y, {})
	hd.spawn_card_at("rubble", pos.x + half_w * 0.5, pos.y + 26.0, {})


## 破碎尘土（一次性爆发 ×2 错峰；FxLibrary 池化节流兜底）
func _dust_burst() -> void:
	var tree := get_tree()
	if tree == null:
		return
	FxPool.spawn_burst_dir(tree, FxLibrary.BUILD_DUST,
			_ground_fx_pos() + Vector2(0, -8.0), Vector2.UP, false)
	get_tree().create_timer(0.35).timeout.connect(func() -> void:
		if is_instance_valid(self):
			FxPool.spawn_burst_dir(tree, FxLibrary.BUILD_DUST,
					_ground_fx_pos() + Vector2(-half_w * 0.4, -4.0), Vector2.UP, false))


## 几何工厂（演练场/生产装配共用）：按种类落位并返回实例。
## kind/faction 见类头表；x = 结构中心，band = 行走带，battle = 所属战斗实例。
static func make(kind: String, faction: int, x: float, band_top: float, band_bottom: float,
		battle: Node = null) -> SiegeStructure:
	var s := SiegeStructure.new()
	var half_w: float = 40.0
	var body_h: float = 160.0
	match kind:
		KIND_WALL: half_w = 40.0; body_h = 150.0
		"wall_end": half_w = 40.0; body_h = 150.0
		KIND_GATE: half_w = 45.0; body_h = 150.0
		KIND_HOUSE: half_w = 46.0; body_h = 110.0
		KIND_LADDER: half_w = 18.0; body_h = 150.0
		KIND_TOWER: half_w = 34.0; body_h = 190.0
		KIND_RAM: half_w = 42.0; body_h = 60.0
		KIND_CATAPULT: half_w = 30.0; body_h = 120.0
	s.setup(kind, faction, half_w, body_h, band_top, band_bottom, battle)
	s.position = Vector2(x, band_top)
	return s
