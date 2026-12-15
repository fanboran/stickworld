extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：模拟/表现分层确定性基线（BattleSim SoA 批模拟 + SettlementSim 纯逻辑）。
##
## 契约：docs/技术/架构/数据与契约/模拟表现分层契约.md。
## 覆盖：同种子固定 tick 回放快照哈希一致 / 不同种子哈希不同 / 全局 RNG 扰动不影响 /
## 每域种子 RNG 独立可复现 / 存档往返后快照哈希一致。
## 纯逻辑，不进场景树主流程；引用一律显式 preload（headless 防御惯例）。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const ScriptBattleSim := preload("res://modules/combat/scripts/battle/battle_sim.gd")
const StateScript := preload("res://modules/economy/scripts/settlement_state.gd")
const Sim := preload("res://modules/economy/scripts/settlement_sim.gd")
const Orgs := preload("res://modules/economy/scripts/sim/sim_orgs.gd")
const SimRng := preload("res://modules/economy/scripts/sim/sim_rng.gd")

const BATTLE_DT: float = 1.0 / 30.0
const BATTLE_TICKS: int = 90
const ECON_DT: float = 0.25
const ECON_STEPS: int = 96

var _runner: TestRunner


## 战斗模拟替身：仅提供 BattleSim 读取的代理接口（不依赖实体/场景树）。
class FakeUnit:
	extends Node2D
	var foot_offset: float = 40.0
	var velocity: Vector2 = Vector2.ZERO
	var dead: bool = false
	var user_controlled: bool = false

	func is_user_controlled() -> bool:
		return user_controlled

	func is_dead() -> bool:
		return dead


class FakeWeapon:
	extends Node
	var strike_calls: int = 0
	var fire_calls: int = 0

	func sim_strike_now() -> void:
		strike_calls += 1

	func sim_fire_now() -> void:
		fire_calls += 1


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("战斗 sim: 同种子固定 tick 回放哈希一致 / 异种子不同", _test_battle_seed_replay)
	_runner.add_test("战斗 sim: 每域种子 RNG 独立（不读全局 RNG）", _test_battle_rng_domains)
	_runner.add_test("聚落 sim: 同种子固定 tick 回放哈希一致 / 异种子不同", _test_settlement_seed_replay)
	_runner.add_test("聚落 sim: 全局 RNG 扰动不影响轨迹", _test_settlement_global_rng_isolation)
	_runner.add_test("聚落 sim: 存档 schema 往返后快照哈希一致", _test_settlement_save_roundtrip_hash)
	_runner.add_test("聚落 sim: 每域种子 RNG 独立且公式稳定", _test_settlement_rng_domains)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


# ─────────────────────────── 战斗 sim ────────────────────────────

func _test_battle_seed_replay() -> void:
	var a: Dictionary = _run_battle(4242)
	var b: Dictionary = _run_battle(4242)
	var c: Dictionary = _run_battle(4243)
	_runner.assert_true(String(a["hash"]).length() == 64, "快照哈希应为首尾完整的 SHA-256 十六进制")
	_runner.assert_equal(a["hash"], b["hash"], "同种子固定 tick 回放快照哈希一致")
	_runner.assert_not_equal(a["hash"], c["hash"], "不同种子快照哈希不同")
	_runner.assert_not_equal(a["initial_hash"], a["hash"], "推进后状态应变化（哈希非恒定）")
	_runner.assert_equal(a["strike_calls"], b["strike_calls"], "同种子命中回调次数一致")
	_runner.assert_equal(a["fire_calls"], b["fire_calls"], "同种子放箭回调次数一致")
	_runner.assert_true(int(a["strike_calls"]) > 0 and int(a["fire_calls"]) > 0,
			"夹具应触达近战命中帧与远程到点回调")


## 战斗回放夹具：seed 同时影响初始摆位、意图与击退（经每域 RNG），固定 tick 推进。
func _run_battle(seed_value: int) -> Dictionary:
	var sim := ScriptBattleSim.new()
	_runner.track_resource(sim)
	sim.set_seed(seed_value)
	sim.set_bounds(-200.0, 1200.0, 100.0, 700.0)
	var r := sim.rng_for_domain("combat_test", 0)
	var units: Array = []
	var intents: Array[Vector2] = []
	for i in 6:
		var u := FakeUnit.new()
		u.foot_offset = 44.0
		_runner.track_node(u)
		var faction: int = 1 if i < 3 else 2
		var side_x: float = -120.0 if faction == 1 else 620.0
		u.global_position = Vector2(side_x + r.randf_range(-40.0, 40.0),
				320.0 + float(i % 3) * 60.0 + r.randf_range(-12.0, 12.0))
		var sid: int = sim.register_unit(u, faction)
		_runner.assert_true(sid == i, "注册 sid 应连续递增")
		units.append(u)
		intents.append(Vector2(
				r.randf_range(55.0, 130.0) * (1.0 if faction == 1 else -1.0),
				r.randf_range(-30.0, 30.0)))
	var weapon := FakeWeapon.new()
	_runner.track_node(weapon)
	sim.register_strike(0, weapon, 0.16)
	sim.register_ranged(1, weapon, units[4], 0.22)
	var knock := Vector2(r.randf_range(-90.0, 90.0), r.randf_range(-40.0, 40.0))
	var initial_hash: String = sim.snapshot_hash()
	for sid in 6:
		sim.set_intent(sid, intents[sid])
	for tick in BATTLE_TICKS:
		if tick == 20:
			sim.add_knockback(2, knock)
		sim.tick(BATTLE_DT)
	var result: Dictionary = {
		"hash": sim.snapshot_hash(),
		"initial_hash": initial_hash,
		"strike_calls": weapon.strike_calls,
		"fire_calls": weapon.fire_calls,
	}
	# BattleSim 与 grid 子域互相回引（既有结构）；用例结束前断开防 RepCounted 环泄漏
	sim.grid.s = null
	return result


func _test_battle_rng_domains() -> void:
	var sim := ScriptBattleSim.new()
	_runner.track_resource(sim)
	sim.set_seed(9876)
	var a := _draw_rng(sim.rng_for_domain("combat", 0))
	var a2 := _draw_rng(sim.rng_for_domain("combat", 0))
	var other_domain := _draw_rng(sim.rng_for_domain("ai", 0))
	var other_salt := _draw_rng(sim.rng_for_domain("combat", 1))
	_runner.assert_equal(a, a2, "同 seed/domain/salt 序列一致")
	_runner.assert_not_equal(a, other_domain, "不同域序列独立")
	_runner.assert_not_equal(a, other_salt, "同域不同盐序列不同")
	# 全局 RNG 状态扰动不得影响域 RNG
	seed(99991)
	randi()
	var a3 := _draw_rng(sim.rng_for_domain("combat", 0))
	_runner.assert_equal(a, a3, "每域 RNG 不读全局 RNG")
	sim.set_seed(9877)
	_runner.assert_not_equal(a, _draw_rng(sim.rng_for_domain("combat", 0)),
			"换模拟种子后序列改变")
	sim.grid.s = null


# ─────────────────────────── 聚落 sim ────────────────────────────

func _test_settlement_seed_replay() -> void:
	var a: Dictionary = _run_settlement(7777)
	var b: Dictionary = _run_settlement(7777)
	var c: Dictionary = _run_settlement(7778)
	_runner.assert_true(String(a["hash"]).length() == 64, "快照哈希应为首尾完整的 SHA-256 十六进制")
	_runner.assert_equal(a["hash"], b["hash"], "同种子固定 tick 回放快照哈希一致")
	_runner.assert_not_equal(a["hash"], c["hash"], "不同种子快照哈希不同")
	_runner.assert_not_equal(a["initial_hash"], a["hash"], "推进后状态应变化（哈希非恒定）")
	_runner.assert_true(int(a["people"]) >= 10, "夹具应有初始人口")


func _test_settlement_global_rng_isolation() -> void:
	var a: String = String(_run_settlement(8888)["hash"])
	seed(12345)
	for i in 7:
		randi()
	var b: String = String(_run_settlement(8888)["hash"])
	_runner.assert_equal(a, b, "全局 RNG 扰动不改变聚落回放哈希")


func _test_settlement_save_roundtrip_hash() -> void:
	var s = _build_settlement(9999)
	for i in ECON_STEPS:
		Sim.advance(s, ECON_DT)
	var before: String = s.snapshot_hash()
	# 存档 schema（to_dict/from_dict）深拷贝往返：验证快照权威字段完整覆盖
	var data: Dictionary = s.to_dict().duplicate(true)
	var s2 = StateScript.new()
	_runner.track_resource(s2)
	s2.from_dict(data)
	_runner.assert_equal(s2.snapshot_hash(), before, "存档 schema 往返后模拟快照哈希一致")
	# 往返后继续固定 tick 推进仍一致
	for i in 8:
		Sim.advance(s, ECON_DT)
		Sim.advance(s2, ECON_DT)
	_runner.assert_equal(s2.snapshot_hash(), s.snapshot_hash(), "往返后续推快照哈希一致")


func _test_settlement_rng_domains() -> void:
	var p1 := _draw_rng(SimRng.person(42, 1))
	var p1b := _draw_rng(SimRng.person(42, 1))
	var p2 := _draw_rng(SimRng.person(43, 1))
	var p_salt := _draw_rng(SimRng.person(42, 2))
	var layout := _draw_rng(SimRng.layout(42))
	var follower := _draw_rng(SimRng.follower(42, 1, 10.0))
	_runner.assert_equal(p1, p1b, "人口域同 seed/盐序列一致")
	_runner.assert_not_equal(p1, p2, "换种子序列改变")
	_runner.assert_not_equal(p1, p_salt, "同域不同盐序列不同")
	_runner.assert_not_equal(layout, follower, "布局域与追随者域各自独立")
	var d1 := _draw_rng(SimRng.for_domain(42, "combat"))
	var d1b := _draw_rng(SimRng.for_domain(42, "combat"))
	var d2 := _draw_rng(SimRng.for_domain(42, "ai"))
	_runner.assert_equal(d1, d1b, "通用域派生可复现")
	_runner.assert_not_equal(d1, d2, "通用域派生按域盐隔离")
	seed(54321)
	randi()
	_runner.assert_equal(p1, _draw_rng(SimRng.person(42, 1)), "聚落每域 RNG 不读全局 RNG")


## 聚落回放夹具：reset(seed) → 固定夹具（锯木坊 + 两座带床民居）→ 固定 dt 推进。
func _run_settlement(seed_value: int) -> Dictionary:
	var s = _build_settlement(seed_value)
	var initial_hash: String = s.snapshot_hash()
	var people_before: int = s.people.size()
	for i in ECON_STEPS:
		Sim.advance(s, ECON_DT)
	return {
		"hash": s.snapshot_hash(),
		"initial_hash": initial_hash,
		"people": people_before,
	}


func _build_settlement(seed_value: int):
	var s = StateScript.new()
	_runner.track_resource(s)
	Sim.reset(s, seed_value)
	# 锯木线：设备 + 组织 + 一名锯工（属性由 seed 决定，产出轨迹随种子变化）
	s.buildings["sawmill"] = [{
		"id": "b900", "type": "sawmill", "storeys": 1,
		"interior": {"锯架": true}, "org_id": "", "operational": true,
	}]
	var saw := Orgs.add_org_raw(s, "sawmill_shop", "锯木坊")
	var pool: Array = s.idle_people()
	Orgs.put_person(s, String(saw.get("id", "")), "锯解", String(pool[0].get("id", "")))
	# 两座带床民居（16 床位）：让 6h 后追随者候选域产生随机候选并进快照
	s.buildings["house"] = [
		{"id": "bh1", "type": "house", "storeys": 1, "interior": {"床铺": true},
			"org_id": "", "operational": true},
		{"id": "bh2", "type": "house", "storeys": 1, "interior": {"床铺": true},
			"org_id": "", "operational": true},
	]
	s.hire_cooldown = 0.0
	return s


func _draw_rng(rng: RandomNumberGenerator) -> Array:
	var out: Array = []
	for i in 4:
		out.append(rng.randf())
	return out
