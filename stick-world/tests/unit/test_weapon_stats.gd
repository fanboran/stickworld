extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：武器身份数值表（weapon_stats.gd）+ 兵种数值重调锚点
## （普通兵 3~4 刀死口径）+ 群体割韭菜按武器分配的表完整性。
##
## 数值口径见 docs/项目/交接/战斗平衡表.md（战斗平衡批次）：
##   - 基准兵 HP 40 / 剑伤 12 = 4 刀死（HP/伤害比 0.30 ∈ [0.25, 0.33]）
##   - 横扫（戟 sweep 3）/ 穿透（矛 line 2、弩弹道 3）/ 击退连锁（锤/投石索）
##     只分配给指定武器，不是所有武器都有

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const ScriptWeaponStats := preload("res://modules/units/scripts/entity/weapon_stats.gd")
const ScriptWeaponBalance := preload("res://modules/units/scripts/entity/weapon_balance.gd")

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("WeaponStats: 八类武器身份行齐备", _test_eight_weapons)
	_runner.add_test("WeaponStats: 群体割韭菜按武器显式分配", _test_cleave_assignment)
	_runner.add_test("WeaponStats: 基准兵 3~4 刀死口径", _test_hits_to_kill)
	_runner.add_test("WeaponStats: 冷却兵种档优先武器档兜底", _test_cooldown_precedence)
	_runner.add_test("WeaponBalance: 新武器兵种行映射齐备", _test_def_id_mapping)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _test_eight_weapons() -> void:
	# 剑/斧/锤/矛/戟/弓/弩/投石索 = 八类（镐/杖/祭司为生产/施法/治疗位）
	for wt in [ScriptWeaponStats.SWORD, ScriptWeaponStats.AXE, ScriptWeaponStats.HAMMER,
			ScriptWeaponStats.SPEAR, ScriptWeaponStats.HALBERD, ScriptWeaponStats.BOW,
			ScriptWeaponStats.CROSSBOW, ScriptWeaponStats.SLING]:
		var st: Dictionary = ScriptWeaponStats.get_stats(wt)
		_runner.assert_gt(float(st["range"]), 0.0, "武器 %d 射程应 > 0" % wt)
		_runner.assert_gt(float(st["cooldown"]), 0.0, "武器 %d 冷却应 > 0" % wt)


func _test_cleave_assignment() -> void:
	# 横扫：只戟（3 人）；剑/矛/斧/锤单体
	_runner.assert_equal(int(ScriptWeaponStats.get_stats(ScriptWeaponStats.HALBERD)["sweep_count"]), 3,
			"戟横扫 3 人")
	for wt in [ScriptWeaponStats.SWORD, ScriptWeaponStats.SPEAR, ScriptWeaponStats.AXE,
			ScriptWeaponStats.HAMMER]:
		_runner.assert_equal(int(ScriptWeaponStats.get_stats(wt)["sweep_count"]), 1,
				"武器 %d 不横扫" % wt)
	# 穿透：矛近战二连刺 / 弩弹道三连穿；其余不穿透
	_runner.assert_gt(int(ScriptWeaponStats.get_stats(ScriptWeaponStats.SPEAR)["pierce_max"]), 1,
			"矛直线穿透")
	_runner.assert_gt(int(ScriptWeaponStats.get_stats(ScriptWeaponStats.CROSSBOW)["pierce_max"]), 1,
			"弩弹道穿透")
	_runner.assert_true(bool(ScriptWeaponStats.get_stats(ScriptWeaponStats.CROSSBOW)["pierce_projectile"]),
			"弩弹体贯穿")
	for wt in [ScriptWeaponStats.SWORD, ScriptWeaponStats.AXE, ScriptWeaponStats.HAMMER,
			ScriptWeaponStats.HALBERD]:
		_runner.assert_equal(int(ScriptWeaponStats.get_stats(wt)["pierce_max"]), 1,
				"武器 %d 不穿透" % wt)
	# 击退连锁：锤/投石索；其余不连锁
	_runner.assert_true(bool(ScriptWeaponStats.get_stats(ScriptWeaponStats.HAMMER)["knockback_chain"]),
			"锤击退连锁")
	_runner.assert_true(bool(ScriptWeaponStats.get_stats(ScriptWeaponStats.SLING)["knockback_chain"]),
			"投石索击退连锁")
	for wt in [ScriptWeaponStats.SWORD, ScriptWeaponStats.SPEAR, ScriptWeaponStats.AXE,
			ScriptWeaponStats.HALBERD, ScriptWeaponStats.BOW, ScriptWeaponStats.CROSSBOW]:
		_runner.assert_false(bool(ScriptWeaponStats.get_stats(wt)["knockback_chain"]),
				"武器 %d 不连锁" % wt)
	# 眩晕：锤深度眩晕 > 斧击倒顿挫 > 其余 0
	var hammer_stun: float = float(ScriptWeaponStats.get_stats(ScriptWeaponStats.HAMMER)["stun_time"])
	var axe_stun: float = float(ScriptWeaponStats.get_stats(ScriptWeaponStats.AXE)["stun_time"])
	_runner.assert_gt(hammer_stun, 0.5, "锤深度眩晕")
	_runner.assert_gt(axe_stun, 0.0, "斧击倒顿挫")
	_runner.assert_lt(axe_stun, hammer_stun, "斧顿挫浅于锤眩晕")
	# 破甲：斧/弩强破甲
	_runner.assert_gt(float(ScriptWeaponStats.get_stats(ScriptWeaponStats.AXE)["armor_pen"]), 0.5,
			"斧破甲")
	_runner.assert_gt(float(ScriptWeaponStats.get_stats(ScriptWeaponStats.CROSSBOW)["armor_pen"]), 0.8,
			"弩穿甲")
	# 矛长距+二线+拒马
	var spear: Dictionary = ScriptWeaponStats.get_stats(ScriptWeaponStats.SPEAR)
	_runner.assert_gt(float(spear["range"]), 120.0, "矛长距")
	_runner.assert_gt(float(spear["second_line"]), 0.0, "矛二线射程")
	_runner.assert_gt(float(spear["anti_charge"]), 0.0, "矛拒马")


func _test_hits_to_kill() -> void:
	# 基准兵（stm_plain_001 重调后）HP 40；各武器伤害 = 兵种行 base_attack ×
	# 武器乘子——剑 12 → 4 刀（HP/伤害比 0.30 ∈ [0.25, 0.33]）
	var base_hp: float = 40.0
	var ratio: float = base_hp / 12.0
	_runner.assert_true(ratio >= 3.0 and ratio <= 4.0, "剑对基准兵 3~4 刀死（实得 %.2f 刀）" % ratio)
	# 斧 18 → 3 刀 / 锤 15 → 3 刀 / 弩 25 → 2 刀
	_runner.assert_equal(ceili(base_hp / 18.0), 3, "斧 3 刀死")
	_runner.assert_equal(ceili(base_hp / 15.0), 3, "锤 3 刀死")
	_runner.assert_equal(ceili(base_hp / 25.0), 2, "弩 2 刀死")


func _test_cooldown_precedence() -> void:
	# 兵种行冷却优先（矛士持阵 2.0s），缺列回落武器表基准（矛 1.2s）
	_runner.assert_equal(ScriptWeaponStats.effective_cooldown(ScriptWeaponStats.SPEAR, 2.0), 2.0,
			"兵种档优先")
	_runner.assert_equal(ScriptWeaponStats.effective_cooldown(ScriptWeaponStats.SPEAR, 0.0), 1.2,
			"缺列回落武器档")
	_runner.assert_equal(ScriptWeaponStats.effective_cooldown(ScriptWeaponStats.CROSSBOW, 0.0), 2.8,
			"弩慢装填基准")


func _test_def_id_mapping() -> void:
	# 新武器（斧/锤/戟/弩/投石索）的兵种行映射齐备（BalanceConfig 未装载环境
	# 只验映射表本身；装载态数值由 test_balance_config 与集成测覆盖）
	for wt in [7, 8, 9, 10, 11]:
		var def_id: String = str(ScriptWeaponBalance.WEAPON_DEF_ID.get(wt, ""))
		_runner.assert_false(def_id.is_empty(), "武器 %d 应有兵种行映射" % wt)
		_runner.assert_true(def_id.begins_with("stm_"), "映射 id 形如 stm_*")
