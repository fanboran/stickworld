class_name ItemPresenter
extends RefCounted
## 物品 → 界面文案与排序（纯函数、无节点）：背包列表 / 容器窗口 / 详情对比卡
## 共用同一份措辞与列内容，可 headless 单测。
##
## 只读数据、不改状态：属性对比走 PlayerInventory.equip_stats(override) 的假设
## 演算（「如果这槽换成它会怎样」），与战斗落地同一份算法。
## 措辞口径：通用描述性称谓；材质词取 items 域的 ARMOR_TIER_NAMES（布/皮/锁子/板）。

## 列表分组（仅 UI 展示顺序）。ItemDef.Category 的枚举序是存档/排序口径，
## 不为好看去改——护甲的七个部位在枚举里分居两段，这里按穿戴顺序归成一组。
const GROUPS: Array = [
	{"name": "武器", "cats": [ItemDef.Category.WEAPON]},
	{"name": "盾", "cats": [ItemDef.Category.SHIELD]},
	{"name": "护甲", "cats": [ItemDef.Category.ARMOR_HEAD, ItemDef.Category.ARMOR_SHOULDER,
		ItemDef.Category.ARMOR_CHEST, ItemDef.Category.ARMOR_HANDS, ItemDef.Category.ARMOR_LEGS,
		ItemDef.Category.ARMOR_FEET, ItemDef.Category.BACK]},
	{"name": "消耗品", "cats": [ItemDef.Category.CONSUMABLE]},
	{"name": "材料", "cats": [ItemDef.Category.MATERIAL]},
	{"name": "弹药", "cats": [ItemDef.Category.AMMO]},
]

## 槽位中文名（背包屏装备格标注 / 列表部位列；顺序 = 头到脚，主副手在后）
const SLOT_NAMES: Dictionary = {
	PlayerInventory.SlotType.HEAD: "头",
	PlayerInventory.SlotType.SHOULDER: "肩",
	PlayerInventory.SlotType.CHEST: "胸",
	PlayerInventory.SlotType.HANDS: "手",
	PlayerInventory.SlotType.LEGS: "腿",
	PlayerInventory.SlotType.FEET: "脚",
	PlayerInventory.SlotType.BACK: "背",
	PlayerInventory.SlotType.MAIN_HAND: "主手",
	PlayerInventory.SlotType.OFF_HAND: "副手",
}


## 装备槽中文名（未知槽返回空串）
static func slot_label(slot: int) -> String:
	return String(SLOT_NAMES.get(slot, ""))


## 物品进哪个装备槽（PlayerInventory.SlotType；不可装备 = -1）
static func slot_of(def: ItemDef) -> int:
	if def == null or not def.is_equipment():
		return -1
	return PlayerInventory.SLOT_KEYS.find(String(def.equip_slot()))


## 物品的材质词（布/皮/锁子/板；非护甲返回空串）
static func material_name(def: ItemDef) -> String:
	if def == null:
		return ""
	return ItemsAPI.armor_tier_name(ItemsAPI.armor_visual_tier(def.id))


## 物品的材质取色（与火柴人皮肤调色板同源；非护甲返回透明 = 不画）
static func material_color(def: ItemDef) -> Color:
	var tier: int = ItemsAPI.armor_visual_tier(def.id) if def != null else ItemsAPI.ARMOR_TIER_NONE
	if tier <= ItemsAPI.ARMOR_TIER_NONE:
		return Color.TRANSPARENT
	return ItemSlotWidget.material_ink(def)


## 品质标签的纸签底色，按内容色板取名（索引 = 品质档 − 1）。品质是内容色：只染标签底，
## 不染字、不进按钮与选中态（设计语言 §2.6「内容色 ≠ 操作色」）。三档沿既有品质色的
## 色相家族在内容色板里取近邻——普通 土石灰 / 精良 天蓝 / 上乘 麦金——上乘不走警告金：
## 饱和金底在黑玻璃上读作琥珀，会和选中行、主行动钮抢「该点哪」。
const QUALITY_TAG_NAMES: Array[StringName] = [&"stone", &"sky_blue", &"wheat"]


## 品质标签底色（越界夹到三档内）
static func quality_tag_color(qual: int) -> Color:
	return StickTokens.content_color(QUALITY_TAG_NAMES[ItemQuality.normalize(qual) - ItemQuality.MIN])


## 列表排序（分组 → 部位序 → 材质档 → 名称 → 品质）。entries = ItemContainer.entries()。
static func sort_entries(entries: Array) -> Array:
	var out: Array = entries.duplicate()
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _cmp(a, b) < 0)
	return out


static func _cmp(a: Dictionary, b: Dictionary) -> int:
	var ka: Array = _sort_key(a)
	var kb: Array = _sort_key(b)
	for i in ka.size():
		if ka[i] < kb[i]:
			return -1
		if ka[i] > kb[i]:
			return 1
	return 0


static func _sort_key(e: Dictionary) -> Array:
	var def: ItemDef = e["def"]
	return [group_index(def.category), slot_order(slot_of(def)),
			ItemsAPI.armor_visual_tier(def.id), def.display_name, int(e.get("qual", 1))]


## 分组下标（未登记类别归最后一组）
static func group_index(category: int) -> int:
	for i in GROUPS.size():
		if (GROUPS[i]["cats"] as Array).has(category):
			return i
	return GROUPS.size()


static func group_name(category: int) -> String:
	for g: Dictionary in GROUPS:
		if (g["cats"] as Array).has(category):
			return String(g["name"])
	return "其他"


## 部位序：护甲按 SLOT_NAMES 声明序（头→背）；主副手与不可装备件各自成组，
## 这个序号不参与它们的组内排序。
static func slot_order(slot: int) -> int:
	return SLOT_NAMES.keys().find(slot)


# ─────────────────────────────── 关键属性 ────────────────────────────────

## 关键属性一行（列表行 / tooltip；无属性的物品返回空串）
static func stat_line(def: ItemDef, qual: int) -> String:
	var parts: Array[String] = []
	for row: Dictionary in stat_rows(def, qual):
		parts.append(String(row["text"]))
	return "  ".join(parts)


## 列表行最多带几项关键数值（全部数值看详情卡）
const ROW_STAT_MAX: int = 2


## 列表行的关键数值：只取前 ROW_STAT_MAX 项；纯外观件（披风 / 背包 / 箭袋）标「外观」，
## 只存放的物品留空。
static func row_stat_line(def: ItemDef, qual: int) -> String:
	var rows: Array = stat_rows(def, qual)
	if rows.is_empty():
		return "外观" if material_color(def).a > 0.0 else ""
	var parts: Array[String] = []
	for i in mini(ROW_STAT_MAX, rows.size()):
		parts.append(String((rows[i] as Dictionary)["text"]))
	return "  ".join(parts)


## 关键属性行：[{key, label, value, text}]——装备给战斗读的那几个量；纯外观件与
## 只存放的物品返回空。label/value 供详情卡分列，text 供列表行与 tooltip 连写。
static func stat_rows(def: ItemDef, qual: int) -> Array:
	var rows: Array = []
	if def == null:
		return rows
	match def.category:
		ItemDef.Category.WEAPON:
			_push(rows, "attack", "伤害", "×%s" % fmt_mult(ItemQuality.weapon_attack_mult(def, qual)))
			_push(rows, "attack_speed", "攻速", "×%s" % fmt_mult(ItemQuality.weapon_speed_mult(def)))
			if def.two_handed:
				_push(rows, "hands", "双手", "占副手")
		ItemDef.Category.SHIELD:
			_push(rows, "shield", "格挡", "举盾挡正面")
		ItemDef.Category.CONSUMABLE:
			var heal: float = def.stat("heal_amount", 0.0)
			if heal > 0.0:
				_push(rows, "heal", "回复", "%d 生命" % roundi(heal))
		_:
			if def.stat("damage_reduction", 0.0) > 0.0:
				_push(rows, "reduction", "减伤",
						fmt_signed(ItemQuality.armor_reduction_for(def, qual)))
			var sp: float = def.stat("speed_penalty", 1.0)
			if sp < 1.0:
				_push(rows, "speed", "移速", fmt_signed(sp - 1.0))
	return rows


static func _push(rows: Array, key: String, label: String, value: String) -> void:
	rows.append({"key": key, "label": label, "value": value,
			"text": ("%s %s" % [label, value]) if not value.is_empty() else label})


# ─────────────────────────────── 换装对比 ────────────────────────────────

## 把背包里的一件 (def_id, qual) 穿上之后，属性怎么变。
## 返回 {
##   slot     目标槽（-1 = 不可装备），
##   worn     这件是否已在身上（同槽同 def 同品质），
##   ok       现在能不能穿（false 时 reason 说明原因），
##   reason   穿不上的原因（ok 时为空），
##   rows     [{label, before, after, delta, delta_text, better}]——delta 为变化量
##            （百分比差或倍率相对差），delta_text 是它的界面写法，better 1 变好 /
##            -1 变差 / 0 不变 }
## 不改背包状态：走 PlayerInventory.equip_stats 的假设演算。
static func compare(inv: PlayerInventory, def_id: StringName, qual: int) -> Dictionary:
	var def: ItemDef = ItemDB.get_def(def_id)
	var out: Dictionary = {"slot": -1, "worn": false, "ok": false, "reason": "", "rows": []}
	if def == null or inv == null:
		return out
	var slot: int = slot_of(def)
	out["slot"] = slot
	if slot < 0:
		out["reason"] = "不可装备"
		return out
	var piece := ItemStack.new(def_id, 1, qual)
	var cur: ItemStack = inv.get_equipped(slot)
	var had: bool = cur != null and not cur.is_empty()
	out["worn"] = had and cur.def_id == def_id and cur.qual == ItemQuality.normalize(qual)
	out["ok"] = inv.can_equip(def_id)
	if not out["ok"]:
		out["reason"] = "主手是双手武器，副手被占用——先卸下它"
		return out
	# 双手武器会顶掉副手盾（装备事务口径），演算里一并拿掉
	var override: Dictionary = {slot: piece}
	if slot == PlayerInventory.SlotType.MAIN_HAND and def.two_handed:
		override[PlayerInventory.SlotType.OFF_HAND] = null
	out["rows"] = _delta_rows(slot, inv.equip_stats(), inv.equip_stats(override), had, true)
	return out


## 卸下某槽之后的属性变化（rows 结构同 compare；空槽返回空）。
static func compare_unequip(inv: PlayerInventory, slot: int) -> Array:
	var s: ItemStack = inv.get_equipped(slot)
	if inv == null or s == null or s.is_empty() or s.def() == null:
		return []
	return _delta_rows(slot, inv.equip_stats(), inv.equip_stats({slot: null}), true, false)


## before/after = equip_stats 结果；had/has = 该槽之前/之后有没有件
## （决定「徒手」这类「有无」写法，以及没有基线时变化量留空）。
static func _delta_rows(slot: int, before: Dictionary, after: Dictionary,
		had: bool, has: bool) -> Array:
	var rows: Array = []
	if PlayerInventory.is_armor_slot(slot):
		rows.append(_row("减伤", fmt_pct(float(before["reduction"])), fmt_pct(float(after["reduction"])),
				float(after["reduction"]) - float(before["reduction"])))
		rows.append(_row("移速", fmt_pct(float(before["speed"])), fmt_pct(float(after["speed"])),
				float(after["speed"]) - float(before["speed"])))
	elif slot == PlayerInventory.SlotType.MAIN_HAND:
		var b_atk: float = float(before["attack"])
		var a_atk: float = float(after["attack"])
		if not has:
			# 卸掉武器 = 徒手，徒手不能攻击
			rows.append(_row("伤害", fmt_mult(b_atk), "徒手", -1.0, "不能攻击"))
			rows.append(_row("攻速", fmt_mult(float(before["attack_speed"])), "—", 0.0, " "))
		elif not had:
			rows.append(_row("伤害", "徒手", fmt_mult(a_atk), _rel(b_atk, a_atk)))
			rows.append(_row("攻速", "—", fmt_mult(float(after["attack_speed"])), 0.0, " "))
		else:
			rows.append(_row("伤害", fmt_mult(b_atk), fmt_mult(a_atk), _rel(b_atk, a_atk)))
			rows.append(_row("攻速", fmt_mult(float(before["attack_speed"])),
					fmt_mult(float(after["attack_speed"])),
					_rel(float(before["attack_speed"]), float(after["attack_speed"]))))
	elif slot == PlayerInventory.SlotType.OFF_HAND:
		rows.append(_row("格挡", "有" if bool(before["shield"]) else "无", "有",
				0.0 if bool(before["shield"]) else 1.0,
				"" if bool(before["shield"]) else "获得"))
	return rows


static func _row(label: String, before: String, after: String, delta: float,
		delta_text: String = "") -> Dictionary:
	var better: int = 0 if absf(delta) < 0.0005 else (1 if delta > 0.0 else -1)
	if delta_text.is_empty():
		delta_text = "不变" if better == 0 else "%+.0f%%" % (delta * 100.0)
	return {"label": label, "before": before, "after": after, "delta": delta,
			"delta_text": delta_text, "better": better}


## 相对变化（after/before - 1）；before 为 0 时不除，按有无给 ±1
static func _rel(before: float, after: float) -> float:
	if before <= 0.0:
		return 1.0 if after > 0.0 else 0.0
	return after / before - 1.0


## 当前装备总览行（详情卡的缺省内容）：[{label, value}]
static func overview_rows(stats: Dictionary) -> Array:
	return [
		{"label": "减伤", "value": fmt_pct(float(stats.get("reduction", 0.0)))},
		{"label": "移速", "value": fmt_pct(float(stats.get("speed", 1.0)))},
		{"label": "伤害", "value": "徒手" if float(stats.get("attack", 1.0)) <= 0.0 \
				else "×%s" % fmt_mult(float(stats.get("attack", 1.0)))},
		{"label": "格挡", "value": "有" if bool(stats.get("shield", false)) else "无"},
	]


## 这件物品左键做什么（详情卡操作提示）
static func action_hint(def: ItemDef) -> String:
	if def == null:
		return ""
	match def.category:
		ItemDef.Category.CONSUMABLE:
			return "左键 使用"
		ItemDef.Category.WEAPON, ItemDef.Category.SHIELD:
			return "左键 装备  ·  右键 指派/取消快捷栏"
		ItemDef.Category.MATERIAL, ItemDef.Category.AMMO:
			return "只存放，不装备"
		_:
			return "左键 穿上"


## 原生 tooltip 文本（Hotbar / 容器窗口的格子用；背包界面用详情卡，不弹它）
static func tooltip_text(def: ItemDef, qual: int) -> String:
	var title: String = def.display_name
	if def.is_equipment():
		var bits: Array[String] = [ItemQuality.name_of(qual), def.display_name]
		var slot := slot_label(slot_of(def))
		if not slot.is_empty():
			bits.append(slot)
		var mat := material_name(def)
		if not mat.is_empty():
			bits.append(mat)
		title = " ".join(bits)
	var lines: Array[String] = [title]
	var stats := stat_line(def, qual)
	if not stats.is_empty():
		lines.append(stats)
	if not def.description.is_empty():
		lines.append(def.description)
	return "\n".join(lines)


# ─────────────────────────────── 数值格式 ────────────────────────────────

## 百分比总量（0.46 → "46%"）
static func fmt_pct(x: float) -> String:
	return "%d%%" % roundi(x * 100.0)


## 带号百分比（+0.03 → "+3%"；-0.02 → "-2%"）
static func fmt_signed(x: float) -> String:
	return "%+d%%" % roundi(x * 100.0)


## 倍率（1.0 → "1.0"；1.32 → "1.32"；1.1 → "1.1"）
static func fmt_mult(x: float) -> String:
	var s := "%.2f" % x
	while s.ends_with("0"):
		s = s.substr(0, s.length() - 1)
	if s.ends_with("."):
		s += "0"
	return s
