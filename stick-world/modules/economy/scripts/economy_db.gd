class_name EconomyDB
extends RefCounted
## 聚落经济内核静态数据表装载（config/economy/*.json）。
##
## 只做数据：goods/buildings/construction/orgs 四表的懒加载、查询与完整性校验，
## 不含任何模拟逻辑（推进管线归 settlement_sim 与 sim/*，本文件零出向依赖）。
## 表 schema 与回铸口径见 docs/技术/架构/数据与契约/聚落经济内核.md §三；
## 数据真相源 = tools/org_sim_web/src/sim.js（RES/BUILDINGS/ORGS/PHASE_LIB…），
## 中文资源/建筑/组织名已回铸为稳定英文 id（映射见各表）。

## 表目录（res:// 根下，四表同目录）
const CONFIG_DIR := "res://config/economy/"

## goods 分类合法值（basic 基础原料 / mat 材料 / prod 制品 / wip 厂内半成品）
const GOOD_CATEGORIES: Array[String] = ["basic", "mat", "prod", "wip"]

## step 上进出料/WIP 字段名（cost 语义字典，key 必须是 goods id）
const STEP_GOODS_FIELDS: Array[String] = ["in_city", "out_city", "alt_city"]
const STEP_WIP_FIELDS: Array[String] = ["wip", "wip_in"]

## 四表缓存（static 持有：进程级只读缓存，随进程存活、装载后无写路径，长驻无害；
## 非 autoload，不进自动加载登记——消费方经本类静态方法按需访问）
static var _goods: Dictionary = {}
static var _buildings: Dictionary = {}
static var _construction: Dictionary = {}
static var _orgs: Dictionary = {}

## 装载完成标记（区分「未装载」与「装载失败留空」，失败不反复重试刷屏）
static var _loaded: bool = false


## 首次访问装载四表；单文件失败 push_error 并留空表（其余照常装载）。
static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	_goods = _load_json(CONFIG_DIR + "goods.json")
	_buildings = _load_json(CONFIG_DIR + "buildings.json")
	_construction = _load_json(CONFIG_DIR + "construction.json")
	_orgs = _load_json(CONFIG_DIR + "orgs.json")


## 读一个 JSON 对象文件；不存在/不可读/解析失败/非对象 → 空字典并 push_error（启动即红）。
static func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("[EconomyDB] 数据表不存在: %s" % path)
		return {}
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		push_error("[EconomyDB] 数据表为空或不可读: %s" % path)
		return {}
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		return parsed as Dictionary
	push_error("[EconomyDB] 数据表 JSON 解析失败（顶层须为对象）: %s" % path)
	return {}


# ─────────────────────────────── 查询 API ────────────────────────────────

## 货物定义（id/name_zh/category/icon/desc）；未知 id 返回空字典。
static func get_goods(id: String) -> Dictionary:
	_ensure_loaded()
	return _goods.get(id, {})


## 全部货物定义数组（保持表内声明序）。
static func all_goods() -> Array:
	_ensure_loaded()
	return _goods.values()


## 建筑类型定义（id/name_zh/form/width/floors/prebuilt/desc/interior/patch）；
## 未知 id 返回空字典。
static func get_building(id: String) -> Dictionary:
	_ensure_loaded()
	return _buildings.get(id, {})


## 全部建筑类型定义数组。
static func all_buildings() -> Array:
	_ensure_loaded()
	return _buildings.values()


## 组织模板定义（id/name_zh/host/bldg/middle/slots/steps/cost）；未知 id 返回空字典。
static func get_org(id: String) -> Dictionary:
	_ensure_loaded()
	return _orgs.get(id, {})


## 全部组织模板定义数组（含中间层总坊/总队）。
static func all_orgs() -> Array:
	_ensure_loaded()
	return _orgs.values()


## 施工表全量（phases/deps/forms/framed_overrides）。
static func get_construction() -> Dictionary:
	_ensure_loaded()
	return _construction


## 施工环节定义表（key=中文环节名，值 {trade, vol, cost}）。
static func get_phases() -> Dictionary:
	_ensure_loaded()
	return _construction.get("phases", {})


## 形制（棚/屋/架）→ 环节名数组；未知形制返回空数组。
static func get_form_phases(form: String) -> Array:
	_ensure_loaded()
	return _construction.get("forms", {}).get(form, [])


## 施工环节基础定义；未知环节返回空字典。
## 注意：架形制的 framed_overrides 换料与建筑级 patch 不在此合并——
## 消费方按形制/建筑叠加（同 sim.js planOf 的合并序：基础 → 架级覆盖 → patch）。
static func get_phase_def(name: String) -> Dictionary:
	_ensure_loaded()
	return get_phases().get(name, {})


## 组织第 index 道工序定义（name/equip/in_city/out_city/wip/wip_in/alt_city/art）；
## 越界或组织无 steps 返回空字典。
static func get_step(org_id: String, index: int) -> Dictionary:
	var org := get_org(org_id)
	var steps: Array = org.get("steps", [])
	if index < 0 or index >= steps.size():
		return {}
	return steps[index]


## 货物中文名（UI 提示用）；未知 id 返回空串。
static func goods_name(id: String) -> String:
	return str(get_goods(id).get("name_zh", ""))


## 货物分类（basic/mat/prod/wip）；未知 id 返回空串。
static func category_of(id: String) -> String:
	return str(get_goods(id).get("category", ""))


## id 是否为已登记货物（含厂内半成品 wip）。
static func is_good(id: String) -> bool:
	_ensure_loaded()
	return _goods.has(id)


# ─────────────────────────────── 完整性校验 ────────────────────────────────

## 数据完整性校验，返回错误字符串数组（空 = 通过）：
## ① cost/in_city/out_city/wip/wip_in/alt_city 的 key 全是已登记货物（含 patch/cost.goods）；
## ② org.bldg 指向存在的建筑；
## ③ step.equip 在该 org.bldg 建筑的 interior 设备目录里（无 bldg 的组织跳过）；
## ④ deps/forms/framed_overrides/patch 引用的环节存在于 phases；
## ⑤ goods 的 category 合法。
static func validate() -> Array[String]:
	_ensure_loaded()
	var errors: Array[String] = []
	# ⑤ goods 分类
	for id: String in _goods:
		var cat := str(_goods[id].get("category", ""))
		if not GOOD_CATEGORIES.has(cat):
			errors.append("goods[%s] 非法 category: %s" % [id, cat])
	# 建筑侧：interior cost key + patch（环节引用与 cost key）
	var interior_of: Dictionary = {}
	for id: String in _buildings:
		var b: Dictionary = _buildings[id]
		var items: Array = []
		for it: Dictionary in b.get("interior", []):
			items.append(str(it.get("item", "")))
			_collect_cost_errors(errors, it.get("cost", {}),
					"building[%s].interior[%s]" % [id, it.get("item", "?")])
		interior_of[id] = items
		for ph: String in b.get("patch", {}):
			if not get_phases().has(ph):
				errors.append("building[%s].patch 引用未知环节: %s" % [id, ph])
			_collect_cost_errors(errors, b["patch"][ph].get("cost", {}),
					"building[%s].patch[%s]" % [id, ph])
	# 施工侧：环节 cost、架级换料（key 须是已登记环节）
	for ph: String in get_phases():
		_collect_cost_errors(errors, get_phases()[ph].get("cost", {}), "phase[%s]" % ph)
	var framed: Dictionary = _construction.get("framed_overrides", {})
	for ph: String in framed:
		if not get_phases().has(ph):
			errors.append("framed_overrides 引用未知环节: %s" % ph)
		_collect_cost_errors(errors, framed[ph].get("cost", {}), "framed[%s]" % ph)
	# 环节依赖与形制环节集
	var deps: Dictionary = _construction.get("deps", {})
	for ph: String in deps:
		if not get_phases().has(ph):
			errors.append("deps 引用未知环节: %s" % ph)
		for dep: String in deps[ph]:
			if not get_phases().has(dep):
				errors.append("phase[%s] 依赖未知环节: %s" % [ph, dep])
	for form: String in _construction.get("forms", {}):
		for ph: String in _construction["forms"][form]:
			if not get_phases().has(ph):
				errors.append("forms[%s] 引用未知环节: %s" % [form, ph])
	# 组织侧：bldg 存在、equip 门槛、进出料/WIP key、成军费 key
	for id: String in _orgs:
		var o: Dictionary = _orgs[id]
		var bldg := str(o.get("bldg", ""))
		if not bldg.is_empty() and not _buildings.has(bldg):
			errors.append("org[%s] 指向未知建筑: %s" % [id, bldg])
		for st: Dictionary in o.get("steps", []):
			var sname := str(st.get("name", "?"))
			var equip := str(st.get("equip", ""))
			if not bldg.is_empty() and not interior_of.get(bldg, []).has(equip):
				errors.append("org[%s] step[%s] 设备 %s 不在建筑 %s 的 interior 目录" % [id, sname, equip, bldg])
			for field: String in STEP_GOODS_FIELDS:
				_collect_cost_errors(errors, st.get(field, {}), "org[%s].%s" % [id, sname])
			for field: String in STEP_WIP_FIELDS:
				var wid := str(st.get(field, ""))
				if not wid.is_empty() and not is_good(wid):
					errors.append("org[%s].%s 未知 WIP 货物: %s" % [id, sname, wid])
		_collect_cost_errors(errors, o.get("cost", {}).get("goods", {}), "org[%s].cost" % id)
	return errors


## cost 语义字典逐 key 断言是已登记货物，违例写入 errors（where 标注出处便于定位）。
static func _collect_cost_errors(errors: Array[String], cost: Variant, where: String) -> void:
	if cost is Dictionary:
		for k: String in cost as Dictionary:
			if not is_good(str(k)):
				errors.append("%s 未知货物 key: %s" % [where, k])
