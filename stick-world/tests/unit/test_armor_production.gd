extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：护甲经济产线（军械坊第七产线）——四档配方产出、原料停摆、
## 工位/在编/设备/手艺依赖、采集副产（兽皮/纤维）、出库实例化（货物→
## items 装备 def + 品质台账 + armors.tres 材质词表）。
##
## 契约：docs/技术/架构/数据与契约/装备材质与生产链契约.md（§一~§四）。
## 运行：进 tests/batch_runner.gd 的 UNIT_SCRIPTS（`bash tests/run_unit.sh`）。
## 纯 RefCounted 状态 + JSON 数据表，零 autoload/场景树——unit 层准入。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const StateScript := preload("res://modules/economy/scripts/settlement_state.gd")
const Sim := preload("res://modules/economy/scripts/settlement_sim.gd")
const Orgs := preload("res://modules/economy/scripts/sim/sim_orgs.gd")
const SimProduction := preload("res://modules/economy/scripts/sim/sim_production.gd")
const SimGearQuality := preload("res://modules/economy/scripts/sim/sim_gear_quality.gd")
const ItemsApiScript := preload("res://modules/items/api.gd")

## 军械坊全套设备（interior 键）
const ARMORER_EQUIP: Array[String] = ["织机", "裁缝台", "鞣制池", "制环钳", "铆接台"]
## 四档货物 → 期望材质档（armor_tier）
const TIER_BY_GOODS: Dictionary = {
	"cloth_robe": 1, "leather_vest": 2, "chain_mail": 3, "plate_armor": 4,
}
## 契约 §二 材质词表（armors.tres material 字段合法值）
const MATERIAL_VOCAB: Array[String] = ["cloth", "leather", "iron_ingot", "iron_plate"]

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("护甲产线: 军械坊四档配方产出（布袍/皮甲/锁子甲/板甲）", _test_four_tier_output)
	_runner.add_test("护甲产线: 上游织造/鞣制出布与皮革", _test_upstream_mats)
	_runner.add_test("护甲产线: 原料不足停摆（缺纤维/缺兽皮）", _test_missing_input_stall)
	_runner.add_test("护甲产线: 工位在编依赖（同名槽位驱动，不凑数）", _test_slot_staffing)
	_runner.add_test("护甲产线: 设备与手艺门槛（缺铆接台/缺锻造）", _test_equip_and_art_gate)
	_runner.add_test("护甲产线: 采集副产（树林带兽皮、搓绳出纤维）", _test_byproducts)
	_runner.add_test("护甲产线: 出库实例化（货物→def/材质档/品质台账）", _test_gear_instantiation)
	_runner.add_test("护甲产线: armors.tres 材质字段对齐契约词表", _test_armors_tres_material)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


# ─────────────────────────── 夹具 ────────────────────────────

## 全套军械坊：建筑（全套设备）+ 组织 + 指定工序派人（缺省补锻造手艺）。
## 返回 {state, org}。
func _armored_state(seed: int, staffed: Array, equip: Array = ARMORER_EQUIP) -> Dictionary:
	var s = StateScript.new()
	Sim.reset(s, seed)
	var interior: Dictionary = {}
	for item in equip:
		interior[String(item)] = true
	s.buildings["armorer"] = [{
		"id": "b880", "type": "armorer", "storeys": 1,
		"interior": interior, "org_id": "", "operational": true,
	}]
	var org := Orgs.add_org_raw(s, "armorer_shop", "军械坊")
	_runner.assert_false(org.is_empty(), "军械坊组织实例化")
	_runner.assert_equal(String(org.get("building_id", "")), "b880", "军械坊自动进驻建筑")
	var pool: Array = s.idle_people()
	for i in staffed.size():
		var fn := String(staffed[i])
		if i >= pool.size():
			break
		var p: Dictionary = pool[i]
		# 金属两岗需锻造手艺：一律补上，手艺门槛单独在设备/手艺用例里反着验
		if not (p.get("skills", []) as Array).has("锻造"):
			(p["skills"] as Array).append("锻造")
		Orgs.put_person(s, String(org.get("id", "")), fn, String(p.get("id", "")))
	return {"state": s, "org": org}


# ─────────────────────────── 用例 ────────────────────────────

func _test_four_tier_output() -> void:
	var fx := _armored_state(4101, ["织造", "裁缝", "鞣制", "缝甲", "制环", "铆接"])
	var s = fx.state
	# 全链原料一次给足（织造吃纤维、鞣制吃兽皮+绳、金属两岗吃锭/板/钉）
	s.add_stock("fiber", 40.0)
	s.add_stock("hide", 40.0)
	s.add_stock("rope", 20.0)
	s.add_stock("iron_ingot", 20.0)
	s.add_stock("iron_plate", 10.0)
	s.add_stock("nail", 20.0)
	for i in 24:
		Sim.advance(s, 1.0)
	for goods_id in TIER_BY_GOODS:
		_runner.assert_gt(s.stock(String(goods_id)), 0.0,
			"24h 内产出 %s（实得 %.2f）" % [goods_id, s.stock(String(goods_id))])
	# 装备产出同时记品质台账（出库戳记真相源）
	for goods_id in TIER_BY_GOODS:
		_runner.assert_gt(SimGearQuality.total_of(s, String(goods_id)), 0.0,
			"%s 有品质台账记录" % goods_id)


func _test_upstream_mats() -> void:
	var fx := _armored_state(4102, ["织造", "鞣制"])
	var s = fx.state
	s.add_stock("fiber", 10.0)
	s.add_stock("hide", 10.0)
	s.add_stock("rope", 10.0)
	var cloth_before: float = s.stock("cloth")
	var leather_before: float = s.stock("leather")
	for i in 12:
		Sim.advance(s, 1.0)
	_runner.assert_gt(s.stock("cloth"), cloth_before, "织造：纤维→布")
	_runner.assert_gt(s.stock("leather"), leather_before, "鞣制：兽皮+绳→皮革")
	# 无人下游：袍/甲不凭空出现
	_runner.assert_approx(s.stock("cloth_robe"), 0.0, 0.001, "裁缝无人→不出布袍")
	_runner.assert_approx(s.stock("leather_vest"), 0.0, 0.001, "缝甲无人→不出皮甲")


func _test_missing_input_stall() -> void:
	# 缺纤维：织造停摆，产线报缺原料
	var fx := _armored_state(4103, ["织造"])
	var s = fx.state
	for i in 6:
		Sim.advance(s, 1.0)
	_runner.assert_approx(s.stock("cloth"), 0.0, 0.001, "无纤维→不出布")
	var info := SimProduction.stall_info(s, fx.org)
	_runner.assert_true(info.contains("缺原料"), "缺纤维时报缺原料（实得：%s）" % info)
	# 补原料后恢复产出
	s.add_stock("fiber", 10.0)
	for i in 6:
		Sim.advance(s, 1.0)
	_runner.assert_gt(s.stock("cloth"), 0.0, "补纤维后织造恢复")
	# 缺兽皮：鞣制停摆（绳在编、池在位，只差皮）
	var fx2 := _armored_state(4104, ["鞣制"])
	var s2 = fx2.state
	s2.add_stock("rope", 10.0)
	for i in 6:
		Sim.advance(s2, 1.0)
	_runner.assert_approx(s2.stock("leather"), 0.0, 0.001, "无兽皮→不出皮革")
	var info2 := SimProduction.stall_info(s2, fx2.org)
	_runner.assert_true(info2.contains("缺原料"), "缺兽皮报缺原料（实得：%s）" % info2)


func _test_slot_staffing() -> void:
	# 只派织造：布出、袍不出（空槽不拿别的槽凑数，同锯木坊口径）
	var fx := _armored_state(4105, ["织造"])
	var s = fx.state
	s.add_stock("fiber", 40.0)
	for i in 12:
		Sim.advance(s, 1.0)
	_runner.assert_gt(s.stock("cloth"), 0.0, "织造在编→出布")
	_runner.assert_approx(s.stock("cloth_robe"), 0.0, 0.001, "裁缝槽空→不出袍（不凑数）")
	# 补派裁缝 → 袍出（消费织造攒下的布）
	var pool: Array = s.idle_people()
	if not pool.is_empty():
		var p: Dictionary = pool[0]
		if not (p.get("skills", []) as Array).has("锻造"):
			(p["skills"] as Array).append("锻造")
		Orgs.put_person(s, String(fx.org.get("id", "")), "裁缝", String(p.get("id", "")))
		for i in 12:
			Sim.advance(s, 1.0)
		_runner.assert_gt(s.stock("cloth_robe"), 0.0, "裁缝补编→布袍出（布×2→袍×1）")


func _test_equip_and_art_gate() -> void:
	# 缺铆接台：铆接有人有手艺也不出板甲（设备门槛）
	var fx := _armored_state(4106, ["铆接"], ["裁缝台", "制环钳"])
	var s = fx.state
	s.add_stock("iron_plate", 10.0)
	s.add_stock("nail", 10.0)
	for i in 12:
		Sim.advance(s, 1.0)
	_runner.assert_approx(s.stock("plate_armor"), 0.0, 0.001, "缺铆接台→不出板甲")
	# 设备补齐 → 出板甲
	var full := _armored_state(4107, ["铆接"])
	var s2 = full.state
	s2.add_stock("iron_plate", 10.0)
	s2.add_stock("nail", 10.0)
	for i in 12:
		Sim.advance(s2, 1.0)
	_runner.assert_gt(s2.stock("plate_armor"), 0.0, "铆接台在位→板甲出")
	# 制环岗无人会锻造：不出锁子甲（末道手艺门槛）
	var no_art := _armored_state(4108, ["制环"])
	var s3 = no_art.state
	# 夹具默认补了锻造——这里反着验：把在编者的锻造摘掉
	for fn in (no_art.org.get("slots", {}) as Dictionary):
		for pid in (no_art.org.slots[fn].get("persons", []) as Array):
			var p: Dictionary = s3.person(String(pid))
			(p.get("skills", []) as Array).erase("锻造")
	s3.add_stock("iron_ingot", 10.0)
	s3.add_stock("nail", 10.0)
	for i in 12:
		Sim.advance(s3, 1.0)
	_runner.assert_approx(s3.stock("chain_mail"), 0.0, 0.001, "制环岗缺锻造→不出锁子甲")
	var info := SimProduction.stall_info(s3, no_art.org)
	_runner.assert_true(info.contains("缺手艺"), "缺锻造报缺手艺（实得：%s）" % info)


func _test_byproducts() -> void:
	# 树林采集线副产兽皮（同茅草口径，挂既有线不新增畜牧）
	var s = StateScript.new()
	Sim.reset(s, 4109)
	var lumber := Orgs.add_org_raw(s, "lumber_team", "伐木队")
	var pool: Array = s.idle_people()
	Orgs.put_person(s, String(lumber.get("id", "")), "伐木", String(pool[0].get("id", "")))
	for i in 10:
		Sim.advance(s, 1.0)
	_runner.assert_gt(float(s.buffers.get("树林|log", 0.0)), 0.0, "伐木出原木场地堆")
	_runner.assert_gt(float(s.buffers.get("树林|hide", 0.0)), 0.0, "树林线副产兽皮堆")
	# 收货开+运输队在岗 → 兽皮回运入库（拉动制物流对副产一视同仁）
	s.intake["log"] = true
	var haul := Orgs.add_org_raw(s, "transport_team", "运输队")
	var pool2: Array = s.idle_people()
	Orgs.put_person(s, String(haul.get("id", "")), "库管", String(pool2[0].get("id", "")))
	Orgs.put_person(s, String(haul.get("id", "")), "搬运", String(pool2[1].get("id", "")))
	for i in 30:
		Sim.advance(s, 1.0)
	_runner.assert_gt(s.stock("hide"), 0.0, "兽皮回运入库")
	# 搓绳副产纤维：绳与纤维同源同批
	var s2 = StateScript.new()
	Sim.reset(s2, 4110)
	s2.buildings["woodshop"] = [{
		"id": "b881", "type": "woodshop", "storeys": 1,
		"interior": {"搓绳架": true}, "org_id": "", "operational": true,
	}]
	var shop := Orgs.add_org_raw(s2, "woodcraft_shop", "木器坊")
	var pool3: Array = s2.idle_people()
	Orgs.put_person(s2, String(shop.get("id", "")), "搓绳", String(pool3[0].get("id", "")))
	s2.add_stock("crops", 20.0)
	for i in 12:
		Sim.advance(s2, 1.0)
	_runner.assert_gt(s2.stock("rope"), 0.0, "搓绳出绳索")
	_runner.assert_gt(s2.stock("fiber"), 0.0, "搓绳副产纤维入库")


func _test_gear_instantiation() -> void:
	# 货物 → ItemDef（跨域唯一翻译表 GEAR_ITEM_BY_GOODS）
	for goods_id in TIER_BY_GOODS:
		var def_id: StringName = ItemsApiScript.item_id_for_goods(goods_id)
		_runner.assert_false(def_id == &"", "%s 已登记出库映射" % goods_id)
		var d: ItemDef = ItemDB.get_def(def_id)
		_runner.assert_true(d != null, "%s → %s def 存在" % [goods_id, def_id])
		if d == null:
			continue
		_runner.assert_true(d.category == ItemDef.Category.ARMOR_CHEST,
			"%s → 胸甲条目" % goods_id)
		_runner.assert_equal(int(d.stat("armor_tier", 0)), int(TIER_BY_GOODS[goods_id]),
			"%s 材质档 armor_tier=%s" % [goods_id, TIER_BY_GOODS[goods_id]])
		_runner.assert_true(d.stat("damage_reduction", 0.0) > 0.0,
			"%s 带减伤数值" % goods_id)
	# 品质台账出库戳记：产线记普通/精良，take_one 低档先出
	var s = StateScript.new()
	Sim.reset(s, 4111)
	s.add_stock("cloth_robe", 2.0)
	SimGearQuality.note_produced(s, {"steps": []}, {}, [], "cloth_robe", 1.0)
	SimGearQuality.note_produced(s, {"steps": []}, {}, [], "cloth_robe", 1.0)
	_runner.assert_true(SimGearQuality.is_gear("cloth_robe"), "护甲货物按装备货物记账")
	var q: int = SimGearQuality.take_one(s, "cloth_robe")
	_runner.assert_true(q >= ItemQuality.NORMAL and q <= ItemQuality.MASTER,
		"出库品质档落在 1~3（实得 %d）" % q)
	_runner.assert_approx(SimGearQuality.total_of(s, "cloth_robe"), 1.0, 0.001,
		"出库扣台账")
	# 武器出库同径参照：武器映射未受影响（回归锚）
	_runner.assert_equal(String(ItemsApiScript.item_id_for_goods("iron_sword")), "wpn_sword_001",
		"武器映射不受护甲登记影响")


func _test_armors_tres_material() -> void:
	var res: Variant = load("res://config/units/armors.tres")
	_runner.assert_true(res != null, "armors.tres 可装载")
	if res == null:
		return
	var data: Array = res.variables.get("data", [])
	var checked: int = 0
	for entry in data:
		var e: Dictionary = entry
		var id := String(e.get("id", ""))
		if not ["arm_cloth_001", "arm_leather_001", "arm_chain_001", "arm_plate_001"].has(id):
			continue
		checked += 1
		var mat := String(e.get("material", ""))
		_runner.assert_true(MATERIAL_VOCAB.has(mat),
			"%s material 在契约词表内（实得：%s）" % [id, mat])
	_runner.assert_equal(checked, 4, "四档护甲条目都带 material 字段")
