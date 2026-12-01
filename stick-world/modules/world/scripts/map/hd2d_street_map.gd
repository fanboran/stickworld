extends Hd2dMapBase
class_name Hd2dStreetMap
## HD-2D 城邦布局图 —— 主街（手摆/算法布局）、村B、L1 聚落壳的宿主。
##
## HD-2D 公共机制（3D 世界挂载/相机镜像/角色 billboard 同步/昼夜/行走带/
## 深度视觉/碰撞墙/城门传送/资源点生成/旅行出口）全部在 Hd2dMapBase；
## 本类只做**布局图特化**：
##   - 共享参数壳：布局驱动图共用 hd2d_layout_map.tscn，实例差异只剩参数，
##     _apply_map_params 钩子按 SceneLoader 注入的 map_id 推导
##     layout_name / city_tier，_apply_hd_layout 钩子生成 CityGen plan 注入
##     3D 场景（新增城邦 = 新增注册条目，零新场景文件）。
##   - 村民闲逛锚 town_center_world_x（街中心 = 出生点）。
##   - 玩家主街＝经济清单的投影：街上有几栋楼、什么楼由聚落经济清单决定，进图时
##     按已读入的经济状态生成，清单变了就让 3D 街景运行期重建（见文末「清单投影」）。
##
## 布局来源两种：玩家主街（hd2d_street）读经济清单——城市规模必须涌现，楼是建出来
## 的（创始人 2026-11-26 裁决：禁止为了大而大）；其余布局图（村B / L1 聚落 / 出图
## 工位）按档位表铺。往游戏内加楼先解决重复度与体量，不靠换更大的档。
##
## 资源图/战场图（Hd2dResourceMap/Hd2dBattlefieldMap）直接继承 Hd2dMapBase
## 侧的公共机制，仅覆写密度/行走带/出口等参数——不经本类。

## 档位（CityGen 八档链键名）：档位布局图的街按它铺；主街上只取街具规则与背景
## 剪影的档（不决定楼数）。默认 townlet，八城薄实例按 city_profiles.json 的 size
## 各自设定。
@export var city_tier: String = "townlet"

## 布局驱动模式：非空时 3D 场景按 CityGen plan 摆街（村B 等按档位表铺；玩家主街按聚落
## 经济清单铺，见文末「清单投影」）。
@export var layout_name: String = ""

## 村民闲逛锚（ai_controller.wander 用；街中心 = 出生点）
var town_center_world_x: float = 0.0

## ── map_id → 参数解析（共享壳收敛）───────────────────────────────────
## 布局驱动图（主街/村B/L1 聚落）共用一张参数壳场景（hd2d_layout_map.tscn），
## 实例差异只剩参数：SceneLoader 实例化时写入 META_MAP_ID，_ready 在搭 3D
## 街景前按下面两条规则推导 layout_name / city_tier。新增城邦 = 新增注册
## 条目（map_id），零新场景文件。
##   规则一：l1_settlement_<整数>（聚落模式）→ layout_name = map_id
##     （兼作 CityGen 确定性种子），city_tier 查 SETTLEMENT_TIERS。
##   规则二：DIRECT_LAYOUT_MAP_IDS（手摆/算法布局图）→ layout_name = map_id。
##   其余 map_id（战场等特化子类图）不匹配 → 不写参数，保留 tscn 自带值。
## 聚落档位表。数据源 tools/worldgen/l1/city_profiles.json 的
## cities.<map_id>.size（T2 镇 00/06，其余 city；该文件在仓库根 tools/，
## res:// 之外运行时不可读，故落为代码常量——改档两处须同步）。
const SETTLEMENT_TIERS := {
	"l1_settlement_00": "town",
	"l1_settlement_01": "city",
	"l1_settlement_02": "city",
	"l1_settlement_03": "city",
	"l1_settlement_04": "city",
	"l1_settlement_05": "city",
	"l1_settlement_06": "town",
	"l1_settlement_07": "city",
}
## 聚落查表缺失时的安全默认档（镇级；CityGen 内部对未知档兜底 townlet，
## 本表缺失意味着新城邦还没登记 profile，给中间小档比给大城安全）
const DEFAULT_SETTLEMENT_TIER := "town"
## 直接以 map_id 作布局名的非聚落布局图（主街手摆布局 / 村B 算法布局）
const DIRECT_LAYOUT_MAP_IDS: PackedStringArray = ["hd2d_street", "village_b"]
const _SETTLEMENT_PREFIX := "l1_settlement_"


## 按注入的 map_id 解析壳参数（基类 _ready 开头经 _apply_map_params 钩子
## 调用，先于 3D 场景搭建）。
## 无 meta（未经 SceneLoader 的直接实例化，如编辑器预览）不动参数。
func _apply_params_from_map_id() -> void:
	if not has_meta(WorldAPI.META_MAP_ID):
		return
	var mid: String = str(get_meta(WorldAPI.META_MAP_ID))
	var is_settlement: bool = mid.begins_with(_SETTLEMENT_PREFIX) \
			and mid.substr(_SETTLEMENT_PREFIX.length()).is_valid_int()
	if is_settlement:
		layout_name = mid
		city_tier = str(SETTLEMENT_TIERS.get(mid, DEFAULT_SETTLEMENT_TIER))
	elif mid in DIRECT_LAYOUT_MAP_IDS:
		layout_name = mid


func _apply_map_params() -> void:
	_apply_params_from_map_id()


func _apply_hd_layout(hd: Node3D) -> void:
	if layout_name.is_empty():
		return
	hd.set("layout_name", layout_name)
	if _is_live_city():
		# 主街：按已读入的经济状态生成（读档不新增存档字段——清单本身在存档里，
		# 进图现算；读档晚于进图时随后的 settlement_changed 会再对一次指纹）
		_city_fp = _city_fingerprint()
		hd.set("layout_data", _generate_from_economy())
		return
	# 档位图：城市生成时机（创始人 2026-09-15：第一次进入该城市生成）——确定性
	# 种子（城名哈希）→ 多局尽量一致；同存档每次进图同城。街宽由建筑排完的
	# 自然跨度推导（建筑变多 → 墙前移 → 野地资源窗随之露出）
	var plan: Dictionary = CityGen.generate(city_tier, hash("city:" + layout_name), CityGen.prop_names())
	hd.set("layout_data", plan)


## 布局驱动模式：按布局街宽收地图边界（±半宽 + 8 格余量），覆盖 tscn 默认值。
func _apply_hd_bounds() -> void:
	if layout_name.is_empty() or _hd == null or not _hd.has_method("get_layout_width"):
		return
	var w: float = _hd.get_layout_width()
	if w <= 0.0:
		return
	# 墙外只留半屏（≈30 格）野地带——创始人口径：可以走出城墙，但墙外就
	# 半屏距离；地图边界随布局宽度推导（城市扩建 → 墙前移 → 野地窗跟着挪）
	var half_px: float = (w * 0.5 + 30.0) * CELL_PX
	map_left = -half_px
	map_right = half_px


## 城门链落点（GameRoot map_loaded 按 spawn_hint="gate" duck 调；实现与
## 内缩口径在城门域组件 hd2d_gate_portals.gd，基类不增行）
func get_gate_spawn_point(entry_side: int) -> Vector2:
	return _gate_portals.get_gate_spawn_point(entry_side)


# ─────────────────────────────── 清单投影（玩家主街）───────────────────────────────
## 单一真相源＝聚落经济清单（EconomyAPI，只经其 api.gd 读写）。本图只做投影：
##   进图 → 按清单生成一次；之后清单变了（楼落成 / 加层 / 建立聚落 / 读档）→ 重新
##   生成 → 3D 街景 relayout（已有楼不挪位，街心恒在原点）→ 宿主侧收口 → 通知 GameRoot。
## 触发是双路的，同一入口、指纹幂等：
##   · building_completed——任务书口径的「楼落成」事件；
##   · settlement_changed——两路 tick 都发；上面那个是差分信号，游戏时钟路径的 tick
##     不冲刷差分（要等玩家下一次操作），只订它在正式对局里不实时。
## 每次信号只比对清单指纹（各翼 type:座号:层数 + 厅层数），没变就不重建。

## 读经济清单的布局图（map_id）：只有玩家主街，村B / NPC 聚落维持档位布局
const LIVE_CITY_MAP_ID := "hd2d_street"
## 街心的厅：经济街带模型的隐式街心（清单只有厅两侧的两翼，厅本身不在清单里；
## economy 的 settlement_city_model.strip_layout 同口径）
const HALL_TYPE := "town_hall"
## 宿主侧收口域组件（hd2d_relayout.gd：边界 / 碰撞墙 / 城门 / 出口 / 占地 / 野地）
const _RelayoutScript := preload("res://modules/world/scripts/map/hd2d_relayout.gd")

## 主街按清单重建完毕（宿主侧已收口）——GameRoot 据此收相机与小地图边界、增量物化
signal city_relayouted

## EconomyAPI 节点（按组查找；可为空＝本进程没装配经济，主街按空清单生成）
var _economy: Node = null
## 上次生成时的清单指纹（空串＝还没生成过）
var _city_fp: String = ""
var _relayout: RefCounted = null


func _ready() -> void:
	_economy = get_tree().get_first_node_in_group("economy_api")
	super()
	_relayout = _RelayoutScript.new(self)
	_subscribe_economy()


func _exit_tree() -> void:
	# 离图即断开：经济节点比地图活得久，不断开会把信号发到已出树的图上
	_unsubscribe_economy()


func _is_live_city() -> bool:
	return layout_name == LIVE_CITY_MAP_ID


## 清单 → 生成器入参：两翼条目补上层数（座号 → 经济建筑实例的 storeys），厅单列
func _generate_from_economy() -> Dictionary:
	var left: Array = []
	var right: Array = []
	var hall: Dictionary = {}
	if _economy != null:
		var lay: Dictionary = _economy.call("get_city_layout")
		var storeys: Dictionary = _storeys_index()
		for pair: Array in [["left", left], ["right", right]]:
			for e_v: Variant in lay.get(pair[0], []):
				var e: Dictionary = e_v if e_v is Dictionary else {}
				var iid := str(e.get("instance_id", ""))
				(pair[1] as Array).append({"type": str(e.get("type", "")), "instance_id": iid,
					"storeys": int(storeys.get(iid, 1))})
		var h: Dictionary = _economy.call("get_building", HALL_TYPE, 0)
		if not h.is_empty():
			hall = {"type": HALL_TYPE, "instance_id": str(h.get("id", "")),
				"storeys": maxi(1, int(h.get("storeys", 1)))}
	return CityGen.generate_from_city(left, right, hash("city:" + layout_name),
			CityGen.prop_names(), hall, city_tier)


## 经济建筑座号 → 层数（加层后层数变，街上的卡跟着换更高的）
func _storeys_index() -> Dictionary:
	var out: Dictionary = {}
	var buildings: Dictionary = _economy.call("get_buildings")
	for type_v: Variant in buildings:
		for inst_v: Variant in buildings[type_v]:
			if inst_v is Dictionary:
				out[str((inst_v as Dictionary).get("id", ""))] = int((inst_v as Dictionary).get("storeys", 1))
	return out


## 清单指纹：两翼逐条 type:座号:层数 + 厅。清单顺序、条目增减、加层任一变化都会变
func _city_fingerprint() -> String:
	if _economy == null:
		return ""
	var lay: Dictionary = _economy.call("get_city_layout")
	var storeys: Dictionary = _storeys_index()
	var parts: PackedStringArray = []
	for side: String in ["left", "right"]:
		for e_v: Variant in lay.get(side, []):
			var e: Dictionary = e_v if e_v is Dictionary else {}
			var iid := str(e.get("instance_id", ""))
			parts.append("%s:%s:%s:%d" % [side, str(e.get("type", "")), iid, int(storeys.get(iid, 1))])
	var h: Dictionary = _economy.call("get_building", HALL_TYPE, 0)
	parts.append("hall:%s:%d" % [str(h.get("id", "")), int(h.get("storeys", 1))])
	return "|".join(parts)


func _subscribe_economy() -> void:
	if not _is_live_city() or _economy == null:
		return
	for sig: String in ["building_completed", "settlement_changed"]:
		if _economy.has_signal(sig) and not _economy.is_connected(sig, _on_economy_changed):
			_economy.connect(sig, _on_economy_changed)


func _unsubscribe_economy() -> void:
	if _economy != null and is_instance_valid(_economy):
		for sig: String in ["building_completed", "settlement_changed"]:
			if _economy.has_signal(sig) and _economy.is_connected(sig, _on_economy_changed):
				_economy.disconnect(sig, _on_economy_changed)
	_economy = null


## 两个信号参数个数不同（building_completed 两参 / settlement_changed 无参），同一入口
func _on_economy_changed(_a: String = "", _b: String = "") -> void:
	if not _is_live_city() or _economy == null or _hd == null or not is_instance_valid(_hd):
		return
	var fp := _city_fingerprint()
	if fp == _city_fp:
		return
	_city_fp = fp
	_hd.call("relayout", _generate_from_economy())
	if _relayout != null:
		_relayout.call("apply")
	city_relayouted.emit()
