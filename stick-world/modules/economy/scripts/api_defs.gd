extends RefCounted
## economy 定义表查询（纯静态库）——api.gd 的定义面子域：组织/建筑 def 的枚举与取名。
## 外部取中文名只经 EconomyAPI.get_def_name（模块唯一出口）；本文件是它的本体，不对外。

const DB := preload("res://modules/economy/scripts/economy_db.gd")


static func all_org_defs() -> Array:
	var all = DB.all_orgs()
	return all.values() if all is Dictionary else all


static func all_building_defs() -> Array:
	var all = DB.all_buildings()
	return all.values() if all is Dictionary else all


## def 中文名（kind = "building" | "org"）；无名回落 id
static func def_name(kind: String, id: String) -> String:
	var d: Dictionary = {}
	if kind == "building":
		d = DB.get_building(id)
	elif kind == "org":
		d = DB.get_org(id)
	var n := String(d.get("name_zh", ""))
	return n if not n.is_empty() else id
