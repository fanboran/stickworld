extends RefCounted
## 战斗实例攻城子域 —— 结构登记/攻防阶段/阻挡钳边/敌结构序列
## （BattleInstance 行数棘轮在册，攻城状态全部收在本子域；宿主只留薄 facade）。
##
## 职责（战斗线「攻城战」批次）：
## - structures：本场攻城结构（SiegeStructure）登记表；死亡经 structure_destroyed
##   回调移出有效集合（残骸节点留场只作画）
## - phase：wall（城墙攻坚）→ gate 破门后 street（巷战——战场扩入城内，房屋
##   作掩体/可破坏）。城门 = 守城战胜利目标（02-战斗 §八-A）：AI 目标选举经
##   敌结构序列自然集火城门；破门不直接结束战斗（打到一方失去作战能力）
## - clamp_x：运动链 x 钳边（存续的墙/门/房/行进中塔在其 x 跨度上阻挡双方；
##   云梯/已展开攻城塔开攀登通道，贴通道穿越放行——登城）
## - enemies_for：攻方敌序列 = 守方士兵 + 守方结构（城门/墙/房）；守方 =
##   攻方士兵 + 攻方器械（冲车/攻城塔/投石车——出门拆器械是守军正解）

## 结构种类常量转发（本文件单一入口；消费方经本常量取，不直连 SiegeStructure）
const KIND_GATE := "gate"
const KIND_WALL := "wall"
const PHASE_WALL := "wall"
const PHASE_STREET := "street"

## 宿主战斗实例（弱类型回引；只读存活列表，不持引用计数）
var _battle: Node = null

## 本场结构登记表（含已毁残骸——有效集合按 is_dead 现滤）
var structures: Array = []
## 城门引用（守城战胜利目标；null = 无城门/野战）
var gate: Node = null
## 攻防阶段：wall=城墙攻坚 / street=巷战（城门破后）
var phase: String = PHASE_WALL
## 阶段切换时刻（_duration 口径秒；演练场分镜/结算摘要消费）
var phase_changed_at: float = -1.0


func _init(battle: Node) -> void:
	_battle = battle


## 登记攻城结构（挂接死亡回调；城门顺手记胜利目标引用）
func register_structure(n: Node) -> void:
	if n == null or not is_instance_valid(n):
		return
	if n in structures:
		return
	structures.append(n)
	if n.has_signal("structure_destroyed") \
			and not n.structure_destroyed.is_connected(_on_structure_destroyed):
		n.structure_destroyed.connect(_on_structure_destroyed)
	if str(n.get("kind")) == KIND_GATE and n.get("faction_id") != 1:
		gate = n


func _on_structure_destroyed(n: Node) -> void:
	# 城门破 → 切巷战阶段（战场扩入城内；战斗继续打到失去作战能力）
	if n != null and n == gate:
		phase = PHASE_STREET
		phase_changed_at = _battle.get_duration() \
				if (_battle != null and _battle.has_method("get_duration")) else -1.0


## 存活敌结构序列（阵营敌意判定：异阵营 ∧ 存活）
func enemies_for(faction: int) -> Array:
	var out: Array = []
	for s in structures:
		if s == null or not is_instance_valid(s):
			continue
		if s.is_dead():
			continue
		if s.get("faction_id") == faction:
			continue
		out.append(s)
	return out


## 运动链 x 钳边：from_x → to_x 的试走被存续障碍截停（返回修正后 x）。
## 语义：
##   - 障碍 = 存续且 blocks_movement()（墙/门/房/行进中塔；死亡即通道）
##   - 攀登通道 = 云梯/已展开攻城塔 has_passage_at（试走终点在通道带宽内放行
##     ——登城；通道对双方开放：守军也可出城反冲击器械）
##   - 已在障碍带内的人放行（不把线内的人卡死在墙里——穿墙无感，靠结构死亡
##     或走通道离开；避免障碍生成瞬间把重叠单位挤飞）
func clamp_x(from_x: float, to_x: float, half_w: float) -> float:
	var x: float = to_x
	for s in structures:
		if s == null or not is_instance_valid(s) or not (s is Node2D):
			continue
		if s.is_dead() or not s.blocks_movement():
			continue
		var sx: float = (s as Node2D).global_position.x
		var sw: float = float(s.get("half_w")) + half_w
		# 已在带内（出生重叠/通道离开路径）：放行不钳
		if absf(from_x - sx) <= sw:
			continue
		# 攀登通道放行（试走终点落在通道带宽 = 正在登城）
		if _passage_open(to_x):
			continue
		if to_x > sx - sw and from_x <= sx - sw:
			x = minf(x, sx - sw)
		elif to_x < sx + sw and from_x >= sx + sw:
			x = maxf(x, sx + sw)
	return x


## 试走终点 x 处是否有攀登通道（任意存活云梯/已展开攻城塔覆盖；
## 城门/墙段死亡由 blocks_movement=false 兜底放行——判定单一来源）
func _passage_open(cross_x: float) -> bool:
	for s in structures:
		if s == null or not is_instance_valid(s):
			continue
		if s.is_dead():
			continue
		if s.has_passage_at(cross_x):
			return true
	return false


## 是否攻城战（有守方结构即攻城语境；野战 = 空）
func is_siege() -> bool:
	return not structures.is_empty()
