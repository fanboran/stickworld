extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：装备皮肤（9 槽 × 4 档外观）与数据接线。
##
## 覆盖：
##   1. 数据真相源：ItemDef.stats 的 armor_tier / armor_kind 与类别槽位（equip_slot）
##   2. 数据齐全：id 命名 arm_<slot>_<material>[_<variant>]、六穿戴槽 × 四材质每格有
##      默认件、chest 四档接经济货物（生产 → 装备 → 外观闭环的入口）
##   3. loadout → 皮肤 spec（两套键 / 七槽 / 形态 / 品质 / 未知回退）
##   4. 部件：槽位各管各的件、全槽同档可见数随档单调不减、同槽形态互斥
##   5. 品质点缀只动 hi 调件
##   6. 几何：肢体挂件沿肢体且落在肢体胶囊内（钉死靴筒横置 / 护腕错向）
##   7. 几何：护肩整圆在头圆之外（钉死下巴上的圆点）；锁子/板档头盔盖头过半
##      （钉死在脸上贴条读成五官）
##   8. 图集规格全量恒定（档位不改指纹）
##   9. 玩家背包：装备槽 → equip_visual（七护甲槽 + 备选形态）
##  10. 契约：ItemsAPI.ARMOR_SLOTS 与 Armor.SLOTS 同词同序
##  11. 数值：loadout 护甲逐槽聚合减伤/移速（纯外观件不进减伤）
##  12. 契约：材质词表只有 布/皮/锁子/板 四档（UI 取词与皮肤档位同源）；
##      品质点缀色与 UI 品质色同值（两处各自持副本，防漂移）

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const ItemDB := preload("res://modules/items/core/item_db.gd")
const ItemsAPI := preload("res://modules/items/api.gd")
const Armor := preload("res://modules/stick_rig/scripts/stickman_armor.gd")
const Skel := preload("res://modules/stick_rig/scripts/stickman_skeleton.gd")
const EntityLoadout := preload("res://modules/units/scripts/entity/entity_loadout.gd")
const PlayerInventory := preload("res://modules/inventory/scripts/player_inventory.gd")
const ScriptItemQuality := preload("res://modules/items/core/item_quality.gd")
const Tokens := preload("res://modules/ui_global/scripts/theme/stick_tokens.gd")

## 材质词 → 外观档（id 命名词表 = 契约《装备材质与生产链》四档材质，无第五种）
const MATERIAL_TIER := {"cloth": 1, "leather": 2, "mail": 3, "plate": 4}
## 变体后缀 → armor_kind
const VARIANT_KIND := {"hood": 1, "cape": 1, "robe": 1, "quiver": 1}
## 肢体骨 → 该骨自带肢体段的末端子骨（SKELETON_DATA：段 = 本骨原点 → 子骨偏移）
const LIMB_CHILD := {
	"shin_outer": 4, "shin_inner": 12, "forearm_outer": 2, "forearm_inner": 15,
	"foot_outer": 5, "foot_inner": 13,
}
## 槽 × 材质矩阵要求每格有默认件的槽：穿戴护甲六槽。背槽是携带件（背包/箭袋），
## 只要求有件可穿、材质取自四种之一——不为凑矩阵自造「锁子背包」。
const MATRIX_SLOTS: Array[String] = ["head", "shoulder", "chest", "hands", "legs", "feet"]
## 锁子/板档头盔至少盖住头圆的比例
const HELM_COVER_MIN := 0.5
## 头圆半径（rig px；= max(SKELETON_DATA[10].length, 厚度×2)/2）
const HEAD_R := 23.0

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("数据: armor_tier / armor_kind / 类别槽位", _test_armor_data)
	_runner.add_test("数据: id 命名 + 槽×材质矩阵齐全 + chest 接产线", _test_armor_catalog)
	_runner.add_test("映射: loadout → 皮肤 spec（两套键/七槽/形态/品质/回退）", _test_loadout_spec)
	_runner.add_test("部件: 槽位各管各的件 + 档位单调 + 形态互斥", _test_parts_slots)
	_runner.add_test("部件: 品质点缀只动 hi 调件", _test_quality_tint)
	_runner.add_test("几何: 肢体挂件沿肢体且落在肢体胶囊内", _test_limb_alignment)
	_runner.add_test("几何: 护肩不进头圆 + 重/板头盔盖头", _test_head_geometry)
	_runner.add_test("图集: 全量规格恒定（档位不改指纹）", _test_atlas_stable)
	_runner.add_test("背包: 装备槽 → equip_visual", _test_inventory_visual)
	_runner.add_test("契约: ItemsAPI.ARMOR_SLOTS 与 Armor.SLOTS 同词同序", _test_slot_contract)
	_runner.add_test("数值: loadout 护甲逐槽聚合减伤/移速（纯外观件不进减伤）", _test_loadout_stats)
	_runner.add_test("契约: 材质词表四档 + 品质点缀色与 UI 同值", _test_material_vocab)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


## ── 1. 数据真相源 ──
func _test_armor_data() -> void:
	_runner.assert_equal(ItemsAPI.armor_visual_tier(&"arm_head_cloth"), 1, "布头巾 = 1")
	_runner.assert_equal(ItemsAPI.armor_visual_tier(&"arm_chest_leather"), 2, "皮甲 = 2")
	_runner.assert_equal(ItemsAPI.armor_visual_tier(&"arm_legs_mail"), 3, "锁子护腿 = 3")
	_runner.assert_equal(ItemsAPI.armor_visual_tier(&"arm_chest_plate"), 4, "板甲 = 4")
	_runner.assert_equal(ItemsAPI.armor_visual_tier(&"wpn_sword_001"), 0, "非护甲 = 0")
	_runner.assert_equal(ItemsAPI.armor_visual_tier(&"no_such_item"), 0, "未知 def = 0")
	_runner.assert_equal(ItemsAPI.armor_visual_tier(&""), 0, "空 id = 0")
	# 形态：同槽的另一种件
	_runner.assert_equal(ItemsAPI.armor_visual_kind(&"arm_head_cloth"), 0, "布头巾 = 默认件")
	_runner.assert_equal(ItemsAPI.armor_visual_kind(&"arm_head_cloth_hood"), 1, "兜帽 = 备选件")
	_runner.assert_equal(ItemsAPI.armor_visual_kind(&"arm_shoulder_cloth_cape"), 1, "披风 = 备选件")
	_runner.assert_equal(ItemsAPI.armor_visual_kind(&"no_such_item"), 0, "未知 def 形态 = 0")
	# 类别 → 槽位名单一出处；既有类别序号不移位（存档按整数比较）
	_runner.assert_equal(int(ItemDef.Category.WEAPON), 0, "WEAPON 序号不动")
	_runner.assert_equal(int(ItemDef.Category.AMMO), 7, "AMMO 序号不动（新类别追加在其后）")
	_runner.assert_equal(ItemDB.get_def(&"arm_shoulder_mail").equip_slot(), &"shoulder", "护肩 → shoulder")
	_runner.assert_equal(ItemDB.get_def(&"arm_back_leather_quiver").equip_slot(), &"back", "箭袋 → back")
	_runner.assert_equal(ItemDB.get_def(&"arm_feet_plate").equip_slot(), &"feet", "板甲靴 → feet")
	_runner.assert_equal(ItemDB.get_def(&"mat_stone").equip_slot(), &"", "材料无槽位")
	for id: StringName in [&"arm_hands_cloth", &"arm_back_cloth", &"arm_head_cloth_hood"]:
		var def: ItemDef = ItemDB.get_def(id)
		_runner.assert_true(def != null and def.is_equipment(), "%s 是装备" % id)
		_runner.assert_true(def != null and def.max_stack == 1, "%s 不可堆叠" % id)


## ── 2. 数据齐全 ──
func _test_armor_catalog() -> void:
	var re := RegEx.new()
	re.compile("^arm_(head|shoulder|chest|hands|legs|feet|back)_(cloth|leather|mail|plate)(?:_(hood|cape|robe|quiver))?$")
	var armor_count := 0
	for id: StringName in ItemDB.all_ids():
		if ItemsAPI.armor_visual_tier(id) <= 0:
			continue
		armor_count += 1
		var m: RegExMatch = re.search(String(id))
		_runner.assert_true(m != null, "id 符合 arm_<slot>_<material>[_<variant>]: %s" % id)
		if m == null:
			continue
		# def 落在 id 写的槽上；材质词与外观档一致（词表只有四种）
		_runner.assert_equal(ItemDB.get_def(id).equip_slot(), StringName(m.get_string(1)),
				"%s 的槽位 = id 槽词" % id)
		_runner.assert_equal(ItemsAPI.armor_visual_tier(id), int(MATERIAL_TIER[m.get_string(2)]),
				"%s 的材质词 = 外观档" % id)
		var variant: String = m.get_string(3)
		var want_kind: int = int(VARIANT_KIND[variant]) if not variant.is_empty() else 0
		_runner.assert_equal(ItemsAPI.armor_visual_kind(id), want_kind, "%s 的变体 = 形态" % id)
	_runner.assert_gt(float(armor_count), 0.0, "注册表里有护甲")
	# 穿戴槽 × 材质矩阵：每格至少一件默认件（每个护甲槽四档都穿得出来）
	for slot: String in MATRIX_SLOTS:
		for material: String in MATERIAL_TIER:
			var found := false
			for id: StringName in ItemDB.all_ids():
				var def: ItemDef = ItemDB.get_def(id)
				if def.equip_slot() == StringName(slot) and def.is_equipment() \
						and ItemsAPI.armor_visual_tier(id) == int(MATERIAL_TIER[material]) \
						and ItemsAPI.armor_visual_kind(id) == 0:
					found = true
			_runner.assert_true(found, "%s × %s 有默认件" % [slot, material])
	# chest 四档是经济产线出品（生产 → 装备 → 外观闭环）
	for pair: Array in [["cloth_robe", &"arm_chest_cloth"], ["leather_vest", &"arm_chest_leather"],
			["chain_mail", &"arm_chest_mail"], ["plate_armor", &"arm_chest_plate"]]:
		_runner.assert_equal(ItemsAPI.item_id_for_goods(pair[0]), pair[1],
				"货物 %s → %s" % [pair[0], pair[1]])


## ── 3. loadout → spec ──
func _test_loadout_spec() -> void:
	var full: Dictionary = EntityLoadout.skin_from_loadout({
		"armor_head": "arm_head_mail", "armor_chest": "arm_chest_plate",
		"armor_legs": "arm_legs_cloth", "armor_shoulder": "arm_shoulder_leather",
		"armor_hands": "arm_hands_mail", "armor_feet": "arm_feet_plate",
		"armor_back": "arm_back_leather_quiver", "armor_chest_qual": 3,
	})
	_runner.assert_equal(full.get("head", -1), 3, "锁子头罩 → 3")
	_runner.assert_equal(full.get("chest", -1), 4, "板甲 → 4")
	_runner.assert_equal(full.get("legs", -1), 1, "布腿带 → 1")
	_runner.assert_equal(full.get("shoulder", -1), 2, "皮护肩 → 2")
	_runner.assert_equal(full.get("hands", -1), 3, "锁子护腕 → 3")
	_runner.assert_equal(full.get("feet", -1), 4, "板甲靴 → 4")
	_runner.assert_equal(full.get("back", -1), 2, "箭袋 → 2（皮）")
	_runner.assert_equal(full.get("back_kind", -1), 1, "箭袋 = 背槽备选形态")
	_runner.assert_equal(full.get("chest_qual", -1), 3, "上乘板甲 → 品质点缀 3")
	# 裸槽名那套键也认（PlayerInventory 风格）
	var alt: Dictionary = EntityLoadout.skin_from_loadout({
		"head": "arm_head_leather", "chest": "arm_chest_cloth", "legs": "arm_legs_leather",
		"feet": "arm_feet_mail",
	})
	_runner.assert_equal(alt.get("head", -1), 2, "head 键也认（皮盔=2）")
	_runner.assert_equal(alt.get("chest", -1), 1, "chest 键也认（布衣=1）")
	_runner.assert_equal(alt.get("legs", -1), 2, "legs 键也认（皮护胫=2）")
	_runner.assert_equal(alt.get("feet", -1), 3, "feet 键也认（锁子靴=3）")
	# 空记录 / 未知 def / 非护甲件：不写外观键（视觉层归一化成 0）
	_runner.assert_true(EntityLoadout.skin_from_loadout({}).is_empty(), "空 loadout 无外观键")
	_runner.assert_true(EntityLoadout.skin_from_loadout({"armor_head": "dead_beef"}).is_empty(),
			"未知 def 不写键")
	_runner.assert_true(EntityLoadout.skin_from_loadout({"armor_head": "wpn_sword_001"}).is_empty(),
			"非护甲件不写键")
	# 备选件与品质
	var hood: Dictionary = EntityLoadout.skin_from_loadout(
			{"armor_head": "arm_head_cloth_hood", "armor_head_qual": 2})
	_runner.assert_equal(hood.get("head_kind", -1), 1, "兜帽 → head_kind=1")
	_runner.assert_equal(hood.get("head_qual", -1), 2, "精良 → head_qual=2")
	_runner.assert_true(EntityLoadout.skin_from_loadout(
			{"armor_head": "arm_head_cloth"}).has("head_qual") == false, "普通不写品质键")
	var cape: Dictionary = EntityLoadout.skin_from_loadout({"armor_shoulder": "arm_shoulder_cloth_cape"})
	_runner.assert_equal(cape.get("shoulder_kind", -1), 1, "披风 → shoulder_kind=1")
	# 三个 id 的便捷入口（工装/测试按槽喂；顺序 头/胸/腿）
	var ids: Dictionary = EntityLoadout.skin_from_armor(
			&"arm_head_cloth", &"arm_chest_mail", &"")
	_runner.assert_equal(ids.get("head", -1), 1, "三 id 接口 head=1")
	_runner.assert_equal(ids.get("chest", -1), 3, "三 id 接口 chest=3")
	_runner.assert_true(not ids.has("legs"), "三 id 接口空腿不写键")
	# 原始 spec 经视觉层归一化后：缺键 = 0，七槽齐全
	var norm: Dictionary = Armor.normalize_spec(ids)
	_runner.assert_equal(norm["legs"], 0, "归一化后缺键 legs=0")
	_runner.assert_equal(norm.size(), Armor.SLOTS.size() * 2 + Armor.KIND_SLOTS.size() + 2,
			"归一化键数 = 七槽档 + 七槽品质 + 四形态槽 + 盾/武器")


## ── 4. 部件：槽位/档位/形态 ──
func _test_parts_slots() -> void:
	var parts: Dictionary = _build_parts()
	_runner.assert_equal(parts.size(), Armor.PARTS.size(), "全量部件建出（%d）" % Armor.PARTS.size())
	_runner.assert_equal(_visible(parts).size(), 0, "无甲起步全隐藏")
	# 单槽点亮：只出该槽的件，且每个 槽 × 档 都有件
	for slot: String in Armor.SLOTS:
		for tier in range(1, Armor.TIER_MAX + 1):
			Armor.apply(parts, {slot: tier})
			var vis: Array = _visible(parts)
			_runner.assert_gt(float(vis.size()), 0.0, "%s 档 %d 有可见件" % [slot, tier])
			for name: String in vis:
				_runner.assert_equal(str(parts[name]["desc"]["slot"]), slot,
						"%s 档 %d 只出本槽的件（%s）" % [slot, tier, name])
	# 全槽同档：可见数随档单调不减（越重覆盖越多），布档 > 0
	var prev := 0
	for tier in range(1, Armor.TIER_MAX + 1):
		Armor.apply(parts, _all_slots(tier))
		var n: int = _visible(parts).size()
		_runner.assert_gt(float(n), (float(prev) if tier > 1 else 0.0),
				"全槽档 %d 可见 %d 件（不少于前一档 %d）" % [tier, n, prev])
		prev = n
	# 同槽形态互斥：备选件与默认件各出一套、两套不同
	for slot: String in Armor.KIND_SLOTS:
		Armor.apply(parts, {slot: 2, slot + "_kind": 0})
		var base_set: Array = _visible(parts)
		Armor.apply(parts, {slot: 2, slot + "_kind": 1})
		var alt_set: Array = _visible(parts)
		_runner.assert_gt(float(alt_set.size()), 0.0, "%s 备选形态有件" % slot)
		_runner.assert_true(str(base_set) != str(alt_set), "%s 两种形态的件不同" % slot)
	# 材质取色：锁子胸甲冷钢 ≠ 皮甲暖褐（PALETTE 真相源）
	var plate: Dictionary = parts["sprite_armor_chest_plate"]
	Armor.apply(parts, {"chest": 3})
	var fill_mail: Color = (plate["fill"] as Line2D).default_color
	_runner.assert_approx(fill_mail.b, Armor.PALETTE[3]["base"].b, 0.001, "锁子胸甲取锁子 base 色")
	Armor.apply(parts, {"chest": 2})
	var fill_leather: Color = (plate["fill"] as Line2D).default_color
	_runner.assert_approx(fill_leather.r, Armor.PALETTE[2]["base"].r, 0.001, "皮甲取皮革 base 色")
	_runner.assert_true(fill_mail != fill_leather, "材质档位改变填充色")
	# 空 spec 回到全隐藏（幂等）
	Armor.apply(parts, Armor.empty_spec())
	_runner.assert_equal(_visible(parts).size(), 0, "空 spec 全隐藏")


## ── 5. 品质点缀 ──
func _test_quality_tint() -> void:
	var parts: Dictionary = _build_parts()
	var hi: Dictionary = parts["sprite_armor_chest_hi"]
	var body: Dictionary = parts["sprite_armor_chest_plate"]
	Armor.apply(parts, {"chest": 3})
	var hi_plain: Color = (hi["fill"] as Line2D).default_color
	Armor.apply(parts, {"chest": 3, "chest_qual": 2})
	var hi_fine: Color = (hi["fill"] as Line2D).default_color
	var want_fine: Color = (Armor.PALETTE[3]["hi"] as Color).lerp(
			Armor.QUALITY_ACCENT[2], Armor.QUALITY_TINT_BLEND)
	_runner.assert_true(hi_fine.is_equal_approx(want_fine), "精良：高光件向品质蓝靠拢")
	_runner.assert_true(hi_plain.is_equal_approx(Armor.PALETTE[3]["hi"]), "普通：高光件取调色板 hi")
	_runner.assert_true((body["fill"] as Line2D).default_color.is_equal_approx(Armor.PALETTE[3]["base"]),
			"品质不改 base 调件")
	Armor.apply(parts, {"chest": 3, "chest_qual": 3})
	var hi_master: Color = (hi["fill"] as Line2D).default_color
	_runner.assert_true(hi_master.is_equal_approx((Armor.PALETTE[3]["hi"] as Color).lerp(
			Armor.QUALITY_ACCENT[3], Armor.QUALITY_TINT_BLEND)), "上乘：向品质金靠拢")


## ── 6. 肢体挂件贴肢体 ──
## rest 下骨的局部轴与 rig 轴同向，所以沿肢体的件 rot 必须等于肢体方向角、
## 位置必须落在肢体胶囊内——偏离就是「靴筒横着长 / 护腕浮在手臂外」。
func _test_limb_alignment() -> void:
	var half: float = float(Skel.SKELETON_DATA[3]["thickness"]) / 2.0
	var checked := 0
	for desc: Dictionary in Armor.PARTS:
		var bone: String = str(desc["bone"])
		var pos: Vector2 = desc["pos"]
		if LIMB_CHILD.has(bone):
			var dir := Vector2(Skel.SKELETON_DATA[LIMB_CHILD[bone]]["x"], Skel.SKELETON_DATA[LIMB_CHILD[bone]]["y"])
			var along: float = pos.dot(dir) / dir.length()
			var across: float = absf(pos.cross(dir)) / dir.length()
			var label := "%s@%s" % [desc["name"], bone]
			_runner.assert_true(along >= -half and along <= dir.length() + half,
					"%s 落在肢体长度内（沿肢体 %.1f）" % [label, along])
			_runner.assert_true(across <= half, "%s 落在肢体宽度内（离骨线 %.1f）" % [label, across])
			if str(desc["shape"]) == "line":
				var off: float = absf(fposmod(float(desc["rot"]) - dir.angle() + PI / 2.0, PI) - PI / 2.0)
				_runner.assert_true(off < 0.03, "%s 沿肢体方向（偏 %.3f rad）" % [label, off])
			checked += 1
		elif bone == "hand_outer" or bone == "hand_inner":
			# 护手圆：整圆落在腕关节圆头（半径 = 肢体半宽）内
			var reach: float = pos.length() + float(desc["r"]) * _max_scale(desc)
			_runner.assert_true(reach <= half, "%s 落在腕圆头内（伸出 %.1f）" % [desc["name"], reach])
			checked += 1
	_runner.assert_gt(float(checked), 10.0, "确有肢体挂件受检（%d）" % checked)


## ── 7. 头部与护肩几何 ──
func _test_head_geometry() -> void:
	# 护肩：最重档整圆在头圆之外（肩关节在头圆内，挂错骨/挂高就是下巴上的圆点）
	# 头圆半径 = max(length, 厚度×2)/2（_build_limb 的 CIRCLE 口径）= 23
	var head_r: float = maxf(float(Skel.SKELETON_DATA[10]["length"]),
			float(Skel.SKELETON_DATA[10]["thickness"]) * 2.0) / 2.0
	var head_c: Vector2 = _rest_pos(10) + Vector2(0.0, -Skel.HEAD_ORBIT)
	for desc: Dictionary in Armor.PARTS:
		if str(desc["name"]) != "sprite_armor_pauldron":
			continue
		var center: Vector2 = _rest_pos(int(Armor.BONE_IDS[str(desc["bone"])])) + (desc["pos"] as Vector2)
		var reach: float = float(desc["r"]) * _max_scale(desc)
		_runner.assert_true(center.distance_to(head_c) >= reach + head_r,
				"护肩最重档（半径 %.1f）不进头圆（圆心距 %.1f）" % [reach, center.distance_to(head_c)])
	# 头盔：锁子/板档盖住头圆过半（盖头 = 头盔；在深色头圆上贴条会读成一张脸）
	var parts: Dictionary = _build_parts()
	for tier in [3, 4]:
		var cover: float = _head_coverage(parts, tier)
		_runner.assert_true(cover >= HELM_COVER_MIN, "头档 %d 盖住头圆 %.0f%%" % [tier, cover * 100.0])
	# 布/皮档是头带/皮帽，不要求盖头，但件要戴在头上（每件的圆心落在头圆内）
	for tier in [1, 2]:
		Armor.apply(parts, {"head": tier})
		for name: String in _visible(parts):
			var center: Vector2 = (parts[name]["cont"] as Node2D).position
			_runner.assert_true(center.distance_to(Vector2(0.0, -Skel.HEAD_ORBIT)) <= head_r,
					"头档 %d 的 %s 戴在头圆内" % [tier, name])


## ── 8. 图集全量规格恒定 ──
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


## ── 9. 玩家背包 → spec ──
func _test_inventory_visual() -> void:
	var inv: PlayerInventory = _runner.track_resource(PlayerInventory.new())
	for id: StringName in [&"arm_head_cloth", &"arm_chest_cloth", &"arm_legs_cloth"]:
		inv.add_item(id, 1)
		_runner.assert_true(inv.equip_from_backpack(id), "布甲可装备: " + String(id))
	var cloth: Dictionary = inv.equip_visual()
	_runner.assert_equal(cloth.get("head", -1), 1, "布头巾 → 1")
	_runner.assert_equal(cloth.get("chest", -1), 1, "布衣 → 1")
	_runner.assert_equal(cloth.get("legs", -1), 1, "布腿带 → 1")
	for id: StringName in [&"arm_head_mail", &"arm_chest_mail", &"arm_legs_mail"]:
		inv.add_item(id, 1)
		_runner.assert_true(inv.equip_from_backpack(id), "锁子甲可装备: " + String(id))
	var mail: Dictionary = inv.equip_visual()
	_runner.assert_equal(mail.get("head", -1), 3, "锁子头罩 → 3")
	_runner.assert_equal(mail.get("chest", -1), 3, "锁子甲 → 3")
	_runner.assert_equal(mail.get("legs", -1), 3, "锁子护腿 → 3")
	# 同槽换装：旧甲回背包，不再占外观
	inv.unequip(PlayerInventory.SlotType.CHEST)
	var mixed: Dictionary = inv.equip_visual()
	# 原始 spec 缺键 = 无外观（视觉层入口归一化成 0）
	_runner.assert_true(not mixed.has("chest"), "卸下胸甲 → 不再写 chest 外观键")
	_runner.assert_equal(Armor.normalize_spec(mixed)["chest"], 0, "卸下胸甲 → 归一化 chest=0")
	_runner.assert_equal(mixed.get("head", -1), 3, "头甲不受影响")
	# 部位化四槽：肩/手/脚/背各穿一件 → 各槽外观键；箭袋/披风带形态键
	for id: StringName in [&"arm_shoulder_leather", &"arm_feet_mail", &"arm_back_leather_quiver",
			&"arm_shoulder_cloth_cape"]:
		inv.add_item(id, 1)
	_runner.assert_true(inv.equip_from_backpack(&"arm_shoulder_leather"), "皮护肩可装备")
	_runner.assert_true(inv.equip_from_backpack(&"arm_feet_mail"), "锁子靴可装备")
	_runner.assert_true(inv.equip_from_backpack(&"arm_back_leather_quiver"), "箭袋可装备")
	var seven: Dictionary = inv.equip_visual()
	_runner.assert_equal(seven.get("shoulder", -1), 2, "皮护肩 → shoulder=2")
	_runner.assert_equal(seven.get("feet", -1), 3, "锁子靴 → feet=3")
	_runner.assert_equal(seven.get("back", -1), 2, "箭袋 → back=2（皮）")
	_runner.assert_equal(seven.get("back_kind", -1), 1, "箭袋 = back 槽备选形态")
	# 同槽换备选件：披风顶掉皮护肩（旧件回包），形态键跟着换
	_runner.assert_true(inv.equip_from_backpack(&"arm_shoulder_cloth_cape"), "披风顶掉护肩")
	_runner.assert_equal(inv.count_of(&"arm_shoulder_leather"), 1, "被顶下的皮护肩回背包")
	var cape: Dictionary = inv.equip_visual()
	_runner.assert_equal(cape.get("shoulder", -1), 1, "布披风 → shoulder=1")
	_runner.assert_equal(cape.get("shoulder_kind", -1), 1, "披风 = shoulder 槽备选形态")


## ── 10. 槽位契约 ──
func _test_slot_contract() -> void:
	_runner.assert_equal(ItemsAPI.ARMOR_SLOTS.size(), Armor.SLOTS.size(), "槽数相等")
	for i in Armor.SLOTS.size():
		_runner.assert_equal(ItemsAPI.ARMOR_SLOTS[i], Armor.SLOTS[i],
				"第 %d 槽同词（%s）" % [i, Armor.SLOTS[i]])


## ── 11. loadout 数值聚合 ──
func _test_loadout_stats() -> void:
	var e := FakeEntity.new()
	EntityLoadout.apply_to_entity(e, {
		"armor_chest": "arm_chest_mail", "armor_chest_qual": 2,
		"armor_feet": "arm_feet_leather", "armor_shoulder": "arm_shoulder_plate",
		"armor_back": "arm_back_leather", "armor_back_qual": 3,
	})
	# 锁子甲 0.18 + 精良 0.01 + 皮靴 0.01 + 板甲护肩 0.04；背包（减伤 0）上乘也不加
	_runner.assert_approx(e.armor_damage_reduction, 0.18 + 0.01 + 0.01 + 0.04, 0.0001,
			"减伤 = 各槽逐件（材料基础 + 品质加值），纯外观件不计")
	_runner.assert_approx(e.armor_speed_factor, 0.94 * 1.0 * 0.97, 0.0001,
			"移速 = 各槽 speed_penalty 连乘")
	# 旧档：只有三槽的记录照常生效
	var old := FakeEntity.new()
	EntityLoadout.apply_to_entity(old, {"armor_head": "arm_head_cloth", "armor_legs": "arm_legs_mail"})
	_runner.assert_approx(old.armor_damage_reduction, 0.04 + 0.14, 0.0001, "三槽旧档减伤")
	_runner.assert_approx(old.armor_speed_factor, 1.0 * 0.96, 0.0001, "三槽旧档移速")


## ── 12. 材质词表与品质色 ──
func _test_material_vocab() -> void:
	# UI 取词的四档 = 契约 §一 的 布/皮/锁子/板，无第五种
	_runner.assert_equal(ItemsAPI.ARMOR_TIER_NAMES.size(), ItemsAPI.ARMOR_TIER_PLATE + 1,
			"材质词数 = 档位上限 + 1（无 + 四档）")
	_runner.assert_equal(ItemsAPI.ARMOR_TIER_NAMES[ItemsAPI.ARMOR_TIER_NONE], "", "无护甲档不取名")
	var expect: Array[String] = ["布", "皮", "锁子", "板"]
	for tier in range(1, ItemsAPI.ARMOR_TIER_PLATE + 1):
		_runner.assert_equal(ItemsAPI.armor_tier_name(tier), expect[tier - 1],
				"档 %d 的材质词 = %s" % [tier, expect[tier - 1]])
	_runner.assert_equal(ItemsAPI.armor_tier_name(99), "板", "越界夹到板")
	_runner.assert_equal(ItemsAPI.armor_tier_name(-3), "", "负值夹到无")
	_runner.assert_equal(Armor.PALETTE.size(), ItemsAPI.ARMOR_TIER_NAMES.size() - 1,
			"皮肤调色板档数 = 材质词数（一档一色，不多不少）")
	# 品质点缀色 = UI 品质色（视觉层 L1 不依赖 ui_global，各持同值副本，这里钉死）
	for qual in [ScriptItemQuality.FINE, ScriptItemQuality.MASTER]:
		_runner.assert_true((Armor.QUALITY_ACCENT[qual] as Color).is_equal_approx(
				Tokens.QUALITY_COLORS[qual - 1]), "品质 %d 点缀色 = UI 品质色" % qual)


# ─────────────────────────────── 内部 ────────────────────────────────

## 只带装备数值字段的假实体（apply_to_entity 鸭子读取）
class FakeEntity:
	var weapon_mount = null
	var armor_damage_reduction := 0.0
	var armor_speed_factor := 1.0
	var _loadout := {}

	func set_equip_skin(_spec: Dictionary) -> void:
		pass


## 假骨架 + 全量护甲部件（节点交 runner 追踪，进程退出不泄漏）
func _build_parts() -> Dictionary:
	var root := _runner.track_node(Node2D.new()) as Node2D
	var bones: Dictionary = {}
	for bid: int in Armor.BONE_IDS.values():
		var b := Node2D.new()
		b.name = "bone_%d" % bid
		root.add_child(b)
		bones[bid] = b
	return Armor.build(root, bones)


func _all_slots(tier: int) -> Dictionary:
	var spec := {}
	for slot: String in Armor.SLOTS:
		spec[slot] = tier
	return spec


## 可见部件名（部件表序）
func _visible(parts: Dictionary) -> Array:
	var out: Array = []
	for desc: Dictionary in Armor.PARTS:
		var name: String = str(desc["name"])
		if (parts[name]["cont"] as Node2D).visible:
			out.append(name)
	return out


## 部件各档缩放的最大值
func _max_scale(desc: Dictionary) -> float:
	var m := 1.0
	for v: Variant in (desc.get("scales", {}) as Dictionary).values():
		m = maxf(m, float(v))
	return m


## rest 下骨原点的 rig 空间位置（rest 旋转全 0：沿父链累加偏移）
func _rest_pos(bone_id: int) -> Vector2:
	var p := Vector2.ZERO
	var id := bone_id
	while id >= 0:
		var d: Dictionary = Skel.SKELETON_DATA[id]
		p += Vector2(d["x"], d["y"])
		id = int(d["parent"])
	return p


## 头圆被头槽可见件盖住的比例（头骨局部坐标网格采样）
func _head_coverage(parts: Dictionary, tier: int) -> float:
	Armor.apply(parts, {"head": tier})
	var inside := 0
	var covered := 0
	for iy in range(-11, 12):
		for ix in range(-11, 12):
			var p := Vector2(float(ix) * 2.0, float(iy) * 2.0 - Skel.HEAD_ORBIT)
			if p.distance_to(Vector2(0.0, -Skel.HEAD_ORBIT)) > HEAD_R:
				continue
			inside += 1
			if _covered(parts, "head", p):
				covered += 1
	return float(covered) / float(maxi(inside, 1))


## 点是否落在该槽某可见件内（圆 / 圆头胶囊；含当前缩放与旋转）
func _covered(parts: Dictionary, slot: String, p: Vector2) -> bool:
	for name: String in parts:
		var rec: Dictionary = parts[name]
		var desc: Dictionary = rec["desc"]
		if str(desc["slot"]) != slot:
			continue
		var cont: Node2D = rec["cont"]
		if not cont.visible:
			continue
		var q: Vector2 = cont.transform.affine_inverse() * p
		if str(desc["shape"]) == "circle":
			if q.length() <= float(desc["r"]):
				return true
		else:
			var half := float(desc["len"]) / 2.0
			var nearest := Vector2(clampf(q.x, -half, half), 0.0)
			if q.distance_to(nearest) <= float(desc["w"]) / 2.0:
				return true
	return false
