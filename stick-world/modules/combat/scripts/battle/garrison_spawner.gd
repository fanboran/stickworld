class_name GarrisonSpawner
extends RefCounted
## 守军生成器（C3 纯管道）：CityState.garrison 账面编成 → 场景实体阵列。
##
## 数据源 = core/entities/city_state.gd 的 garrison（兵种 profile id → 数量，
## 由 WorldContractInitializer/WorldLedger 维护）。本类只做「账面→实体」投影，
## 不决定何时开战/归属（C2 出征入口负责）。
##
## 布阵先落基础行列（列距/行距可注入）；按据点类型的战形（营地野战/要塞攻坚/
## 城镇巷战）由 C2 传入不同 origin/columns/间距，后续战形批再做专属几何。

## 兵种档案 → 武器枚举 int（0=SWORD / 1=SPEAR / 2=BOW，与 WeaponMount.WeaponType 同值）。
## 这里用 int 而非引用 units 的 WeaponMount：combat 不得反向依赖 units（依赖环审计）。
const PROFILE_WEAPON := {
	"stm_spear_001": 1,
	"stm_sword_001": 0,
	"stm_bow_001": 2,
	"stm_plain_001": 0,
}
## 遍历序固定（确定性；同编成同阵型）
const PROFILE_ORDER: Array[String] = ["stm_sword_001", "stm_spear_001", "stm_bow_001", "stm_plain_001"]


## 生成守军实体；返回存活实例数组。
## opts:
##   scene: PackedScene（必填；由 world 组合根注入 UnitsAPI.STICKMAN_ENTITY_SCENE，
##          避免 combat→units 依赖；测试可注入假场景）
##   faction_id: int（默认 1 = 敌方）
##   columns: int（每行列数，默认 10）
##   gap_x: float（列距 px，默认 48）
##   row_gap: float（行距 px，默认 20）
##   center: bool（true = origin 为阵列中心；false = 左端）
##   max_units: int（>0 = 按 PROFILE_ORDER 顺序最多刷这么多；0/缺省 = 全部）
## 返回存活实例数组。
static func spawn(map: Node2D, garrison: Dictionary, origin: Vector2, opts: Dictionary = {}) -> Array:
	if map == null or garrison.is_empty():
		return []
	var scene: PackedScene = opts.get("scene", null)
	if scene == null:
		push_warning("[GarrisonSpawner] 缺少 scene（由调用方注入 StickmanEntity 场景）")
		return []
	var faction_id: int = int(opts.get("faction_id", 1))
	var columns: int = maxi(1, int(opts.get("columns", 10)))
	var gap_x: float = float(opts.get("gap_x", 48.0))
	var row_gap: float = float(opts.get("row_gap", 20.0))
	var max_units: int = int(opts.get("max_units", 0))
	var total := _total(garrison)
	var to_spawn: int = total if max_units <= 0 else mini(total, max_units)
	var start := origin
	if bool(opts.get("center", true)):
		var width := float(mini(to_spawn, columns) - 1) * gap_x
		start.x -= width * 0.5
	var units: Array = []
	var idx := 0
	for profile in PROFILE_ORDER:
		var count := int(garrison.get(profile, 0))
		for i in count:
			if idx >= to_spawn:
				return units
			var col := idx % columns
			var row := idx / columns
			var pos := start + Vector2(float(col) * gap_x, -float(row) * row_gap)
			var unit: Node2D = map.spawn_entity(scene, pos, profile)
			if unit == null:
				continue
			unit.set("faction_id", faction_id)
			unit.set_meta("garrison_unit", true)
			_equip(unit, profile)
			units.append(unit)
			idx += 1
	return units


static func _total(garrison: Dictionary) -> int:
	var n := 0
	for profile in garrison:
		n += maxi(0, int(garrison[profile]))
	return n


static func _equip(unit: Node, profile: String) -> void:
	if not PROFILE_WEAPON.has(profile):
		return
	var mount: Variant = unit.get("weapon_mount")
	if mount != null and is_instance_valid(mount) and "weapon_type" in mount:
		mount.set("weapon_type", PROFILE_WEAPON[profile])
