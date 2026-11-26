class_name PlayerInventory
extends RefCounted
## 玩家背包 + 装备栏 + Hotbar 指派（纯数据，可 headless 单测）。
##
## 列表制（创始人裁决，docs/设计/系统/14-背包与装备系统.md §2.2/§2.3）：
## 背包 = items 域 ItemContainer——**无总数量限制，唯一上限=每类 max_stack**；
## 装备规则（双手锁副手 / 类别约束）收敛在 can_* 与装备事务里；列表制下
## "背包满"不存在（装备/卸装恒可行，无回滚分支）。战斗端桥接由
## InventoryService 监听信号完成。
##
## 品质三档（§2.7）：装备条目带 qual（1 普通/2 精良/3 上乘），装备槽里的
## ItemStack 保留品质；护甲减伤按 [材料基础 + 品质加值] 逐件聚合，武器品质
## 由 InventoryService 写入 weapon_mount 乘子链。同 def 多品质分条互不合并。
##
## Hotbar 指派（10 格）：存 def_id（指向而非移动）——只收 WEAPON/TOOL/
## CONSUMABLE（护甲/材料无高频切换语义）；wield() 是数字键/滚轮切换武器
## 的共用路径。

## 装备槽位（9 槽）。序号只追加不移位：前 5 个是既有序（旧代码/测试按序号
## 引用），部位化的四槽接在尾部。存档按 SLOT_KEYS 的名字落库，不存序号。
enum SlotType { HEAD, CHEST, LEGS, MAIN_HAND, OFF_HAND, SHOULDER, HANDS, FEET, BACK }

## Hotbar 指派格数（数字键 1-9/0）
const HOTBAR_SIZE: int = 10
## 护甲减伤硬上限（防词条堆穿）。
## 数值真源在 items 域 ItemQuality（材质+品质共同决定后封顶同一常量）
const ARMOR_REDUCTION_CAP: float = ItemQuality.ARMOR_REDUCTION_CAP

## slot key 序列化名（to_dict/from_dict 用；顺序对齐 SlotType）。名字 = 物品域的
## 槽位词汇（ItemDef.equip_slot）——物品按自己的槽位名入槽，加槽只改这两处。
const SLOT_KEYS: Array[String] = [
	"head", "chest", "legs", "main_hand", "off_hand", "shoulder", "hands", "feet", "back",
]

## 背包（items 域列表制容器；无总数量限制）
var bag: ItemContainer = ItemContainer.new()
## 装备槽（SlotType -> ItemStack；无装备无键）
var equipped: Dictionary = {}
## Hotbar 指派（def_id 或 &""；空=未指派）
var hotbar: Array[StringName] = []
## Hotbar 当前选中格（滚轮/数字键切换的锚点）
var hotbar_selected: int = 0

signal inventory_changed
signal equipment_changed
signal item_used(def_id: StringName)


func _init() -> void:
	hotbar.resize(HOTBAR_SIZE)
	hotbar.fill(&"")
	# 注意：不要在此把 bag.contents_changed 自连成 inventory_changed 转发——
	# lambda 捕 self，bag 持该 Callable 强引用 = inventory→bag→inventory 的
	# RefCounted 引用环，进程退出前永不释放（ObjectDB 退出泄漏的源头）。
	# 转发桥挂在 InventoryService（树节点）上，环断在节点生命周期（见该类 setup）。


# ─────────────────────────────── 查询 ────────────────────────────────

func get_equipped(slot: SlotType) -> ItemStack:
	return equipped.get(slot, null)


func get_main_weapon() -> ItemStack:
	return get_equipped(SlotType.MAIN_HAND)


func has_shield() -> bool:
	var s: ItemStack = get_equipped(SlotType.OFF_HAND)
	return s != null and not s.is_empty()


## 主手是否双手武器（弓）——锁副手
func is_offhand_locked() -> bool:
	var w: ItemStack = get_main_weapon()
	return w != null and not w.is_empty() and w.def() != null and w.def().two_handed


## 该槽是否护甲槽（穿带外观件的部位甲；主手/副手不算）
static func is_armor_slot(slot: int) -> bool:
	return slot >= 0 and slot < SLOT_KEYS.size() \
			and ItemsAPI.ARMOR_SLOTS.has(SLOT_KEYS[slot])


## 装备聚合数值（战斗落地与界面属性对比共用同一份算法）：
##   reduction     护甲总减伤率（各护甲槽逐件 = 材料基础 + 品质加值，总和封顶）
##   speed         护甲总移速乘子（各护甲槽 speed_penalty 连乘）
##   attack        主手伤害倍率（武器档 × 品质系数）
##   attack_speed  主手攻速倍率
##   shield        副手是否有盾
## override = {槽: ItemStack 或 null}：假设这些槽换成给定件（null = 空槽）后的结果
## ——只做演算，不改状态（界面「换上后会怎样」的对比）。
## 纯外观件（披风/背包/箭袋：damage_reduction 为 0）不进减伤——品质加值只加在
## 真挡刀的件上，与个体 loadout 侧（EntityLoadout._apply_quality_stats）同口径。
func equip_stats(override: Dictionary = {}) -> Dictionary:
	var pieces: Array = []
	var speed: float = 1.0
	for slot: int in SLOT_KEYS.size():
		var s: ItemStack = override[slot] if override.has(slot) else equipped.get(slot, null)
		if s == null or s.is_empty() or s.def() == null:
			continue
		var def: ItemDef = s.def()
		if is_armor_slot(slot):
			if def.stat("damage_reduction", 0.0) > 0.0:
				pieces.append({"def": def, "qual": s.qual})
			speed *= def.stat("speed_penalty", 1.0)
	var weapon: ItemStack = override[SlotType.MAIN_HAND] if override.has(SlotType.MAIN_HAND) \
			else get_main_weapon()
	var off: ItemStack = override[SlotType.OFF_HAND] if override.has(SlotType.OFF_HAND) \
			else get_equipped(SlotType.OFF_HAND)
	var wdef: ItemDef = weapon.def() if weapon != null and not weapon.is_empty() else null
	return {
		"reduction": ItemQuality.armor_reduction_sum(pieces),
		"speed": speed,
		"attack": ItemQuality.weapon_attack_mult(wdef,
				weapon.qual if wdef != null else ItemQuality.NORMAL),
		"attack_speed": ItemQuality.weapon_speed_mult(wdef),
		"shield": off != null and not off.is_empty(),
	}


## 护甲总减伤率（见 equip_stats）
func armor_damage_reduction() -> float:
	return float(equip_stats()["reduction"])


## 护甲总移速乘子（见 equip_stats）
func armor_speed_factor() -> float:
	return float(equip_stats()["speed"])


## 装备皮肤 spec（护甲外观；与数值同一份 ItemDef 数据源——armor_tier /
## armor_kind 在 ItemDB 定义，视觉层不按 def_id 猜材质）。
## 逐个已装备条目取外观片段（ItemsAPI.armor_skin：槽 = 物品自己的 equip_slot，
## 带材质档的件才写），空槽/武器/盾不写外观键。加新装备槽无需改这里。
func equip_visual() -> Dictionary:
	var pieces: Array = []
	for slot: int in equipped:
		var s: ItemStack = equipped[slot]
		if s != null and not s.is_empty():
			pieces.append(s)
	var spec: Dictionary = ItemsAPI.skin_spec(pieces)
	spec["shield"] = 1 if has_shield() else 0
	spec["weapon"] = 1
	return spec


# ─────────────────────────────── 背包存取 ────────────────────────────────

## 放入物品（列表制：合并进该 (def, qual) 条目，超 max_stack 的部分返回余量）
func add_item(def_id: StringName, count: int = 1,
		qual: int = ItemQuality.NORMAL) -> int:
	return bag.add(def_id, count, qual)


## 移除物品（数量不足整体失败；qual = 0 任意品质，>0 指定品质）
func remove_item(def_id: StringName, count: int = 1, qual: int = 0) -> bool:
	return bag.remove(def_id, count, qual)


func count_of(def_id: StringName, qual: int = 0) -> int:
	return bag.count_of(def_id, qual)


## 背包内该 def 的最高品质档（0 = 没有；装备切换默认取最好的一件）
func best_qual(def_id: StringName) -> int:
	var best: int = 0
	for e in bag.entries():
		if e["def_id"] == def_id:
			best = maxi(best, int(e["qual"]))
	return best


## 使用一件物品（消耗品扣 1 并广播；非消耗品返回空 id）
func use_item(def_id: StringName) -> StringName:
	var def: ItemDef = ItemDB.get_def(def_id)
	if def == null or def.category != ItemDef.Category.CONSUMABLE:
		return &""
	if not bag.remove(def_id, 1):
		return &""
	item_used.emit(def_id)
	return def_id


# ─────────────────────────────── 装备操作 ────────────────────────────────

## 物品对应的装备槽（不合法返回 -1）。槽位名单一出处 = ItemDef.equip_slot
## （类别 → 槽位名），本类只认 SLOT_KEYS 里已有的槽：双手约束在 equip 事务里
## 校验（要看当前主手状态）。
func slot_for(def_id: StringName) -> int:
	var def: ItemDef = ItemDB.get_def(def_id)
	if def == null or not def.is_equipment():
		return -1
	return SLOT_KEYS.find(String(def.equip_slot()))


## 装备是否可行（UI 灰显用）。列表制无"背包满"，唯一不可行项=盾进被双手锁的副手。
func can_equip(def_id: StringName) -> bool:
	var slot: int = slot_for(def_id)
	if slot < 0:
		return false
	var def: ItemDef = ItemDB.get_def(def_id)
	return not (def.category == ItemDef.Category.SHIELD and is_offhand_locked())


## 装备（背包条目 → 装备槽）。qual = 0 自动取背包里该 def 的最高品质；
## qual > 0 精确指定品质档（同 def 多品质分条时 UI 点哪条装哪条）。
## 列表制下卸旧恒可行（无背包满分支）：双手武器顶掉的副手盾与旧装备
## 带各自品质回背包条目。
func equip_from_backpack(def_id: StringName, qual: int = 0) -> bool:
	var slot: int = slot_for(def_id)
	if slot < 0 or not can_equip(def_id):
		return false
	var q: int = ItemQuality.normalize(qual) if qual > 0 else best_qual(def_id)
	if q <= 0 or count_of(def_id, q) <= 0:
		return false
	if not bag.remove(def_id, 1, q):
		return false
	var def: ItemDef = ItemDB.get_def(def_id)
	# 双手武器顶掉副手盾（回背包条目，品质保真）
	if def.two_handed and equipped.has(SlotType.OFF_HAND):
		var off: ItemStack = equipped[SlotType.OFF_HAND]
		equipped.erase(SlotType.OFF_HAND)
		bag.add(off.def_id, off.count, off.qual)
	# 旧装备回背包（品质保真）
	var old: ItemStack = equipped.get(slot, null)
	if old != null and not old.is_empty():
		equipped.erase(slot)
		bag.add(old.def_id, old.count, old.qual)
	equipped[slot] = ItemStack.new(def_id, 1, q)
	inventory_changed.emit()
	equipment_changed.emit()
	return true


## 卸下装备（装备槽 → 背包条目，品质保真；列表制恒成功）
func unequip(slot: SlotType) -> bool:
	var old: ItemStack = get_equipped(slot)
	if old == null or old.is_empty():
		return false
	equipped.erase(slot)
	bag.add(old.def_id, old.count, old.qual)
	inventory_changed.emit()
	equipment_changed.emit()
	return true


## 换装主手武器（Hotbar 数字键/滚轮切武器的共用路径）：
## 已在手=空操作返回 true；否则从背包装备最高品质的一件（旧武器品质保真回包）。
func wield(def_id: StringName, qual: int = 0) -> bool:
	var cur: ItemStack = get_main_weapon()
	if cur != null and not cur.is_empty() and cur.def_id == def_id \
			and (qual <= 0 or cur.qual == ItemQuality.normalize(qual)):
		return true
	var q: int = ItemQuality.normalize(qual) if qual > 0 else best_qual(def_id)
	if not can_equip(def_id) or q <= 0 or count_of(def_id, q) <= 0:
		return false
	return equip_from_backpack(def_id, q)


# ─────────────────────────────── Hotbar 指派 ────────────────────────────────

## 指派是否合法：只收武器/工具/消耗品（护甲/材料无高频切换语义）
func hotbar_assignable(def_id: StringName) -> bool:
	var def: ItemDef = ItemDB.get_def(def_id)
	if def == null:
		return false
	return def.category == ItemDef.Category.WEAPON \
			or def.category == ItemDef.Category.CONSUMABLE


## 指派物品到格（不合法返回 false；同物已在别格=先清旧格再指派）
func hotbar_assign(index: int, def_id: StringName) -> bool:
	if index < 0 or index >= HOTBAR_SIZE or not hotbar_assignable(def_id):
		return false
	for i in HOTBAR_SIZE:
		if hotbar[i] == def_id:
			hotbar[i] = &""
	hotbar[index] = def_id
	inventory_changed.emit()
	return true


## 清除指派格
func hotbar_clear(index: int) -> void:
	if index < 0 or index >= HOTBAR_SIZE:
		return
	hotbar[index] = &""
	inventory_changed.emit()


## 选中格（数字键/点击）；选中格即"当前武器格"（UI 高亮锚点）
func hotbar_select(index: int) -> void:
	if index < 0 or index >= HOTBAR_SIZE:
		return
	hotbar_selected = index


## 滚轮切换武器：从当前选中格出发，循环找上/下一个**武器类**指派格并 wield；
## 顺带把选中锚点移过去。返回切到的 def_id（无武器格返回空）。
func hotbar_cycle_weapon(dir: int) -> StringName:
	var n: int = 0
	var i: int = hotbar_selected
	while n < HOTBAR_SIZE:
		i = (i + dir + HOTBAR_SIZE) % HOTBAR_SIZE
		n += 1
		var id: StringName = hotbar[i]
		if id != &"":
			var def: ItemDef = ItemDB.get_def(id)
			if def != null and def.category == ItemDef.Category.WEAPON and wield(id):
				hotbar_selected = i
				return id
	return &""


## 使用 Hotbar 格（数字键/点击）：武器=换装；消耗品=使用；返回发生动作的 def_id
func use_hotbar_slot(index: int) -> StringName:
	if index < 0 or index >= HOTBAR_SIZE:
		return &""
	var id: StringName = hotbar[index]
	if id == &"":
		return &""
	hotbar_selected = index
	var def: ItemDef = ItemDB.get_def(id)
	if def == null:
		return &""
	if def.category == ItemDef.Category.WEAPON:
		return id if wield(id) else &""
	if def.category == ItemDef.Category.CONSUMABLE:
		return use_item(id)
	return &""


# ─────────────────────────────── 序列化 ────────────────────────────────

func to_dict() -> Dictionary:
	var eq: Dictionary = {}
	for key in equipped:
		var st: ItemStack = equipped[key]
		if st != null and not st.is_empty():
			eq[SLOT_KEYS[key]] = st.to_dict()
	var hb: Array = []
	for id in hotbar:
		hb.append(String(id))
	return {
		"items": bag.to_dict(),
		"equipped": eq,
		"hotbar": hb,
		"hotbar_selected": hotbar_selected,
	}


func from_dict(d: Dictionary) -> void:
	bag.from_dict(d.get("items", {}))
	equipped.clear()
	var eq: Dictionary = d.get("equipped", {})
	for key in eq:
		var idx: int = SLOT_KEYS.find(str(key))
		if idx >= 0 and eq[key] is Dictionary:
			equipped[idx] = ItemStack.from_dict(eq[key])
	var hb: Array = d.get("hotbar", [])
	hotbar.clear()
	hotbar.resize(HOTBAR_SIZE)
	hotbar.fill(&"")
	for i in mini(hb.size(), HOTBAR_SIZE):
		var id := StringName(String(hb[i]))
		hotbar[i] = id if ItemDB.get_def(id) != null else &""
	hotbar_selected = clampi(int(d.get("hotbar_selected", 0)), 0, HOTBAR_SIZE - 1)
	inventory_changed.emit()
	equipment_changed.emit()
