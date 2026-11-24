class_name CodexData
extends RefCounted
## 图鉴数据（L1 UI 只读）——直接读项目配置 JSON，不依赖玩法模块。
##
## 目录：物品（goods.json）/ 建筑（buildings.json）/ 组织（orgs.json）。
## 只做展示聚合，不改玩法数值；配置新增条目自动出现，不做人工清单同步。

const GOODS_PATH := "res://config/economy/goods.json"
const BUILDINGS_PATH := "res://config/economy/buildings.json"
const ORGS_PATH := "res://config/economy/orgs.json"

const SECTIONS: Array[Dictionary] = [
	{"id": "goods", "title": "物品"},
	{"id": "buildings", "title": "建筑"},
	{"id": "orgs", "title": "组织"},
]

const CATEGORY_LABELS := {
	"basic": "基础", "mat": "材料", "prod": "制品", "wip": "半成品",
}

## 建筑解锁门禁的里程碑 id → 手艺人话（配置里是 tech_* 内部 id，图鉴直接显示
## 会变成「需 tech_education」的中英混排；这里只做展示翻译，不改配置。
const TECH_LABELS := {
	"tech_smithing": "锻造", "tech_medicine": "医药",
	"tech_military_1": "军事", "tech_education": "教育",
}


static func entries(section: String) -> Array:
	match section:
		"goods":
			return _goods_entries()
		"buildings":
			return _building_entries()
		"orgs":
			return _org_entries()
	return []


static func _load_dict(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


static func _goods_entries() -> Array:
	var out: Array = []
	var rows: Dictionary = _load_dict(GOODS_PATH)
	var keys := rows.keys()
	keys.sort()
	for key in keys:
		var g: Dictionary = rows[key]
		out.append({
			"title": String(g.get("name_zh", key)),
			"desc": String(g.get("desc", "")),
			# 英文 id 不进玩家视野（标题已是中文名，再挂 key 只是中英混排噪音）
			"meta": String(CATEGORY_LABELS.get(String(g.get("category", "")), "其他")),
		})
	return out


static func _building_entries() -> Array:
	var out: Array = []
	var rows: Dictionary = _load_dict(BUILDINGS_PATH)
	var keys := rows.keys()
	keys.sort()
	for key in keys:
		var b: Dictionary = rows[key]
		var unlock := String(b.get("unlock", ""))
		var unlock_label := String(TECH_LABELS.get(unlock, ""))
		out.append({
			"title": String(b.get("name_zh", key)),
			"desc": String(b.get("desc", "")),
			"meta": "宽 %d 格 · %d 层 · %s%s" % [
				int(b.get("width", 0)), int(b.get("floors", 0)),
				String(b.get("form", "")),
				"" if unlock_label.is_empty() else " · 需 " + unlock_label],
		})
	return out


static func _org_entries() -> Array:
	var out: Array = []
	var rows: Dictionary = _load_dict(ORGS_PATH)
	var keys := rows.keys()
	keys.sort()
	for key in keys:
		var o: Dictionary = rows[key]
		var slots: Array = o.get("slots", [])
		var steps: Array = o.get("steps", [])
		out.append({
			"title": String(o.get("name_zh", key)),
			"desc": "宿 %s · %d 个槽位 · %d 道工序" % [
				String(o.get("host", "—")), slots.size(), steps.size()],
			# 描述已含宿主/槽位/工序，key 是内部 id，不再重复上屏
			"meta": "",
		})
	return out
