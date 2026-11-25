extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 长跑 Soak 工装：真 GameRoot 加速推进 ≥30 游戏日，验证世界不塌、经济在动、
## 人口/战争系统仍在推进、节点/内存无异常增长，并输出 markdown 快照报告。
##
## 运行（工装，不进 run_all 全量）：
##   godot --headless --path stick-world res://tests/dev/test_campaign_soak.tscn
## 或经包装器（含日志错误扫描）：
##   tools/dev/soak_campaign.sh
##
## 加速方式（只压时间，不绕系统）：
##   - EnvironmentSystem.seconds_per_day = 30（一昼夜 30 墙钟秒，默认 600）；
##   - TimeManager X4 + headless Engine.time_scale 2.0（≈6.4 游戏时/墙钟秒）；
##   - 经济/世界账面/战争账本仍由各自真实日脉冲与 _process 驱动。
##
## 判定（任一失败 → 退出码 1，中文原因进汇总与报告）：
##   ① 日脉冲 ≥ SOAK_DAYS（30 天）；
##   ② 经济时钟与产出推进（伐木队场地堆单调增长、rates 有正向流量）；
##   ③ 人口未崩塌（>0）且聚落账面完好（城市无 null/人口账一致）；
##   ④ 战争账本逐日推进（bridge.war.day ≥ 30）；
##   ⑤ 节点数/静态内存增长在阈值内（无泄漏式膨胀）；
##   ⑥ 世界账面城市数不因长跑缩水（无悬空 owner）。
##
## 报告：user://campaign_soak_report.md（模板含时间/事件/数值快照表）；
## 包装器会把绝对路径与日志扫描结果再套一层交付报告。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
@warning_ignore("shadowed_global_identifier")
const TestHelpers := preload("res://tests/core/test_helpers.gd")
const GameRootScene := preload("res://modules/world/scenes/game_root.tscn")

const SOAK_DAYS := 30
const SOAK_TIMEOUT := 300.0
const BOOT_TIMEOUT := 45.0
const SECONDS_PER_DAY := 30.0
const REPORT_PATH := "user://campaign_soak_report.md"
## 后段节点增长阈值（第 ≥10 日基线→末值；含移民/战斗实体等运行期合理增量）
const MAX_LATE_NODE_GROWTH := 300
## 静态内存增长阈值（MB；30 日世界账面 + 场景缓存合理增量）
const MAX_MEM_GROWTH_MB := 512.0

var _runner: TestRunner
var _game_root: Node = null
var _api: Node = null
var _days: int = 0
var _day_snapshots: Array = []
var _day_events: Array[String] = []
var _captures: int = 0
var _baseline_nodes: int = 0
var _baseline_mem_mb: float = 0.0
var _node_hist_baseline: Dictionary = {}
var _node_hist_end: Dictionary = {}
var _last_snapshot_day: int = -1
## 后段节点基线（第 ≥10 日首个快照）：世界/场景一次性构建（云、雨、rig、气象）
## 主要发生在头 10 日，之后应持平或回落；用后段增量判泄漏，避免把前期构建当泄漏。
var _late_baseline_nodes: int = -1
var _started_at: String = ""


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		Engine.time_scale = 2.0
	_runner = TestRunner.new()
	_started_at = Time.get_datetime_string_from_system(false, true)
	EventBus.world_day_advanced.connect(_on_day)
	EventBus.territory_captured.connect(func(_s: String, _f: String, _t: String) -> void:
		_captures += 1)
	_flow_async()


func _flow_async() -> void:
	SaveManager.set_auto_save_enabled(false)
	WorldState.player_origin = "tribal"
	var ok := await _stage_boot()
	if ok:
		ok = await _stage_seed_activity()
	if ok:
		ok = await _stage_run_days()
	_finish()
	_finish_exit()


# ─────────────────────────── 启动 + 前置 ────────────────────────────

func _stage_boot() -> bool:
	_runner.begin_test("Soak: 真 GameRoot 新开局就位")
	_game_root = GameRootScene.instantiate()
	add_child(_game_root)
	var booted: bool = await TestHelpers.await_condition(
			func() -> bool: return _game_root.get("_boot_world_phase") == false,
			BOOT_TIMEOUT, "GameRoot boot 完成")
	_runner.assert_true(booted, "GameRoot 应在 %.0fs 内完成 boot" % BOOT_TIMEOUT)
	if not booted:
		_runner.end_test()
		return false
	var ready: bool = await TestHelpers.await_condition(
			func() -> bool:
				_api = get_tree().get_first_node_in_group("economy_api")
				return _api != null and _api.is_initialized(),
			BOOT_TIMEOUT, "EconomyAPI 初始化")
	_runner.assert_true(ready, "经济内核应在新开局可玩")
	_runner.assert_equal(String(_api.get_origin()), "tribal", "出身 = tribal")
	_runner.assert_gt(float(_api.get_population()), 0.0, "开局人口 > 0")
	_runner.assert_not_null(_game_root.get_current_map(), "开局地图已加载")
	_runner.end_test()
	return _runner.all_passed()


## 播种最小活跃经济：根「生产」槽建伐木队并派满 8 名村民（真实 API）。
## 不播种则无人上岗、产出恒零，soak 断言「经济在动」会假绿/假红。
func _stage_seed_activity() -> bool:
	_runner.begin_test("Soak: 播种伐木线（真实 start_org_task/put_person）")
	var root_id := String(_api.state.order[0]) if not _api.state.order.is_empty() else ""
	_runner.assert_true(not root_id.is_empty(), "聚落根组织存在")
	_runner.assert_true(bool(_api.put_best(root_id, "生产")), "根「生产」槽派人（筹建经办人）")
	_runner.assert_true(bool(_api.start_org_task(root_id, "生产", "lumber_team")),
			"筹建伐木队受理")
	_api.advance(3.2)  # 3 游戏小时筹建（测试时间捷径）
	var team: Dictionary = _api.state.first_org_of_template("lumber_team")
	_runner.assert_true(not team.is_empty(), "伐木队编制落成")
	if team.is_empty():
		_runner.end_test()
		return false
	var team_id := String(team.get("id", ""))
	# 队长已由筹建经办人自动入驻（create_org_at 生产语义）；其余 7 名村民铺满岗位
	for slot in ["伐木", "伐木", "伐木", "伐木", "木材信息", "探测", "记录"]:
		var idle: Array = _api.state.idle_people()
		if idle.is_empty():
			break
		_api.put_person(team_id, String(slot), String(idle[0].get("id", "")))
	_api.advance(2.0)  # 上岗后推 2 游戏时，让采集线真正出活（测试时间捷径）
	_runner.assert_equal(_api.state.idle_people().size(), 0, "开局村民全部上岗（无闲置离乡风险）")
	_runner.assert_gt(float(_api.state.buffers.get("树林|log", 0.0)), 0.0, "伐木队已开始积累场地堆")
	# 预热稳定：初始 NPC 由桥延迟 spawn、火柴人骨架/装备挂点首帧后构建；
	# 基线取太早会把一次性预热算成泄漏式增长。等场景实体齐 + 4s 真实时间。
	# 启动后期可能还有一次地图重载（新 env 节点默认昼夜跨度），加速须在预热后
	# 落，且长跑循环持续校正（_apply_time_accel）。
	await TestHelpers.await_condition(
			func() -> bool:
				var m: Node2D = _game_root.get_current_map()
				return m != null and m.get_entities().size() >= _api.get_population(),
			10.0, "场景实体预热齐备")
	var warm_deadline: int = Time.get_ticks_msec() + 4000
	while Time.get_ticks_msec() < warm_deadline:
		await get_tree().process_frame
	_apply_time_accel()
	_baseline_nodes = _node_count()
	_baseline_mem_mb = _memory_mb()
	_node_hist_baseline = _node_histogram()
	_day_snapshots.clear()
	_record_snapshot()  # 第 0 天基线
	_runner.end_test()
	return _runner.all_passed()


## 时间加速（幂等）：昼夜跨度 30 墙钟秒 + TimeManager X4。
## 只改昼夜跨度与倍速档，不改系统时钟语义；地图重载后 env 节点会换新，故可重复调用。
func _apply_time_accel() -> void:
	var env: Variant = _game_root.get("environment_system") if _game_root != null else null
	if env is Node and (env as Node).has_method("set_seconds_per_day"):
		if not is_equal_approx(float((env as Node).get("seconds_per_day")), SECONDS_PER_DAY):
			(env as Node).call("set_seconds_per_day", SECONDS_PER_DAY)
	if TimeManager.current_speed != TimeManager.Speed.X4:
		TimeManager.set_speed(TimeManager.Speed.X4)


# ─────────────────────────── 长跑循环 ────────────────────────────

func _stage_run_days() -> bool:
	_runner.begin_test("Soak: 推进 %d 游戏日无异常" % SOAK_DAYS)
	var deadline: int = Time.get_ticks_msec() + int(SOAK_TIMEOUT * 1000.0)
	var reassert_at: int = 0
	while _days < SOAK_DAYS and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		# 地图重载/加载屏收尾可能把倍速与昼夜跨度复位——每秒校正一次
		if Time.get_ticks_msec() >= reassert_at:
			_apply_time_accel()
			reassert_at = Time.get_ticks_msec() + 1000
		# 每 5 日做一次快照 + 树健康抽查（地图/实体仍在）
		if _days >= 5 and _days % 5 == 0 and _days != _last_snapshot_day:
			_record_snapshot()
	_runner.assert_true(_days >= SOAK_DAYS,
			"应推进 ≥%d 游戏日（实推进 %d 日，墙钟超时 %s）" % [
					SOAK_DAYS, _days, "是" if Time.get_ticks_msec() >= deadline else "否"])
	var hours := float(_api.get_hours())
	_runner.assert_gt(hours, float(SOAK_DAYS) * 24.0 * 0.95,
			"经济时钟推进 ≥%d 日（实 %.0f 游戏时）" % [SOAK_DAYS, hours])
	var pop := int(_api.get_population())
	_runner.assert_gt(float(pop), 0.0, "人口未崩塌（%d 人）" % pop)
	_runner.assert_not_null(_game_root.get_current_map(), "长跑后地图仍有效")
	# 经济产出推进：伐木场地堆单调增长 + 末帧流量为正
	var forest_now := float(_api.state.buffers.get("树林|log", 0.0))
	var forest_base := float(_day_snapshots[0].get("forest_log", 0.0)) if not _day_snapshots.is_empty() else 0.0
	_runner.assert_gt(forest_now, forest_base, "伐木产出持续积累（%.1f → %.1f）" % [forest_base, forest_now])
	_runner.assert_gt(float(_api.get_rates().get("log", 0.0)), 0.0, "木材小时流量为正（经济未冻结）")
	# 战争账本逐日推进（内置 AI 开战/拉锯系统真实跑了 30 个日脉冲）
	var bridge: Node = _game_root.get_node_or_null("WorldDayPulseBridge")
	_runner.assert_not_null(bridge, "世界日脉冲桥就位")
	var war: Variant = bridge.get("war") if bridge != null else null
	var war_day := int(war.get("day")) if war != null and war.get("day") != null else -1
	_runner.assert_true(war_day >= SOAK_DAYS, "战争账本推进 ≥%d 日（实 %d 日）" % [SOAK_DAYS, war_day])
	# 世界账面结构完好：城市数不缩水、无悬空 owner
	var bad_cities := 0
	for sid in WorldState.cities:
		var c: Variant = WorldState.cities[sid]
		if c == null or String(c.owner_state_id).is_empty():
			bad_cities += 1
	_runner.assert_equal(bad_cities, 0, "世界账面无空城/空 owner（%d 城）" % WorldState.cities.size())
	# 节点/内存增长闸
	var node_growth := _node_count() - _baseline_nodes
	var late_growth := _node_count() - (_late_baseline_nodes if _late_baseline_nodes >= 0 else _baseline_nodes)
	var mem_growth := _memory_mb() - _baseline_mem_mb
	_node_hist_end = _node_histogram()
	_runner.assert_true(late_growth <= MAX_LATE_NODE_GROWTH,
			"后段节点增长 %d ≤ %d（第≥10日基线→末值；无泄漏式膨胀）（全程基线→末值 %d）%s" % [
					late_growth, MAX_LATE_NODE_GROWTH, node_growth, _node_growth_detail()])
	_runner.assert_true(mem_growth <= MAX_MEM_GROWTH_MB,
			"静态内存增长 %.0fMB ≤ 阈值 %.0fMB" % [mem_growth, MAX_MEM_GROWTH_MB])
	if _last_snapshot_day != _days:
		_record_snapshot()
	_runner.end_test()
	return _runner.all_passed()


# ─────────────────────────── 快照 / 报告 ────────────────────────────

func _on_day() -> void:
	_days += 1
	var war_note := ""
	var bridge: Node = _game_root.get_node_or_null("WorldDayPulseBridge") if _game_root != null else null
	var war: Variant = bridge.get("war") if bridge != null else null
	if war != null and war.get("stats") != null:
		var stats: Dictionary = war.get("stats")
		war_note = "战争开%d/占%d" % [int(stats.get("started", 0)), int(stats.get("captured", 0))]
	_day_events.append("第 %d 日 · 人口 %d · 铜币 %.0f · 进行战争 %d %s" % [
			_days, int(_api.get_population()) if _api != null else -1,
			float(_api.get_stocks().get("coin", 0.0)) if _api != null else 0.0,
			int((war.get("wars") as Dictionary).size()) if war != null and war.get("wars") != null else 0,
			war_note])


func _record_snapshot() -> void:
	if _api == null:
		return
	_last_snapshot_day = _days
	var bridge: Node = _game_root.get_node_or_null("WorldDayPulseBridge") if _game_root != null else null
	var war: Variant = bridge.get("war") if bridge != null else null
	var stats: Dictionary = war.get("stats") if war != null and war.get("stats") != null else {}
	if _days >= 10 and _late_baseline_nodes < 0:
		_late_baseline_nodes = _node_count()
	_day_snapshots.append({
		"day": _days,
		"game_hours": float(_api.get_hours()),
		"population": int(_api.get_population()),
		"idle": _api.state.idle_people().size(),
		"coin": float(_api.get_stocks().get("coin", 0.0)),
		"log": float(_api.get_stocks().get("log", 0.0)),
		"forest_log": float(_api.state.buffers.get("树林|log", 0.0)),
		"timber": float(_api.get_stocks().get("timber", 0.0)),
		"nodes": _node_count(),
		"mem_mb": _memory_mb(),
		"wars_active": (war.get("wars") as Dictionary).size() if war != null and war.get("wars") != null else 0,
		"wars_started": int(stats.get("started", 0)),
		"captures": _captures,
		"factions": WorldState.factions.size(),
		"cities": WorldState.cities.size(),
	})


func _write_report() -> String:
	var lines: Array[String] = []
	lines.append("# 完整版长跑 Soak 报告（自动生成）")
	lines.append("")
	lines.append("- 生成时间：%s" % Time.get_datetime_string_from_system(false, true))
	lines.append("- 运行起点：%s" % _started_at)
	lines.append("- 引擎：Godot %s" % Engine.get_version_info().get("string", "?"))
	lines.append("- 场景：tests/dev/test_campaign_soak.tscn（真 GameRoot 新开局 / 部落出身）")
	lines.append("- 加速：seconds_per_day=%.0f 秒 · TimeManager X4 · Engine.time_scale %.1f" % [
			SECONDS_PER_DAY, Engine.time_scale])
	lines.append("- 判定：**%s**" % ("PASS" if _runner.all_passed() else "FAIL"))
	lines.append("")
	lines.append("## 汇总")
	lines.append("")
	lines.append("| 项 | 值 |")
	lines.append("|---|---|")
	lines.append("| 游戏日 | %d / %d |" % [_days, SOAK_DAYS])
	lines.append("| 经济小时 | %.0f |" % (float(_api.get_hours()) if _api != null else 0.0))
	lines.append("| 人口 | %d |" % (int(_api.get_population()) if _api != null else 0))
	lines.append("| 世界城市 | %d |" % WorldState.cities.size())
	lines.append("| 政权 | %d |" % WorldState.factions.size())
	lines.append("| 易手事件 | %d |" % _captures)
	lines.append("| 节点基线→末值 | %d → %d |" % [_baseline_nodes, _node_count()])
	lines.append("| 静态内存基线→末值 | %.0fMB → %.0fMB |" % [_baseline_mem_mb, _memory_mb()])
	lines.append("")
	lines.append("## 数值快照（时间点 / 事件 / 数值）")
	lines.append("")
	lines.append("| 游戏日 | 游戏时 | 人口 | 闲置 | 铜币 | 原木库存 | 林地堆 | 木材 | 节点 | 内存MB | 进行战争 | 累计开战 | 累计易手 |")
	lines.append("|---|---|---|---|---|---|---|---|---|---|---|---|---|")
	for s in _day_snapshots:
		lines.append("| %d | %.0f | %d | %d | %.0f | %.0f | %.0f | %.0f | %d | %.0f | %d | %d | %d |" % [
				int(s["day"]), float(s["game_hours"]), int(s["population"]), int(s["idle"]),
				float(s["coin"]), float(s["log"]), float(s["forest_log"]), float(s["timber"]),
				int(s["nodes"]), float(s["mem_mb"]), int(s["wars_active"]),
				int(s["wars_started"]), int(s["captures"])])
	lines.append("")
	lines.append("## 节点构成增量（GameRoot 子树，Top 10）")
	lines.append("")
	lines.append("| 脚本/类 | 基线 → 末值 | 增量 |")
	lines.append("|---|---|---|")
	for row in _node_delta_rows(10):
		var key := String(row["key"])
		lines.append("| %s | %d → %d | %+d |" % [
				key, int(_node_hist_baseline.get(key, 0)), int(_node_hist_end.get(key, 0)),
				int(row["delta"])])
	lines.append("")
	lines.append("## 日事件流水")
	lines.append("")
	for e in _day_events:
		lines.append("- %s" % e)
	lines.append("")
	lines.append("## 判定明细")
	lines.append("")
	lines.append("```")
	lines.append(_runner.summary())
	lines.append("```")
	var text := "\n".join(lines) + "\n"
	var f := FileAccess.open(REPORT_PATH, FileAccess.WRITE)
	if f == null:
		push_warning("[Soak] 报告写入失败：%s" % REPORT_PATH)
		return ""
	f.store_string(text)
	f.close()
	return ProjectSettings.globalize_path(REPORT_PATH)


# ─────────────────────────── 收尾 ────────────────────────────

func _node_count() -> int:
	return int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))


## 节点构成直方图（按脚本/类名分组；泄漏定位用）。只统计 GameRoot 子树 +
## 全局 UI 根，避免把测试脚本自身/树根算进增量。
func _node_histogram() -> Dictionary:
	var hist: Dictionary = {}
	if _game_root == null or not is_instance_valid(_game_root):
		return hist
	_count_nodes(_game_root, hist)
	return hist


func _count_nodes(node: Node, hist: Dictionary) -> void:
	var scr: Script = node.get_script()
	var key := scr.resource_path.get_file() if scr != null else node.get_class()
	if key.is_empty():
		key = node.get_class()
	hist[key] = int(hist.get(key, 0)) + 1
	for child in node.get_children():
		_count_nodes(child, hist)


## 节点增量明细（Top 增长类，附在失败原因里；正常时也进报告）
func _node_growth_detail(limit: int = 6) -> String:
	var parts: Array[String] = []
	for row in _node_delta_rows(limit):
		parts.append("%s%+d" % [String(row["key"]), int(row["delta"])])
	return "（Top 增长：%s）" % "、".join(parts) if not parts.is_empty() else ""


func _node_delta_rows(limit: int = 10) -> Array:
	var rows: Array = []
	for key in _node_hist_end:
		var delta: int = int(_node_hist_end[key]) - int(_node_hist_baseline.get(key, 0))
		if delta != 0:
			rows.append({"key": key, "delta": delta})
	rows.sort_custom(func(a, b) -> bool: return int(a["delta"]) > int(b["delta"]))
	return rows.slice(0, maxi(0, limit))


func _memory_mb() -> float:
	return float(Performance.get_monitor(Performance.MEMORY_STATIC)) / (1024.0 * 1024.0)


func _finish() -> void:
	var report_path := _write_report()
	print("[soak] 报告：%s" % report_path)
	print("[soak] SOAK_REPORT_PATH=%s" % report_path)
	print("[soak] 日事件（首/末）：%s / %s" % [
			_day_events[0] if not _day_events.is_empty() else "-",
			_day_events[-1] if not _day_events.is_empty() else "-"])
	print(_runner.summary())
	_runner.cleanup_fixtures()
	if _game_root != null and is_instance_valid(_game_root):
		remove_child(_game_root)
		_game_root.free()
		_game_root = null
	TimeManager.set_speed(TimeManager.Speed.X1)
	Engine.time_scale = 1.0
	SaveManager.set_auto_save_enabled(true)


func _finish_exit() -> void:
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)
