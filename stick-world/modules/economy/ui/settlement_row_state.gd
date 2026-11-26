extends RefCounted
## 槽位行的行情（纯读 economy api，零副作用）：首行几何 / 状态文案 / 次行有无。
##
## settlement_slot_row.gd 只管画；「这一行该显示什么、显示在哪一行」在这里判——
## 状态文案整句放得进首行余位就上首行，放不下挪次行行首（窄列不出「先…」碎字）；
## 机构自己 0 人、下辖有人时报子树在编数。全是纯函数，单测直测。

const Model := preload("res://modules/economy/ui/settlement_model.gd")
const Gate := preload("res://modules/economy/ui/settlement_gate.gd")
const CityModel := preload("res://modules/economy/ui/settlement_city_model.gd")
const Draw := preload("res://modules/economy/ui/settlement_draw.gd")

## 首行高 / 次行高 / 左右内边距 / 操作位宽（与槽位行同一组常量）
const H1 := 34.0
const H2 := 26.0
const PAD_X := 8.0
const CHIP_H := 22.0
const ACTION_W := 56.0


static func slot(org: Dictionary, slot_name: String) -> Dictionary:
	return (org.get("slots", {}) as Dictionary).get(slot_name, {})


## 工序行的工序定义（普通槽行＝空）
static func step_of(org: Dictionary, step_index: int) -> Dictionary:
	if step_index < 0 or step_index >= (org.get("steps", []) as Array).size():
		return {}
	return (org.get("steps", []) as Array)[step_index]


## 在编数文案：同质化坑位「在编/上限」；工序槽一设备多班「N人」
static func count_text(api, org: Dictionary, slot_name: String) -> String:
	var persons: Array = slot(org, slot_name).get("persons", [])
	var def: Dictionary = Model.slot_def(org, slot_name)
	if bool(def.get("homog", false)):
		return "%d/%d" % [persons.size(), Model.slot_cap(api, org, slot_name)]
	if def.has("step") and persons.size() > 1:
		return "%d人" % persons.size()
	return ""


## 首行几何 {x: 岗位名之后的位置, limit: 状态文案右缘, action: 操作位矩形, show_action}
static func first_line(api, org: Dictionary, slot_name: String, width: float) -> Dictionary:
	var def: Dictionary = Model.slot_def(org, slot_name)
	var x := PAD_X + 12.0
	if bool(def.get("lead", false)):
		x += 16.0
	x += Draw.text_w(slot_name, Draw.FS_BODY) + 10.0
	var count := count_text(api, org, slot_name)
	if not count.is_empty():
		x += Draw.text_w(count, Draw.FS_AUX) + 10.0
	var locked := Model.req_locked(api, org, slot_name)
	var show_action := locked.is_empty() and String(slot(org, slot_name).get("institution", "")).is_empty()
	var action := Rect2()
	var limit := width - PAD_X
	if show_action:
		action = Rect2(Vector2(width - ACTION_W - PAD_X * 0.5, (H1 - CHIP_H) * 0.5), Vector2(ACTION_W, CHIP_H))
		limit = action.position.x - 10.0
	return {"x": x, "limit": limit, "action": action, "show_action": show_action}


## 状态文案 {text, color}（空 = 无）。判序：工序态 > 锁槽 > 机构在编 > 空槽 > 职能。
static func state(api, org: Dictionary, slot_name: String, step_index: int) -> Dictionary:
	var s := slot(org, slot_name)
	var persons: Array = s.get("persons", [])
	var inst := String(s.get("institution", ""))
	var step := step_of(org, step_index)
	if not step.is_empty():
		var code := CityModel.step_state(api, org, step)
		return {"text": String(CityModel.STEP_STATE.get(code, code)), "color": CityModel.step_state_color(code)}
	var locked := Model.req_locked(api, org, slot_name)
	if not locked.is_empty():
		return {"text": locked, "color": StickTokens.DANGER}
	if not inst.is_empty():
		var child: Dictionary = api.get_org(inst)
		# 机构自己 0 人、下辖有人＝子树在履职：报子树数，不出「在编 0」配绿字
		if api.state.members_of(child) > 0:
			return {"text": "在编 %d" % Gate.subtree_members(api, inst), "color": StickTokens.SUCCESS}
		if Gate.slot_staffed(api, org, slot_name):
			return {"text": "下辖在编 %d" % Gate.subtree_members(api, inst), "color": StickTokens.SUCCESS}
		return {"text": "空编 · 机构无人在编", "color": StickTokens.DANGER}
	if persons.is_empty():
		if Model.idle_count(api) == 0:
			return {"text": "无人可派", "color": StickTokens.DANGER}
		var names := PackedStringArray()
		for tpl in api.get_slot_candidates(slot_name):
			names.append(String(tpl.get("name_zh", "")))
		if not names.is_empty():
			return {"text": "先放人 → 可构筑 %s" % "/".join(names), "color": StickTokens.TEXT_DIM}
		return {"text": String(Model.slot_def(org, slot_name).get("role", "")), "color": StickTokens.TEXT_DIM}
	return {}


## 状态文案能否整句上首行（操作位左侧的余位放得下全句）；无状态文案＝不上
static func state_first(state: Dictionary, first: Dictionary) -> bool:
	var text := String(state.get("text", ""))
	if text.is_empty():
		return false
	return float(first["limit"]) - float(first["x"]) - 8.0 >= Draw.text_w(text, Draw.FS_AUX)


## 有状态文案但首行放不下 → 挪到次行行首
static func state_deferred(state: Dictionary, first: Dictionary) -> bool:
	return not String(state.get("text", "")).is_empty() and not state_first(state, first)


## 次行有没有内容：工序行恒有；否则有人 / 入驻机构 / 筹建在办 / 状态文案挪了下来
static func needs_second(api, org: Dictionary, slot_name: String, step_index: int, width: float) -> bool:
	if step_index >= 0:
		return true
	var s := slot(org, slot_name)
	if s.is_empty():
		return false
	if not String(s.get("institution", "")).is_empty() or not (s.get("persons", []) as Array).is_empty():
		return true
	if not Model.task_on(api, String(org.get("id", "")), slot_name).is_empty():
		return true
	return state_deferred(state(api, org, slot_name, step_index), first_line(api, org, slot_name, width))
