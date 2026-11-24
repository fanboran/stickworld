extends RefCounted
## behavior_attack_slot.gd —— 槽位锚定驻防子域（从 behavior_attack.gd 拆出，
## 行数棘轮口径）。
##
## 产线战线在役时，接敌/驻防的站位目标 = 编队槽位（formation_system 的班战斗
## 锚方阵）：远程查 get_unit_combat_slot（战线优先）、近战查 get_unit_line_slot；
## 距槽超死区走向槽位（远处奔跑归位）、死区内站定待敌——不追敌不空走（SWL
## 接战常态：站在方阵里等敌人进射程）。观察场无战线时两个 API 均返回 INF，
## 回落原接敌/站桩语义零回归。
##
## 纪律：无自持状态，宿主 behavior_attack 经 h 回引（entity/_tpos/_self_pos/
## _cap_*/_w_is_ranged 全读宿主本拍值）。

## 槽位锚定死区（px）：距槽位 ≤ 此值站定不追（SWL FormationPositionIsStable 防抖同源）
const SLOT_HOLD_DEADZONE: float = 48.0
## 距槽位超此值转奔跑归位（方阵重排/危险重冻结后的整队追赶）
const SLOT_RUN_DIST: float = 240.0

const StickProf := preload("res://core/services/stick_prof.gd")

## 宿主 behavior_attack 回引（禁类型标注防循环 preload）
var h = null


func _init(host) -> void:
	h = host


## 槽位锚定驻防（射程内远程单位的站位目标 = 编队槽位）。返回是否处于锚定态
## （无班/无锚/无编队系统 = false，回落原站桩语义）。
## archer_hold_dist：弓手保距线（宿主常量，保距带内不迎敌回槽）。
func hold_formation_slot(dist: float, archer_hold_dist: float) -> bool:
	if h.entity == null or not is_instance_valid(h.entity) \
			or not h.entity.has_method("get_formation_system"):
		return false
	var fs: Node = h.entity.get_formation_system()
	if fs == null or not is_instance_valid(fs) or not fs.has_method("get_unit_combat_slot"):
		return false
	var slot: Vector2 = fs.get_unit_combat_slot(h.entity)
	if is_inf(slot.x):
		return false
	# 保距带（SWL 真值口径，翻译档 §7.1.2）：敌进 3u 内不迎敌回槽——槽位在
	# 敌远侧（后撤归位）才走；保距带内站定还击。
	if dist < archer_hold_dist:
		var slot_farther: bool = h._tpos.distance_to(slot) > dist + 20.0
		if not slot_farther:
			if h._cap_ai_stop:
				h.entity.ai_stop()
			return true
	var d_slot: float = h._self_pos.distance_to(slot)
	if d_slot <= SLOT_HOLD_DEADZONE:
		if h._cap_ai_stop:
			h.entity.ai_stop()
		return true
	var dir: Vector2 = (slot - h._self_pos).normalized()
	if h._cap_ai_move:
		h.entity.ai_move(dir, d_slot > SLOT_RUN_DIST)
	return true


## 锚定期接敌改道（approach 分支消费）：射程外成员走向自身槽位，死区内站定
## 待敌。无槽位返回 false 走原接敌。
func approach_via_slot() -> bool:
	if h.entity == null or not is_instance_valid(h.entity) \
			or not h.entity.has_method("get_formation_system"):
		return false
	var _pt := StickProf.t0()
	var fs: Node = h.entity.get_formation_system()
	if fs == null or not is_instance_valid(fs):
		StickProf.t1("攻击·槽位", _pt)
		return false
	var slot: Vector2 = Vector2.INF
	if h._w_is_ranged and fs.has_method("get_unit_combat_slot"):
		slot = fs.get_unit_combat_slot(h.entity)
	elif fs.has_method("get_unit_line_slot"):
		slot = fs.get_unit_line_slot(h.entity)
	if is_inf(slot.x):
		StickProf.t1("攻击·槽位", _pt)
		return false
	var d_slot: float = h._self_pos.distance_to(slot)
	if d_slot <= SLOT_HOLD_DEADZONE:
		if h._cap_ai_stop:
			h.entity.ai_stop()
		StickProf.t1("攻击·槽位", _pt)
		return true
	if h._cap_ai_move:
		h.entity.ai_move((slot - h._self_pos).normalized(), d_slot > SLOT_RUN_DIST)
	StickProf.t1("攻击·槽位", _pt)
	return true
