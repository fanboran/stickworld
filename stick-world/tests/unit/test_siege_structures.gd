extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：攻城战结构体与战斗子域（战斗线「攻城战」批次）。
##
## 用例：
##   ① SiegeStructure.make：种类 HP 表/建筑组/阻挡语义
##   ② siege_battle.enemies_for：阵营敌结构序列（攻方见守方结构、守方见器械）
##   ③ siege_battle.clamp_x：墙段挡通行 / 云梯开通道放行 / 墙段破坏即通道
##   ④ siege_battle.clamp_x 纵深带与带沿：障碍只挡自己的纵深段 / 攀登通道只在自己
##      的纵深带内放行 / 钳停在带沿的单位下一刻不得越沿（含 float32 存回舍入）
##   ⑤ 城门 = 胜利目标：破门切巷战阶段（战斗不因破门结束）
##   ⑥ StrongholdForm.form_of：三战形参数（营地=野战无结构 / 要塞=墙+门+器械 /
##      城镇=巷战房群）

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const ScriptStructure := preload("res://modules/combat/scripts/siege/siege_structure.gd")
const ScriptSiegeBattle := preload("res://modules/combat/scripts/siege/siege_battle.gd")
const ScriptForm := preload("res://modules/combat/scripts/siege/stronghold_form.gd")
const ScriptBattleInstance := preload("res://modules/combat/scripts/battle/battle_instance.gd")

## 纵深取样（画布 y px；坐标系同要塞战形，band_top = 516）：墙段纵深内、离云梯
## 锚点 300px 的一处，与云梯锚点所在的那一处
const DEPTH_WALL_ONLY: float = 696.0
const DEPTH_LADDER: float = 996.0

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("攻城: 结构工厂种类表", _test_structure_factory)
	_runner.add_test("攻城: 敌结构序列按阵营", _test_enemies_for)
	_runner.add_test("攻城: 钳边挡通行与通道放行", _test_clamp_and_passage)
	_runner.add_test("攻城: 钳边纵深带与带沿", _test_clamp_depth)
	_runner.add_test("攻城: 破门切巷战阶段", _test_gate_phase)
	_runner.add_test("攻城: 三战形参数表", _test_forms)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _make_battle() -> Node:
	var b := ScriptBattleInstance.new()
	return b


func _test_structure_factory() -> void:
	var gate: Node = ScriptStructure.make("gate", 2, 0.0, 0.0, 800.0, null)
	_runner.assert_equal(int(gate.get("faction_id")), 2, "城门归守方")
	_runner.assert_gt(float(gate.get_node("HealthComponent").max_hp), 0.0, "城门有 HP")
	_runner.assert_true(gate.is_building(), "城门是建筑（吃钝化）")
	_runner.assert_true(gate.blocks_movement(), "城门存续挡通行")
	var ram: Node = ScriptStructure.make("ram", 1, 0.0, 0.0, 800.0, null)
	_runner.assert_false(ram.is_building(), "冲车是器械（全伤可拆）")
	_runner.assert_false(ram.blocks_movement(), "冲车不挡通行")
	var ladder: Node = ScriptStructure.make("ladder", 1, 0.0, 0.0, 800.0, null)
	_runner.assert_true(ladder.has_passage_at(0.0), "云梯原位开通道")
	_runner.assert_false(ladder.has_passage_at(200.0), "云梯带外无通道")
	var tower: Node = ScriptStructure.make("tower", 1, 0.0, 0.0, 800.0, null)
	_runner.assert_false(tower.has_passage_at(0.0), "攻城塔未展开无通道")
	tower.set("deployed", true)
	_runner.assert_true(tower.has_passage_at(0.0), "攻城塔展开开通道")
	_runner.assert_false(tower.blocks_movement(), "展开后塔身不再挡行进")
	gate.queue_free()
	ram.queue_free()
	ladder.queue_free()
	tower.queue_free()


func _test_enemies_for() -> void:
	var battle := _make_battle()
	var siege: ScriptSiegeBattle = ScriptSiegeBattle.new(battle)
	var gate: Node = ScriptStructure.make("gate", 2, 100.0, 0.0, 800.0, null)
	var ram: Node = ScriptStructure.make("ram", 1, -100.0, 0.0, 800.0, null)
	siege.register_structure(gate)
	siege.register_structure(ram)
	_runner.assert_true(siege.enemies_for(1).has(gate), "攻方敌序列含守方城门")
	_runner.assert_true(siege.enemies_for(2).has(ram), "守方敌序列含攻方冲车")
	_runner.assert_false(siege.enemies_for(1).has(ram), "己方器械不在敌序列")
	gate.get_node("HealthComponent").take_damage(9999.0, null)
	_runner.assert_false(siege.enemies_for(1).has(gate), "已毁结构移出敌序列")
	_runner.assert_true(siege.is_siege(), "有结构即攻城语境")


func _test_clamp_and_passage() -> void:
	var battle := _make_battle()
	var siege: ScriptSiegeBattle = ScriptSiegeBattle.new(battle)
	var wall: Node = ScriptStructure.make("wall", 2, 0.0, 0.0, 800.0, null)
	var ladder: Node = ScriptStructure.make("ladder", 1, -128.0, 0.0, 800.0, null)
	siege.register_structure(wall)
	siege.register_structure(ladder)
	# 墙段（half_w 40）+ 单位半宽 24 = 带宽 64：从左试走被截停在墙左沿 -64
	var stopped: float = siege.clamp_x(-200.0, 200.0, 24.0)
	_runner.assert_true(absf(stopped - (-64.0)) < 0.01, "墙段左沿截停（实得 %.0f）" % stopped)
	# 从右侧试走截停在右沿 +64
	var stopped_r: float = siege.clamp_x(200.0, -200.0, 24.0)
	_runner.assert_true(absf(stopped_r - 64.0) < 0.01, "墙段右沿截停（实得 %.0f）" % stopped_r)
	# 云梯带内放行（正在登城）
	var via_ladder: float = siege.clamp_x(-200.0, -128.0, 24.0)
	_runner.assert_true(absf(via_ladder - (-128.0)) < 0.01, "云梯带内放行（实得 %.0f）" % via_ladder)
	# 已在带内的人放行（出生重叠不卡死）
	var inside: float = siege.clamp_x(10.0, 30.0, 24.0)
	_runner.assert_true(absf(inside - 30.0) < 0.01, "带内单位放行（实得 %.0f）" % inside)
	# 墙段破坏 = 天然通道
	wall.get_node("HealthComponent").take_damage(9999.0, null)
	var after: float = siege.clamp_x(-200.0, 200.0, 24.0)
	_runner.assert_true(absf(after - 200.0) < 0.01, "墙毁即通道（实得 %.0f）" % after)


## 纵深夹具（坐标照要塞战形落在 battlefield 上的实值，band_top = 516；节点登记
## runner，用例末释放）：
##   墙段 x=0、锚点 y=774（z 10.75 格）、run 纵深 [504, 1044]（z −0.5→22 格，
##   deploy 的注入写法——跨度必须是正的画布 y，≤0 会被当成没给）；
##   云梯 x=−64（x_off −2 格 × 32）、锚点 y=996（z 20 格）——通道 x 带
##   [−112, −16] 与墙带 [−64, 64] 的左沿重叠，攻方从左沿登城。
## 取样单位半宽 24 → 墙带 [−64, 64]、墙段挡人的纵深 [480, 1068]。
## with_ladder = false 只落墙段。返回 {"wall": 节点, "ladder": 节点或 null}
func _make_depth_fixture(siege: ScriptSiegeBattle, with_ladder: bool) -> Dictionary:
	var wall = _runner.track_node(ScriptStructure.make("wall", 2, 0.0, 516.0, 2316.0, null))
	wall.position = Vector2(0.0, 774.0)
	wall.vis_z0_px = 504.0
	wall.vis_z1_px = 1044.0
	siege.register_structure(wall)
	var ladder = null
	if with_ladder:
		ladder = _runner.track_node(ScriptStructure.make("ladder", 1, -64.0, 516.0, 2316.0, null))
		ladder.position = Vector2(-64.0, DEPTH_LADDER)
		siege.register_structure(ladder)
	return {"wall": wall, "ladder": ladder}


## 新攻城子域（宿主战斗实例登记 runner）
func _new_siege() -> ScriptSiegeBattle:
	return ScriptSiegeBattle.new(_runner.track_node(_make_battle()))


## 逐帧试走（模拟运动链逐刻调用：上一刻的钳边结果作下一刻的起点），返回终点 x。
## store 给了 PackedFloat32Array 时照 sim 的存法：每刻结果存进 float32 再读回。
func _walk(siege: ScriptSiegeBattle, from_x: float, step: float, frames: int, y: float,
		store = null) -> float:
	var x: float = from_x
	for i in frames:
		x = siege.clamp_x(x, x + step, 24.0, y)
		if store != null:
			store[0] = x
			x = store[0]
	return x


## 纵深带与带沿。纵深取样两处：DEPTH_WALL_ONLY（墙段纵深内、离云梯锚点 300px）、
## DEPTH_LADDER（云梯纵深带内，墙段在这一纵深照样在挡）。
func _test_clamp_depth() -> void:
	# 纵深口径本身：墙段取 deploy 注入的跨度；云梯没注入 = 锚点 ±72
	var siege_a := _new_siege()
	var fa: Dictionary = _make_depth_fixture(siege_a, true)
	var wz: Vector2 = fa["wall"].z_span()
	_runner.assert_true(is_equal_approx(wz.x, 504.0) and is_equal_approx(wz.y, 1044.0),
			"墙段纵深跨度取注入值（实得 %s）" % str(wz))
	var lz: Vector2 = fa["ladder"].z_span()
	_runner.assert_true(is_equal_approx(lz.x, 924.0) and is_equal_approx(lz.y, 1068.0),
			"云梯纵深跨度 = 锚点 ±72（实得 %s）" % str(lz))
	# ① 墙 + 活云梯，单位在墙段的纵深、不在云梯的纵深：通道不放行，墙左沿截停
	#    （旧口径只量 x——场上有活云梯就整面墙放行）
	var held: float = siege_a.clamp_x(-70.0, -60.0, 24.0, DEPTH_WALL_ONLY)
	_runner.assert_true(absf(held - (-64.0)) < 0.01, "墙段纵深内、云梯纵深外：钳住不穿（实得 %.0f）" % held)
	var held_far: float = siege_a.clamp_x(-200.0, 200.0, 24.0, DEPTH_WALL_ONLY)
	_runner.assert_true(absf(held_far - (-64.0)) < 0.01, "同纵深整步试走同样截停（实得 %.0f）" % held_far)
	# ② 单位在云梯纵深带内：通道放行，越墙左沿
	var via: float = siege_a.clamp_x(-70.0, -60.0, 24.0, DEPTH_LADDER)
	_runner.assert_true(absf(via - (-60.0)) < 0.01, "云梯纵深带内放行（实得 %.0f）" % via)
	var walked_in: float = _walk(siege_a, -200.0, 2.4, 170, DEPTH_LADDER)
	_runner.assert_true(walked_in > 64.0, "云梯纵深带内逐帧试走穿过墙带（实得 %.1f）" % walked_in)
	var walked_held: float = _walk(siege_a, -200.0, 2.4, 170, DEPTH_WALL_ONLY)
	_runner.assert_true(absf(walked_held - (-64.0)) < 0.01, "云梯纵深带外逐帧试走停在左沿（实得 %.1f）" % walked_held)

	# ③ 没有任何通道（只落墙段）：钳住——云梯纵深那个位置、出城方向、不传纵深
	#    的旧调用面，三个方向都挡
	var siege_b := _new_siege()
	var fb: Dictionary = _make_depth_fixture(siege_b, false)
	var no_pass: float = siege_b.clamp_x(-70.0, -60.0, 24.0, DEPTH_LADDER)
	_runner.assert_true(absf(no_pass - (-64.0)) < 0.01, "无通道：钳住（实得 %.0f）" % no_pass)
	var no_pass_r: float = siege_b.clamp_x(70.0, 60.0, 24.0, DEPTH_LADDER)
	_runner.assert_true(absf(no_pass_r - 64.0) < 0.01, "无通道：出城方向也钳住（实得 %.0f）" % no_pass_r)
	var no_pass_noy: float = siege_b.clamp_x(-70.0, -60.0, 24.0)
	_runner.assert_true(absf(no_pass_noy - (-64.0)) < 0.01, "无通道：不传纵深照旧钳住（实得 %.0f）" % no_pass_noy)
	# 墙段只挡自己那一段纵深：带 = z_span 外扩单位半宽 24 → y ∈ [480, 1068]
	var at_band: float = siege_b.clamp_x(-200.0, 200.0, 24.0, 1060.0)
	_runner.assert_true(absf(at_band - (-64.0)) < 0.01, "墙段纵深带内（外扩后）挡（实得 %.0f）" % at_band)
	var past_band: float = siege_b.clamp_x(-200.0, 200.0, 24.0, 1100.0)
	_runner.assert_true(absf(past_band - 200.0) < 0.01, "墙段纵深带外不归这段墙管（实得 %.0f）" % past_band)
	# ④ 墙已死（blocks_movement 为假）→ 放行
	var wall_b: Node = fb["wall"]
	wall_b.get_node("HealthComponent").take_damage(9999.0, null)
	_runner.assert_false(wall_b.blocks_movement(), "墙毁后 blocks_movement 为假")
	var after_death: float = siege_b.clamp_x(-200.0, 200.0, 24.0, DEPTH_WALL_ONLY)
	_runner.assert_true(absf(after_death - 200.0) < 0.01, "墙毁即通道（实得 %.0f）" % after_death)

	# 不传纵深的旧调用面不变：通道只量 x，任意纵深放行
	var siege_c := _new_siege()
	var fc: Dictionary = _make_depth_fixture(siege_c, true)
	var legacy: float = siege_c.clamp_x(-70.0, -60.0, 24.0)
	_runner.assert_true(absf(legacy - (-60.0)) < 0.01, "不传纵深：通道任意纵深放行（实得 %.0f）" % legacy)
	_runner.assert_true(fc["ladder"].has_passage_at(-60.0), "has_passage_at 不传纵深只量 x")
	_runner.assert_false(fc["ladder"].has_passage_at(-60.0, DEPTH_WALL_ONLY), "云梯纵深带外无通道")
	_runner.assert_true(fc["ladder"].has_passage_at(-60.0, 912.0), "云梯纵深带沿（外扩 12）内放行")
	_runner.assert_false(fc["ladder"].has_passage_at(-60.0, 911.0), "云梯纵深带沿外 1px 无通道")

	# 带沿：单位连续压向带沿——第一帧被钳停在带沿上，第二帧起不得越过。
	# 演练场实测路径：守方 x 466.4 → 464.0（墙线 400 + 带半宽 64），下一刻直接
	# 走到 392——「已在带内」含沿判，把刚钳停的单位当成了带内。墙在 x=0 时
	# 同一路径是 66.4 → 64.0
	var siege_d := _new_siege()
	_make_depth_fixture(siege_d, false)
	var edge_r: float = siege_d.clamp_x(66.4, 64.0, 24.0, DEPTH_WALL_ONLY)
	_runner.assert_true(absf(edge_r - 64.0) < 0.001, "第一帧钳停在带沿（实得 %.1f）" % edge_r)
	var edge_r2: float = siege_d.clamp_x(edge_r, edge_r - 2.4, 24.0, DEPTH_WALL_ONLY)
	_runner.assert_true(absf(edge_r2 - 64.0) < 0.001, "第二帧不得越过带沿（实得 %.1f）" % edge_r2)
	var edge_l: float = siege_d.clamp_x(-66.4, -64.0, 24.0, DEPTH_WALL_ONLY)
	var edge_l2: float = siege_d.clamp_x(edge_l, edge_l + 2.4, 24.0, DEPTH_WALL_ONLY)
	_runner.assert_true(absf(edge_l2 - (-64.0)) < 0.001, "左沿同理：第二帧不得越过（实得 %.1f）" % edge_l2)
	# 一直压下去也过不去；带内的人（出生重叠）与停在沿上退回的人照旧不受阻
	var walked_def: float = _walk(siege_d, 200.0, -2.4, 170, DEPTH_WALL_ONLY)
	_runner.assert_true(absf(walked_def - 64.0) < 0.01, "守方逐帧压向墙带始终停在右沿（实得 %.1f）" % walked_def)
	var walked_att: float = _walk(siege_d, -200.0, 2.4, 170, DEPTH_WALL_ONLY)
	_runner.assert_true(absf(walked_att - (-64.0)) < 0.01, "攻方逐帧压向墙带始终停在左沿（实得 %.1f）" % walked_att)
	var leave: float = siege_d.clamp_x(50.0, 70.0, 24.0, DEPTH_WALL_ONLY)
	_runner.assert_true(absf(leave - 70.0) < 0.001, "带内单位离开不受阻（实得 %.1f）" % leave)
	var back: float = siege_d.clamp_x(64.0, 66.4, 24.0, DEPTH_WALL_ONLY)
	_runner.assert_true(absf(back - 66.4) < 0.001, "带沿上退回不受阻（实得 %.1f）" % back)

	# 存回舍入：sim 的 pos_x 是 float32——钳边结果 sx + sw 存回去可能落进沿内
	# 一丝（墙 x=448.032 时右沿 512.032013 → 存回 512.031982）。逐帧照 sim 的
	# 存法走，不得从这一丝缝里漏过去
	var siege_e := _new_siege()
	var fe: Dictionary = _make_depth_fixture(siege_e, false)
	var wall_e: Node2D = fe["wall"]
	wall_e.position.x = 448.032
	var store := PackedFloat32Array([514.4])
	_walk(siege_e, 514.4, -2.4, 1, DEPTH_WALL_ONLY, store)
	var edge_true: float = wall_e.position.x + 64.0
	_runner.assert_true(store[0] < edge_true and edge_true - store[0] < 0.001,
			"前置：钳边结果存回 float32 确实落进沿内一丝（沿 %.6f，存回 %.6f）" % [edge_true, store[0]])
	var stored: float = _walk(siege_e, store[0], -2.4, 40, DEPTH_WALL_ONLY, store)
	_runner.assert_true(absf(stored - edge_true) < 0.01, "存回舍入后持续压向带沿仍停在沿上（实得 %.6f）" % stored)


func _test_gate_phase() -> void:
	var battle := _make_battle()
	var siege: ScriptSiegeBattle = ScriptSiegeBattle.new(battle)
	var gate: Node = ScriptStructure.make("gate", 2, 0.0, 0.0, 800.0, null)
	siege.register_structure(gate)
	_runner.assert_equal(str(siege.phase), "wall", "开局城墙攻坚阶段")
	gate.get_node("HealthComponent").take_damage(9999.0, null)
	_runner.assert_equal(str(siege.phase), "street", "破门切巷战阶段")
	# phase_changed_at = 宿主战斗时长（未开战的裸实例 = 0；演练场实跑 > 0，
	# 无头分镜已验：siege_arena「阶段=破门 t=13.5」）
	_runner.assert_true(float(siege.phase_changed_at) >= 0.0, "阶段切换记时字段就绪")


func _test_forms() -> void:
	var camp: Dictionary = ScriptForm.form_of("camp")
	_runner.assert_true((camp["structures"] as Array).is_empty(), "营地=野战无结构")
	var fortress: Dictionary = ScriptForm.form_of("fortress")
	var f_structs: Array = fortress["structures"]
	var kinds: Array = []
	for e in f_structs:
		kinds.append(e[0])
	_runner.assert_true(kinds.has("gate"), "要塞战形含城门")
	_runner.assert_true(kinds.has("wall"), "要塞战形含城墙段")
	var e_kinds: Array = []
	for e in fortress["engines"]:
		e_kinds.append(e[0])
	for must in ["ram", "tower", "ladder", "catapult"]:
		_runner.assert_true(e_kinds.has(must), "要塞战形含器械 %s" % must)
	var town: Dictionary = ScriptForm.form_of("town")
	_runner.assert_equal(str(town["phase0"]), "street", "城镇战形开局即巷战")
	_runner.assert_true((town["street_houses"] as Array).size() >= 3, "城镇战形含房群")
