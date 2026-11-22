extends RefCounted
## EconomyAPI 追随者动作面（雇佣/婉拒/人望），由 API 持有为 `api.followers`。
## 规则在 sim_followers；本助手只做调用 + 信号/呈报编排。

const SimScript := preload("res://modules/economy/scripts/settlement_sim.gd")

var api: Node = null


func hire() -> Dictionary:
	if api == null or not api._initialized:
		return {"ok": false, "reason": "经济内核未初始化"}
	var result: Dictionary = SimScript.hire_candidate(api.state)
	if not bool(result.get("ok", false)):
		api.state.feed.append({"t": api.state.hours,
			"text": "雇佣失败：%s" % String(result.get("reason", "未知原因")),
			"level": "bad"})
		api._flush_feed()
		api.settlement_changed.emit()
		return result
	api._signals.snapshot(api)
	api._flush_feed()
	api.settlement_changed.emit()
	var person: Dictionary = result.get("person", {})
	if not person.is_empty():
		api.person_joined.emit(String(person.get("id", "")))
	return result


func dismiss() -> void:
	if api == null or not api._initialized:
		return
	SimScript.dismiss_candidate(api.state)
	api._flush_feed()
	api.settlement_changed.emit()


func add_renown(amount: int) -> void:
	if api == null or not api._initialized:
		return
	SimScript.add_renown(api.state, amount)
	api._flush_feed()
	api.settlement_changed.emit()


func renown() -> int:
	return int(api.state.renown) if api != null else 0


func candidate() -> Dictionary:
	return api.state.hire_candidate if api != null else {}
