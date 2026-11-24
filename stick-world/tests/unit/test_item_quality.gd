extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：装备品质三档（模型 / 容器 / 转移 / 数值 / 制造规则）。
##
## 覆盖域（docs/设计/系统/14-背包与装备系统.md §2.7）：
##   ① 模型：ItemStack.qual 默认/夹取/roundtrip；ItemQuality 名称与系数
##   ② 容器：同 def 不同 qual 分条、非装备归一到普通、每档上限、序列化旧档兼容
##   ③ 转移：ItemTransfer 按品质保真（精确档/任意档/整类）
##   ④ 背包：精确品质装备/最优品质自动装备/卸装回包保真/护甲品质聚合
##   ⑤ 数值：武器品质系数进 weapon_mount 伤害链；NPC loadout 品质/护甲落地
##   ⑥ 制造：产线品质规则（手艺/完整工序链/精料路线）+ 台账出库 + 征募戳品质

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const ScriptItemQuality := preload("res://modules/items/core/item_quality.gd")
const ScriptItemStack := preload("res://modules/items/core/item_stack.gd")
const ScriptItemContainer := preload("res://modules/items/core/item_container.gd")
const ScriptItemTransfer := preload("res://modules/items/core/item_transfer.gd")
const ScriptItemDB := preload("res://modules/items/core/item_db.gd")
const ScriptPlayerInventory := preload("res://modules/inventory/scripts/player_inventory.gd")
const ScriptWeaponMount := preload("res://modules/units/scripts/entity/weapon_mount.gd")
const ScriptEntityLoadout := preload("res://modules/units/scripts/entity/entity_loadout.gd")
const StateScript := preload("res://modules/economy/scripts/settlement_state.gd")
const Sim := preload("res://modules/economy/scripts/settlement_sim.gd")
const Orgs := preload("res://modules/economy/scripts/sim/sim_orgs.gd")
const GearQ := preload("res://modules/economy/scripts/sim/sim_gear_quality.gd")

## NPC loadout 数值落地桩（EntityLoadout.apply_to_entity 的 duck 面）
class StubGear extends RefCounted:
	var _loadout: Dictionary = {}
	var weapon_mount: Node = null
	var armor_damage_reduction: float = 0.0
	var armor_speed_factor: float = 1.0

	func set_equip_skin(_spec: Dictionary) -> void:
		pass


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("品质-三档名与系数", _test_quality_core)
	_runner.add_test("ItemStack-品质默认/夹取/roundtrip", _test_stack_qual)
	_runner.add_test("容器-同def不同品质分条/非装备归一", _test_container_split)
	_runner.add_test("容器-品质档上限/count/remove 普通优先", _test_container_caps_remove)
	_runner.add_test("容器-序列化含品质+旧档兼容", _test_container_serialize)
	_runner.add_test("转移-品质保真与整类", _test_transfer_quality)
	_runner.add_test("背包-精确/最优品质装备与卸装保真", _test_inventory_equip_quality)
	_runner.add_test("数值-武器品质系数进伤害链", _test_weapon_quality_damage)
	_runner.add_test("数值-护甲品质加值与封顶", _test_armor_quality)
	_runner.add_test("数值-NPC loadout 品质落地", _test_npc_loadout_quality)
	_runner.add_test("制造-产线品质规则(手艺/工序/精料)", _test_craft_quality_rule)
	_runner.add_test("制造-产出记账与出库取件", _test_gear_ledger)
	_runner.add_test("制造-征募出库戳品质到个体", _test_recruit_stamps_quality)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


var _runner: TestRunner


# ─────────────────────────────── ① 模型 ────────────────────────────────

func _test_quality_core() -> void:
	_runner.assert_equal(ScriptItemQuality.name_of(1), "普通", "1=普通")
	_runner.assert_equal(ScriptItemQuality.name_of(2), "精良", "2=精良")
	_runner.assert_equal(ScriptItemQuality.name_of(3), "上乘", "3=上乘")
	_runner.assert_equal(ScriptItemQuality.name_of(9), "上乘", "越界夹到上限")
	_runner.assert_equal(ScriptItemQuality.name_of(0), "普通", "越界夹到下限")
	_runner.assert_approx(ScriptItemQuality.weapon_damage_mult(1), 1.0, 0.0001, "普通 ×1.0")
	_runner.assert_approx(ScriptItemQuality.weapon_damage_mult(2), 1.1, 0.0001, "精良 ×1.1")
	_runner.assert_approx(ScriptItemQuality.weapon_damage_mult(3), 1.2, 0.0001, "上乘 ×1.2")
	# 非装备品质归一（材料/消耗品不产生品质分条）
	var stone = ScriptItemDB.get_def(&"mat_stone")
	_runner.assert_equal(ScriptItemQuality.of_def(stone, 3), 1, "材料品质归一为普通")
	var sword = ScriptItemDB.get_def(&"wpn_sword_001")
	_runner.assert_equal(ScriptItemQuality.of_def(sword, 3), 3, "装备保留品质")


func _test_stack_qual() -> void:
	var s := ScriptItemStack.new(&"wpn_sword_001", 1)
	_runner.assert_equal(s.qual, 1, "默认品质=普通")
	s = ScriptItemStack.new(&"wpn_sword_001", 1, 2)
	_runner.assert_equal(s.qual, 2, "构造带品质")
	_runner.assert_equal(s.quality_name(), "精良", "品质名")
	s = ScriptItemStack.new(&"wpn_sword_001", 1, 99)
	_runner.assert_equal(s.qual, 3, "越界品质夹到上限")
	var d := ScriptItemStack.new(&"wpn_sword_001", 1, 3).to_dict()
	var back := ScriptItemStack.from_dict(d)
	_runner.assert_equal(back.qual, 3, "roundtrip 品质")
	# 旧档缺 qual → 1
	_runner.assert_equal(ScriptItemStack.from_dict({"id": "wpn_sword_001", "count": 1}).qual, 1,
			"旧档缺字段默认普通")
	# 合并只认同 def 同品质
	var a := ScriptItemStack.new(&"con_bandage", 3, 1)
	var b := ScriptItemStack.new(&"con_bandage", 3, 2)
	_runner.assert_false(a.can_merge_with(b), "不同品质不可合并")


# ─────────────────────────────── ② 容器 ────────────────────────────────

func _test_container_split() -> void:
	var c := ScriptItemContainer.new()
	_runner.assert_equal(c.add(&"wpn_sword_001", 1, 1), 0, "普通铁剑入包")
	_runner.assert_equal(c.add(&"wpn_sword_001", 1, 2), 0, "精良铁剑入包")
	_runner.assert_equal(c.add(&"wpn_sword_001", 1, 3), 0, "上乘铁剑入包")
	_runner.assert_equal(c.entry_count(), 3, "同 def 三品质 = 三条目")
	_runner.assert_equal(c.count_of(&"wpn_sword_001"), 3, "总持有 3")
	_runner.assert_equal(c.count_of(&"wpn_sword_001", 2), 1, "精良恰好 1 件")
	var es: Array = c.entries()
	_runner.assert_equal(int(es[0]["qual"]), 1, "同 def 条目按品质升序")
	_runner.assert_equal(int(es[2]["qual"]), 3, "上乘在最后")
	# 非装备品质归一：石料即便传 qual=3 也只落普通条目
	c.add(&"mat_stone", 2, 3)
	_runner.assert_equal(c.count_of(&"mat_stone", 3), 0, "材料不产生上乘条目")
	_runner.assert_equal(c.count_of(&"mat_stone", 1), 2, "材料落普通档")


func _test_container_caps_remove() -> void:
	var c := ScriptItemContainer.new()
	_runner.assert_equal(c.add(&"wpn_sword_001", 1, 2), 0, "精良 1 件")
	_runner.assert_equal(c.add(&"wpn_sword_001", 1, 2), 1, "每品质档上限 1（余量返回）")
	_runner.assert_equal(c.room_for(&"wpn_sword_001", 2), 0, "精良档已满")
	_runner.assert_equal(c.room_for(&"wpn_sword_001", 3), 1, "上乘档仍可放")
	c.add(&"wpn_sword_001", 1, 1)
	c.add(&"wpn_sword_001", 1, 3)
	# 任意品质扣减：普通→精良→上乘
	_runner.assert_true(c.remove(&"wpn_sword_001", 1), "任意档扣 1")
	_runner.assert_equal(c.count_of(&"wpn_sword_001", 1), 0, "先扣普通")
	_runner.assert_equal(c.count_of(&"wpn_sword_001", 2), 1, "精良还在")
	_runner.assert_true(c.remove(&"wpn_sword_001", 1, 3), "精确扣上乘")
	_runner.assert_equal(c.count_of(&"wpn_sword_001", 3), 0, "上乘已扣")
	_runner.assert_equal(c.count_of(&"wpn_sword_001", 2), 1, "精良未受影响")
	_runner.assert_false(c.remove(&"wpn_sword_001", 2), "数量不足整体失败")
	_runner.assert_equal(c.count_of(&"wpn_sword_001"), 1, "失败不动条目")


func _test_container_serialize() -> void:
	var c := ScriptItemContainer.new()
	c.add(&"wpn_sword_001", 1, 1)
	c.add(&"wpn_sword_001", 1, 3)
	c.add(&"mat_stone", 7)
	var d := c.to_dict()
	var c2 := ScriptItemContainer.new()
	c2.from_dict(d)
	_runner.assert_equal(c2.entry_count(), 3, "roundtrip 条目数")
	_runner.assert_equal(c2.count_of(&"wpn_sword_001", 1), 1, "普通档还原")
	_runner.assert_equal(c2.count_of(&"wpn_sword_001", 3), 1, "上乘档还原")
	_runner.assert_equal(c2.count_of(&"mat_stone"), 7, "材料数量还原")
	# 旧档平铺格式 {def_id: count} → 全部按普通
	var c3 := ScriptItemContainer.new()
	c3.from_dict({"wpn_sword_001": 1, "mat_stone": 5})
	_runner.assert_equal(c3.count_of(&"wpn_sword_001", 1), 1, "旧档装备落普通")
	_runner.assert_equal(c3.count_of(&"mat_stone"), 5, "旧档材料数量")


# ─────────────────────────────── ③ 转移 ────────────────────────────────

func _test_transfer_quality() -> void:
	var from := ScriptItemContainer.new()
	var to := ScriptItemContainer.new()
	from.add(&"wpn_sword_001", 1, 1)
	from.add(&"wpn_sword_001", 1, 3)
	_runner.assert_equal(ScriptItemTransfer.move(from, to, &"wpn_sword_001", 1, 3), 0,
			"精确转移上乘")
	_runner.assert_equal(to.count_of(&"wpn_sword_001", 3), 1, "目标得手的是上乘")
	_runner.assert_equal(from.count_of(&"wpn_sword_001", 3), 0, "源上乘搬空")
	_runner.assert_equal(from.count_of(&"wpn_sword_001", 1), 1, "普通留在源")
	# 任意档：普通先走
	_runner.assert_equal(ScriptItemTransfer.move_all(from, to, &"wpn_sword_001"), 0,
			"整类搬空")
	_runner.assert_equal(to.count_of(&"wpn_sword_001", 1), 1, "普通补进目标")
	_runner.assert_equal(to.entry_count(), 2, "目标两条品质条目并存")


# ─────────────────────────────── ④ 背包 ────────────────────────────────

func _test_inventory_equip_quality() -> void:
	var inv := ScriptPlayerInventory.new()
	for q in [1, 2, 3]:
		_runner.assert_equal(inv.add_item(&"wpn_sword_001", 1, q), 0, "入包品质 %d" % q)
	_runner.assert_equal(inv.best_qual(&"wpn_sword_001"), 3, "最高品质=上乘")
	_runner.assert_true(inv.equip_from_backpack(&"wpn_sword_001", 2), "精确装备精良")
	_runner.assert_equal(inv.get_main_weapon().qual, 2, "主手是精良")
	_runner.assert_equal(inv.count_of(&"wpn_sword_001", 2), 0, "精良从背包移出")
	_runner.assert_true(inv.unequip(ScriptPlayerInventory.SlotType.MAIN_HAND), "卸下")
	_runner.assert_equal(inv.count_of(&"wpn_sword_001", 2), 1, "卸装回包保真精良")
	_runner.assert_true(inv.equip_from_backpack(&"wpn_sword_001"), "自动装最好的一件")
	_runner.assert_equal(inv.get_main_weapon().qual, 3, "自动取上乘")
	# 双手武器顶掉的盾也保真品质
	var inv2 := ScriptPlayerInventory.new()
	inv2.add_item(&"shd_wood_001", 1, 3)
	inv2.add_item(&"wpn_bow_001", 1, 1)
	inv2.equip_from_backpack(&"shd_wood_001", 3)
	inv2.equip_from_backpack(&"wpn_bow_001")
	_runner.assert_equal(inv2.count_of(&"shd_wood_001", 3), 1, "顶下的盾回包保真上乘")


# ─────────────────────────────── ⑤ 数值 ────────────────────────────────

func _test_weapon_quality_damage() -> void:
	var wm: Node = _runner.track_node(ScriptWeaponMount.new())
	wm.weapon_type = 0
	wm.damage = 20.0
	wm.equip_attack_mult = 1.2 * ScriptItemQuality.weapon_damage_mult(1)
	_runner.assert_approx(wm.effective_damage(), 24.0, 0.0001, "普通铁剑=20×1.2")
	wm.equip_attack_mult = 1.2 * ScriptItemQuality.weapon_damage_mult(2)
	_runner.assert_approx(wm.effective_damage(), 26.4, 0.0001, "精良 ×1.1")
	wm.equip_attack_mult = 1.2 * ScriptItemQuality.weapon_damage_mult(3)
	_runner.assert_approx(wm.effective_damage(), 28.8, 0.0001, "上乘 ×1.2")


func _test_armor_quality() -> void:
	var inv := ScriptPlayerInventory.new()
	inv.add_item(&"arm_chest_cloth", 1, 1)
	inv.equip_from_backpack(&"arm_chest_cloth", 1)
	_runner.assert_approx(inv.armor_damage_reduction(), 0.05, 0.0001, "普通布衣 0.05")
	var inv2 := ScriptPlayerInventory.new()
	for pair in [["arm_head_mail", 3], ["arm_chest_mail", 3], ["arm_legs_mail", 3]]:
		inv2.add_item(pair[0], 1, pair[1])
		inv2.equip_from_backpack(pair[0], pair[1])
	# 0.14+0.18+0.14 + 3 档 × 0.01 × 3 件 = 0.46 + 0.06 = 0.52
	_runner.assert_approx(inv2.armor_damage_reduction(), 0.52, 0.0001,
			"上乘锁子三件=0.52（材料档 + 品质加值，未触 0.6 硬闸）")


func _test_npc_loadout_quality() -> void:
	var stub := StubGear.new()
	var wm: Node = _runner.track_node(ScriptWeaponMount.new())
	stub.weapon_mount = wm
	ScriptEntityLoadout.apply_to_entity(stub, {
		"main_hand": "wpn_sword_001", "main_hand_qual": 3,
		"armor_chest": "arm_chest_mail", "armor_chest_qual": 2,
	})
	_runner.assert_equal(stub._loadout.get("main_hand_qual", 0), 3, "loadout 记录品质")
	_runner.assert_approx(wm.equip_attack_mult, 1.2, 0.0001,
			"NPC 上乘武器 → 品质系数 ×1.2（不叠加 def attack_mult，护校准锚点）")
	_runner.assert_approx(stub.armor_damage_reduction, 0.19, 0.0001,
			"NPC 精良锁子胸 0.18+0.01")
	_runner.assert_approx(stub.armor_speed_factor, 0.94, 0.0001, "移速惩罚照材料档")
	# 缺品质字段旧档 → 普通，零回归
	var stub2 := StubGear.new()
	stub2.weapon_mount = wm
	ScriptEntityLoadout.apply_to_entity(stub2, {"main_hand": "wpn_sword_001"})
	_runner.assert_approx(wm.equip_attack_mult, 1.0, 0.0001, "旧档缺品质=×1.0")
	_runner.assert_approx(stub2.armor_damage_reduction, 0.0, 0.0001, "无护甲=0")
	# spawn 建档带品质（经济出库路径）
	var lo: Dictionary = ScriptEntityLoadout.for_spawn(0, true, 2, 3)
	_runner.assert_equal(int(lo.get("main_hand_qual", 0)), 2, "spawn 主手品质")
	_runner.assert_equal(int(lo.get("off_hand_qual", 0)), 3, "spawn 副手品质")
	_runner.assert_false(ScriptEntityLoadout.for_spawn(0, false).has("main_hand_qual"),
			"普通品质不写键（存档精简）")


# ─────────────────────────────── ⑥ 制造 ────────────────────────────────

## 锻造坊工序骨架（WIP 链 熔炼→锻打→淬火→开刃，锻造坊制剑同构）
func _smithy_org(staffed: Array, refined: bool) -> Dictionary:
	var steps: Array = [
		{"name": "熔炼", "in_city": {"iron_ore": 1}, "wip": "molten_iron"},
		{"name": "锻打", "wip_in": "molten_iron", "wip": "billet",
				"alt_city": {"iron_ingot": 1}},
		{"name": "淬火", "wip_in": "billet", "wip": "quenched_blade"},
		{"name": "开刃", "wip_in": "quenched_blade", "out_city": {"iron_sword": 1}},
	]
	var slots: Dictionary = {}
	for i in steps.size():
		slots[String(steps[i]["name"])] = {
			"persons": ["p%d" % i] if bool(staffed[i]) else []}
	return {
		"settings": {"锻打原料": "铁锭优先" if refined else "铁水优先"},
		"steps": steps,
		"slots": slots,
	}


func _state_with_craft(cft: int) -> Variant:
	var s = StateScript.new()
	s.people = []
	for i in 4:
		s.people.append({"id": "p%d" % i, "attrs": {"cft": cft}})
	return s


func _test_craft_quality_rule() -> void:
	var high = _state_with_craft(8)   # cft 系数 1.18
	var org := _smithy_org([true, true, true, true], true)
	var step: Dictionary = org["steps"][3]
	_runner.assert_equal(GearQ.quality_of_production(high, org, step, ["p3"]), 3,
			"全链在编 + 精料 + 高cft → 上乘")
	var mid = _state_with_craft(5)    # cft 系数 1.0
	var org_mid := _smithy_org([true, true, true, true], false)
	_runner.assert_equal(GearQ.quality_of_production(
			mid, org_mid, org_mid["steps"][3], ["p3"]), 2,
			"全链在编（无精料）→ 精良")
	var low = _state_with_craft(3)    # cft 系数 0.88
	var org_low := _smithy_org([false, false, false, true], false)
	_runner.assert_equal(GearQ.quality_of_production(
			low, org_low, org_low["steps"][3], ["p3"]), 1,
			"缺工序 + 低cft → 普通")
	# 木器坊单道工序：美味链不计完整加值，只吃手艺
	var org_bow := {"settings": {}, "steps": [{"name": "制弓", "out_city": {"wood_bow": 1}}],
			"slots": {"制弓": {"persons": ["p3"]}}}
	_runner.assert_equal(GearQ.quality_of_production(
			high, org_bow, org_bow["steps"][0], ["p3"]), 3, "单工序高cft → 上乘")
	_runner.assert_equal(GearQ.quality_of_production(
			low, org_bow, org_bow["steps"][0], ["p3"]), 1, "单工序低cft → 普通")


func _test_gear_ledger() -> void:
	var s = _state_with_craft(8)
	s.gear_quality = {}
	s.stocks = {"iron_sword": 2.0}
	var org := _smithy_org([true, true, true, true], true)
	GearQ.note_produced(s, org, org["steps"][3], ["p3"], "iron_sword", 2.0)
	var dist: Dictionary = GearQ.distribution(s, "iron_sword")
	_runner.assert_approx(float(dist.get(3, 0.0)), 2.0, 0.001, "账本记 2 件上乘")
	_runner.assert_equal(GearQ.take_one(s, "iron_sword"), 3, "出库取上乘（账本唯一档）")
	# 低品质先出库
	s.gear_quality = {"iron_sword": {"1": 1.0, "2": 1.0, "3": 1.0}}
	s.stocks = {"iron_sword": 3.0}
	_runner.assert_equal(GearQ.take_one(s, "iron_sword"), 1, "普通先出")
	_runner.assert_equal(GearQ.take_one(s, "iron_sword"), 2, "其次精良")
	_runner.assert_equal(GearQ.take_one(s, "iron_sword"), 3, "上乘最后")
	# 台账漂移自愈：账本 3 件但库存只剩 1 → 裁到库存（保上乘）
	s.gear_quality = {"iron_sword": {"1": 1.0, "2": 1.0, "3": 1.0}}
	s.stocks = {"iron_sword": 1.0}
	_runner.assert_equal(GearQ.take_one(s, "iron_sword"), 3, "超库存裁掉低品质，上乘留存")
	# 非装备货物不记账
	GearQ.note_produced(s, org, org["steps"][3], ["p3"], "iron_ingot", 5.0)
	_runner.assert_false(s.gear_quality.has("iron_ingot"), "非装备货物不入品质台账")


func _test_recruit_stamps_quality() -> void:
	var s = StateScript.new()
	Sim.reset(s, 4242)
	var army := Orgs.add_org_raw(s, "standing_army", "常备军")
	var pool: Array = s.idle_people()
	Orgs.put_person(s, String(army.get("id", "")), "军事", String(pool[0].get("id", "")))
	var recruit: Dictionary = pool[1]
	recruit["entity_id"] = "123456"
	s.add_stock("iron_sword", 2.0)
	s.gear_quality = {"iron_sword": {"2": 1.0, "3": 1.0}}
	var result: Dictionary = Sim.recruit_soldier(s)
	_runner.assert_true(bool(result.get("ok", false)),
			"征募成功（实得：%s）" % str(result.get("reason", "")))
	_runner.assert_equal(int(recruit.get("weapon_qual", 0)), 2,
			"出库戳品质（低档先出：精良）")
	_runner.assert_approx(s.stock("iron_sword"), 1.0, 0.01, "库存扣 1")
	var dist: Dictionary = GearQ.distribution(s, "iron_sword")
	_runner.assert_approx(float(dist.get(3, 0.0)), 1.0, 0.001, "上乘仍留库")
	_runner.assert_false(dist.has(2), "精良已出库")
