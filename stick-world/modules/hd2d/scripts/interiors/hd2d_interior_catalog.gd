extends RefCounted
## hd2d_interior_catalog.gd —— 内景资产目录（管线 def → 已烘内景 PNG 映射，纯逻辑）。
##
## 资产：`modules/hd2d/assets/tex/proto25d/interiors/pbr_int_<def>_{back,front}.png`
## （34 套，Blender 管线 `tools/blender_buildings/interiors.py` 烘制、对齐门禁
## 34/34 通过，台账 `docs/技术/架构/建筑管线/images/interiors/pbr_int_alignment.json`）。
## `_back` = 内景层（后墙+地板+家具+暖光）；`_front` = 前墙外皮（窗格 thin_glass
## 真透明）——HD-2D 卡组合里前墙由建筑卡承担（卡即前墙层），卡窗真透走
## 运行时 glow 掩码（hd2d_window_mask：只对下段窗格 discard，见 HD-2D街景
## 系统 §6.8），不依赖重烘；`_front` 留给管线侧对位。
##
## 覆盖：管线 34 def 全量（`_WIDTHS`，档位=内景基准宽度档）。查询不到的 def
## 一律回退空串/否——调用方据此安全跳过，不猜文件名（未知 def 回退是验收项）。
##
## wc（宽度档）记录自 interiors.py `_WIDTHS`：只作映射台账与测试锚（运行时
## 缩放吃实测 alpha bbox，不消费 wc，见 hd2d_interior_layout）。

const DIR := "res://modules/hd2d/assets/tex/proto25d/interiors/"

## 管线 def → 内景基准宽度档（格）。与 interiors.py `_WIDTHS` 同源；
## 新增内景 def 时在此补一行即接入（文件名按 `pbr_int_<def>_*.png` 约定）。
const DEFS := {
	# —— 首轮 7 套
	"house": 12, "townhouse": 12, "smithy1": 8, "tavern": 12,
	"bakery": 12, "shop": 12, "cathedral": 16,
	# —— 扩展轮装配器 def
	"barn": 12, "cottage": 8, "stable": 12, "shelter": 6, "hayloft": 12,
	"guildhall": 12, "smithy2": 8, "smithy3": 12, "smithy4": 12,
	"barracks": 12, "warehouse": 12, "alchemy": 12, "library": 12,
	"rowhouse": 12, "windmill": 6, "tower": 6, "gatehouse": 8,
	"mage_tower": 6, "lighthouse": 6,
	# —— 别名 def（前层走装配器别名，后层内景同名交付）
	"plaster_house": 12, "church": 12, "chapel": 8,
	# —— 行政轮
	"council_hall": 8, "town_hall": 12, "governor_palace": 16,
	"imperial_palace": 16, "mint": 12,
}


## def 是否在册（34 套映射的成员查询）
static func has_def(def: String) -> bool:
	return DEFS.has(def)


## 内景层（_back）贴图路径；未知 def 返回空串（调用方按空回退）
static func back_path(def: String) -> String:
	return DIR.path_join("pbr_int_%s_back.png" % def) if DEFS.has(def) else ""


## 前墙外皮（_front）贴图路径；未知 def 返回空串
static func front_path(def: String) -> String:
	return DIR.path_join("pbr_int_%s_front.png" % def) if DEFS.has(def) else ""


## 内景基准宽度档（格）；未知 def 返回 0
static func tier_cells(def: String) -> int:
	return int(DEFS.get(def, 0))


## 卡名 → 管线 def：优先吃卡元数据的 def 字段（cards.json 烘焙导出），
## 缺失回退卡名解析（如 smithy1_w8 → smithy1；shell_wood_f2_w8 →
## shell_wood；house_f2_w8 → house）。`_w<格>` 之后的开口后缀（_door_forge 等）
## 一并切掉，旧功能卡与新壳体卡共用同一条回退规则。
static func def_of_card(card: String, meta: Dictionary) -> String:
	var d := str(meta.get("def", ""))
	if not d.is_empty():
		return d
	var base := card
	# 从右找 `_w<格>`：材质名 shell_wood 自身含 `_w`，find() 会把它当宽度分隔符
	var wi := base.rfind("_w")
	if wi >= 0:
		base = base.substr(0, wi)
	var fi := base.rfind("_f")
	if fi >= 0 and fi + 2 < base.length() and base.substr(fi + 2, 1).is_valid_int():
		base = base.substr(0, fi)
	return base
