extends RefCounted
## EconomyAPI 玩家/世界动作助手（征募/阵亡移除/占领反哺）。
## 规则在 settlement_sim，本类只做「调用 + 信号/呈报」编排，API 一行转发。

const SimScript := preload("res://modules/economy/scripts/settlement_sim.gd")


static func recruit_soldier(api) -> Dictionary:
	if not api._initialized:
		return {"ok": false, "reason": "经济内核未初始化"}
	var result: Dictionary = SimScript.recruit_soldier(api.state)
	if not bool(result.get("ok", false)):
		api.state.feed.append({"t": api.state.hours,
			"text": "征募失败：%s" % String(result.get("reason", "未知原因")), "level": "bad"})
		api._flush_feed()
		api.settlement_changed.emit()
		return result
	api.soldier_ready.emit(String(result.get("person_id", "")))
	api._signals.snapshot(api)
	api._flush_feed()
	api.settlement_changed.emit()
	return result


static func demobilize_soldiers(api) -> int:
	if not api._initialized:
		return 0
	var ids: Array = SimScript.demobilize_soldiers(api.state)
	if not ids.is_empty():
		api.soldiers_demobilized.emit(ids)
		api._signals.snapshot(api)
		api._flush_feed()
		api.settlement_changed.emit()
	return ids.size()


static func remove_person(api, person_id: String) -> void:
	if not api._initialized:
		return
	SimScript.remove_person(api.state, person_id)
	api._signals.emit_diffs(api)
	api._flush_feed()
	api.settlement_changed.emit()


static func found_settlement(api) -> bool:
	var ok: bool = SimScript.found_settlement(api.state)
	if ok:
		api.settlement_founded.emit()
		api._signals.snapshot(api)
		api._flush_feed()
		api.settlement_changed.emit()
	return ok


static func apply_conquest_rewards(api, pop_gain: int) -> void:
	if not api._initialized:
		return
	SimScript.apply_conquest_rewards(api.state, pop_gain)
	api._signals.snapshot(api)
	api._flush_feed()
	api.settlement_changed.emit()
