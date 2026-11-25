extends Node
## 组织控制中枢截图工装（必须带显示运行）——组织页 / 页签门控 / 生产页 / 建造页 /
## 剖视图 / 运输页 / 情报页的逐态截图，供对话贴图判读与回归对照。
##
##   godot --audio-driver Dummy --position -3200,-2000 --resolution 1920x1080 \
##         --path stick-world res://tests/dev/org_civic_shots.tscn
##
## 产物：res://temp/org-civic/<序号_名>.png（gitignored，每条打一行绝对路径）。
## 场景即真相：UIRoot 场景装配 + SettlementPanel 走 UIKit.full_rect 进 ModalOverlay 槽；
## 本脚本只造经济状态、驱动面板（真实鼠标事件走视口输入管线）与拍照。
## 场景按序推进（后景依赖前景的状态），全跑约半分钟。

const OUT_DIR := "res://temp/org-civic/"
const UiRootScene := preload("res://modules/ui_global/scenes/ui_root.tscn")
const PanelScript := preload("res://modules/economy/ui/settlement_panel.gd")
const ApiScript := preload("res://modules/economy/api.gd")

## 拍照前把鼠标挪到面板外的落点（避开展示悬停态的场景）
const PARK := Vector2(60.0, 600.0)

var _api: Node = null
var _panel: Control = null
var _out_dir := ""


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_out_dir = ProjectSettings.globalize_path(OUT_DIR)
	DirAccess.make_dir_recursive_absolute(_out_dir)
	get_window().size = Vector2i(1920, 1080)
	await _frames(4)
	var ui: CanvasLayer = UiRootScene.instantiate()
	add_child(ui)
	await _frames(3)
	_api = ApiScript.new()
	_api.name = "EconomyAPI"
	add_child(_api)
	var fake := Node.new()
	fake.name = "FakeGameRoot"
	fake.set_meta("api", _api)
	add_child(fake)
	_panel = UIKit.full_rect(PanelScript, "SettlementPanel")
	ui.add_to_slot("ModalOverlay", _panel)
	_panel.setup(fake)
	await _part_start()
	await _part_demo()
	print("=== ORG CIVIC SHOTS DONE ===")
	get_tree().quit(0)


## 开局聚落：四页全锁 → 点空槽放人（页签解锁过渡）→ 筹建读条 → 成编制转任主管。
func _part_start() -> void:
	_api.setup(20261124)
	_panel.open()
	await _stable()
	await _hover(_tab("prod"))
	await _shot("01_tabs_locked")
	await _hover(_row("o001", "生产"))
	await _shot("02a_slot_empty_hover")
	_click(_row("o001", "生产"))
	await _frames(4)
	await _park()
	await _shot("02b_tab_unlocking")
	await _frames(40)
	await _shot("02c_placed_ops")
	var build := _find("Build_o001_生产_production_bureau")
	_click(build)
	await _frames(6)
	_api.advance(1.6)
	await _stable()
	await _shot("03a_founding_bar")
	_api.advance(1.6)
	_panel.select_org("o002")
	await _stable()
	await _shot("03b_founded_chief")


## 完全体样板：组织页全景 / 工程队双层 / 生产页 / 建造页落位 / 剖视图 / 加层 / 运输 / 情报。
func _part_demo() -> void:
	_api.load_demo()
	_panel.set_tab("org")
	await _stable()
	await _shot("04_org_board")
	var crew := _crew()
	if not crew.is_empty():
		_panel.select_org(crew)
		await _stable()
		await _shot("05_org_crew_two_tier")
	_panel.set_tab("prod")
	await _stable()
	await _shot("06_prod_lines")
	var step := _find("Step_%s_熔炼" % _first_of("smithy_shop"))
	if step != null:
		await _hover(step, Vector2(step.size.x * 0.82, step.size.y * 0.5))
		await _shot("06b_prod_stall_hover")
	_panel.set_tab("build")
	await _stable()
	await _shot("07_city_strip")
	var strip := _find("CityStrip")
	if strip != null:
		var anchors: Array = strip._geo.get("anchors", [])
		var right := Vector2.ZERO
		for a in anchors:
			if String(a["side"]) == "右":
				right = a["c"]
		var snap_w := strip.size.x
		var snap_h := strip.size.y
		_click(strip, right)
		await _frames(6)
		strip = _find("CityStrip")
		var card := _find("Card_house")
		await _hover(card)
		await _shot("08a_city_place_menu")
		# 鼠标移到街带左半：虚影按格吸附到左翼端，点街带落位（控件会随重建失效，坐标先存）
		var at := Vector2(snap_w * 0.1, snap_h - 20.0)
		if strip != null:
			var motion := InputEventMouseMotion.new()
			_push_at(strip, at, motion)
			await _frames(8)
			await _shot("08b_city_place_snap_left")
			var pos: Vector2 = get_viewport().get_final_transform() * (strip.get_global_transform() * at)
			_mouse_at(pos, true)
			_mouse_at(pos, false)
			await _stable()
		await _shot("08c_city_placed")
	# 剖视图：先撤走大匠（锁卡）→ 再放回（剖面 + 软装 + 产线）
	var saw := _first_of("sawmill_shop")
	var saw_inst: Dictionary = _api.state.building_by_id(String(_api.get_org(saw).get("building_id", "")))
	var saw_idx := _index_of(String(saw_inst.get("type", "")), String(saw_inst.get("id", "")))
	var crew2 := _crew()
	if not crew2.is_empty() and not saw.is_empty():
		_api.pull_persons(crew2, "大匠")
		_panel.selection = {"org": "", "slot": "", "building_type": "sawmill", "building_idx": saw_idx}
		_panel.request_refresh()
		await _stable()
		await _shot("09_cutaway_locked")
		_api.put_best(crew2, "大匠")
		_panel.request_refresh()
		await _stable()
		await _shot("10_cutaway_line")
		# 加层演示用民居（木板房上限 3 层）；锯木坊是茅草棚上限 1 层，加层入口本就禁用。
		# 六环节要木梁/木板，样板库里木梁为 0（制梁台未装）——先垫料，否则入口因缺料禁用
		_api.state.add_stock("beam", 10.0)
		_api.state.add_stock("plank", 20.0)
		var house_idx := _index_of("house", "")
		_panel.selection = {"org": "", "slot": "", "building_type": "house", "building_idx": house_idx}
		_panel.request_refresh()
		await _stable()
		var open_btn := _find("FloorOpen")
		_click(open_btn)
		await _stable()
		await _shot("11a_floor_six_phases")
		var go := _find("FloorGo")
		_click(go)
		await _stable()
		_api.advance(12.0)
		await _stable()
		await _shot("11b_floor_in_progress")
	_panel.set_tab("haul")
	await _stable()
	await _shot("12_haul")
	_panel.set_tab("intel")
	await _stable()
	await _shot("13_intel")
	# 当前页被上锁：解散生产局 → 生产页盖锁卡（页面不跳走）
	_panel.set_tab("prod")
	await _stable()
	var dept := _first_of("production_bureau")
	if not dept.is_empty():
		_api.disband_org(dept)
		_panel.selection = {"org": "", "slot": "", "building_type": "", "building_idx": -1}
		_panel.request_refresh()
		await _stable()
		await _frames(40)
		await _shot("14_page_relocked")


# ───────────────────────── 驱动 ─────────────────────────

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## 让面板落定：强制刷新 + 等几帧布局。
func _stable() -> void:
	_panel.request_refresh()
	await _frames(3)


func _find(node_name: String) -> Control:
	return _panel.find_child(node_name, true, false) as Control


func _tab(_tab_id: String) -> Control:
	return _find("TabStrip")


func _row(org_id: String, slot_name: String) -> Control:
	return _find("Slot_%s_%s" % [org_id, slot_name])


func _first_of(template: String) -> String:
	for oid in _api.get_order():
		if String(_api.get_org(String(oid)).get("template", "")) == template:
			return String(oid)
	return ""


func _crew() -> String:
	return _first_of("construction_crew")


func _index_of(btype: String, instance_id: String) -> int:
	var list: Array = _api.state.buildings_of_type(btype)
	for i in list.size():
		if instance_id.is_empty() or String(list[i].get("id", "")) == instance_id:
			return i
	return -1


func _push_at(control: Control, local: Vector2, ev: InputEvent) -> void:
	var pos: Vector2 = get_viewport().get_final_transform() * (control.get_global_transform() * local)
	ev.position = pos
	if ev is InputEventMouse:
		(ev as InputEventMouse).global_position = pos
	get_viewport().push_input(ev)


## 真实鼠标事件走视口输入管线（命中区/悬停态与玩家操作同路）。local 缺省＝控件中心。
func _click(control: Control, local: Vector2 = Vector2(-1.0, -1.0)) -> void:
	if control == null:
		push_error("[OrgCivicShots] 点击目标缺失：%s" % control)
		return
	var at := control.size * 0.5 if local.x < 0.0 else local
	var move := InputEventMouseMotion.new()
	_push_at(control, at, move)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	_push_at(control, at, press)   # 按下即可能触发重建（控件随之失效），松开按坐标补发
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.position = press.position
	release.global_position = press.global_position
	get_viewport().push_input(release)


## 按视口坐标补发一次按下/松开（目标控件可能在按下时就随重建失效）
func _mouse_at(pos: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = pos
	ev.global_position = pos
	get_viewport().push_input(ev)


## 悬停到提示弹出（tooltip_delay + 余量）。
func _hover(control: Control, local: Vector2 = Vector2(-1.0, -1.0)) -> void:
	if control == null:
		push_error("[OrgCivicShots] 悬停目标缺失")
		return
	var at := control.size * 0.5 if local.x < 0.0 else local
	var move := InputEventMouseMotion.new()
	_push_at(control, at, move)
	await _frames(45)


## 把鼠标挪到面板外并等提示收起。
func _park() -> void:
	var move := InputEventMouseMotion.new()
	move.position = PARK
	move.global_position = PARK
	get_viewport().push_input(move)
	await _frames(3)


func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := "%s%s.png" % [_out_dir, shot_name]
	img.save_png(path)
	print("[OrgCivicShots] %s -> %s" % [shot_name, path])
