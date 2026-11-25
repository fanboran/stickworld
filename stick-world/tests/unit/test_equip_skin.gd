extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：装备皮肤（护甲/头盔分档外观）。
##
## 覆盖：
##   1. 数据真相源：ItemDef.stats["armor_tier"] 三档（布/皮/锁子）+ 非护甲回退 0
##   2. loadout → 皮肤 spec 映射（armor_* 与 head/chest/legs 两套键、未知 def 回退）
##   3. 部件表：三档显隐数（0/5/11/19）、缩放/颜色随档变化、隐藏件不可见
##   4. 图集规格：全量恒定（图集全场景共享，档位不能改指纹）
##   5. 玩家背包：装备槽 → equip_visual（与减伤/移速同一份数据源）

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const ItemDB := preload("res://modules/items/core/item_db.gd")
const ItemsAPI := preload("res://modules/items/api.gd")
const Armor := preload("res://modules/stick_rig/scripts/stickman_armor.gd")
const EntityLoadout := preload("res://modules/units/scripts/entity/entity_loadout.gd")
const PlayerInventory := preload("res://modules/inventory/scripts/player_inventory.gd")

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("数据: 护甲三档 armor_tier + 非护甲回退", _test_armor_tiers)
	_runner.add_test("映射: loadout → 皮肤 spec（两套键/未知回退）", _test_loadout_spec)
	_runner.add_test("部件: 三档显隐数 0/5/11/19 + 颜色材质", _test_parts_tiers)
	_runner.add_test("图集: 全量规格恒定（档位不改指纹）", _test_atlas_stable)
	_runner.add_test("背包: 装备槽 → equip_visual", _test_inventory_visual)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


## ── 1. 数据真相源 ──
func _test_armor_tiers() -> void:
	_runner.assert_equal(ItemsAPI.armor_visual_tier(&"arm_head_cloth"), 1, "布头巾 = 1")
	_runner.assert_equal(ItemsAPI.armor_visual_tier(&"arm_chest_leather"), 2, "皮甲 = 2")
	_runner.assert_equal(ItemsAPI.armor_visual_tier(&"arm_legs_mail"), 3, "锁子护腿 = 3")
	_runner.assert_equal(ItemsAPI.armor_visual_tier(&"wpn_sword_001"), 0, "非护甲 = 0")
	_runner.assert_equal(ItemsAPI.armor_visual_tier(&"no_such_item"), 0, "未知 def = 0")
	_runner.assert_equal(ItemsAPI.armor_visual_tier(&""), 0, "空 id = 0")


## ── 2. loadout → spec ──
func _test_loadout_spec() -> void:
	var mail: Dictionary = EntityLoadout.skin_from_loadout({
		"armor_head": "arm_head_mail",
		"armor_chest": "arm_chest_mail",
		"armor_legs": "arm_legs_mail",
	})
	_runner.assert_equal(mail["head"], 3, "锁子头罩 → 3")
	_runner.assert_equal(mail["chest"], 3, "锁子甲 → 3")
	_runner.assert_equal(mail["legs"], 3, "锁子护腿 → 3")
	var alt: Dictionary = EntityLoadout.skin_from_loadout({
		"head": "arm_head_leather", "chest": "arm_chest_cloth", "legs": "arm_legs_leather",
	})
	_runner.assert_equal(alt["head"], 2, "head 键也认（皮盔=2）")
	_runner.assert_equal(alt["chest"], 1, "chest 键也认（布衣=1）")
	_runner.assert_equal(alt["legs"], 2, "legs 键也认（皮护胫=2）")
	var bare: Dictionary = EntityLoadout.skin_from_loadout({})
	_runner.assert_equal(bare["head"], 0, "空 loadout 无甲")
	_runner.assert_equal(bare["chest"], 0, "空 loadout 无甲")
	_runner.assert_equal(bare["legs"], 0, "空 loadout 无甲")
	var unknown: Dictionary = EntityLoadout.skin_from_loadout({"armor_head": "dead_beef"})
	_runner.assert_equal(unknown["head"], 0, "未知 def 回退无甲")
	# 显式三 id 接口（玩家背包/工装共用）
	var ids: Dictionary = EntityLoadout.skin_from_armor(
			&"arm_head_cloth", &"arm_chest_mail", &"")
	_runner.assert_equal(ids["head"], 1, "三 id 接口 head=1")
	_runner.assert_equal(ids["chest"], 3, "三 id 接口 chest=3")
	_runner.assert_equal(ids["legs"], 0, "空 legs=0")


## ── 3. 部件显隐/颜色 ──
func _test_parts_tiers() -> void:
	var root := _runner.track_node(Node2D.new()) as Node2D
	var bones: Dictionary = {}
	for bid: int in Armor.BONE_IDS.values():
		var b := Node2D.new()
		b.name = "bone_%d" % bid
		root.add_child(b)
		bones[bid] = b
	var parts: Dictionary = Armor.build(root, bones)
	_runner.assert_equal(parts.size(), Armor.PARTS.size(), "全量部件建出（%d）" % Armor.PARTS.size())
	_runner.assert_equal(_visible_count(parts), 0, "无甲起步全隐藏")
	# 布：头带 + 布衣 + 腰带 + 两腿布带 = 5
	Armor.apply(parts, {"head": 1, "chest": 1, "legs": 1})
	_runner.assert_equal(_visible_count(parts), 5, "布甲可见 5 件")
	# 皮：+皮帽/胸甲/肩甲/护腕×2/裙/护胫×2/护膝×2 = 11
	Armor.apply(parts, {"head": 2, "chest": 2, "legs": 2})
	_runner.assert_equal(_visible_count(parts), 11, "皮甲可见 11 件")
	# 锁子：+盔壳/顶/颊×2/鼻梁/盔脊/裙侧摆×2 = 19
	Armor.apply(parts, {"head": 3, "chest": 3, "legs": 3})
	_runner.assert_equal(_visible_count(parts), 19, "锁子甲可见 19 件")
	# 颜色/材质：锁子胸甲冷钢色 ≠ 皮甲暖褐；颜色取自 PALETTE 真相源
	var plate: Dictionary = parts["sprite_armor_chest_plate"]
	var fill_mail: Color = (plate["fill"] as Line2D).default_color
	_runner.assert_approx(fill_mail.b, Armor.PALETTE[3]["base"].b, 0.001,
			"锁子胸甲取锁子 base 色")
	Armor.apply(parts, {"head": 2, "chest": 2, "legs": 2})
	var fill_leather: Color = (plate["fill"] as Line2D).default_color
	_runner.assert_approx(fill_leather.r, Armor.PALETTE[2]["base"].r, 0.001,
			"皮甲取皮革 base 色")
	_runner.assert_true(fill_mail != fill_leather, "材质档位改变填充色")
	# 头盔壳是 behind 件（垫在头填充之下，只露外圈）
	var hood: Dictionary = parts["sprite_armor_hood"]
	_runner.assert_true((hood["cont"] as Node2D).has_meta("armor_behind"), "盔壳为 behind 件")
	# 全隐藏后再套一次空 spec 幂等
	Armor.apply(parts, Armor.empty_spec())
	_runner.assert_equal(_visible_count(parts), 0, "空 spec 全隐藏")


func _visible_count(parts: Dictionary) -> int:
	var n := 0
	for k in parts:
		if (parts[k]["cont"] as Node2D).visible:
			n += 1
	return n


## ── 4. 图集全量规格恒定 ──
func _test_atlas_stable() -> void:
	var specs: Array = Armor.atlas_specs()
	_runner.assert_equal(specs.size(), Armor.PARTS.size(), "每个部件一条规格")
	var names := {}
	for s: Dictionary in specs:
		var n: String = str(s["name"])
		_runner.assert_false(names.has(n), "规格名唯一: " + n)
		names[n] = true
		if bool(s.get("circle", false)):
			_runner.assert_gt(float(s["r_fill"]), 0.0, n + " 半径>0")
		else:
			_runner.assert_gt(float(s["length"]), 0.0, n + " 长度>0")
			_runner.assert_gt(float(s["w_fill"]), 0.0, n + " 宽度>0")
	# 两次调用逐字相同（char_rig_3d 指纹稳定，不因档位重烘）
	_runner.assert_equal(str(specs), str(Armor.atlas_specs()), "图集规格两次调用一致")


## ── 5. 玩家背包 → spec ──
func _test_inventory_visual() -> void:
	var inv: PlayerInventory = _runner.track_resource(PlayerInventory.new())
	for id: StringName in [&"arm_head_cloth", &"arm_chest_cloth", &"arm_legs_cloth"]:
		inv.add_item(id, 1)
		_runner.assert_true(inv.equip_from_backpack(id), "布甲可装备: " + String(id))
	var cloth: Dictionary = inv.equip_visual()
	_runner.assert_equal(cloth["head"], 1, "布头巾 → 1")
	_runner.assert_equal(cloth["chest"], 1, "布衣 → 1")
	_runner.assert_equal(cloth["legs"], 1, "布腿带 → 1")
	for id: StringName in [&"arm_head_mail", &"arm_chest_mail", &"arm_legs_mail"]:
		inv.add_item(id, 1)
		_runner.assert_true(inv.equip_from_backpack(id), "锁子甲可装备: " + String(id))
	var mail: Dictionary = inv.equip_visual()
	_runner.assert_equal(mail["head"], 3, "锁子头罩 → 3")
	_runner.assert_equal(mail["chest"], 3, "锁子甲 → 3")
	_runner.assert_equal(mail["legs"], 3, "锁子护腿 → 3")
	# 同槽换装：旧甲回背包，不再占外观
	inv.unequip(PlayerInventory.SlotType.CHEST)
	var mixed: Dictionary = inv.equip_visual()
	_runner.assert_equal(mixed["chest"], 0, "卸下胸甲 → 0")
	_runner.assert_equal(mixed["head"], 3, "头甲不受影响")
