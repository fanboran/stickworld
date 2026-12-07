extends RefCounted
## 相位号令域助手 —— 小队相位计划（A5）的触发、节拍与角色分派取数。
##
## 覆盖：参数装载/调参、班号令与组织树号令的通知转发、计划激活/撤销/节拍驱动、
## 相位计划取数口（槽位快照 / 班锚 / 单位素质代理 / 组织树根解析）。
## 计划逻辑本体在 squad_phase_plan.gd（RefCounted 纯逻辑）；换班市场与权威值评分
## 另见 squad_authority / squad_authority_market。
##
## 纪律：_squad_phase_plans / _phase_plan_params / _phase_plan_timer 留宿主，
## 经 _host 读写；本类无自持状态。

const ScriptSquadSnapshot := preload("res://modules/formation/scripts/squad_snapshot.gd")
## 小队相位计划脚本（同模块，显式 preload 惯例）
const ScriptSquadPhasePlan := preload("res://modules/formation/scripts/squad_phase_plan.gd")
## 推进类号令枚举值（相位计划激活判定用；tactics TacticalOrders.OrderType 直取，
## 显式 preload 走 tactics/api.gd 契约出口）
const ScriptTacticalOrders: GDScript = preload("res://modules/tactics/api.gd").Orders
const ADVANCE_ORDER_TYPES: Array = [
	ScriptTacticalOrders.OrderType.ADVANCE_ALL,
	ScriptTacticalOrders.OrderType.SPRINT,
]
## 武器档位素质权重（max_hp 代理缺失时的回退序；对齐 unit_weights 语义的简化镜像，
## 【提案/待定】待素质档案定稿后替换）
const QUALITY_WEAPON_TIER: Dictionary = {
	0: 1.0,   ## SWORD
	1: 2.0,   ## SPEAR
	2: 1.5,   ## BOW
	3: 0.5,   ## PICKAXE
	4: 2.5,   ## STAFF
	5: 1.0,   ## MERIC
}

var _host


func _init(host) -> void:
	_host = host


## 装载相位计划参数（setup 调用）：代码默认 ← BalanceConfig ai.squad_phase_plan.global
## 行覆盖（只认默认键防错字；缺载安全回退代码默认）。循环内核见 squad_snapshot.load_overrides。
func load_phase_plan_params() -> void:
	_host._phase_plan_params = ScriptSquadSnapshot.load_overrides(
			ScriptSquadPhasePlan.DEFAULTS.duplicate(true), "ai.squad_phase_plan.global")


## 测试/调参出口：合并覆盖相位计划参数（不改 BalanceConfig）。
func set_phase_plan_params(params: Dictionary) -> void:
	for k in params.keys():
		if _host._phase_plan_params.has(k):
			_host._phase_plan_params[k] = params[k]


## 号令通知（TacticalOrders.issue 下发成功后回查调用，A5 触发点）：推进类号令
## （ADVANCE_ALL/SPRINT）激活/重定该小队相位计划；其余号令撤销计划——计划不得与
## 号令打架。开关关闭 / 非战斗小队 / 小队不存在：静默忽略（零回归闸门）。
func notify_squad_order(order_type: int, squad_id: String, target_pos: Vector2) -> void:
	if not bool(_host._phase_plan_params.get("phase_plan_enabled", false)):
		return
	if not _host._squads.has(squad_id) or not _host.is_combat_squad(squad_id):
		return
	if order_type in ADVANCE_ORDER_TYPES:
		activate_phase_plan(squad_id, target_pos)
	else:
		deactivate_phase_plan(squad_id)


## 组织号令通知（TacticalOrders.issue_to_org 受理后回查调用）：解析挂在该组织
## 树下的全部战斗 L1 小队，逐队转发 notify_squad_order（编制=原子，整编制入计划）。
func notify_org_order(order_type: int, org_root_id: String, target_pos: Vector2) -> void:
	if not bool(_host._phase_plan_params.get("phase_plan_enabled", false)):
		return
	if org_root_id.is_empty():
		return
	for squad_id_v in _host._squads.keys():
		var squad_id := str(squad_id_v)
		if not _host.is_combat_squad(squad_id):
			continue
		if org_root_of_squad(squad_id) == org_root_id:
			notify_squad_order(order_type, squad_id, target_pos)


## 激活（或重定）小队相位计划。跟随玩家/锚定跟队的小队不激活——成员号令
## 已分别归 BehaviorFollow / 跟队 tick 决策，相位计划不得抢决策权。
func activate_phase_plan(squad_id: String, target: Vector2) -> void:
	var squad: Dictionary = _host._squads.get(squad_id, {})
	if squad.is_empty():
		return
	if squad.get("follow_player", false):
		return
	if String(squad.get("follow_squad_id", "")) != "":
		return
	var plan: Variant = _host._squad_phase_plans.get(squad_id)
	if plan == null:
		plan = ScriptSquadPhasePlan.new()
		plan.setup(_host, _host._phase_plan_params)
		_host._squad_phase_plans[squad_id] = plan
	plan.activate(squad_id, target)


## 撤销小队相位计划（号令改向/小队消亡；成员在途号令不回收，与 deactivate 语义一致）。
func deactivate_phase_plan(squad_id: String) -> void:
	var plan: Variant = _host._squad_phase_plans.get(squad_id)
	if plan != null:
		plan.deactivate()
	_host._squad_phase_plans.erase(squad_id)


## 相位计划节拍驱动（_process 调用）：按 phase_tick_interval 累积推进全部活跃计划；
## 小队已消亡的计划惰性清理（解散路径零新增挂点）。
func tick_phase_plans(delta: float) -> void:
	if _host._squad_phase_plans.is_empty():
		return
	if not bool(_host._phase_plan_params.get("phase_plan_enabled", false)):
		return
	_host._phase_plan_timer += delta
	var beat: float = maxf(float(_host._phase_plan_params.get("phase_tick_interval", 0.5)), 0.05)
	if _host._phase_plan_timer < beat:
		return
	_host._phase_plan_timer = 0.0
	for squad_id_v in _host._squad_phase_plans.keys().duplicate():
		var squad_id := str(squad_id_v)
		var plan: Variant = _host._squad_phase_plans[squad_id]
		if plan == null or not _host._squads.has(squad_id):
			_host._squad_phase_plans.erase(squad_id)
			continue
		plan.tick(beat)
		# 计划自身完成（末跳到位 deactivate）→ 从宿主注销
		if not plan.is_active():
			_host._squad_phase_plans.erase(squad_id)


## 小队编队槽位快照（相位计划角色分派取数口，11b 槽位基建复用）。
func get_squad_slots(squad_id: String) -> Dictionary:
	if not _host._squads.has(squad_id):
		return {}
	return (_host._squads[squad_id].get("slots", {}) as Dictionary).duplicate()


## 小队锚信息（相位计划角色分派取数口）：{"centroid", "facing"}，见宿主 _squad_anchor。
func get_squad_anchor(squad_id: String) -> Dictionary:
	return _host._squad_anchor(squad_id)


## 单位素质代理（角色分派·素质维【提案/待定】）：max_hp 简单代理优先（耐久=素质），
## 无健康组件回退武器档位权重，再回退 1.0 平权。仅作分派排序，不参与任何数值结算。
func get_unit_quality(u: Node) -> float:
	if u == null or not is_instance_valid(u):
		return 1.0
	if u.has_method("get_health"):
		var h: Node = u.get_health()
		if h != null and is_instance_valid(h) and "max_hp" in h:
			return float(h.get("max_hp"))
	if u.has_method("get_weapon"):
		var w: Node = u.get_weapon()
		if w != null and is_instance_valid(w) and "weapon_type" in w:
			return float(QUALITY_WEAPON_TIER.get(int(w.get("weapon_type")), 1.0))
	return 1.0


## 小队所在组织树根 id（组织号令的编制解析用；沿 parent_org 上溯上限防环，
## org_api 缺失/查询失败返回 "" 按散兵口径不入编制组）。
func org_root_of_squad(squad_id: String) -> String:
	if _host._org_api == null or not _host._org_api.has_method("get_organization"):
		return ""
	var cur := squad_id
	for _i in 8:
		var info: Dictionary = _host._org_api.get_organization(cur)
		if not info.get("ok", false):
			return ""
		var data: Dictionary = info.get("data", {})
		var parent := String(data.get("parent_org", ""))
		if parent.is_empty():
			return String(data.get("id", cur))
		cur = parent
	return cur
