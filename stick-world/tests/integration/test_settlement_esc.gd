extends Node
## 集成测试：聚落面板 ESC 逐级退在**真机链路上**成立（真 GameRoot + 真经济内核 + 真视口输入管线）。
##
## 运行：
##   godot --headless --path stick-world res://tests/integration/test_settlement_esc.tscn -- --fresh-start
##
## 覆盖（ESC 全部经 Input.parse_input_event 投喂，与玩家按键同一条视口输入管线：
## `_input` → GUI → `_shortcut_input` → `_unhandled_key_input` → `_unhandled_input`）：
##   - 开机后 B 键打开聚落面板（ShortcutGate → group 查找 → panel.open）；
##   - 建造页把三级「退」同时打开（扩建位 armed ＋ 建筑详情 ＋ 加层明细），ESC 逐级退：
##       #1 收扩建位（面板不关） → #2 收加层明细（详情还在） → #3 收建筑详情（回总览）
##       → #4 关面板——且这一发 ESC 不再被 ShortcutGate 当成空栈 ESC 去开暂停菜单；
##   - 每一级都断言旁的界面（暂停菜单 / 设置 / 背包 / 组织管理 / 模态栈）没被开或关；
##   - 接管模式中 ESC 先退接管（UserControlInterface 在 `_input` 层，比面板的
##     `_unhandled_input` 早），面板状态原样保留；再按一次才轮到面板逐级退。
##
## 为什么不能像 O2 工装那样直投面板 _unhandled_input：真机上 ESC 先过 `_input`
## （接管接口就是这一层），面板的 `_unhandled_input` 还得跟 GameRoot.ShortcutGate
## （同样 `_unhandled_input`）抢先后——直投面板量不到这两段。
##
## 退出码：0 全部通过，1 有失败。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const TestHelpers := preload("res://tests/core/test_helpers.gd")
const GameRootScene := preload("res://modules/world/scenes/game_root.tscn")

const BOOT_TIMEOUT := 45.0
## 投键后的观察窗口：面板刷新按 TICK=0.1s 合并，页面淡入要几帧，4 帧足够读到落定态
const SETTLE_FRAMES := 4

var _runner: TestRunner
var _game_root: Node = null
var _api: Node = null
var _panel: Control = null
var _pause: Control = null


func _ready() -> void:
	_runner = TestRunner.new()
	_flow_async()


func _flow_async() -> void:
	# 开局种子钉死（同 test_city_live）：开局仓库左/右翼由 run_seed 决定，锁死免逐局漂移
	seed(20261129)
	SaveManager.set_auto_save_enabled(false)
	_game_root = GameRootScene.instantiate()
	add_child(_game_root)
	var booted: bool = await TestHelpers.await_condition(
			func() -> bool: return _game_root.get("_boot_world_phase") == false \
					and _game_root.get_pause_menu_panel() != null,
			BOOT_TIMEOUT, "GameRoot boot 完成（载入屏淡出+面板装配）")
	_api = get_tree().get_first_node_in_group("economy_api")
	_panel = get_tree().get_first_node_in_group("settlement_panel") as Control
	_pause = _game_root.get_pause_menu_panel() if _game_root.has_method("get_pause_menu_panel") else null

	# ── 1. 开机 + B 键打开 ──
	_runner.begin_test("开机: 真 GameRoot 装上聚落面板，B 键经 ShortcutGate 打开")
	_runner.assert_true(booted, "GameRoot 应在 %.0fs 内 boot 完成" % BOOT_TIMEOUT)
	_runner.assert_true(_api != null and bool(_api.call("is_initialized")), "经济内核在新开局可玩")
	_runner.assert_not_null(_panel, "聚落面板已装配（group settlement_panel）")
	_runner.assert_not_null(_pause, "暂停菜单已装配")
	if _panel == null or _api == null:
		_runner.end_test()
		_finish()
		return
	_runner.assert_false(_panel.visible, "开机时聚落面板隐藏")
	_runner.assert_false(TimeManager.is_paused(), "开机不处于暂停（面板是非模态浮动窗）")
	# 建造页门控：建造←任一「建造」槽在编。真机路径走真组织动作（根「生产」槽放人 → 筹建生产局 →
	# 生产局「建造」槽放人），与 test_city_live 起工程队的同一套 api
	var unlocked := _unlock_build_tab()
	_runner.assert_true(unlocked, "建造页门控已解锁（生产局「建造」槽在编）")
	_send_key(KEY_B)
	var opened: bool = await TestHelpers.await_condition(
			func() -> bool: return _panel.visible, 2.0, "B 键打开聚落面板")
	_runner.assert_true(opened, "B 键应经 ShortcutGate 打开聚落面板")
	_runner.assert_true(_others_quiet(), "打开面板不碰旁的界面（暂停/设置/背包/组织/模态栈）")
	_runner.end_test()

	# ── 2. 建造页三级同开（都走真控件/公共入口） ──
	_runner.begin_test("建造页: 扩建位 / 建筑详情 / 加层明细三级同时打开")
	_panel.call("set_tab", "build")
	await _settle()
	_runner.assert_equal(String(_panel.call("current_tab_id")), "build", "切到建造页")
	_runner.assert_true(_press_anchor("右"), "街景条右端有扩建位 Anchor_右")
	await _settle()
	_runner.assert_equal(String(_ui_state().get("city_menu", "")), "右", "点扩建位＝选定右翼端（armed）")
	# 点街上的楼＝开详情：面板公共入口（与点楼落的同一个 selection + 重建）
	_panel.call("focus_building", "town_hall", 0)
	await _settle()
	_runner.assert_not_null(_find("DetailBox"), "建筑详情已打开（市政厅）")
	var open_btn := _find("FloorOpen")
	_runner.assert_not_null(open_btn, "详情里有「加层 ▸」入口")
	if open_btn != null:
		open_btn.emit_signal("pressed")
	await _settle()
	_runner.assert_true(bool(_ui_state().get("floor_open", false)), "「加层 ▸」展开六环节明细")
	_runner.assert_not_null(_find("FloorGo"), "明细展开后「开工」钮在位")
	_runner.assert_true(_panel.visible, "三级同开时面板仍在")
	_runner.end_test()

	# ── 3. ESC 第一级：收扩建位 ──
	_runner.begin_test("ESC 第一级: 收扩建位（面板不关、明细与详情不动）")
	var consumed := await _press_esc()
	_runner.assert_true(consumed, "ESC 事件被消费（不是无人认领）")
	_runner.assert_true(_panel.visible, "第一级 ESC 不关面板")
	_runner.assert_equal(String(_ui_state().get("city_menu", "")), "", "扩建位已收起")
	_runner.assert_true(bool(_ui_state().get("floor_open", false)), "加层明细仍在展开")
	_runner.assert_equal(String((_panel.get("selection") as Dictionary).get("building_type", "")),
			"town_hall", "建筑详情仍选中市政厅")
	_runner.assert_not_null(_find("DetailBox"), "详情节点仍在")
	_runner.assert_true(_others_quiet(), "第一级 ESC 没碰旁的界面")
	_runner.end_test()

	# ── 4. ESC 第二级：收加层明细 ──
	_runner.begin_test("ESC 第二级: 收加层明细（详情还在、面板不关）")
	consumed = await _press_esc()
	_runner.assert_true(consumed, "ESC 事件被消费")
	_runner.assert_true(_panel.visible, "第二级 ESC 不关面板")
	_runner.assert_false(bool(_ui_state().get("floor_open", false)), "加层明细已收起")
	_runner.assert_null(_find("FloorGo"), "「开工」钮随明细收起")
	_runner.assert_not_null(_find("DetailBox"), "建筑详情还在")
	_runner.assert_equal(String((_panel.get("selection") as Dictionary).get("building_type", "")),
			"town_hall", "选中仍是市政厅")
	_runner.assert_true(_others_quiet(), "第二级 ESC 没碰旁的界面")
	_runner.end_test()

	# ── 5. ESC 第三级：收建筑详情 ──
	_runner.begin_test("ESC 第三级: 收建筑详情回总览（面板不关）")
	consumed = await _press_esc()
	_runner.assert_true(consumed, "ESC 事件被消费")
	_runner.assert_true(_panel.visible, "第三级 ESC 不关面板")
	_runner.assert_null(_find("DetailBox"), "详情已收起回总览")
	_runner.assert_equal(String((_panel.get("selection") as Dictionary).get("building_type", "")),
			"", "选中已清")
	_runner.assert_not_null(_find("CityStrip"), "总览的街景条回来了")
	_runner.assert_true(_others_quiet(), "第三级 ESC 没碰旁的界面")
	_runner.end_test()

	# ── 6. ESC 第四级：关面板，且不误开暂停菜单 ──
	_runner.begin_test("ESC 第四级: 关面板，且这一发不被 ShortcutGate 抢去开暂停菜单")
	consumed = await _press_esc()
	_runner.assert_true(consumed, "ESC 事件被消费")
	_runner.assert_false(_panel.visible, "面板已关")
	_runner.assert_false(_pause.visible, "暂停菜单没被开（ESC 到面板为止，没落到 ShortcutGate）")
	_runner.assert_false(TimeManager.is_paused(), "关面板不暂停")
	_runner.assert_true(_others_quiet(), "关面板没碰旁的界面")
	_runner.end_test()

	# ── 7. 接管模式 ESC 的优先级：先退接管，再按才轮到面板 ──
	_runner.begin_test("接管中 ESC: 先退接管（_input 层），面板状态原样保留")
	_send_key(KEY_B)
	var reopened: bool = await TestHelpers.await_condition(
			func() -> bool: return _panel.visible, 2.0, "再按 B 重开面板")
	_runner.assert_true(reopened, "再按 B 重开面板")
	var dispatcher: Node = _game_root.get("input_dispatcher")
	_runner.assert_not_null(dispatcher, "输入分发器已装配")
	_panel.call("set_tab", "build")
	await _settle()
	_runner.assert_true(_press_anchor("右"), "再选右翼端")
	await _settle()
	var arm_before := String(_ui_state().get("city_menu", ""))
	if dispatcher != null:
		dispatcher.call("enter_user_control_mode")
	await _settle()
	_runner.assert_equal(int(dispatcher.call("get_mode")) if dispatcher != null else -1,
			PlayerControlAPI.Mode.USER_CONTROL, "已进入接管模式")
	consumed = await _press_esc()
	_runner.assert_true(consumed, "接管中 ESC 被消费（退出接管）")
	_runner.assert_equal(int(dispatcher.call("get_mode")) if dispatcher != null else -1,
			PlayerControlAPI.Mode.EXPLORE, "ESC 先退接管回探索")
	_runner.assert_true(_panel.visible, "退接管这一发 ESC 不动面板")
	_runner.assert_equal(String(_ui_state().get("city_menu", "")), arm_before,
			"面板的扩建位原样保留")
	# 再按一次才轮到面板：收扩建位
	consumed = await _press_esc()
	_runner.assert_true(consumed, "再按 ESC 被消费")
	_runner.assert_true(_panel.visible, "第二发才轮到面板（收一级，不关）")
	_runner.assert_equal(String(_ui_state().get("city_menu", "")), "", "第二发收起扩建位")
	_runner.end_test()

	_finish()


# ─────────────────────────────── 夹具 ────────────────────────────────

## 建造页门控解锁：根「生产」槽派人 → 筹建生产局（3 游戏时）→ 生产局「建造」槽派人。
## 用真组织动作（与 test_city_live 起工程队同一套），不造 demo 状态。
func _unlock_build_tab() -> bool:
	var order: Array = _api.get("state").order
	if order.is_empty():
		return false
	var root_id := str(order[0])
	if not bool(_api.call("put_best", root_id, "生产")):
		return false
	if not bool(_api.call("start_org_task", root_id, "生产", "production_bureau")):
		return false
	_api.call("advance", 3.2)
	var bureau: Dictionary = _api.get("state").first_org_of_template("production_bureau")
	if bureau.is_empty():
		return false
	return bool(_api.call("put_best", str(bureau.get("id", "")), "建造"))


## 键盘投喂（同玩家按键）：keycode 与 physical_keycode 双填（OS 真键两字段都有，
## 玩法键是 physical 绑定，只填 keycode 不命中 is_action）。
func _send_key(code: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = true
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


## 真机 ESC：Input.parse_input_event → 视口输入管线（_input → GUI → _unhandled_input）。
## 返回这一发是否被消费（视口 handled 标记）。松开事件随后补发，避免 Input 一直认为 ESC 按着。
func _press_esc() -> bool:
	var ev := InputEventKey.new()
	ev.keycode = KEY_ESCAPE
	ev.physical_keycode = KEY_ESCAPE
	ev.pressed = true
	Input.parse_input_event(ev)
	Input.flush_buffered_events()
	var handled: bool = get_viewport().is_input_handled()
	await _settle()
	var up := InputEventKey.new()
	up.keycode = KEY_ESCAPE
	up.physical_keycode = KEY_ESCAPE
	up.pressed = false
	Input.parse_input_event(up)
	Input.flush_buffered_events()
	return handled


## 点扩建位：发控件自己的 pressed 信号（与真点击经 _gui_input 发的是同一个信号，
## 点→信号的命中与坐标由 tests/dev/org_civic_shots.gd 的真鼠标点击链守）。
func _press_anchor(side: String) -> bool:
	var a := _find("Anchor_" + side)
	if a == null:
		return false
	a.emit_signal("pressed", side)
	return true


func _ui_state() -> Dictionary:
	return _panel.get("ui_state")


func _find(node_name: String) -> Control:
	return _panel.find_child(node_name, true, false) as Control


## 旁的界面一个都没开/关（ESC 只该动聚落面板）
func _others_quiet() -> bool:
	if _pause != null and _pause.visible:
		return false
	var settings: Control = _game_root.get_settings_menu_panel() \
			if _game_root.has_method("get_settings_menu_panel") else null
	if settings != null and settings.visible:
		return false
	var inv: Control = _game_root.get("_inventory_screen") as Control
	if inv != null and inv.visible:
		return false
	var org: Control = _game_root.get_org_panel() \
			if _game_root.has_method("get_org_panel") else null
	if org != null and org.visible:
		return false
	var ui_root: Variant = _game_root.get("ui_root")
	if ui_root != null and ui_root.has_method("get_modal_stack"):
		var stack: Node = ui_root.get_modal_stack()
		if stack != null and bool(stack.call("is_any_open")):
			return false
	return true


func _settle() -> void:
	for i in SETTLE_FRAMES:
		await get_tree().process_frame


func _finish() -> void:
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)
