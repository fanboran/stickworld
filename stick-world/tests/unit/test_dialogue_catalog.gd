extends Node
## 单元测试：城街对话/新手提示数据表（纯 JSON + 纯算法，零 autoload/场景树）。
##
## 覆盖：人物表结构 / 独特追随者一致性（id·名字与 SimFollowers.UNIQUE_NPCS 同源）/
## 条件行筛选（requires·forbids·上限）/ 旗标文档完备（数据里用到的旗标都登记）/
## 提示表触发点白名单 / {key:动作} 占位渲染 / 提示已读位（TipMemory）一次性与往返。

## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const Catalog := preload("res://modules/world/scripts/dialogue/dialogue_catalog.gd")
const TipMemoryScript := preload("res://modules/world/scripts/dialogue/tip_memory.gd")
const SimFollowers := preload("res://modules/economy/scripts/sim/sim_followers.gd")

const NPCS_PATH := "res://config/dialogues/street_npcs.json"
const TIPS_PATH := "res://config/dialogues/beginner_tips.json"

var _runner: TestRunner
var _npcs: Array = []


func _ready() -> void:
	_runner = TestRunner.new()
	_npcs = Catalog.load_npcs(NPCS_PATH)
	_runner.add_test("城街人物: 数据表结构与身份完整性", _test_npc_structure)
	_runner.add_test("城街人物: 独特追随者 id/名字与 SimFollowers 同源", _test_unique_npc_alignment)
	_runner.add_test("城街人物: 台词条件筛选（requires/forbids/上限）", _test_line_selection)
	_runner.add_test("城街人物: 台词用到的状态旗标都有文档", _test_flags_documented)
	_runner.add_test("新手提示: 触发点在白名单且 id 唯一", _test_tips_structure)
	_runner.add_test("文案: {key:动作} 用键位解析器替换，无残留占位", _test_render_key_token)
	_runner.add_test("提示已读位: 一次性语义与 JSON 往返", _test_seen_tips_roundtrip)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _test_npc_structure() -> void:
	_runner.assert_equal(_npcs.size(), 4, "主街人物 4 位（3 独特追随者 + 动员官）")
	var ids: Dictionary = {}
	for npc_v: Variant in _npcs:
		var npc: Dictionary = npc_v
		var id := String(npc.get("id", ""))
		_runner.assert_false(ids.has(id), "人物 id 唯一: %s" % id)
		ids[id] = true
		_runner.assert_false(String(npc.get("name", "")).is_empty(), "%s 有称呼" % id)
		_runner.assert_false(String(npc.get("identity", "")).is_empty(), "%s 有身份介绍" % id)
		_runner.assert_false(String(npc.get("spot", "")).is_empty(), "%s 有落脚点" % id)
		_runner.assert_true((npc.get("lines", []) as Array).size() >= 4, "%s 台词行足够筛选" % id)


func _test_unique_npc_alignment() -> void:
	for tier: Variant in SimFollowers.UNIQUE_NPCS:
		var def: Dictionary = SimFollowers.UNIQUE_NPCS[tier]
		var found := Catalog.find_npc(_npcs, String(def.get("id", "")))
		_runner.assert_false(found.is_empty(), "独特追随者 %s 有对话条目" % String(def.get("id", "")))
		if not found.is_empty():
			_runner.assert_equal(String(found.get("name", "")), String(def.get("name", "")),
					"名字与追随者表一致: %s" % String(def.get("name", "")))


func _test_line_selection() -> void:
	var smith := Catalog.find_npc(_npcs, "unique_smith_zhou")
	_runner.assert_false(smith.is_empty(), "周铁匠条目存在")
	# 无条件全假 → 只命中兜底行，仍在 2~4 行区间
	var base: Array = Catalog.select_lines(smith, {})
	_runner.assert_true(base.size() >= 2 and base.size() <= Catalog.MAX_LINES,
			"无条件命中时取 2~4 行兜底（实际 %d）" % base.size())
	# 没有锻造坊 → 命中开店建议
	var missing := _joined(Catalog.select_lines(smith, {"smithy_missing": true}))
	_runner.assert_true(missing.contains("锻造坊"), "smithy_missing 命中锻造坊台词")
	# 已派人 + 缺矿 → 命中缺矿台词；已派人时"没人看炉子"行被 forbids 排除
	var low_ore_flags := {"smithy_built": true, "smithy_staffed": true, "iron_ore_low": true}
	var low_ore := _joined(Catalog.select_lines(smith, low_ore_flags))
	_runner.assert_true(low_ore.contains("铁矿"), "已派人且缺矿时提到铁矿")
	_runner.assert_false(low_ore.contains("炉子还没人看"), "已派人时排掉无人看炉台词（forbids）")
	# 上限：命中行多也只取 MAX_LINES
	var all_flags := {}
	for flag: Variant in (smith.get("lines", []) as Array):
		for req: Variant in ((flag as Dictionary).get("requires", []) as Array):
			all_flags[String(req)] = true
	var capped: Array = Catalog.select_lines(smith, all_flags)
	_runner.assert_true(capped.size() <= Catalog.MAX_LINES,
			"台词最多 %d 行（实际 %d）" % [Catalog.MAX_LINES, capped.size()])


func _test_flags_documented() -> void:
	var data := Catalog.load_json(NPCS_PATH)
	var doc: Dictionary = data.get("_doc", {})
	var known: Dictionary = doc.get("可用状态旗标", {})
	_runner.assert_false(known.is_empty(), "数据表登记了可用状态旗标")
	for npc_v: Variant in _npcs:
		var npc: Dictionary = npc_v
		for line_v: Variant in (npc.get("lines", []) as Array):
			var line: Dictionary = line_v
			for key: Variant in (line.get("requires", []) as Array):
				_runner.assert_true(known.has(String(key)),
						"%s 的 requires 旗标 %s 已登记" % [String(npc.get("id", "")), String(key)])
			for key: Variant in (line.get("forbids", []) as Array):
				_runner.assert_true(known.has(String(key)),
						"%s 的 forbids 旗标 %s 已登记" % [String(npc.get("id", "")), String(key)])


func _test_tips_structure() -> void:
	var tips := Catalog.load_tips(TIPS_PATH)
	_runner.assert_equal(tips.size(), 4, "四条新手提示（主街/聚落面板/可招募/出征）")
	var triggers: Dictionary = {}
	for tip_v: Variant in tips:
		var tip: Dictionary = tip_v
		var trigger := String(tip.get("trigger", ""))
		_runner.assert_true(Catalog.TIP_TRIGGERS.has(trigger), "触发点在白名单: %s" % trigger)
		triggers[trigger] = true
		_runner.assert_false(String(tip.get("text", "")).is_empty(), "提示 %s 有正文" % String(tip.get("id", "")))
	for expected in Catalog.TIP_TRIGGERS:
		_runner.assert_true(triggers.has(expected), "触发点 %s 有对应提示" % expected)


func _test_render_key_token() -> void:
	var tips := Catalog.load_tips(TIPS_PATH)
	var resolver := func(action: String) -> String:
		return "F" if action == "user_control/interact" else "B"
	for tip_v: Variant in tips:
		var tip: Dictionary = tip_v
		var text := Catalog.render_text(String(tip.get("text", "")), resolver)
		_runner.assert_false(text.contains("{key:"), "提示 %s 无残留键位占位" % String(tip.get("id", "")))
		_runner.assert_false(text.is_empty(), "提示 %s 渲染非空" % String(tip.get("id", "")))
	var raw := "按{key:user_control/interact}交谈，再按{key:world/panel_settlement}管理"
	var rendered := Catalog.render_text(raw, resolver)
	_runner.assert_equal(rendered, "按F交谈，再按B管理", "多个占位按解析器结果替换")
	var no_resolver := Catalog.render_text(raw, Callable())
	_runner.assert_false(no_resolver.contains("{key:"), "无解析器也不留占位")


func _test_seen_tips_roundtrip() -> void:
	var mem: RefCounted = TipMemoryScript.new()
	_runner.assert_false(mem.has("street_first_enter"), "新存档未读")
	_runner.assert_true(mem.mark("street_first_enter"), "首次标记返回 true")
	_runner.assert_false(mem.mark("street_first_enter"), "重复标记返回 false（一次性）")
	_runner.assert_true(mem.has("street_first_enter"), "标记后已读")
	# JSON 往返（存档行真实口径：data = JSON.stringify(memory.to_dict())）
	var parsed: Variant = JSON.parse_string(JSON.stringify(mem.to_dict()))
	_runner.assert_true(parsed is Dictionary, "已读位 JSON 可解析")
	var mem2: RefCounted = TipMemoryScript.new()
	mem2.from_dict(parsed)
	_runner.assert_true(mem2.has("street_first_enter"), "读档后已读位恢复（不重弹）")
	# 旧档无行 = 空载荷
	var mem3: RefCounted = TipMemoryScript.new()
	mem3.from_dict({})
	_runner.assert_false(mem3.has("street_first_enter"), "空载荷 = 未读")
	mem2.clear()
	_runner.assert_false(mem2.has("street_first_enter"), "新开局清空已读位")


func _joined(lines: Array) -> String:
	return "｜".join(lines)
