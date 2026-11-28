extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：EconomyDB 数据表装载与完整性（config/economy/*.json 回铸自 org_sim_web/sim.js）。
##
## 运行方式：进 batch_runner 批量清单（UNIT_SCRIPTS）——`bash tests/run_unit.sh`。
## 覆盖：四表规模、validate 零错误、工序链/软装抽查、goods id 映射、无中文 key 残留。
## 依赖纯数据装载器，零 autoload——符合 unit 层准入（batch_runner 直接 load(.gd)）。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const EconomyDBScript := preload("res://modules/economy/scripts/economy_db.gd")

## cost 语义字典的键名（这些字典的 key 必须是 goods id，出现中文 key = 回铸漏改）
const COST_KEYS: Array[String] = ["cost", "goods", "in_city", "out_city", "alt_city"]
## WIP 引用字段（值为 goods id 字符串）
const WIP_KEYS: Array[String] = ["wip", "wip_in"]

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("EconomyDB: 四表装载非空且规模达标", _test_tables_loaded)
	_runner.add_test("EconomyDB: validate 零错误", _test_validate_clean)
	_runner.add_test("EconomyDB: 抽查工序链与建筑软装", _test_spot_checks)
	_runner.add_test("EconomyDB: goods id 映射与分类", _test_goods_mapping)
	_runner.add_test("EconomyDB: 无中文 key 残留（cost key 全为 goods id）", _test_no_chinese_keys)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _test_tables_loaded() -> void:
	# 规模下限（回铸自 sim.js RES×18+WIP×5 / BUILDINGS×14 / ORGS×25+MIDDLES×9 / PHASE_LIB×10）
	_runner.assert_gt(EconomyDBScript.all_goods().size(), 17, "goods ≥18")
	_runner.assert_gt(EconomyDBScript.all_buildings().size(), 13, "buildings ≥14")
	_runner.assert_gt(EconomyDBScript.all_orgs().size(), 33, "orgs ≥34（含 9 中间层）")
	_runner.assert_gt(EconomyDBScript.get_phases().size(), 9, "施工环节 ≥10")
	# 表结构最小契约：主键字段在位
	for g: Dictionary in EconomyDBScript.all_goods():
		_runner.assert_false(str(g.get("id", "")).is_empty(), "goods 缺 id")
		_runner.assert_false(str(g.get("name_zh", "")).is_empty(), "goods 缺 name_zh")
	for b: Dictionary in EconomyDBScript.all_buildings():
		_runner.assert_true(b.has("form") and b.has("width") and b.has("prebuilt"), "building[%s] 缺 form/width/prebuilt" % b.get("id", "?"))
	for o: Dictionary in EconomyDBScript.all_orgs():
		_runner.assert_false(str(o.get("host", "")).is_empty(), "org[%s] 缺 host" % o.get("id", "?"))
		_runner.assert_true(o.get("slots", []) is Array and (o.get("slots", []) as Array).size() > 0, "org[%s] slots 非空" % o.get("id", "?"))
	# 中间层标记在位（总坊/总队）
	_runner.assert_true(bool(EconomyDBScript.get_org("sawmill_guild").get("middle", false)), "sawmill_guild 应为 middle")


func _test_validate_clean() -> void:
	var errors: Array[String] = EconomyDBScript.validate()
	for e: String in errors:
		print("  [validate] %s" % e)
	_runner.assert_true(errors.is_empty(), "validate 应零错误，实得 %d 条" % errors.size())


func _test_spot_checks() -> void:
	# 锯木坊 6 工序 6 槽，首工序锯解（原木→木材，设备锯架）
	_runner.assert_equal((EconomyDBScript.get_org("sawmill_shop").get("steps", []) as Array).size(), 6, "sawmill_shop 6 steps")
	_runner.assert_equal((EconomyDBScript.get_org("sawmill_shop").get("slots", []) as Array).size(), 6, "sawmill_shop 6 slots")
	var saw_step := EconomyDBScript.get_step("sawmill_shop", 0)
	_runner.assert_equal(str(saw_step.get("name", "")), "锯解", "sawmill_shop[0] 工序名")
	_runner.assert_equal(str(saw_step.get("equip", "")), "锯架", "sawmill_shop[0] 设备")
	_runner.assert_equal(int(saw_step.get("in_city", {}).get("log", 0)), 1, "锯解 耗原木1")
	_runner.assert_equal(int(saw_step.get("out_city", {}).get("timber", 1)), 1, "锯解 出木材1")
	# 冶炼坊配方：铁矿2+木炭1→铁锭2（块炼炉批次语义）
	var smelt := EconomyDBScript.get_step("smelter_shop", 0)
	_runner.assert_equal(int(smelt.get("in_city", {}).get("iron_ore", 0)), 2, "冶炼 耗铁矿2")
	_runner.assert_equal(int(smelt.get("in_city", {}).get("charcoal", 0)), 1, "冶炼 耗木炭1")
	_runner.assert_equal(int(smelt.get("out_city", {}).get("iron_ingot", 0)), 2, "冶炼 出铁锭2")
	# 烧炭：木材3→木炭1
	var char_step := EconomyDBScript.get_step("charcoal_team", 0)
	_runner.assert_equal(int(char_step.get("in_city", {}).get("timber", 0)), 3, "烧炭 耗木材3")
	_runner.assert_equal(int(char_step.get("out_city", {}).get("charcoal", 0)), 1, "烧炭 出木炭1")
	# 锻造坊 10 工序 + 7 设备目录（铁剑四步链 + 制钉/轧板/制矛 + 斧/锤/戟）
	_runner.assert_equal((EconomyDBScript.get_org("smithy_shop").get("steps", []) as Array).size(), 10, "smithy_shop 10 工序")
	_runner.assert_equal((EconomyDBScript.get_building("smithy").get("interior", []) as Array).size(), 7, "锻造坊 7 项软装设备")
	# 新五类武器的工序配方（产线是出库的上游：配方少了就永远无货可领）
	var axe := EconomyDBScript.get_step("smithy_shop", 7)
	_runner.assert_equal(str(axe.get("name", "")), "制斧", "smithy_shop[7] 制斧")
	_runner.assert_equal(str(axe.get("equip", "")), "铁砧", "制斧设备铁砧")
	_runner.assert_equal(int(axe.get("in_city", {}).get("iron_ingot", 0)), 1, "制斧 耗铁锭1")
	_runner.assert_equal(int(axe.get("in_city", {}).get("timber", 0)), 1, "制斧 耗木材1")
	_runner.assert_equal(int(axe.get("out_city", {}).get("iron_axe", 0)), 1, "制斧 出战斧1")
	var hammer := EconomyDBScript.get_step("smithy_shop", 8)
	_runner.assert_equal(int(hammer.get("in_city", {}).get("iron_ingot", 0)), 2, "制锤 耗铁锭2")
	_runner.assert_equal(int(hammer.get("out_city", {}).get("iron_hammer", 0)), 1, "制锤 出战锤1")
	var halberd := EconomyDBScript.get_step("smithy_shop", 9)
	_runner.assert_equal(int(halberd.get("in_city", {}).get("iron_ingot", 0)), 2, "制戟 耗铁锭2")
	_runner.assert_equal(int(halberd.get("in_city", {}).get("timber", 0)), 2, "制戟 耗木材2")
	_runner.assert_equal(int(halberd.get("out_city", {}).get("iron_halberd", 0)), 1, "制戟 出长戟1")
	var crossbow := EconomyDBScript.get_step("woodcraft_shop", 5)
	_runner.assert_equal(str(crossbow.get("equip", "")), "组装架", "制弩设备组装架")
	_runner.assert_equal(int(crossbow.get("in_city", {}).get("plank", 0)), 2, "制弩 耗木板2")
	_runner.assert_equal(int(crossbow.get("in_city", {}).get("iron_ingot", 0)), 1, "制弩 耗铁锭1")
	_runner.assert_equal(int(crossbow.get("in_city", {}).get("rope", 0)), 1, "制弩 耗绳索1")
	_runner.assert_equal(int(crossbow.get("out_city", {}).get("wood_crossbow", 0)), 1, "制弩 出手弩1")
	var sling := EconomyDBScript.get_step("woodcraft_shop", 6)
	_runner.assert_equal(str(sling.get("equip", "")), "搓绳架", "制投石索设备搓绳架")
	_runner.assert_equal(int(sling.get("in_city", {}).get("rope", 0)), 2, "制投石索 耗绳索2")
	_runner.assert_equal(int(sling.get("in_city", {}).get("hide", 0)), 1, "制投石索 耗兽皮1")
	_runner.assert_equal(int(sling.get("out_city", {}).get("rope_sling", 0)), 1, "制投石索 出投石索1")
	# 民居有床铺；仓库/市政厅开局预置
	var house_items: Array = []
	for it: Dictionary in EconomyDBScript.get_building("house").get("interior", []):
		house_items.append(str(it.get("item", "")))
	_runner.assert_true(house_items.has("床铺"), "民居 interior 含床铺")
	_runner.assert_true(bool(EconomyDBScript.get_building("warehouse").get("prebuilt", false)), "仓库 prebuilt")
	_runner.assert_true(bool(EconomyDBScript.get_building("town_hall").get("prebuilt", false)), "市政厅 prebuilt")
	# get_step 越界返回空字典（消费方可安全判空）
	_runner.assert_true(EconomyDBScript.get_step("sawmill_shop", 99).is_empty(), "get_step 越界返回空")
	# 人事局两个同名「考绩」槽不能被合并（slots 数组保序保重）
	var hr_fns: Array = []
	for s: Dictionary in EconomyDBScript.get_org("hr_bureau").get("slots", []):
		hr_fns.append(str(s.get("fn", "")))
	_runner.assert_equal(hr_fns.count("考绩"), 2, "人事局两个「考绩」槽都保留")


func _test_goods_mapping() -> void:
	# 中文资源名 → 稳定英文 id 的映射锚点（类别 + 中文名）
	_runner.assert_equal(str(EconomyDBScript.get_goods("log").get("category", "")), "basic", "log=basic")
	_runner.assert_equal(str(EconomyDBScript.get_goods("log").get("name_zh", "")), "原木", "log=原木")
	_runner.assert_equal(str(EconomyDBScript.get_goods("timber").get("category", "")), "mat", "timber=mat")
	_runner.assert_equal(str(EconomyDBScript.get_goods("timber").get("name_zh", "")), "木材", "timber=木材")
	_runner.assert_equal(str(EconomyDBScript.get_goods("plank").get("category", "")), "mat", "plank=mat")
	_runner.assert_equal(str(EconomyDBScript.get_goods("iron_sword").get("category", "")), "prod", "iron_sword=prod")
	_runner.assert_equal(str(EconomyDBScript.get_goods("iron_sword").get("name_zh", "")), "铁剑", "iron_sword=铁剑")
	_runner.assert_equal(str(EconomyDBScript.get_goods("thatch").get("category", "")), "mat", "thatch 茅草归材料（收割副产，非基础原料）")
	# 厂内半成品 wip 类
	_runner.assert_equal(str(EconomyDBScript.get_goods("molten_iron").get("category", "")), "wip", "molten_iron=wip")
	# 中文不是 id：is_good 对中文名必须为 false（防回铸漏改的中文 key 诈尸）
	_runner.assert_false(EconomyDBScript.is_good("原木"), "中文「原木」不是 goods id")
	_runner.assert_false(EconomyDBScript.is_good("木材"), "中文「木材」不是 goods id")
	_runner.assert_equal(EconomyDBScript.goods_name("log"), "原木", "goods_name(log)=原木")
	_runner.assert_equal(EconomyDBScript.goods_name("no_such"), "", "未知 id 的 goods_name 返回空串")


func _test_no_chinese_keys() -> void:
	# 三张实体表的主键 id 全为英文 slug（construction.json 的环节名/形制名按契约保留中文，不查）
	for g: Dictionary in EconomyDBScript.all_goods():
		_runner.assert_true(_is_slug(str(g.get("id", ""))), "goods id 应为英文 slug: %s" % g.get("id", "?"))
	for b: Dictionary in EconomyDBScript.all_buildings():
		_runner.assert_true(_is_slug(str(b.get("id", ""))), "building id 应为英文 slug: %s" % b.get("id", "?"))
	for o: Dictionary in EconomyDBScript.all_orgs():
		_runner.assert_true(_is_slug(str(o.get("id", ""))), "org id 应为英文 slug: %s" % o.get("id", "?"))
	# 递归遍历三表 + 施工表：所有 cost 语义字典的 key 断言 is_good、WIP 引用断言 is_good
	for b: Dictionary in EconomyDBScript.all_buildings():
		_walk_cost_keys(b, "", "building[%s]" % b.get("id", "?"))
	for o: Dictionary in EconomyDBScript.all_orgs():
		_walk_cost_keys(o, "", "org[%s]" % o.get("id", "?"))
	_walk_cost_keys(EconomyDBScript.get_construction(), "", "construction")


## id 是否为英文 slug（小写字母开头，仅小写字母/数字/下划线）——不用 RegEx，逐字符判即可
func _is_slug(s: String) -> bool:
	if s.is_empty():
		return false
	for i: int in s.length():
		var c := s[i]
		var lower := c >= "a" and c <= "z"
		var legal := lower or (c >= "0" and c <= "9") or c == "_"
		if i == 0 and not lower:
			return false
		if not legal:
			return false
	return true


## 递归走查：COST_KEYS 下的字典逐 key 断言是 goods id；WIP_KEYS 下的字符串值断言是 goods id；
## 其余容器继续下钻（role/desc 等中文散文不动）。
## 例外：组织级 cost 是包装层 {goods:{...}, prereq_skill:...}——本层 key 非货物，下钻断言 goods 层。
func _walk_cost_keys(node: Variant, key: String, path: String) -> void:
	if key in WIP_KEYS:
		var s := str(node)
		if not s.is_empty():
			_runner.assert_true(EconomyDBScript.is_good(s), "%s WIP 引用应为 goods id: %s" % [path, s])
		return
	if node is Dictionary:
		var d := node as Dictionary
		var is_wrapper := key == "cost" and d.get("goods") is Dictionary
		if key in COST_KEYS and not is_wrapper:
			for k: Variant in d:
				_runner.assert_true(EconomyDBScript.is_good(str(k)), "%s cost key 应为 goods id，实为: %s" % [path, str(k)])
		for k: Variant in d:
			_walk_cost_keys(d[k], str(k), "%s.%s" % [path, str(k)])
	elif node is Array:
		for i: int in (node as Array).size():
			_walk_cost_keys(node[i], key, "%s[%d]" % [path, i])
