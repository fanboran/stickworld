extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：攻城战结构体与战斗子域（战斗线「攻城战」批次）。
##
## 用例：
##   ① SiegeStructure.make：种类 HP 表/建筑组/阻挡语义
##   ② siege_battle.enemies_for：阵营敌结构序列（攻方见守方结构、守方见器械）
##   ③ siege_battle.clamp_x：墙段挡通行 / 云梯开通道放行 / 墙段破坏即通道
##   ④ 城门 = 胜利目标：破门切巷战阶段（战斗不因破门结束）
##   ⑤ StrongholdForm.form_of：三战形参数（营地=野战无结构 / 要塞=墙+门+器械 /
##      城镇=巷战房群）

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const ScriptStructure := preload("res://modules/combat/scripts/siege/siege_structure.gd")
const ScriptSiegeBattle := preload("res://modules/combat/scripts/siege/siege_battle.gd")
const ScriptForm := preload("res://modules/combat/scripts/siege/stronghold_form.gd")
const ScriptBattleInstance := preload("res://modules/combat/scripts/battle/battle_instance.gd")

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("攻城: 结构工厂种类表", _test_structure_factory)
	_runner.add_test("攻城: 敌结构序列按阵营", _test_enemies_for)
	_runner.add_test("攻城: 钳边挡通行与通道放行", _test_clamp_and_passage)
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
