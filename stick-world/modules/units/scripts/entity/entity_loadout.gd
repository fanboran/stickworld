class_name EntityLoadout
extends RefCounted
## spawn 按兵种生成个体装备记录（掉落个体化两步机制的第一步）。
##
## 蓝图《武器装备与个人库存》§3.4 奠基消费面：loadout 结构就位但无人写入
## （此前仅读档回填）。本类补上"spawn 按兵种生成"——外部 spawn 路径
## （GarrisonSpawner/RecruitManager/法师召唤）设置 weapon_type 时经实体
## note_spawn_weapon 单点建档，死亡掉落即可按个体记录生成（entity_death），
## 存档随 extra_data["loadout"] 往返（读档 set_loadout 回填主手）。
##
## 结构（奠基 flat dict 的扩展，纯 JSON 可序列化）：
##   {"main_hand": def_id,          # 主手武器（无映射兵种缺省）
##    "main_hand_qual": 1~3,        # 主手品质（缺省/旧档 = 1 普通）
##    "off_hand": def_id,           # 副手盾（兵种默认盾=矛兵/显式配盾）
##    "off_hand_qual": 1~3,         # 副手品质（缺省 = 1）
##    "armor_head|armor_chest|armor_legs|…": def_id,
##                                  # 护甲各槽 = armor_<槽>，槽名见
##                                  # ItemsAPI.ARMOR_SLOTS（头/肩/胸/手/腿/脚/背）
##    "armor_*_qual": 1~3,          # 护甲品质（缺省 = 1）
##    "ammo": {def_id: count}}      # 出生弹药（弓手一束箭；NPC 消耗=E-4）
## 条目缺省即无——不写空键，读侧 get 兜底（品质缺省按普通，向前兼容）。
## 护甲外观（材质档/形态/品质点缀）与数值（减伤/移速）读同一批 def，不在
## 视觉层按 def_id 猜材质：皮肤 spec 由 ItemsAPI.skin_spec 生成。

## 矛兵兵种默认盾规则（weapon_mount.shield_visual_enabled 同款：SPEAR+enabled）
const WEAPON_TYPE_SPEAR: int = 1
const WEAPON_TYPE_BOW: int = 2

## 出生弹药缺省（bow def.stats.spawn_ammo 缺省回落；数值取整十不膨胀）
const SPAWN_AMMO_FALLBACK: int = 20

## loadout 护甲键前缀（个体装备记录沿用蓝图 §3.4 的 armor_<槽>；PlayerInventory
## 的装备槽键是不带前缀的裸槽名 head/chest/legs…，读侧两套都认，写侧保持原风格）
const ARMOR_KEY_PREFIX: String = "armor_"


## 槽名 → loadout 护甲键（armor_head / armor_shoulder / …）
static func armor_key(slot: String) -> String:
	return ARMOR_KEY_PREFIX + slot


## 按兵种武器类型生成 spawn loadout。
## shield = 该单位配盾（兵种默认盾或显式装备盾，由调用侧按 shield 规则给出）。
## weapon_qual/shield_qual = 出库实例化品质（经济产线台账戳记；缺省 1 普通）。
static func for_spawn(weapon_type: int, shield: bool,
		weapon_qual: int = ItemQuality.NORMAL,
		shield_qual: int = ItemQuality.NORMAL) -> Dictionary:
	var out: Dictionary = {}
	var wid: StringName = ItemsAPI.WEAPON_ITEM_BY_TYPE.get(weapon_type, &"")
	if wid != &"":
		out["main_hand"] = String(wid)
		var wq: int = ItemQuality.normalize(weapon_qual)
		if wq > ItemQuality.NORMAL:
			out["main_hand_qual"] = wq
	if shield:
		out["off_hand"] = "shd_wood_001"
		var sq: int = ItemQuality.normalize(shield_qual)
		if sq > ItemQuality.NORMAL:
			out["off_hand_qual"] = sq
	# 弓手带一束箭（弹药进 loadout：死亡掉落出箭束的个体化来源；
	# NPC 侧射击消耗属 E-4 loadout 消费，本批只入档不掉档）
	if weapon_type == WEAPON_TYPE_BOW and wid != &"":
		var wdef: ItemDef = ItemDB.get_def(wid)
		var aid: StringName = wdef.ammo_id if wdef != null else &""
		if aid != &"" and ItemDB.get_def(aid) != null:
			var n: int = int(wdef.stat("spawn_ammo", SPAWN_AMMO_FALLBACK)) if wdef != null \
					else SPAWN_AMMO_FALLBACK
			if n > 0:
				out["ammo"] = {String(aid): n}
	return out


## loadout → 装备皮肤 spec（原始字典，视觉层入口归一化）。外观由各件 def 的
## armor_tier / armor_kind / 品质决定（ItemsAPI.armor_skin），不在视觉层按 def_id
## 猜材质。护甲键两套都认：armor_head|head、armor_chest|chest…逐槽同式；
## 缺键/def 不存在的槽不写（= 无护甲），安全回退。
static func skin_from_loadout(d: Dictionary) -> Dictionary:
	var pieces: Array = []
	for slot: String in ItemsAPI.ARMOR_SLOTS:
		var id: StringName = _armor_id(d, armor_key(slot), slot)
		if id == &"":
			continue
		pieces.append({"id": id, "qual": _qual_of(d, armor_key(slot) + "_qual", slot + "_qual")})
	return ItemsAPI.skin_spec(pieces)


## 三个 id → 皮肤 spec（工装/测试按槽喂的便捷入口；顺序 头/胸/腿，空 id = 该槽无）
static func skin_from_armor(head: StringName, chest: StringName, legs: StringName) -> Dictionary:
	return ItemsAPI.skin_spec([head, chest, legs])


static func _armor_id(d: Dictionary, primary: String, fallback: String) -> StringName:
	var v: Variant = d.get(primary, d.get(fallback, ""))
	return StringName(str(v)) if v != null else &""


## 品质读取（主键缺省回落备用键；再缺省 = 1 普通——旧档无品质字段向前兼容）
static func _qual_of(d: Dictionary, primary: String, fallback: String = "") -> int:
	var v: Variant = d.get(primary, d.get(fallback, ItemQuality.NORMAL) if not fallback.is_empty() else ItemQuality.NORMAL)
	return ItemQuality.normalize(int(v) if (v is int or v is float) else ItemQuality.NORMAL)


## 应用个体装备记录（实体薄壳转发）：main_hand 覆盖兵种默认 weapon_type；
## 护甲各槽 def → 皮肤 spec（视觉与数值同一份数据源）；武器/护甲品质 →
## 战斗读取链（weapon_mount.equip_attack_mult / entity.armor_damage_reduction）。
static func apply_to_entity(e, d: Dictionary) -> void:
	e._loadout = d
	e.set_equip_skin(skin_from_loadout(d))
	_apply_quality_stats(e, d)
	var main_id: StringName = StringName(String(d.get("main_hand", "")))
	if main_id == &"":
		return
	for wt in ItemsAPI.WEAPON_ITEM_BY_TYPE:
		if ItemsAPI.WEAPON_ITEM_BY_TYPE[wt] == main_id:
			if e.weapon_mount != null and is_instance_valid(e.weapon_mount):
				e.weapon_mount.weapon_type = int(wt)
			return


## 品质 → 战斗数值（武器品质系数进 weapon_mount 乘子链；护甲逐槽逐件按
## 材料基础 + 品质加值聚合减伤与移速惩罚）。缺键/无对应属性安全跳过。
## 纯外观件（披风/背包/箭袋：damage_reduction 为 0）不进减伤聚合——品质
## 加值只加在真挡刀的件上，不因披风精良而更耐打；移速乘子照乘（它们为 1.0）。
static func _apply_quality_stats(e, d: Dictionary) -> void:
	var wm: Variant = e.get("weapon_mount")
	if wm != null and is_instance_valid(wm) and "equip_attack_mult" in wm:
		wm.equip_attack_mult = ItemQuality.weapon_damage_mult(
				_qual_of(d, "main_hand_qual"))
	if not ("armor_damage_reduction" in e):
		return
	var pieces: Array = []
	var speed: float = 1.0
	for slot: String in ItemsAPI.ARMOR_SLOTS:
		var id: StringName = _armor_id(d, armor_key(slot), slot)
		if id == &"":
			continue
		var def: ItemDef = ItemDB.get_def(id)
		if def == null:
			continue
		if def.stat("damage_reduction", 0.0) > 0.0:
			pieces.append({"def": def,
					"qual": _qual_of(d, armor_key(slot) + "_qual", slot + "_qual")})
		speed *= def.stat("speed_penalty", 1.0)
	e.armor_damage_reduction = ItemQuality.armor_reduction_sum(pieces)
	e.armor_speed_factor = speed


## spawn 按兵种建档（实体薄壳转发）：接管实体不建档、已有记录不覆盖
## （读档 set_loadout 先写档再设武器）。
static func note_spawn_weapon(e, weapon_type: int) -> void:
	if e.user_controlled or not (e._loadout as Dictionary).is_empty():
		return
	var shield: bool = false
	if e.weapon_mount != null and is_instance_valid(e.weapon_mount):
		shield = bool(e.weapon_mount.equipped_shield) \
				or (bool(e.weapon_mount.shield_enabled) and weapon_type == WEAPON_TYPE_SPEAR)
	e._loadout = for_spawn(weapon_type, shield)
