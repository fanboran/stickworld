extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：聚落经济内核（SettlementSim）——开局/生产/施工/物流/人口/存档/样板 soak。
##
## 运行：进 tests/batch_runner.gd 的 UNIT_SCRIPTS（`bash tests/run_unit.sh`）。
## 纯 RefCounted 状态 + JSON 数据表，零 autoload/场景树——unit 层准入。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const StateScript := preload("res://modules/economy/scripts/settlement_state.gd")
const Sim := preload("res://modules/economy/scripts/settlement_sim.gd")
const Demo := preload("res://modules/economy/scripts/settlement_demo.gd")
const Orgs := preload("res://modules/economy/scripts/sim/sim_orgs.gd")
const SimResearch := preload("res://modules/economy/scripts/sim/sim_research.gd")
const SimPopulation := preload("res://modules/economy/scripts/sim/sim_population.gd")
const Construction := preload("res://modules/economy/scripts/sim/sim_construction.gd")

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("聚落: 开局最小形态（根组织/预置建筑/10人/自举本金）", _test_reset)
	_runner.add_test("聚落: 锯木线（设备门槛→原木出木材）", _test_sawmill)
	_runner.add_test("聚落: 工序按槽派人 + 主产物库存门只停主工序", _test_step_staffing_target)
	_runner.add_test("聚落: 结构工作量制施工（民居全环节落成）", _test_construction)
	_runner.add_test("聚落: 拉动制物流（关收货堆积→开收货回运）", _test_logistics)
	_runner.add_test("聚落: 床位移民（空床来投）", _test_migration)
	_runner.add_test("聚落: 三出身初始条件与建立聚落", _test_origins)
	_runner.add_test("聚落: 建筑解锁门禁（未解锁→资源检查前拒绝）", _test_unlock_gate)
	_runner.add_test("聚落: 征募士兵（常备军+铁剑→soldier）", _test_recruit_soldier)
	_runner.add_test("聚落: 常备军轮转领武器（新武器入库即出库）", _test_recruit_weapon_rotation)
	_runner.add_test("聚落: 军械磨损按在役人数缩放", _test_wear_scales_with_soldiers)
	_runner.add_test("聚落: 训练落个体（属性+1）", _test_training)
	_runner.add_test("聚落: 科研院产出新技能长在实验员身上", _test_research)
	_runner.add_test("聚落: 追随者雇佣/人望来投（铜币闸+床位闸）", _test_followers)
	_runner.add_test("聚落: 占领反哺（归附人口+战利品）", _test_conquest_rewards)
	_runner.add_test("聚落: 存档 JSON 往返后继续推进等价", _test_save_roundtrip)
	_runner.add_test("聚落: 完全体样板 200 时 soak（人口/剑产出）", _test_demo_soak)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _test_reset() -> void:
	var s = StateScript.new()
	Sim.reset(s, 1001)
	_runner.assert_equal(s.people.size(), 10, "开局 10 人（你+动员官+村民×8）")
	_runner.assert_equal(s.orgs.size(), 1, "根组织唯一")
	_runner.assert_equal(s.order.size(), 1, "组织序唯一")
	_runner.assert_equal(s.count_buildings("warehouse"), 1, "仓库预置一座")
	_runner.assert_equal(s.count_buildings("town_hall"), 1, "市政厅预置一座")
	_runner.assert_equal(s.stock("log"), 30.0, "自举原木 30")
	_runner.assert_equal(s.stock("timber"), 20.0, "自举木材 20")
	_runner.assert_equal(s.housing_cap(), 0, "开局无民居/无床位")
	var root: Dictionary = s.org("o001")
	_runner.assert_equal(String(root.get("name", "")), "聚落", "根组织名为聚落")
	_runner.assert_equal((root.get("slots", {}).get("市长", {}).get("persons", []) as Array).size(), 1, "市长在编（你）")
	_runner.assert_equal((root.get("slots", {}).get("军事", {}).get("persons", []) as Array).size(), 1, "动员官在军事岗")


func _test_sawmill() -> void:
	var s = StateScript.new()
	Sim.reset(s, 2222)
	s.buildings["sawmill"] = [{
		"id": "b900", "type": "sawmill", "storeys": 1,
		"interior": {"锯架": true}, "org_id": "", "operational": true,
	}]
	var saw := Orgs.add_org_raw(s, "sawmill_shop", "锯木坊")
	_runner.assert_false(saw.is_empty(), "锯木坊组织实例化")
	_runner.assert_equal(String(saw.get("building_id", "")), "b900", "组织自动进驻空置锯木坊")
	var idle: Array = s.idle_people()
	_runner.assert_true(Orgs.put_person(s, String(saw.get("id", "")), "锯解", String(idle[0].get("id", ""))), "派一人锯解")
	var before: float = s.stock("timber")
	for i in 10:
		Sim.advance(s, 1.0)
	_runner.assert_gt(s.stock("timber"), before, "10 时后木材增加（原木→木材）")
	_runner.assert_lt(s.stock("log"), 30.0, "原木被消耗")
	# 设备门槛：没有制梁台，制梁工序不可跑
	var beam_before: float = s.stock("beam")
	for i in 5:
		Sim.advance(s, 1.0)
	_runner.assert_equal(s.stock("beam"), beam_before, "缺设备时制梁不产")


func _test_step_staffing_target() -> void:
	var s = StateScript.new()
	Sim.reset(s, 3333)
	s.buildings["sawmill"] = [{
		"id": "b901", "type": "sawmill", "storeys": 1,
		"interior": {"锯架": true, "刨台": true}, "org_id": "", "operational": true,
	}]
	var saw := Orgs.add_org_raw(s, "sawmill_shop", "锯木坊")
	_runner.assert_equal(String(saw.get("settings", {}).get("库存目标", "")), "满80",
		"工厂默认库存目标=满80（防无限囤积）")
	var pool: Array = s.idle_people()
	Orgs.put_person(s, String(saw.get("id", "")), "锯解", String(pool[0].get("id", "")))
	var plank_before: float = s.stock("plank")
	for i in 10:
		Sim.advance(s, 1.0)
	_runner.assert_gt(s.stock("timber"), 0.0, "锯解有人→出木材")
	_runner.assert_approx(s.stock("plank"), plank_before, 0.001,
		"刨光槽无人→不产木板（不拿锯解的人凑数）")
	# 主产物=木板、库存已满：只停刨光，锯解继续供木材
	saw["settings"]["出材偏好"] = "优先木板"
	saw["settings"]["库存目标"] = "满20"
	s.add_stock("plank", 20.0)
	Orgs.put_person(s, String(saw.get("id", "")), "刨光", String(pool[1].get("id", "")))
	var timber_before: float = s.stock("timber")
	var plank_full: float = s.stock("plank")
	for i in 5:
		Sim.advance(s, 1.0)
	_runner.assert_gt(s.stock("timber"), timber_before, "木板满仓时锯解仍转（燃料线不断供）")
	_runner.assert_approx(s.stock("plank"), plank_full, 0.001, "木板满仓→刨光停")


func _test_construction() -> void:
	var s = StateScript.new()
	Sim.reset(s, 3333)
	var crew := Orgs.add_org_raw(s, "construction_crew", "工程队")
	var pool: Array = s.idle_people()
	Orgs.put_person(s, String(crew.get("id", "")), "木作", String(pool[0].get("id", "")))
	Orgs.put_person(s, String(crew.get("id", "")), "泥瓦", String(pool[1].get("id", "")))
	Orgs.put_person(s, String(crew.get("id", "")), "小工", String(pool[2].get("id", "")))
	Orgs.put_person(s, String(crew.get("id", "")), "小工", String(pool[3].get("id", "")))
	_runner.assert_true(Sim.queue_shell(s, "house", "右"), "民居施工单可下（料齐）")
	_runner.assert_equal(s.build_orders.size(), 1, "施工队列 1 单")
	var log_before: float = s.stock("log")
	for i in 300:
		Sim.advance(s, 1.0)
	_runner.assert_equal(s.count_buildings("house"), 1, "民居落成（全环节）")
	_runner.assert_equal(s.build_orders.size(), 0, "施工队列清空")
	_runner.assert_lt(s.stock("log"), log_before, "逐环节扣料（原木下降）")
	_runner.assert_equal(s.housing_cap(), 4, "无床铺民居基准 4 位")


func _test_logistics() -> void:
	var s = StateScript.new()
	Sim.reset(s, 4444)
	var lumber := Orgs.add_org_raw(s, "lumber_team", "伐木队")
	var pool: Array = s.idle_people()
	Orgs.put_person(s, String(lumber.get("id", "")), "伐木", String(pool[0].get("id", "")))
	# 默认收货全关：产出堆产地
	for i in 10:
		Sim.advance(s, 1.0)
	_runner.assert_gt(float(s.buffers.get("树林|log", 0.0)), 0.0, "收货关时原木堆在产地")
	var stock_before: float = s.stock("log")
	s.intake["log"] = true
	var haul := Orgs.add_org_raw(s, "transport_team", "运输队")
	var pool2: Array = s.idle_people()
	Orgs.put_person(s, String(haul.get("id", "")), "库管", String(pool2[0].get("id", "")))
	Orgs.put_person(s, String(haul.get("id", "")), "搬运", String(pool2[1].get("id", "")))
	for i in 20:
		Sim.advance(s, 1.0)
	_runner.assert_gt(s.stock("log"), stock_before, "收货开+库管/搬运在岗→回运入库")
	_runner.assert_lt(float(s.buffers.get("树林|log", 0.0)), 4.0, "产地堆被搬走")


func _test_migration() -> void:
	var s = StateScript.new()
	Sim.reset(s, 5555)
	s.buildings["house"] = [
		{"id": "h1", "type": "house", "storeys": 1, "interior": {"床铺": true}, "org_id": "", "operational": true},
		{"id": "h2", "type": "house", "storeys": 1, "interior": {"床铺": true}, "org_id": "", "operational": true},
	]
	_runner.assert_equal(s.housing_cap(), 16, "2 座带床民居=16 位")
	var before: int = s.people.size()
	Sim.advance(s, 24.0)
	_runner.assert_equal(s.people.size(), before + 1, "24 时后空床引来一名移民")


func _test_origins() -> void:
	var d = StateScript.new()
	Sim.reset(d, 777, "drifter")
	_runner.assert_equal(d.origin, "drifter", "出身记录")
	_runner.assert_equal(d.people.size(), 4, "该溜子 4 人（你+3 帮手）")
	_runner.assert_true(d.building("town_hall", 0).is_empty(), "该溜子开局无市政厅")
	_runner.assert_equal(String(d.org("o001").get("name", "")), "队伍", "根组织为队伍")
	_runner.assert_true(Sim.found_settlement(d), "建立聚落成功")
	_runner.assert_false(d.building("town_hall", 0).is_empty(), "建立后市政厅落成")
	_runner.assert_equal(d.count_buildings("warehouse"), 1, "建立后仓库一座")
	_runner.assert_equal(String(d.org("o001").get("name", "")), "聚落", "根组织更名聚落")
	var t = StateScript.new()
	Sim.reset(t, 888, "townsman")
	_runner.assert_equal(t.people.size(), 6, "城邦平民 6 人")
	_runner.assert_true(t.building("town_hall", 0).is_empty(), "城邦平民开局无市政厅")
	_runner.assert_gt(t.stock("iron_ingot"), 0.0, "城邦平民带少量铁锭本金")


func _test_unlock_gate() -> void:
	var s = StateScript.new()
	Sim.reset(s, 6666)
	s.unlock_checker = func(_id: String) -> bool: return false
	var why := Construction.build_blocked(s, "shell", "smithy", "", -1)
	_runner.assert_true(why.begins_with("未解锁"), "未解锁时锻造坊拒绝（实得：%s）" % why)
	s.unlock_checker = func(_id: String) -> bool: return true
	why = Construction.build_blocked(s, "shell", "smithy", "", -1)
	_runner.assert_false(why.begins_with("未解锁"), "解锁后不再报未解锁（实得：%s）" % why)
	# 无 unlock 字段的锯木坊不受影响
	s.unlock_checker = func(_id: String) -> bool: return false
	why = Construction.build_blocked(s, "shell", "sawmill", "", -1)
	_runner.assert_false(why.begins_with("未解锁"), "无门禁建筑不受解锁影响")


func _test_recruit_soldier() -> void:
	var s = StateScript.new()
	Sim.reset(s, 9191)
	var army := Orgs.add_org_raw(s, "standing_army", "常备军")
	var pool: Array = s.idle_people()
	Orgs.put_person(s, String(army.get("id", "")), "军事", String(pool[0].get("id", "")))
	# 给一名待业者造一个实体绑定（生产里由 initial_content/bridge 写）
	var recruit: Dictionary = pool[1]
	recruit["entity_id"] = "123456"
	s.add_stock("iron_sword", 2.0)
	var result: Dictionary = Sim.recruit_soldier(s)
	_runner.assert_true(bool(result.get("ok", false)), "征募成功（实得：%s）" % str(result.get("reason", "")))
	_runner.assert_true(bool(recruit.get("soldier", false)), "人口标记 soldier")
	_runner.assert_approx(s.stock("iron_sword"), 1.0, 0.01, "铁剑消耗 1")
	var no_sword: Dictionary = Sim.recruit_soldier(s)
	_runner.assert_false(bool(no_sword.get("ok", false)), "无第二名有实体待业者→第二次征募失败")
	_runner.assert_approx(s.stock("iron_sword"), 1.0, 0.01, "失败不扣铁剑")
	var demob: Array = Sim.demobilize_soldiers(s)
	_runner.assert_equal(demob.size(), 1, "复员 1 名士兵")
	_runner.assert_false(bool(recruit.get("soldier", false)), "复员后不再是在役士兵")
	_runner.assert_true(s.idle_people().has(recruit), "复员回待业池")


## ③ 出库口轮转：库里有哪型兵器，兵就领哪型——玩家开哪条产线，军队里就出现哪种兵。
## 两条落点：a) 只有长戟有货 → 领长戟（旧口径写死三件武器时永远领不到）、库存 −1、
## 品质照产线台账戳上（无台账 = 普通）；b) 矛/剑各 2 → 连征四人交替领
## [矛, 剑, 矛, 剑]（轮转序号 n = 征募前在役士兵数，在「有货武器」的环上取第 n 项）。
func _test_recruit_weapon_rotation() -> void:
	# a) 只有新武器有货：长戟也在出库口之内
	var s = StateScript.new()
	Sim.reset(s, 9393)
	var army := Orgs.add_org_raw(s, "standing_army", "常备军")
	var pool: Array = s.idle_people()
	Orgs.put_person(s, String(army.get("id", "")), "军事", String(pool[0].get("id", "")))
	var first: Dictionary = pool[1]
	first["entity_id"] = "930001"
	s.add_stock("iron_halberd", 1.0)
	var r1: Dictionary = Sim.recruit_soldier(s)
	_runner.assert_true(bool(r1.get("ok", false)),
			"只有长戟有货也应征募成功（实得：%s）" % str(r1.get("reason", "")))
	var soldier: Dictionary = s.person(String(r1.get("person_id", "")))
	_runner.assert_equal(String(soldier.get("weapon", "")), "iron_halberd",
			"领到的应是长戟（实得：%s）" % String(soldier.get("weapon", "")))
	_runner.assert_approx(s.stock("iron_halberd"), 0.0, 0.01, "长戟库存 −1")
	_runner.assert_true(soldier.has("weapon_qual"), "出库应戳品质字段")
	_runner.assert_true(int(soldier.get("weapon_qual", 0)) >= 1
			and int(soldier.get("weapon_qual", 0)) <= 3, "品质档落在 1~3")
	var feed_text := String((s.feed[s.feed.size() - 1] as Dictionary).get("text", ""))
	_runner.assert_true(feed_text.contains("长戟"), "入伍通报用中文名（实得：%s）" % feed_text)
	_runner.assert_false(feed_text.contains("iron_halberd"), "入伍通报不印货物 id")
	# b) 矛 + 剑各 2：四名新兵轮转领，两型交替
	var s2 = StateScript.new()
	Sim.reset(s2, 9394)
	var army2 := Orgs.add_org_raw(s2, "standing_army", "常备军")
	var pool2: Array = s2.idle_people()
	Orgs.put_person(s2, String(army2.get("id", "")), "军事", String(pool2[0].get("id", "")))
	for i in 4:
		(pool2[i + 1] as Dictionary)["entity_id"] = "94000%d" % i
	s2.add_stock("iron_spear", 2.0)
	s2.add_stock("iron_sword", 2.0)
	var issued: Array[String] = []
	for i in 4:
		var r: Dictionary = Sim.recruit_soldier(s2)
		_runner.assert_true(bool(r.get("ok", false)),
				"第 %d 次征募应成功（实得：%s）" % [i + 1, str(r.get("reason", ""))])
		issued.append(String(s2.person(String(r.get("person_id", ""))).get("weapon", "")))
	_runner.assert_equal(issued, ["iron_spear", "iron_sword", "iron_spear", "iron_sword"] as Array[String],
			"连征四人轮转领兵器（实得：%s）" % str(issued))
	_runner.assert_approx(s2.stock("iron_spear"), 0.0, 0.01, "矛 2 件领尽")
	_runner.assert_approx(s2.stock("iron_sword"), 0.0, 0.01, "剑 2 件领尽")


func _test_wear_scales_with_soldiers() -> void:
	var s = StateScript.new()
	Demo.load_demo(s)
	var army: Dictionary = s.first_org_of_template("standing_army")
	army["settings"]["兵役制度"] = "常备兵役"
	s.add_stock("iron_sword", 20.0)
	# 补足 6 名在役：军事1 + 军需1 + 哨卫4（磨损=dt×人数）
	for i in 5:
		var p := Orgs.add_person_raw(s, "士兵")
		var slots: Array = ["军需", "哨卫", "哨卫2", "哨卫2", "哨卫2"]
		Orgs.put_person(s, String(army.get("id", "")), String(slots[i]), String(p.get("id", "")))
	var before := s.stock("iron_sword")
	var soldiers := s.members_of(army)
	_runner.assert_gt(soldiers, 1, "夹具应在役多人")
	SimPopulation._advance_wear(s, 150.0)
	_runner.assert_approx(s.stock("iron_sword"), before - float(soldiers), 0.01,
		"%d 名在役×150h → 换装同数铁剑（旧口径只 1 把）" % soldiers)


func _test_training() -> void:
	var s = StateScript.new()
	Sim.reset(s, 9292)
	# 受训组织：锯木坊（1 名锯工）+ 训练营（1 名教官）
	var saw_bldg := {"id": "b900", "type": "sawmill", "storeys": 1,
		"interior": {"锯架": true}, "org_id": "", "operational": true}
	s.buildings["sawmill"] = [saw_bldg]
	var saw := Orgs.add_org_raw(s, "sawmill_shop", "锯木坊")
	var pool: Array = s.idle_people()
	Orgs.put_person(s, String(saw.get("id", "")), "锯解", String(pool[0].get("id", "")))
	var camp := Orgs.add_org_raw(s, "training_camp", "训练营")
	Orgs.put_person(s, String(camp.get("id", "")), "教官", String(pool[1].get("id", "")))
	camp["settings"]["受训组织"] = String(saw.get("id", ""))
	camp["settings"]["训练目标"] = "属性·cft"
	var trainee: Dictionary = s.person(String((saw.slots["锯解"]["persons"] as Array)[0]))
	var before := float(trainee["attrs"].get("cft", 0.0))
	for i in 60:
		Sim.advance(s, 1.0)
	_runner.assert_gt(float(trainee["attrs"].get("cft", 0.0)), before, "训练 60h 后受训者 cft 提升")


func _test_conquest_rewards() -> void:
	var s = StateScript.new()
	Sim.reset(s, 9090)
	var before: int = s.people.size()
	Sim.apply_conquest_rewards(s, 2)
	_runner.assert_equal(s.people.size(), before + 2, "归附 2 人入城")
	_runner.assert_gt(s.stock("iron_sword"), 0.0, "铁剑战利品入库")
	_runner.assert_gt(s.stock("iron_ingot"), 0.0, "铁锭战利品入库")


func _test_save_roundtrip() -> void:
	var a = StateScript.new()
	Demo.load_demo(a)
	var json_text := JSON.stringify(a.to_dict())
	var parsed: Variant = JSON.parse_string(json_text)
	_runner.assert_true(parsed is Dictionary, "存档 JSON 可解析")
	var b = StateScript.new()
	b.from_dict(parsed)
	_runner.assert_equal(b.people.size(), a.people.size(), "往返人口数一致")
	_runner.assert_equal(b.order.size(), a.order.size(), "往返组织数一致")
	for i in 10:
		Sim.advance(a, 1.0)
		Sim.advance(b, 1.0)
	_runner.assert_approx(b.stock("iron_sword"), a.stock("iron_sword"), 0.01, "往返后继续推进剑产出一致")
	_runner.assert_approx(b.stock("timber"), a.stock("timber"), 0.01, "往返后木材存量一致")


func _test_research() -> void:
	var s = StateScript.new()
	Sim.reset(s, 4444, "drifter")
	s.buildings["academy"] = [{
		"id": "b950", "type": "academy", "storeys": 1,
		"interior": {"书架": true, "实验台": true}, "org_id": "", "operational": true,
	}]
	var academy := Orgs.add_org_raw(s, "research_academy", "科研院")
	_runner.assert_equal(String(academy.get("building_id", "")), "b950", "科研院进驻书院")
	var you: Dictionary = s.people[0]
	Orgs.put_person(s, String(academy.get("id", "")), "课题管理", String(you.get("id", "")))
	var researchers: Array = []
	for i in 2:
		var p := Orgs.add_person_raw(s, "研究员", {"attr": {"int": 8}, "skills": ["识字"]})
		researchers.append(p)
		Orgs.put_person(s, String(academy.get("id", "")), "实验", String(p.get("id", "")))
	_runner.assert_equal((academy.slots["实验"].get("persons", []) as Array).size(), 2, "两名实验员在编")
	_runner.assert_equal(SimResearch.progress_of(s), 0.0, "开局科研进度为 0")
	for i in 60:
		Sim.advance(s, 1.0)
	_runner.assert_gt(SimResearch.progress_of(s), 0.0, "实验推进科研进度")
	var learned := false
	for p in researchers:
		for art in (p.get("skills", []) as Array):
			if String(art) in SimResearch.RESEARCH_ARTS:
				learned = true
	_runner.assert_true(learned, "60h 内至少产出一门制造技能")
	var has_feed := false
	for f in s.feed:
		if String(f.get("text", "")).contains("科研院："):
			has_feed = true
	_runner.assert_true(has_feed, "产出有呈报")


func _test_followers() -> void:
	var s = StateScript.new()
	Sim.reset(s, 5555)
	_add_test_houses(s)
	_runner.assert_gt(s.stock("coin"), 0.0, "开局有铜币")
	# 6h 门口刷新候选
	for i in 7:
		Sim.advance(s, 1.0)
	var cand: Dictionary = s.hire_candidate
	_runner.assert_false(cand.is_empty(), "6h 后门口出现候选")
	var cost := int(cand.get("cost", 0))
	var coins_before := s.stock("coin")
	var pop_before := s.population()
	var result := Sim.hire_candidate(s)
	_runner.assert_true(bool(result.get("ok", false)), "雇佣成功: %s" % result.get("reason", ""))
	_runner.assert_equal(s.population(), pop_before + 1, "雇佣后人口 +1")
	_runner.assert_approx(s.stock("coin"), coins_before - float(cost), 0.001, "扣铜币")
	_runner.assert_true(s.hire_candidate.is_empty(), "候选已入伙清空")
	var person: Dictionary = result.get("person", {})
	_runner.assert_false((person.get("skills", []) as Array).is_empty(), "追随者带手艺")
	# 人望阈值：8 触发免费慕名来投
	var s2 = StateScript.new()
	Sim.reset(s2, 6666)
	_add_test_houses(s2)
	Sim.add_renown(s2, 8)
	_runner.assert_equal(int(s2.renown_tier), 1, "人望 8 触发第一档")
	_runner.assert_false(s2.hire_candidate.is_empty(), "慕名者出现")
	_runner.assert_equal(int(s2.hire_candidate.get("cost", -1)), 0, "慕名来投免费")
	_runner.assert_true(bool(s2.hire_candidate.get("renown", false)), "标记为慕名")
	_runner.assert_equal(String(s2.hire_candidate.get("unique_id", "")), "unique_smith_zhou",
		"首档人望来投的是独特命名追随者（周铁匠）")
	var pop2 := s2.population()
	var r2 := Sim.hire_candidate(s2)
	_runner.assert_true(bool(r2.get("ok", false)), "免费收留成功")
	_runner.assert_equal(s2.population(), pop2 + 1, "慕名者入人口")


func _test_demo_soak() -> void:
	var s = StateScript.new()
	Demo.load_demo(s)
	_runner.assert_equal(s.people.size(), 57, "样板 57 人（你+动员官+55 村民）")
	_runner.assert_equal(s.count_buildings("house"), 7, "样板 7 座民居")
	_runner.assert_equal(s.housing_cap(), 56, "7 座带床民居=56 位")
	for i in 200:
		Sim.advance(s, 1.0)
	_runner.assert_gt(float(s.people.size()), 50.0, "200 时后人口未崩（无大规模离乡）")
	_runner.assert_gt(s.stock("iron_sword"), 20.0, "锻造线产出铁剑")
	_runner.assert_gt(float(s.stock("timber") + s.stock("plank") + s.stock("iron_ingot") + s.stock("charcoal")), 0.0, "加工品/燃料有存量")


## 追随者用例夹具：两座带床民居（16 床位）——reset 后才有空床招人。
func _add_test_houses(s) -> void:
	s.buildings["house"] = [
		{"id": "bh1", "type": "house", "storeys": 1, "interior": {"床铺": true},
			"org_id": "", "operational": true},
		{"id": "bh2", "type": "house", "storeys": 1, "interior": {"床铺": true},
			"org_id": "", "operational": true},
	]
