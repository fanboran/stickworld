class_name SiegeStructure
extends Node2D
## 攻城结构体 —— 城墙/城门/云梯/攻城塔/冲车/投石车/巷战房屋的战斗侧基座。
##
## 定位（战斗线「攻城战」批次，建模用几何拼装——精细美术归建筑/装备线后续替换）：
##   kind       阻挡  可破坏  参战阵营  语义
##   wall       ✓     ✓(×0.3)  守方     城墙段：阻挡通行，破段即通
##   gate       ✓     ✓(×0.3)  守方     城门：守城战胜利目标，破门=巷战阶段
##   house      ✓     ✓(×0.3)  守方     巷战房屋：掩体+可破坏（破城后战场扩入城内）
##   ladder     ✗     ✓        攻方     云梯：贴墙架设=该墙段开出攀登通道
##   tower      ✓(行进中) ✓    攻方     攻城塔：推到墙边展开=攀登通道（行进中挡道）
##   ram        ✗     ✓        攻方     冲车：对城门重击（破门主力）
##   catapult   ✗     ✓        攻方     投石车：远程抛石压制（落点 AOE+器械伤）
##
## 伤害路径：全部走 DamagePipeline 单入口（HealthComponent 子节点）；城门/城墙/
## 房屋入 group "building" 吃建筑钝化 ×0.3（箭矢刮墙慢、冲车/投石重击快——
## 攻城器械是破城效率的正解，徒手拆城是下策）。器械不入 group（机械全伤可拆）。
##
## 胜利点语义（02-战斗 §八-A）：城门 = 守城战胜利目标——AI 目标选举里它是
## 攻方最近的"敌建筑"，破门不直接结束战斗（battle 实例切巷战阶段，战斗打到
## 一方失去作战能力为止）。结构体不进 BattleInstance 的 faction 单位列表——
## 胜负清点（全灭判定）只数士兵，不数建筑。
##
## 阻挡语义：wall/gate/house 存续期在其 x 跨度上阻挡双方通行（BattleSim 运动
## 链 obstacle 钳边，见 battle_sim_grid.clip_axis）；云梯/攻城塔在该跨度上开
## 攀登通道（has_passage_at），破城（gate/wall 段死亡）即天然通道。

## 结构种类
const KIND_WALL := "wall"
const KIND_GATE := "gate"
const KIND_HOUSE := "house"
const KIND_LADDER := "ladder"
const KIND_TOWER := "tower"
const KIND_RAM := "ram"
const KIND_CATAPULT := "catapult"

## 阻挡通行的种类（存续期=障碍物；死亡即移出）
const BLOCKING_KINDS: Array = [KIND_WALL, KIND_GATE, KIND_HOUSE, KIND_TOWER]
## 建筑（吃 ×0.3 钝化的种类——入 group "building"）
const BUILDING_KINDS: Array = [KIND_WALL, KIND_GATE, KIND_HOUSE]
## 登城通道提供者（架设/展开后在所属墙段开攀登点）
const PASSAGE_KINDS: Array = [KIND_LADDER, KIND_TOWER]

## 结构种类（setup 注入）
var kind: String = KIND_WALL
## 参战阵营（FACTION_ATTACKER=1 / FACTION_DEFENDER=2，对齐 BattleInstance 常量）
var faction_id: int = 2
## x 跨度半宽（px；障碍钳边/通道判定用）
var half_w: float = 40.0
## 视觉高（px；墙/塔的高，其他种类默认）
var body_h: float = 160.0
## 行走带顶/底（世界 y；视觉贴地带用，setup 注入）
var band_top: float = 0.0
var band_bottom: float = 0.0
## 攻城塔专用：已展开（贴墙）= 该处开攀登通道；行进中 = 移动障碍
var deployed: bool = false
## 器械动线子域（ram/tower/catapult 的推进/重击/抛石；非器械为 null）
var engine_ai: RefCounted = null
## 所属战斗实例（死亡回调/登城通道登记用；add_child 进战斗地图时注入）
var battle: Node = null

## 结构被毁（kind 参数；battle/演练场驱动订阅——破门=切巷战阶段）
signal structure_destroyed(structure: Node)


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
	queue_redraw()


func _draw() -> void:
	_draw_body()
	_draw_damage_tint()


## 几何拼装（按种类分色分形；原点 = 地面线锚点）
func _draw_body() -> void:
	var band_h: float = maxf(band_bottom - band_top, 1.0)
	match kind:
		KIND_WALL:
			# 城墙段：石灰色立墙贯穿行走带（顶部垛口锯齿）
			var col := Color(0.62, 0.62, 0.66)
			draw_rect(Rect2(-half_w, -body_h, half_w * 2.0, body_h + band_h), col)
			draw_rect(Rect2(-half_w, -body_h, half_w * 2.0, 10.0), col.darkened(0.25))
			var merlon_w: float = half_w * 0.4
			for i in 3:
				draw_rect(Rect2(-half_w + i * merlon_w * 2.2, -body_h - 10.0, merlon_w, 10.0), col)
		KIND_GATE:
			# 城门：木门拱（嵌在墙段视觉里——左右各留半段墙）
			draw_rect(Rect2(-half_w * 2.6, -body_h, half_w * 1.6, body_h + band_h), Color(0.62, 0.62, 0.66))
			draw_rect(Rect2(half_w, -body_h, half_w * 1.6, body_h + band_h), Color(0.62, 0.62, 0.66))
			draw_rect(Rect2(-half_w, -body_h * 0.9, half_w * 2.0, body_h * 0.9 + band_h), Color(0.45, 0.3, 0.16))
			draw_rect(Rect2(-half_w, -body_h * 0.9, half_w * 2.0, 8.0), Color(0.3, 0.2, 0.1))
		KIND_HOUSE:
			# 巷战房屋：木墙 + 双坡顶
			draw_rect(Rect2(-half_w, -body_h * 0.7, half_w * 2.0, body_h * 0.7 + band_h * 0.5), Color(0.55, 0.42, 0.28))
			draw_colored_polygon(PackedVector2Array([
				Vector2(-half_w * 1.1, -body_h * 0.7), Vector2(0, -body_h * 1.15),
				Vector2(half_w * 1.1, -body_h * 0.7)]), Color(0.4, 0.28, 0.18))
		KIND_LADDER:
			# 云梯：竖梯（两轨 + 横档）贴墙
			draw_rect(Rect2(-10.0, -body_h, 3.0, body_h + 24.0), Color(0.5, 0.36, 0.2))
			draw_rect(Rect2(7.0, -body_h, 3.0, body_h + 24.0), Color(0.5, 0.36, 0.2))
			for i in int(body_h / 22.0):
				draw_rect(Rect2(-10.0, -body_h + 8.0 + i * 22.0, 20.0, 3.0), Color(0.42, 0.3, 0.17))
		KIND_TOWER:
			# 攻城塔：木塔架（行进中带轮，展开后前倾靠墙）
			var off_x: float = -10.0 if deployed else 0.0
			draw_rect(Rect2(-half_w + off_x, -body_h, half_w * 2.0, body_h + band_h * 0.6), Color(0.52, 0.38, 0.22))
			draw_rect(Rect2(-half_w + off_x, -body_h, half_w * 2.0, 8.0), Color(0.4, 0.28, 0.16))
			for i in 2:
				draw_rect(Rect2(-half_w * 0.5 + i * half_w, -body_h * 0.5, 4.0, body_h * 0.5), Color(0.42, 0.3, 0.17))
			if not deployed:
				draw_circle(Vector2(-half_w * 0.6, 10.0), 9.0, Color(0.25, 0.22, 0.2))
				draw_circle(Vector2(half_w * 0.6, 10.0), 9.0, Color(0.25, 0.22, 0.2))
		KIND_RAM:
			# 冲车：木棚 + 悬挂撞木 + 四轮
			draw_rect(Rect2(-half_w, -44.0, half_w * 2.0, 40.0), Color(0.52, 0.38, 0.22))
			draw_rect(Rect2(-half_w * 0.7, -36.0, half_w * 1.4, 12.0), Color(0.35, 0.24, 0.14))
			for i in 4:
				draw_circle(Vector2(-half_w * 0.7 + i * half_w * 0.47, 4.0), 8.0, Color(0.25, 0.22, 0.2))
		KIND_CATAPULT:
			# 投石车：机架 + 抛臂 + 配重
			draw_rect(Rect2(-half_w * 0.8, -26.0, half_w * 1.6, 22.0), Color(0.5, 0.36, 0.2))
			draw_line(Vector2(-half_w * 0.5, -24.0), Vector2(half_w * 0.2, -body_h), Color(0.42, 0.3, 0.17), 6.0)
			draw_circle(Vector2(-half_w * 0.55, -20.0), 12.0, Color(0.3, 0.3, 0.32))


## 损伤染色（血量比例 → 越残越红；受击反馈的最低限度可视）
func _draw_damage_tint() -> void:
	var health: Node = get_node_or_null("HealthComponent")
	if health == null or not ("hp" in health):
		return
	var ratio: float = float(health.get("hp")) / maxf(float(health.get("max_hp")), 1.0)
	if ratio < 0.999:
		var alpha: float = clampf((1.0 - ratio) * 0.45, 0.0, 0.45)
		var band_h: float = maxf(band_bottom - band_top, 1.0)
		draw_rect(Rect2(-half_w * 1.4, -body_h, half_w * 2.8, body_h + band_h),
				Color(0.8, 0.15, 0.1, alpha))


func _process(_delta: float) -> void:
	# 血量比例变化即重绘（低频：结构受击才有变化；_draw_damage_tint 消费）
	var health: Node = get_node_or_null("HealthComponent")
	if health != null and "hp" in health:
		var r: float = float(health.get("hp")) / maxf(float(health.get("max_hp")), 1.0)
		if not is_equal_approx(r, _last_hp_ratio):
			_last_hp_ratio = r
			queue_redraw()
	# 器械动线（冲车/攻城塔/投石车推进-作业循环）
	if engine_ai != null and not is_dead():
		engine_ai.tick(_delta)


var _last_hp_ratio: float = 1.0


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


## 该 x 处是否有攀登通道（云梯/已展开的攻城塔开点；墙段死亡=墙本体移出障碍表）
func has_passage_at(x: float) -> bool:
	if is_dead():
		return false
	if not (kind in PASSAGE_KINDS):
		return false
	if kind == KIND_TOWER and not deployed:
		return false
	return absf(global_position.x - x) <= half_w + 30.0


func _on_died() -> void:
	structure_destroyed.emit(self)
	# 残骸视觉：半透明（不 queue_free——障碍表按 is_dead 过滤，残骸只作画）
	modulate.a = 0.35
	queue_redraw()


## 几何工厂（演练场/生产装配共用）：按种类落位并返回实例。
## kind/faction 见类头表；x = 结构中心，band = 行走带，battle = 所属战斗实例。
static func make(kind: String, faction: int, x: float, band_top: float, band_bottom: float,
		battle: Node = null) -> SiegeStructure:
	var s := SiegeStructure.new()
	var half_w: float = 40.0
	var body_h: float = 160.0
	match kind:
		KIND_WALL: half_w = 40.0; body_h = 150.0
		KIND_GATE: half_w = 45.0; body_h = 150.0
		KIND_HOUSE: half_w = 46.0; body_h = 110.0
		KIND_LADDER: half_w = 18.0; body_h = 150.0
		KIND_TOWER: half_w = 34.0; body_h = 190.0
		KIND_RAM: half_w = 42.0; body_h = 60.0
		KIND_CATAPULT: half_w = 30.0; body_h = 120.0
	s.setup(kind, faction, half_w, body_h, band_top, band_bottom, battle)
	s.position = Vector2(x, band_top)
	return s
