extends Node
## 集成测试：玩家主街读经济清单——楼落成一栋，街上多一栋（真 GameRoot 开机 + 真经济内核）。
##
## 运行：
##   godot --headless --path stick-world res://tests/integration/test_city_live.tscn -- --fresh-start
##
## 覆盖（全真系统，不 emit 假信号）：
##   - 开机：默认开局图是读经济清单的主街，前排 = 厅 + 清单两翼逐座对应；
##   - 落成：起工程队 → 民居施工单入队 → 推进到 building_completed → 主街重建：
##     前排 +1 栋，原有各栋的卡与位置不变，新楼 = 清单末位那座、落在本翼外沿；
##   - 收口：碰撞墙换新且楼形数跟上、地图边界 = 新街宽推导式、相机与小地图边界跟着换；
##   - 物化：新楼在 BuildingHost 下多一个带经济座号的实体，原有实体不重建；
##   - 离图：地图卸载后经济信号连接断开，经济照常推进不往已销毁的图上发。
##
## 退出码：0 全部通过，1 有失败。
## 街宽是否真变大取决于开局清单离下限多远（一条民居常被街宽下限吃掉），所以边界
## 一路断言「推导式」而不是「变大」；街宽随楼数增长由单测 test_city_live 钉。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const TestHelpers := preload("res://tests/core/test_helpers.gd")
const GameRootScene := preload("res://modules/world/scenes/game_root.tscn")
const StreetLayout := preload("res://modules/world/scripts/map/city_gen_layout.gd")

const BOOT_TIMEOUT := 30.0
const BOOT_SEED := 20261127
## 施工推进上限（游戏小时）：单测里四人工程队 300 时内落成，这里给足余量
const BUILD_HOURS := 400
## 宿主收界：墙线外留的野地带（格），同 Hd2dStreetMap._apply_hd_bounds
const WALL_MARGIN_CELLS := 30.0
const CELL_PX := 24.0

var _runner: TestRunner
var _game_root: Node = null
var _api: Node = null
var _map: Node2D = null
var _completed: Array = []   # building_completed 落到的 (座号, 类型)
var _relayouts: int = 0


func _ready() -> void:
	_runner = TestRunner.new()
	_flow_async()


func _flow_async() -> void:
	# 开局种子钉死：新开局 run_seed 取自全局随机数，而开局仓库落左翼还是右翼由它决定
	# （settlement_sim.reset）——不钉则本套件的翼侧断言逐局漂移
	seed(BOOT_SEED)
	SaveManager.set_auto_save_enabled(false)
	_game_root = GameRootScene.instantiate()
	add_child(_game_root)
	var booted: bool = await TestHelpers.await_condition(
			func() -> bool: return _game_root.get("_boot_world_phase") == false,
			BOOT_TIMEOUT, "GameRoot boot 完成")
	_api = get_tree().get_first_node_in_group("economy_api")
	_map = _game_root.get_current_map() if _game_root.has_method("get_current_map") else null

	# ── 1. 开机：主街 = 开局经济清单的投影 ──
	_runner.begin_test("开机: 默认开局图是读经济清单的主街，前排 = 厅 + 清单两翼")
	_runner.assert_true(booted, "GameRoot 应在 %.0fs 内 boot 完成" % BOOT_TIMEOUT)
	_runner.assert_true(_api != null and _api.is_initialized(), "经济内核在新开局可玩")
	_runner.assert_true(_map != null and _map.has_signal("city_relayouted"),
		"开局地图是读经济清单的主街（hd2d_street）")
	var before: Dictionary = _front_snapshot()
	var wing_ids: Array = []
	if _api != null:
		var lay0: Dictionary = _api.call("get_city_layout")
		for side: String in ["left", "right"]:
			for e_v: Variant in lay0.get(side, []):
				wing_ids.append(str((e_v as Dictionary).get("instance_id", "")))
	for iid: Variant in wing_ids:
		_runner.assert_true(before.has(str(iid)), "清单里的 %s 在街上有自己的楼" % str(iid))
	_runner.assert_equal(before.size(), wing_ids.size() + 1,
		"前排栋数 = 厅 1 + 清单两翼 %d（开局只有经济预置的楼）" % wing_ids.size())
	var hd: Node = _map.get("_hd") if _map != null else null
	_runner.assert_equal((hd.get("_front_occ") as Array).size() if hd != null else -1, before.size(),
		"3D 前排占用账 = plan 前排（真建出来了）")
	_runner.end_test()
	if hd == null or before.is_empty():
		_cleanup()
		print(_runner.summary())
		TestRunner.finish_process(self, 1)
		return

	# ── 2. 施工到落成：主街收到事件并重建 ──
	_runner.begin_test("落成: 民居施工单推进到完工，主街收到事件并重建（前排 +1 栋）")
	_api.connect("building_completed",
		func(bid: String, btype: String) -> void: _completed.append([bid, btype]))
	_map.connect("city_relayouted", func() -> void: _relayouts += 1)
	var solids_before: Node = _map.get_node_or_null("HD2DSolids")
	var ents_before: Dictionary = _entities_by_instance()
	var right0: int = (_api.call("get_city_layout") as Dictionary).get("right", []).size()
	var outer0: float = _wing_outer_edge(before, 1.0)
	var built := _build_house()
	_runner.assert_true(built, "民居应落成（building_completed）")
	var new_id := str(_completed[0][0]) if not _completed.is_empty() else ""
	_runner.assert_true(_relayouts >= 1, "主街收到事件并重建（city_relayouted）")
	var after: Dictionary = _front_snapshot()
	_runner.assert_equal(after.size(), before.size() + 1, "前排 +1 栋——楼建成一栋，街上多一栋")
	for iid: Variant in before:
		var was: Dictionary = before[iid]
		_runner.assert_true(after.has(iid), "原有楼 %s 仍在街上" % str(iid))
		if after.has(iid):
			_runner.assert_equal(str(after[iid]["card"]), str(was["card"]), "原有楼 %s 的卡不变" % str(iid))
			_runner.assert_approx(float(after[iid]["x"]), float(was["x"]), 0.0001,
				"原有楼 %s 的位置不变" % str(iid))
	_runner.assert_true(after.has(new_id), "落成的那座（%s）在街上" % new_id)
	var lay1: Dictionary = _api.call("get_city_layout")
	var right1: Array = lay1.get("right", [])
	_runner.assert_equal(right1.size(), right0 + 1, "经济清单右翼 +1 座")
	if not right1.is_empty() and after.has(new_id):
		var nb: Dictionary = after[new_id]
		_runner.assert_equal(str((right1[right1.size() - 1] as Dictionary).get("instance_id", "")), new_id,
			"清单右翼末位 = 街上新增那座（单一真相源）")
		_runner.assert_equal(str(nb.get("econ_type", "")), "house", "新楼带经济类型 house")
		_runner.assert_true(float(nb["x"]) > 0.0, "右翼的新楼落在街心右侧")
		var inner := float(nb["x"]) - float(nb["cells"]) * 0.5
		_runner.assert_true(inner - outer0 >= StreetLayout.MIN_GAP - 0.02,
			"新楼落在本翼原最外一楼的外侧（内沿 %.1f ≥ 原外沿 %.1f + 保底间隙）" % [inner, outer0])
		_runner.assert_true(inner - outer0 < StreetLayout.MIN_GAP + 1.5, "新楼贴着往外长，不留空档")
	_runner.assert_equal((hd.get("_front_occ") as Array).size(), after.size(), "3D 前排同步到新前排")
	_runner.assert_equal((hd.call("get_minimap_layout", 24.0) as Dictionary)["buildings"].size(),
		after.size(), "小地图平面图同步到新前排")
	_runner.end_test()

	# ── 3. 宿主侧收口 ──
	_runner.begin_test("收口: 碰撞墙 / 地图边界 / 相机与小地图边界跟着新街走")
	for i in 6:
		await get_tree().process_frame   # 让 GameRoot 的收口协程（小地图重烘）跑过 await 点
	var solids_after: Node = _map.get_node_or_null("HD2DSolids")
	_runner.assert_true(solids_after != null and solids_after != solids_before, "碰撞墙已换新（不是旧墙线）")
	if solids_after != null:
		var shapes := 0
		for ch: Node in solids_after.get_children():
			if ch.has_meta("hd2d_building"):
				shapes += 1
		_runner.assert_equal(shapes, after.size(), "碰撞墙上的楼形数 = 新前排栋数")
	var street_w: float = float(hd.call("get_layout_width"))
	var half_px: float = (street_w * 0.5 + WALL_MARGIN_CELLS) * CELL_PX
	_runner.assert_approx(float(_map.get("map_right")), half_px, 0.01, "地图右界 = 新街宽推导式")
	_runner.assert_approx(float(_map.get("map_left")), -half_px, 0.01, "地图左界 = 新街宽推导式")
	var rig: Node = _game_root.get("camera_rig")
	_runner.assert_true(rig != null and is_equal_approx(float(rig.get("map_right")), float(_map.get("map_right"))),
		"相机可行走边界收到新右界")
	var minimap: Node = _game_root.get("_minimap")
	_runner.assert_true(minimap != null
		and is_equal_approx(float((minimap.call("get_map_info") as Array)[1]), float(_map.get("map_right"))),
		"小地图投影边界收到新右界")
	_runner.assert_true(_map.get_node_or_null("GatePortals") != null
		and _map.get_node_or_null("ChunkTriggers") != null, "城门传送带与出口触发器仍在场")
	# 楼长在人身上：站进新楼楼基带的人被挪到带外的行走带（x 不动），带外的人不动
	var solids_n: int = ((_map.get("_hd") as Node).call("get_building_rects") as Array).size()
	var band: Array = _building_band(after.get(new_id, {}))
	_runner.assert_equal(band.size(), 4, "新楼在实心表里有自己的楼基带（实心表前 %d 项 = 楼）" % solids_n)
	if band.size() == 4:
		var host: Node = _map.get_node("EntityHost")
		var inside := CharacterBody2D.new()
		var outside := CharacterBody2D.new()
		host.add_child(inside)
		host.add_child(outside)
		inside.global_position = Vector2((float(band[0]) + float(band[1])) * 0.5, float(band[2]) + 10.0)
		outside.global_position = Vector2((float(band[0]) + float(band[1])) * 0.5, float(band[3]) + 60.0)
		(_map.get("_relayout") as RefCounted).call("apply")
		_runner.assert_true(inside.global_position.y >= float(band[3]), "楼基带里的人被挪出楼（y=%.0f）" % inside.global_position.y)
		_runner.assert_approx(outside.global_position.y, float(band[3]) + 60.0, 0.001, "带外的人不动")
		_runner.assert_approx(inside.global_position.x, (float(band[0]) + float(band[1])) * 0.5, 0.001, "只挪纵深不挪沿街")
		inside.free()
		outside.free()
	_runner.end_test()

	# ── 4. 物化增量 ──
	_runner.begin_test("物化: 新楼多一个带经济座号的实体，原有实体不重建")
	var ents_after: Dictionary = _entities_by_instance()
	_runner.assert_true(ents_after.has(new_id), "新楼已物化（plan_instance_id = 经济座号 %s）" % new_id)
	for iid: Variant in ents_before:
		_runner.assert_true(ents_after.get(iid) == ents_before[iid], "原有实体 %s 没被重建" % str(iid))
	_runner.assert_equal(ents_after.size(), ents_before.size() + 1, "带座号的实体 +1（不重复物化）")
	if ents_after.has(new_id):
		var ent: Node2D = ents_after[new_id]
		var nb: Dictionary = after.get(new_id, {})
		_runner.assert_approx(ent.global_position.x, (float(nb.get("x", 0.0)) - float(nb.get("cells", 0.0)) * 0.5) * CELL_PX,
			0.5, "新楼实体贴着它的 3D 卡左沿落位")
	_runner.end_test()

	# ── 5. 离图：经济信号连接断开 ──
	_runner.begin_test("离图: 地图卸载后经济信号连接断开，经济照常推进")
	var map_iid := _map.get_instance_id()
	_runner.assert_true(_connections_from(map_iid) >= 2, "在图时主街订阅着经济信号（落成 + 清单变更）")
	_game_root.scene_loader.unload_current_map()
	await get_tree().process_frame
	await get_tree().process_frame
	_runner.assert_equal(_connections_from(map_iid), 0, "卸载后连接全部断开")
	var houses0: int = _api.call("get_city_layout").get("right", []).size()
	_api.advance(2.0)
	_runner.assert_true(is_instance_valid(_api), "卸图后经济照常推进（不往已销毁的图上发）")
	_runner.assert_equal(_api.call("get_city_layout").get("right", []).size(), houses0, "推进期间清单不变（无重复落成）")
	_runner.end_test()

	_cleanup()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


# ─────────────────────────────── 夹具 ────────────────────────────────

## 真 API 起工程队并下民居施工单，推进到落成。返回是否等到 building_completed。
## 组织是两级挂靠的：聚落根组织只有「生产」等总局槽，工程队挂在生产局的「建造」槽下——
## 根「生产」槽派经办人 → 筹建生产局 → 生产局「建造」槽派经办人 → 筹建工程队（各 3 游戏时
## 成编制，经办人自动任主管）→ 工序槽逐个派人 → queue_shell → 逐游戏时推进。
func _build_house() -> bool:
	var order: Array = _api.state.order
	if order.is_empty():
		return false
	var root_id := str(order[0])
	if not bool(_api.put_best(root_id, "生产")):
		return false
	if not bool(_api.start_org_task(root_id, "生产", "production_bureau")):
		return false
	_api.advance(3.2)
	var bureau: Dictionary = _api.state.first_org_of_template("production_bureau")
	if bureau.is_empty():
		return false
	var bureau_id := str(bureau.get("id", ""))
	if not bool(_api.put_best(bureau_id, "建造")):
		return false
	if not bool(_api.start_org_task(bureau_id, "建造", "construction_crew")):
		return false
	_api.advance(3.2)
	var crew: Dictionary = _api.state.first_org_of_template("construction_crew")
	if crew.is_empty():
		return false
	var crew_id := str(crew.get("id", ""))
	for slot: String in ["木作", "泥瓦", "小工", "小工", "监工"]:
		var idle: Array = _api.state.idle_people()
		if idle.is_empty():
			break
		_api.put_person(crew_id, slot, str((idle[0] as Dictionary).get("id", "")))
	if not bool(_api.queue_shell("house", "右")):
		return false
	var done0 := _completed.size()
	for i in BUILD_HOURS:
		_api.advance(1.0)
		if _completed.size() > done0:
			return true
	return false


## plan 前排快照：经济座号 → 条目（经 map.get_plan_buildings——宿主读前排的同一口）
func _front_snapshot() -> Dictionary:
	var out: Dictionary = {}
	if _map == null or not _map.has_method("get_plan_buildings"):
		return out
	for e_v: Variant in _map.call("get_plan_buildings"):
		var e: Dictionary = e_v
		var iid := str(e.get("instance_id", ""))
		if not iid.is_empty():
			out[iid] = {"card": str(e.get("card", "")), "x": float(e.get("x", 0.0)),
				"cells": float(e.get("cells", 0.0)), "econ_type": str(e.get("econ_type", ""))}
	return out


## 某栋前排楼在实心表里的楼基带 [x0, x1, y0, y1]（px）：实心表前 N 项 = 楼（同
## _build_solid_bodies），按「plan 条目的中心落在哪条带的沿街区间里」对上；对不上返回空表
func _building_band(entry: Dictionary) -> Array:
	var hd: Node = _map.get("_hd")
	var n: int = (hd.call("get_building_rects") as Array).size()
	var cx: float = float(entry.get("x", 0.0)) * CELL_PX
	var i := 0
	for r: Variant in hd.call("get_solid_rects"):
		if i >= n:
			break
		i += 1
		if cx > float(r[0]) * CELL_PX - 0.5 and cx < float(r[1]) * CELL_PX + 0.5:
			return [float(r[0]) * CELL_PX, float(r[1]) * CELL_PX, float(r[2]), float(r[3])]
	return []


## 某一翼（sign = -1 左 / 1 右）原最外一楼的外沿到街心的距离（格）
static func _wing_outer_edge(front: Dictionary, sign: float) -> float:
	var edge := 0.0
	for e: Variant in front.values():
		var x := float((e as Dictionary)["x"])
		if x * sign > 0.0:
			edge = maxf(edge, absf(x) + float((e as Dictionary)["cells"]) * 0.5)
	return edge


## BuildingHost 下带经济座号的物化实体：座号 → 节点
func _entities_by_instance() -> Dictionary:
	var out: Dictionary = {}
	var host: Node = _map.get("building_host") if "building_host" in _map else null
	if host == null:
		return out
	for ch: Node in host.get_children():
		if ch.has_meta("plan_instance_id"):
			out[str(ch.get_meta("plan_instance_id"))] = ch
	return out


## 经济信号上来自某节点（按 instance_id，节点已销毁也认得）的连接数
func _connections_from(obj_iid: int) -> int:
	var n := 0
	for sig: String in ["building_completed", "settlement_changed"]:
		for c: Dictionary in _api.get_signal_connection_list(sig):
			if (c["callable"] as Callable).get_object_id() == obj_iid:
				n += 1
	return n


func _cleanup() -> void:
	SaveManager.set_auto_save_enabled(true)
	_map = null
	if _game_root != null and is_instance_valid(_game_root):
		remove_child(_game_root)
		_game_root.free()
		_game_root = null
