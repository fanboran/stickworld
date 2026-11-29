extends Node
## 集成测试：城街人物对话 + 新手提示分层（真 GameRoot 新开局全链）。
##
## 覆盖：
##   1. 主街有名人物落位（3 独特追随者 + 动员官实体挂对话身份，同一个人只有一份）
##   2. 对话 view 数据驱动（身份/2~4 行状态台词）+ 打开对话窗不写任何账面（只读）
##   3. 状态旗标变化 → 台词随之变化（无锻造坊 → 有锻造坊但无人看炉）
##   4. 新手提示：主街首次进入只播一次（已读位持久，第二次 fire 为 0）
##   5. 新手提示：聚落面板/可招募/出征三节点各一次；可招募提示由候选出现自动触发
##   6. 文案键位来自 InputBindings（无 {key:} 残留），玩家改键自动跟随
##   7. 雇佣独特追随者后复用街头实体（不再多出一份场景实体）
##
## 运行：
##   godot --headless --path stick-world res://tests/integration/test_npc_dialogue.tscn -- --fresh-start

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const TestHelpers := preload("res://tests/core/test_helpers.gd")
const GameRootScene := preload("res://modules/world/scenes/game_root.tscn")

const BOOT_TIMEOUT := 60.0
const STREET_NPC_COUNT := 4

var _runner: TestRunner
var _game_root: Node = null
var _notifications: Array = []
var _api: Node = null


func _ready() -> void:
	SaveManager.set_auto_save_enabled(false)
	EventBus.ui_notification.connect(_on_notification)
	_runner = TestRunner.new()
	_boot_async()


func _on_notification(title: String, body: String, _level: String) -> void:
	_notifications.append({"title": title, "body": body})


func _boot_async() -> void:
	_game_root = GameRootScene.instantiate()
	add_child(_game_root)
	var ok := await TestHelpers.await_condition(
		func(): return _game_root.get_current_map() != null, BOOT_TIMEOUT, "GameRoot 地图就绪")
	if not ok:
		print("[FATAL] 地图未就绪")
		TestRunner.finish_process(self, 1)
		return
	_api = get_tree().get_first_node_in_group("economy_api")
	ok = await TestHelpers.await_condition(
		func(): return _api != null and _api.is_initialized(), BOOT_TIMEOUT, "经济内核初始化")
	if ok:
		ok = await TestHelpers.await_condition(
			func(): return get_tree().get_nodes_in_group("dialogue_npc").size() >= STREET_NPC_COUNT,
			BOOT_TIMEOUT, "主街对话人物落位（含动员官实体）")
	if not ok:
		print("[FATAL] 对话人物未落位（经济/地图/装配异常）")
		TestRunner.finish_process(self, 1)
		return
	_runner.add_test("主街人物: 四位有名人物挂对话身份且不重复", _test_street_roster, true)
	_runner.add_test("对话: view 数据驱动 + 打开窗口不写账面", _test_dialogue_view_readonly, true)
	_runner.add_test("对话: 状态变化切换台词（无坊 → 有坊缺人）", _test_dialogue_state_change, true)
	_runner.add_test("新手提示: 进主街只播一次（第二次 fire 为 0）", _test_tip_street_once, true)
	_runner.add_test("新手提示: 面板/可招募/出征各一次 + 候选自动触发", _test_tips_nodes, true)
	_runner.add_test("雇佣: 独特追随者复用街头实体（场景只有一份）", _test_hire_reuses_anchor, true)
	await _runner.run_async()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


# ─────────────────────────── 用例 ───────────────────────────

func _test_street_roster() -> void:
	var svc := get_tree().get_first_node_in_group("street_dialogue_service")
	_runner.assert_not_null(svc, "StreetDialogueService 已装配")
	if svc == null:
		return
	var names: Dictionary = {}
	var seen_ids: Dictionary = {}
	for node: Node in get_tree().get_nodes_in_group("dialogue_npc"):
		var npc := node as Node2D
		if npc == null or not is_instance_valid(npc) or not npc.is_inside_tree():
			continue
		var id := String(npc.get_meta("dialogue_npc_id", ""))
		var npc_name := String(npc.get_meta("dialogue_npc_name", ""))
		_runner.assert_false(id.is_empty(), "对话人物 %s 有 id" % str(npc))
		_runner.assert_false(npc_name.is_empty(), "对话人物 %s 有称呼" % str(npc))
		names[npc_name] = true
		seen_ids[id] = true
	_runner.assert_equal(seen_ids.size(), STREET_NPC_COUNT, "四位人物 id 各不相同（%d）" % seen_ids.size())
	for expected in ["周铁匠", "林药师", "独眼老兵", "动员官"]:
		_runner.assert_true(names.has(expected), "主街有 %s" % expected)


func _test_dialogue_view_readonly() -> void:
	var svc := get_tree().get_first_node_in_group("street_dialogue_service")
	_runner.assert_not_null(svc, "StreetDialogueService 可用")
	if svc == null:
		return
	var before := _economy_snapshot()
	var view: Dictionary = svc.build_dialogue_view("unique_smith_zhou")
	_runner.assert_equal(String(view.get("name", "")), "周铁匠", "view 带人物称呼")
	_runner.assert_true(String(view.get("identity", "")).contains("铁匠"), "扣题一句身份介绍")
	var lines: Array = view.get("lines", [])
	_runner.assert_true(lines.size() >= 2 and lines.size() <= 4, "台词 2~4 行（实际 %d）" % lines.size())
	_runner.assert_true(String(view.get("status", "")).contains("人望"), "抬头状态行带账面对账")
	# 四位人物都能构建对话（数据与人口匹配链路齐全）
	for npc_id in ["unique_smith_zhou", "unique_herbalist_lin", "unique_veteran_oneeye", "mobilization_officer"]:
		var each: Dictionary = svc.build_dialogue_view(npc_id)
		_runner.assert_false(each.is_empty(), "%s 可构建对话 view" % npc_id)
		_runner.assert_true((each.get("lines", []) as Array).size() >= 2, "%s 至少有 2 行台词" % npc_id)
	# 模拟真实交互：玩家站到周铁匠旁边再发请求（否则自动关窗逻辑会立刻收窗）
	var anchor := _find_dialogue_entity("unique_smith_zhou")
	var player: Node2D = _game_root.get_player_entity()
	if anchor != null and player != null:
		player.global_position = anchor.global_position + Vector2(36.0, 0.0)
	EventBus.dialogue_requested.emit("unique_smith_zhou")
	await _frames(2)
	var panel: Control = get_tree().get_first_node_in_group("settlement_panel")
	_runner.assert_not_null(panel, "聚落面板仍在（未被打扰）")
	var dlg: Control = get_tree().get_first_node_in_group("npc_dialogue_panel")
	_runner.assert_not_null(dlg, "对话窗已挂载")
	if dlg != null:
		_runner.assert_true(dlg.visible, "按交互请求后对话窗可见")
		dlg.close()
	_runner.assert_equal(_economy_snapshot(), before, "打开对话窗不写任何经济/世界账面（只读）")


func _test_dialogue_state_change() -> void:
	var svc := get_tree().get_first_node_in_group("street_dialogue_service")
	_runner.assert_not_null(svc, "StreetDialogueService 可用")
	if svc == null:
		return
	var before: Dictionary = svc.build_dialogue_view("unique_smith_zhou")
	_runner.assert_false(_joined(before.get("lines", [])).contains("炉子还没人看"),
			"无锻造坊时不出现'有人看炉'分支")
	# 追加一座锻造坊（只改建筑账，不派人）：台词应切到"架子立起来了，炉子没人看"
	var buildings: Dictionary = _api.state.buildings
	(buildings.get("smithy", []) as Array).append({
		"id": "b_test_smithy", "type": "smithy", "storeys": 1,
		"interior": {"熔炉": true}, "org_id": "", "operational": true,
	})
	_api.settlement_changed.emit()
	await _frames(2)
	var after: Dictionary = svc.build_dialogue_view("unique_smith_zhou")
	var text := _joined(after.get("lines", []))
	_runner.assert_true(text.contains("炉子还没人看"), "有锻造坊且无人时台词切换（%s）" % text)


func _test_tip_street_once() -> void:
	var tips := get_tree().get_first_node_in_group("beginner_tips_service")
	_runner.assert_not_null(tips, "BeginnerTipsService 已装配")
	_runner.assert_true(tips.has_seen("street_first_enter"), "进主街已记已读")
	var fired: int = tips.fire_trigger("street_enter")
	_runner.assert_equal(fired, 0, "第二次进主街不再播报")
	var street_notice := _find_notice("新手提示 · 主街")
	_runner.assert_false(street_notice.is_empty(), "主街提示进过通知流")
	if not street_notice.is_empty():
		var body := String(street_notice.get("body", ""))
		_runner.assert_false(body.contains("{key:"), "提示文案无未替换键位占位")
		_runner.assert_true(body.contains(InputBindings.action_key_hint("user_control/interact")),
				"交互提示键位来自 InputBindings")
		# 导航教程句已删（UT-2a）：「按 B 打开聚落管理」由阶段目标与顶栏承担，
		# 主街提示不再教聚落面板键
		_runner.assert_false(body.contains(InputBindings.action_key_hint("world/panel_settlement")),
				"主街提示不再教聚落面板键（导航句已删）")


func _test_tips_nodes() -> void:
	var tips := get_tree().get_first_node_in_group("beginner_tips_service")
	if tips == null:
		_runner.assert_not_null(tips, "BeginnerTipsService 可用")
		return
	# 聚落面板：首次开→1，再开→0
	var panel_first: int = tips.fire_trigger("settlement_panel")
	_runner.assert_equal(panel_first, 1, "聚落面板提示只播一次")
	_runner.assert_equal(tips.fire_trigger("settlement_panel"), 0, "重开面板不再播")
	var panel_notice := _find_notice("新手提示 · 聚落管理")
	_runner.assert_false(panel_notice.is_empty(), "聚落面板提示进过通知流")
	if not panel_notice.is_empty():
		_runner.assert_false(String(panel_notice.get("body", "")).contains("{key:"),
				"面板提示无未替换键位占位")
	# 可招募：造出床位 → 人望 8 → 慕名候选出现，服务自动播一次
	var houses: Array = _api.state.buildings.get("house", [])
	houses.append({"id": "b_test_house", "type": "house", "storeys": 2,
		"interior": {"床铺": true}, "org_id": "", "operational": true})
	_api.followers.add_renown(8)
	await _frames(3)
	var cand: Dictionary = _api.state.hire_candidate
	_runner.assert_false(cand.is_empty(), "人望越过阈值后门口出现候选")
	_runner.assert_equal(String(cand.get("unique_id", "")), "unique_smith_zhou", "首档候选是独特追随者周铁匠")
	_runner.assert_true(tips.has_seen("hire_first_available"), "可招募提示已自动播报")
	_runner.assert_equal(tips.fire_trigger("hire_candidate"), 0, "可招募提示不重播")
	# 出征：首次请求只播一次
	_runner.assert_equal(tips.fire_trigger("expedition"), 1, "首次出征提示播一次")
	_runner.assert_equal(tips.fire_trigger("expedition"), 0, "再次出征不重播")
	var exp_notice := _find_notice("新手提示 · 出征")
	_runner.assert_false(exp_notice.is_empty(), "出征提示进过通知流")
	if not exp_notice.is_empty():
		_runner.assert_false(String(exp_notice.get("body", "")).contains("{key:"),
				"出征提示无未替换键位占位")
		_runner.assert_true(String(exp_notice.get("body", "")).contains(
				InputBindings.action_key_hint("common/toggle_world_map")), "战略图键位来自 InputBindings")


func _test_hire_reuses_anchor() -> void:
	var cand: Dictionary = _api.state.hire_candidate
	if cand.is_empty():
		_runner.assert_false(cand.is_empty(), "有可雇佣候选（前序用例已造出）")
		return
	var result: Dictionary = _api.followers.hire()
	_runner.assert_true(bool(result.get("ok", false)), "雇佣成功（%s）" % String(result.get("reason", "")))
	await _frames(5)
	var person: Dictionary = {}
	for p: Variant in _api.get_people():
		if p is Dictionary and String((p as Dictionary).get("unique_id", "")) == "unique_smith_zhou":
			person = p
			break
	_runner.assert_false(person.is_empty(), "周铁匠已入聚落人口")
	if person.is_empty():
		return
	var entity_id := String(person.get("entity_id", ""))
	_runner.assert_false(entity_id.is_empty(), "人口记录绑定了场景实体")
	var count := 0
	var bound: Node2D = null
	for node: Node in get_tree().get_nodes_in_group("dialogue_npc"):
		var npc := node as Node2D
		if npc == null or not is_instance_valid(npc) or not npc.is_inside_tree():
			continue
		if String(npc.get_meta("dialogue_npc_id", "")) != "unique_smith_zhou":
			continue
		count += 1
		bound = npc
	_runner.assert_equal(count, 1, "周铁匠在场景里只有一份（不重复实体）")
	_runner.assert_not_null(bound, "对话实体仍在")
	if bound != null:
		_runner.assert_equal(str(bound.get_instance_id()), entity_id, "人口记录复用原街头实体")


# ─────────────────────────── 小工具 ───────────────────────────

func _economy_snapshot() -> String:
	if _api == null or not _api.is_initialized():
		return "uninit"
	var parts: Array = [
		JSON.stringify(_api.get_stocks()),
		str(_api.get_population()),
		str(_api.get_housing_cap()),
		str(int(_api.state.renown)),
		JSON.stringify(_api.state.hire_candidate),
		str(_api.get_people().size()),
	]
	return "|".join(parts)


func _find_notice(title: String) -> Dictionary:
	for row: Variant in _notifications:
		if row is Dictionary and String((row as Dictionary).get("title", "")) == title:
			return row as Dictionary
	return {}


func _find_dialogue_entity(npc_id: String) -> Node2D:
	for node: Node in get_tree().get_nodes_in_group("dialogue_npc"):
		var npc := node as Node2D
		if npc != null and is_instance_valid(npc) \
				and String(npc.get_meta("dialogue_npc_id", "")) == npc_id:
			return npc
	return null


func _joined(lines: Array) -> String:
	return "｜".join(lines)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame
