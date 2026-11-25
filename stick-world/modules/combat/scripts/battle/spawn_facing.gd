extends RefCounted
## 出生朝向落定子域 —— 从 battle_instance.gd 拆出的 spawn 面向管理
## （RefCounted 持宿主回引；挂起队列状态随迁本类）。
##
## 语义（裁决#21c）：所有出生路径（战场遭遇/驻军/召唤/测试夹具）都经
## BattleInstance.add_unit 登记，故朝向在此一次性落定——朝**敌军一侧的质心**。
## 历史只有观察场在出生点自己设了朝向，生产路径全军保持默认 _facing=+1（背敌），
## 开局肉眼可见"橘方转身"。先出生的一侧（对面还没有单位）挂起，对面首个单位
## 登记时补定。

## 宿主战斗实例（弱类型回引：读参战列表/FACTION 常量）
var _battle: Node = null
## 挂起补定队列（先出生侧无敌人可面时挂起，对面首登时补定）
var _face_pending: Array = []


func _init(battle: Node) -> void:
	_battle = battle


## 出生朝向落定（add_unit 尾部调用）
func settle(unit: Node, faction: int) -> void:
	if not unit.has_method("face_towards") or not unit.has_method("get_faction"):
		return
	if not (unit is Node2D):
		return
	var foes: Array = _battle._units_defender if faction == _battle.FACTION_ATTACKER \
			else _battle._units_attacker
	var cx: float = 0.0
	var n: int = 0
	for f in foes:
		if is_instance_valid(f) and not (f.has_method("is_dead") and f.is_dead()):
			cx += (f as Node2D).global_position.x
			n += 1
	if n == 0:
		if not _face_pending.has(unit):
			_face_pending.append(unit)
		return
	cx /= float(n)
	unit.face_towards(Vector2(cx, (unit as Node2D).global_position.y))
	if _face_pending.is_empty():
		return
	# 挂起方补定：挂起单位要面朝**自己的敌人**＝刚登记的触发者（对面阵营），
	# 不能用触发者的 foes 质心——那是挂起方自己一侧，会造开局集体背敌。
	var pend: Array = _face_pending
	_face_pending = []
	for p in pend:
		if is_instance_valid(p) and p is Node2D \
				and p.has_method("get_faction") and p.get_faction() != unit.get_faction():
			p.face_towards((unit as Node2D).global_position)
