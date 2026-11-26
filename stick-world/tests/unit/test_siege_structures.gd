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
##   ⑦ 攀登通道对双方开放：通道按被挡的那道障碍判——守方在通道纵深带内出城、
##      攻方与守方在同一通道反向越带、攻城塔展开位、相接的边界、民居照旧全挡、
##      云梯被拆即关口、不传纵深不放开双向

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
	_runner.add_test("攻城: 攀登通道对双方开放", _test_passage_bidirectional)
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
	# 云梯贴墙（要塞战形 x_off −2 格）：通道 x 带 [−112, −16] 与墙带 [−64, 64] 的
	# 左沿重叠。离得再远就够不着墙带——如 x=−128 时带 [−176, −80] 与墙带隔着
	# 16px，开不了墙
	var ladder: Node = ScriptStructure.make("ladder", 1, -64.0, 0.0, 800.0, null)
	siege.register_structure(wall)
	siege.register_structure(ladder)
	# 墙段（half_w 40）+ 单位半宽 24 = 带宽 64：从左试走被截停在墙左沿 -64
	var stopped: float = siege.clamp_x(-200.0, 200.0, 24.0)
	_runner.assert_true(absf(stopped - (-64.0)) < 0.01, "墙段左沿截停（实得 %.0f）" % stopped)
	# 从右侧试走截停在右沿 +64
	var stopped_r: float = siege.clamp_x(200.0, -200.0, 24.0)
	_runner.assert_true(absf(stopped_r - 64.0) < 0.01, "墙段右沿截停（实得 %.0f）" % stopped_r)
	# 云梯开通道放行（正在登城；本用例不传纵深 = 只按试走终点的 x 判）。
	# 云梯带内：越墙左沿那一试走的终点落在通道 x 带内 → 不钳；进带后靠「已在
	# 带内放行」走完——逐帧从带外压进带内、穿过墙带
	var first_in: float = siege.clamp_x(-64.0, -61.6, 24.0)
	_runner.assert_true(absf(first_in - (-61.6)) < 0.01,
			"云梯带内：从墙带左沿压进带内的试走放行（实得 %.1f）" % first_in)
	var walked_via: float = _walk(siege, -200.0, 2.4, 170, NAN)
	_runner.assert_true(walked_via > 64.0, "云梯带内：逐帧从带外压进带内、穿过墙带（实得 %.1f）" % walked_via)
	# 云梯带外：一步跨过通道 x 带的试走（终点落在通道带外）照旧钳在墙带左沿
	var jumped: float = siege.clamp_x(-70.0, 60.0, 24.0)
	_runner.assert_true(absf(jumped - (-64.0)) < 0.01,
			"云梯带外：一步跨过通道 x 带的试走钳在左沿（实得 %.0f）" % jumped)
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
##   [−112, −16] 与墙带 [−64, 64] 的左沿重叠，双方经这里越墙。
## 取样单位半宽 24 → 墙带 [−64, 64]、墙段挡人的纵深 [480, 1068]。
## with_ladder = false 只落墙段；ladder_x = 云梯落位（缺省贴墙位）。
## 返回 {"wall": 节点, "ladder": 节点或 null}
func _make_depth_fixture(siege: ScriptSiegeBattle, with_ladder: bool,
		ladder_x: float = -64.0) -> Dictionary:
	var wall = _runner.track_node(ScriptStructure.make("wall", 2, 0.0, 516.0, 2316.0, null))
	wall.position = Vector2(0.0, 774.0)
	wall.vis_z0_px = 504.0
	wall.vis_z1_px = 1044.0
	siege.register_structure(wall)
	var ladder = null
	if with_ladder:
		ladder = _runner.track_node(ScriptStructure.make("ladder", 1, ladder_x, 516.0, 2316.0, null))
		ladder.position = Vector2(ladder_x, DEPTH_LADDER)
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


## 攀登通道对双方开放：通道按「被挡的那道障碍」判，不按「试走终点落在器械自身
## 的 x 带内」判。
## 为什么按障碍判而不是按器械判：云梯/攻城塔立在墙的外侧，器械自身的通道 x 带
## （中心 ± passage_half_span）只够得着墙带的攻方一沿。按器械判时，守方从城内
## 压到墙带右沿，试走终点离器械还远，永远判「无通道」钳在沿上——守军出不了城，
## 「出城拆器械」的敌序列形同虚设。通道是墙上的口子：某段纵深上有器械的通道
## x 带与这道障碍的障碍带相接，这道障碍在该纵深就是口子，谁越都放行。
func _test_passage_bidirectional() -> void:
	# ① 守方在云梯纵深带内，从墙带右沿向左试走：不钳
	var siege_a := _new_siege()
	var fa: Dictionary = _make_depth_fixture(siege_a, true)
	var out_step: float = siege_a.clamp_x(70.0, 60.0, 24.0, DEPTH_LADDER)
	_runner.assert_true(absf(out_step - 60.0) < 0.01,
			"守方在云梯纵深带内从墙带右沿向左试走放行（实得 %.0f）" % out_step)
	# 运动链实跑路径：单位先在通道纵深外被钳停在右沿 64，再挪进通道纵深带——
	# 从沿上起步的逐帧试走也要出得去
	var out_walk: float = _walk(siege_a, 64.0, -2.4, 170, DEPTH_LADDER)
	_runner.assert_true(out_walk < -64.0, "守方从墙带右沿逐帧出城、穿过墙带（实得 %.1f）" % out_walk)
	# 同一单位在云梯纵深带外 → 钳住（口子只开在通道的纵深）
	var held_step: float = siege_a.clamp_x(70.0, 60.0, 24.0, DEPTH_WALL_ONLY)
	_runner.assert_true(absf(held_step - 64.0) < 0.01,
			"同一试走在云梯纵深带外钳在右沿（实得 %.0f）" % held_step)
	var held_walk: float = _walk(siege_a, 200.0, -2.4, 170, DEPTH_WALL_ONLY)
	_runner.assert_true(absf(held_walk - 64.0) < 0.01,
			"云梯纵深带外逐帧压向墙带始终停在右沿（实得 %.1f）" % held_walk)
	# ② 同一通道、两个方向：攻方从左侧越带，守方反向越带——逐帧交替试走都放行
	var att_x: float = -200.0
	var def_x: float = 200.0
	for i in 170:
		att_x = siege_a.clamp_x(att_x, att_x + 2.4, 24.0, DEPTH_LADDER)
		def_x = siege_a.clamp_x(def_x, def_x - 2.4, 24.0, DEPTH_LADDER)
	_runner.assert_true(att_x > 64.0, "攻方经通道从左侧越带（实得 %.1f）" % att_x)
	_runner.assert_true(def_x < -64.0, "守方在同一通道反向越带（实得 %.1f）" % def_x)
	# ③ 云梯被拆 → 口子关上，守方又钳在右沿
	fa["ladder"].get_node("HealthComponent").take_damage(9999.0, null)
	var closed_r: float = siege_a.clamp_x(70.0, 60.0, 24.0, DEPTH_LADDER)
	_runner.assert_true(absf(closed_r - 64.0) < 0.01, "云梯被拆后守方又钳在右沿（实得 %.0f）" % closed_r)

	# ④ 不传纵深（旧调用面）保守：纵深未知不放开双向——守方照旧钳在右沿；攻方
	#    越沿那一试走的终点落在通道 x 带内才放行（见「钳边挡通行与通道放行」）
	var siege_b := _new_siege()
	_make_depth_fixture(siege_b, true)
	var noy_r: float = siege_b.clamp_x(70.0, 60.0, 24.0)
	_runner.assert_true(absf(noy_r - 64.0) < 0.01, "不传纵深：守方试走照旧钳在右沿（实得 %.0f）" % noy_r)
	var noy_walk: float = _walk(siege_b, 200.0, -2.4, 170, NAN)
	_runner.assert_true(absf(noy_walk - 64.0) < 0.01,
			"不传纵深：守方逐帧压向墙带始终停在右沿（实得 %.1f）" % noy_walk)

	# ⑤ 已展开攻城塔同样是通道，同样双向：贴墙展开位（离墙心 80 + 墙半宽 40 =
	#    120px），通道 x 带 [−184, −56] 与墙带 [−64, 64] 重叠 8px。行进中它是障碍
	#    而不是通道——攻方停在塔身左沿、守方停在墙带右沿
	var siege_c := _new_siege()
	_make_depth_fixture(siege_c, false)
	var tower: Node2D = _runner.track_node(
			ScriptStructure.make("tower", 1, -120.0, 516.0, 2316.0, null))
	tower.position = Vector2(-120.0, DEPTH_LADDER)
	siege_c.register_structure(tower)
	var march_l: float = siege_c.clamp_x(-200.0, -60.0, 24.0, DEPTH_LADDER)
	_runner.assert_true(absf(march_l - (-178.0)) < 0.01,
			"攻城塔行进中是障碍：攻方停在塔身左沿（实得 %.0f）" % march_l)
	var march_r: float = siege_c.clamp_x(70.0, 60.0, 24.0, DEPTH_LADDER)
	_runner.assert_true(absf(march_r - 64.0) < 0.01,
			"攻城塔行进中不开通道：守方停在右沿（实得 %.0f）" % march_r)
	tower.set("deployed", true)
	var tower_l: float = _walk(siege_c, -200.0, 2.4, 170, DEPTH_LADDER)
	_runner.assert_true(tower_l > 64.0, "攻城塔展开后攻方经通道越带（实得 %.1f）" % tower_l)
	var tower_r: float = _walk(siege_c, 200.0, -2.4, 170, DEPTH_LADDER)
	_runner.assert_true(tower_r < -64.0, "攻城塔展开后守方经同一通道反向越带（实得 %.1f）" % tower_r)

	# ⑥ 相接的边界：通道 x 带右端正好接上墙带左沿（云梯 x=−112 → 带 [−160, −64]）
	#    算相接、双向放行；再远 1px（x=−113 → 带 [−161, −65]）接不上，双向照旧钳住
	var siege_d := _new_siege()
	_make_depth_fixture(siege_d, true, -112.0)
	var touch_r: float = siege_d.clamp_x(70.0, 60.0, 24.0, DEPTH_LADDER)
	_runner.assert_true(absf(touch_r - 60.0) < 0.01, "通道带正好接上墙带左沿：守方放行（实得 %.0f）" % touch_r)
	var touch_l: float = siege_d.clamp_x(-70.0, -60.0, 24.0, DEPTH_LADDER)
	_runner.assert_true(absf(touch_l - (-60.0)) < 0.01, "通道带正好接上墙带左沿：攻方放行（实得 %.0f）" % touch_l)
	var siege_e := _new_siege()
	_make_depth_fixture(siege_e, true, -113.0)
	var gap_l: float = siege_e.clamp_x(-70.0, -60.0, 24.0, DEPTH_LADDER)
	_runner.assert_true(absf(gap_l - (-64.0)) < 0.01, "通道带离墙带 1px：攻方钳在左沿（实得 %.0f）" % gap_l)
	var gap_r: float = siege_e.clamp_x(70.0, 60.0, 24.0, DEPTH_LADDER)
	_runner.assert_true(absf(gap_r - 64.0) < 0.01, "通道带离墙带 1px：守方钳在右沿（实得 %.0f）" % gap_r)

	# ⑦ 没有通道的障碍照旧全挡：要塞战形最靠墙的一张民居（house_w8，x_off 6.5 格）
	#    障碍带 [138, 278]，离云梯通道 x 带右端（−16）还差 154px，接不上——同一
	#    纵深墙开着口，民居两个方向都钳；攻方穿墙后也停在民居左沿
	var siege_f := _new_siege()
	_make_depth_fixture(siege_f, true)
	var house: Node2D = _runner.track_node(
			ScriptStructure.make("house", 2, 208.0, 516.0, 2316.0, null))
	house.position = Vector2(208.0, DEPTH_LADDER)
	siege_f.register_structure(house)
	var wall_open: float = siege_f.clamp_x(70.0, 60.0, 24.0, DEPTH_LADDER)
	_runner.assert_true(absf(wall_open - 60.0) < 0.01, "对照组：同一纵深墙开着口（实得 %.0f）" % wall_open)
	var house_l: float = siege_f.clamp_x(128.0, 140.0, 24.0, DEPTH_LADDER)
	_runner.assert_true(absf(house_l - 138.0) < 0.01, "民居仍挡人：攻方停在民居左沿（实得 %.0f）" % house_l)
	var house_r: float = siege_f.clamp_x(288.0, 276.0, 24.0, DEPTH_LADDER)
	_runner.assert_true(absf(house_r - 278.0) < 0.01, "民居仍挡人：城内一侧停在民居右沿（实得 %.0f）" % house_r)
	var to_house: float = _walk(siege_f, -200.0, 2.4, 170, DEPTH_LADDER)
	_runner.assert_true(absf(to_house - 138.0) < 0.01, "攻方穿过墙带后停在民居左沿（实得 %.1f）" % to_house)

	# ⑧ 行进中的攻城塔不被别人的通道打开：塔推到最后会贴进云梯的通道 x 带，按「相接
	#    即开」判会让人从塔身里穿过去——塔是实物，不是墙上的口子。同一纵深、同一把
	#    云梯：墙开着口，塔照挡
	var siege_g := _new_siege()
	_make_depth_fixture(siege_g, true)
	var march: Node2D = _runner.track_node(
			ScriptStructure.make("tower", 1, -120.0, 516.0, 2316.0, null))
	march.position = Vector2(-120.0, DEPTH_LADDER)
	siege_g.register_structure(march)
	var tower_hold: float = siege_g.clamp_x(-200.0, -60.0, 24.0, DEPTH_LADDER)
	_runner.assert_true(absf(tower_hold - (-178.0)) < 0.01,
			"云梯开着口时行进中的攻城塔仍挡人：攻方停在塔身左沿（实得 %.0f）" % tower_hold)
	var wall_open2: float = siege_g.clamp_x(70.0, 60.0, 24.0, DEPTH_LADDER)
	_runner.assert_true(absf(wall_open2 - 60.0) < 0.01,
			"对照组：同一纵深的墙经云梯开着口（实得 %.0f）" % wall_open2)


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
