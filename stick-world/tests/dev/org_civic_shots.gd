extends Node
## 组织控制中枢截图工装（必须带显示运行）——组织页 / 页签门控 / 生产页 / 建造页 /
## 剖视图 / 运输页 / 情报页的逐态截图，供对话贴图判读与回归对照；建造页段顺带跑点击链自检
## （点楼开详情 / 点「建」进入筹建 / 点停摆楼看到原因 / ESC 逐级退），逐条打 [OK] / [FAIL]，
## 有 FAIL 退出码 1（末行 ORG-CIVIC-EXIT 记 checks / fails——shot.sh 退出段引擎自毁的退出码不作数，看这行）。
##
##   bash tools/dev/shot.sh res://tests/dev/org_civic_shots.tscn
##
## 产物：res://temp/org-civic/<序号_名>.png（gitignored，每条打一行绝对路径）。
## 场景即真相：UIRoot 场景装配 + SettlementPanel 走 UIKit.full_rect 进 ModalOverlay 槽；
## 本脚本只造经济状态、驱动面板（真实鼠标事件走视口输入管线）与拍照。
## 场景按序推进（后景依赖前景的状态），全跑约一分钟。

const OUT_DIR := "res://temp/org-civic/"
const UiRootScene := preload("res://modules/ui_global/scenes/ui_root.tscn")
const PanelScript := preload("res://modules/economy/ui/settlement_panel.gd")
const ApiScript := preload("res://modules/economy/api.gd")
const Overview := preload("res://modules/economy/ui/settlement_city_overview.gd")
const NextRows := preload("res://modules/economy/ui/settlement_next_rows.gd")
const CityRow := preload("res://modules/economy/ui/settlement_city_row.gd")
const Gate := preload("res://modules/economy/ui/settlement_gate.gd")
const TabStrip := preload("res://modules/economy/ui/settlement_tab_strip.gd")

## 拍照前把鼠标挪到面板外的落点（避开展示悬停态的场景）
const PARK := Vector2(60.0, 600.0)

var _api: Node = null
var _panel: Control = null
var _out_dir := ""
var _checks := 0
var _fails := 0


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
	print("ORG-CIVIC-EXIT checks=%d fails=%d" % [_checks, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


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
	var appointed := _row("o001", "生产")
	_check("点空槽任命后该行短促高亮（flash > 0.2，实测 %s）" % str(appointed.get("flash") if appointed != null else null),
			appointed != null and float(appointed.get("flash")) > 0.2)
	var notice := _find("Notice") as Label
	_check("任命成功写结果提示（「%s」）" % (notice.text if notice != null else "无"),
			notice != null and notice.text.contains("已任命"))
	await _park()
	await _shot_region("02b1_appoint_flash_row", appointed)
	await _shot("02b_tab_unlocking")
	await _frames(40)
	await _shot("02c_placed_ops")
	var build := _find("Build_o001_生产_production_bureau")
	_click(build)
	await _frames(6)
	_api.advance(1.6)
	await _stable()
	await _shot("03a_founding_bar")
	# 筹建读条的时间预期在行悬停里（还剩 N 时）：悬停同一行出提示，判读读条的口径
	await _hover(_row("o001", "生产"))
	await _shot("03a2_founding_hover")
	await _park()
	_api.advance(1.6)
	_panel.select_org("o002")
	await _stable()
	await _shot("03b_founded_chief")


## 完全体样板：组织页全景 / 工程队双层 / 生产页 / 建造页落位 / 剖视图 / 加层 / 运输 / 情报。
func _part_demo() -> void:
	_api.load_demo()
	# 空态走查（样板 t=0：全建齐但还没产出）：运输页三块空板先量一遍——
	# 注脚可见 / 写明去哪 / 放得进卡片 / 点了切页；跑起来之后再看它们自动收起（见 12_haul）
	_panel.set_tab("haul")
	await _stable()
	var buf_card := _find("BufferCard") as Control
	var buf_note := _find("Empty_buffers") as Control
	var buf_state := _child(buf_note, "State") as Label
	var buf_go := _child(buf_note, "Go") as Button
	_check("开局样板运输页「产地场地堆」注脚＝状态词「%s」＋钮「%s」" % [
			buf_state.text if buf_state != null else "无", buf_go.text if buf_go != null else "无"],
			buf_note != null and buf_note.is_visible_in_tree() and buf_state != null
			and buf_state.text == "空" and buf_go != null and buf_go.is_visible_in_tree()
			and buf_go.text == "去建造")
	_check("空态注脚放得进卡片（注脚 %d px ≤ 卡宽 %d px − 内衬 16）" % [
			buf_note.size.x if buf_note != null else -1, buf_card.size.x if buf_card != null else -1],
			buf_note != null and buf_card != null and buf_note.size.x <= buf_card.size.x - 16.0)
	var wip_note := _find("Empty_wip") as Control
	var wip_state := _child(wip_note, "State") as Label
	var wip_go := _child(wip_note, "Go") as Button
	_check("「厂内半成品」注脚＝状态词「%s」＋钮「%s」" % [
			wip_state.text if wip_state != null else "无", wip_go.text if wip_go != null else "无"],
			wip_note != null and wip_note.is_visible_in_tree() and wip_state != null
			and wip_state.text == "无工序在转" and wip_go != null and wip_go.is_visible_in_tree()
			and wip_go.text == "去生产")
	# 全灰按钮①：运输队三条设置钮看着灰，悬停里连「现在缺 / 等什么」一起说
	var grey_tips: Array[String] = []
	var grey_ok := true
	for key in ["载具", "装卸规则", "运输计划"]:
		var btn := _find("Set_" + String(key)) as Button
		grey_ok = grey_ok and btn != null and not btn.tooltip_text.is_empty()
		grey_tips.append("%s→%s" % [key, btn.tooltip_text.replace("\n", " / ") if btn != null else "无"])
	_check("运输队三条设置钮的悬停都有原因（%s）" % "；".join(grey_tips), grey_ok)
	await _park()
	await _shot("03a_haul_empty_notes")
	# 点击链⑥：点注脚的去向钮＝切到建造页（钮就是「去哪开」的入口，整行不再可点）
	_click(buf_go)
	await _frames(8)
	_check("点「产地场地堆」注脚的去向钮＝切到建造页（当前页「%s」）" % _panel.current_tab_id(),
			_panel.current_tab_id() == "build" and _find("ExistingCard") != null)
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
	# 右栏置灰行：名称 / 按钮位压暗、原因文字全亮；点缺料行＝切到运输页看库存与缺口
	await _park()
	var lack_key := _first_next_key("资源不足：")
	_check("右栏有缺料行（用于验点击直达；缺料行 %s）" % lack_key, not lack_key.is_empty())
	if not lack_key.is_empty():
		var lack_row := _find("Next_" + lack_key)
		var lack_name := lack_row.get_node_or_null("Name") as Label
		var lack_status := lack_row.get_node_or_null("Status") as Label
		var name_a := lack_name.modulate.a if lack_name != null else -1.0
		var reason_a := lack_status.modulate.a if lack_status != null else -1.0
		_check("置灰行只压暗名称（%.2f）不压暗原因（%.2f）" % [name_a, reason_a],
				lack_name != null and absf(name_a - CityRow.DIM_A) < 0.01 and absf(reason_a - 1.0) < 0.01)
		await _shot_region("07b_next_rows_lack", _find("NextCard"))
		_click(lack_row)
		await _frames(8)
		_check("点缺料行＝切到运输页（当前页「%s」）" % _panel.current_tab_id(),
				_panel.current_tab_id() == "haul" and _find("HaulBody") != null)
		await _park()
		await _shot("07c_lack_jump_haul")
		_panel.set_tab("build")
		await _stable()
	# 点未解锁行＝切到组织页并选中能筹建它的入口（父组织里该 host 槽）
	var lock_key := _first_next_key("未解锁：")
	if not lock_key.is_empty():
		_click(_find("Next_" + lock_key))
		await _frames(8)
		var focus := _panel.get_meta("last_focus", {}) as Dictionary
		var sel_ok := String(_panel.selection.get("org", "")) == String(focus.get("org", "")) \
				and String(_panel.selection.get("slot", "")) == String(focus.get("slot", ""))
		_check("点未解锁行＝切到组织页并选中入口（%s·%s）" % [String(focus.get("org", "")),
				String(focus.get("slot", ""))], _panel.current_tab_id() == "org"
				and String(focus.get("kind", "")) == "unlock" and sel_ok)
		await _park()
		await _shot("07d_unlock_jump_org")
		_panel.set_tab("build")
		await _stable()
	# 扩建位是滚动区两侧的常驻控件（Anchor_左 / Anchor_右）：点开＝选定这一翼
	_click(_find("Anchor_右"))
	await _frames(6)
	_check("点扩建位＝选定这一翼（右翼端转琥珀、提示行改写）",
			String(_panel.ui_state.get("city_menu", "")) == "右" and _hint_text().begins_with("已选右翼端"))
	_press_esc()
	await _frames(20)
	_check("ESC 收起扩建位（第一级）", String(_panel.ui_state.get("city_menu", "")).is_empty())
	_click(_find("Anchor_右"))   # 重新点开，接着拍 08a
	await _frames(6)
	# 悬停右栏「下一步能建」里民居那一行＝街景条在右翼端出占地虚影（提示同时弹出）
	var next_house := _find("Next_shell_house")
	_check("右栏有民居那一行（Next_shell_house）", next_house != null)
	if next_house != null:
		await _hover(next_house)
	await _shot("08a_city_place_menu")
	# 点击链②：点行尾的「建」＝落到这一端，进筹建队列；鼠标先挪开，出图不带悬停态
	var shells_before := _shell_orders()
	if next_house != null:
		_click(next_house.get_node("Go") as Control)
	await _park()
	await _stable()
	await _shot("08c_city_placed")
	var shells_after := _shell_orders()
	var last: Dictionary = shells_after[shells_after.size() - 1] if not shells_after.is_empty() else {}
	_check("点「建」进入筹建：新楼施工单 %d → %d，队尾 民居 落右翼端" % [shells_before.size(), shells_after.size()],
			shells_after.size() == shells_before.size() + 1 and String(last.get("type", "")) == "house"
			and String(last.get("side", "")) == "右")
	_check("开工后扩建位自动收起", String(_panel.ui_state.get("city_menu", "")).is_empty())
	# 点击链①：点街上的楼＝下半区换成它的详情；ESC 回总览
	var strip := _find("CityStrip")
	var hall: Rect2 = strip.block_rect("town_hall", 0)
	var hall_seen: bool = await _show_block(strip, hall) if hall.size.x > 0.0 else false
	_check("市政厅的块滚得进街景条视野", hall_seen)
	if hall_seen:
		_click(strip, hall.get_center())
	await _frames(20)
	var detail_title := _label_in("TitleRow", "Title")
	_check("点街上的楼＝开它的详情（选中 市政厅，题「%s」）" % (detail_title.text if detail_title != null else "无"),
			String(_panel.selection.get("building_type", "")) == "town_hall" and detail_title != null
			and detail_title.text.contains("市政厅"))
	await _park()
	await _shot("07e_hall_detail")
	_press_esc()
	await _frames(20)
	_check("ESC 收起建筑详情回总览", _find("DetailBox") == null
			and String(_panel.selection.get("building_type", "")) == "")
	# 点击链③：点停摆的楼＝详情题下写它为什么停（先把它滚进视野）
	var stalled: Array = Overview.stalled_buildings(_api)
	_check("样板里有停摆的楼（%d 栋）" % stalled.size(), not stalled.is_empty())
	if not stalled.is_empty():
		var st: Dictionary = stalled[0]
		var why := String(st["why"])
		# 经济逐拍在走，页面随时可能重建：用前重新找街景条（旧引用已释放）
		strip = _find("CityStrip")
		var r: Rect2 = strip.block_rect(String(st["type"]), int(st["idx"]))
		_check("街景条上量得到 %s 的块" % String(st["name"]), r.size.x > 0.0)
		if r.size.x > 0.0:
			# 停摆的楼多半在视野外：先把街滚到它
			var seen: bool = await _show_block(strip, r)
			_check("停摆的楼已滚进街景条视野", seen)
			if seen:
				_click(strip, r.get_center())
			await _frames(20)
			await _park()
			await _shot("08d_stalled_detail")
			var line := _find("StateLine") as Label
			_check("点停摆的楼＝详情题下写原因「%s」" % why, line != null and line.is_visible_in_tree()
					and line.text.contains(why))
			# 点击链④：点剖视里的停摆设备＝右栏产线配置滚到那道工序行并短促高亮
			var cut := _find("Cutaway")
			var dev_r: Rect2 = cut.zone_rect("device", "铁砧") if cut != null else Rect2()
			_check("停摆楼剖视图量得到停摆设备块（铁砧）", dev_r.size.x > 0.0)
			if dev_r.size.x > 0.0:
				var org_id := String(_api.state.building(String(st["type"]), int(st["idx"])).get("org_id", ""))
				var step_row := "Step_%s_锻打" % org_id
				_click(cut, dev_r.get_center())
				await _frames(3)
				var focused := _find(step_row) as Control
				_check("点停摆设备＝右栏滚到产线配置的锻打行并高亮",
						focused != null and _in_view(focused) and float(focused.get("flash")) > 0.2
						and String(_panel.selection.get("slot", "")) == "锻打")
				await _shot("08e_stall_device_focus")
			# 右栏已滚到工序行，先滚回顶部才点得到题行的「收起」
			var side_top := _find("DetailScroll") as ScrollContainer
			if side_top != null:
				side_top.scroll_vertical = 0
				await _frames(4)
			_click(_find("Close"))
			await _frames(6)
			_check("「收起」回总览", _find("DetailBox") == null)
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
		# 全灰按钮的悬停：锯木坊是茅草棚（上限 1 层），「加层」钮置灰——悬停里要写清为什么灰
		var floor_btn := _find("FloorOpen") as Button
		_check("置灰按钮带悬停原因（「加层」：%s）" % (floor_btn.tooltip_text if floor_btn != null else "无"),
				floor_btn != null and floor_btn.disabled and not floor_btn.tooltip_text.is_empty())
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
		_press_esc()
		await _stable()
		_check("ESC 收起加层明细（第二级；「开工」钮随之收起）", _find("FloorGo") == null
				and not bool(_panel.ui_state.get("floor_open", true))
				and _find("DetailBox") != null)
		_click(_find("FloorOpen"))   # 重新展开，接着拍 11b
		await _stable()
		var go := _find("FloorGo")
		_click(go)
		await _stable()
		_api.advance(12.0)
		await _stable()
		await _shot("11b_floor_in_progress")
		# 点击链⑤：点未建层虚影＝右栏滚回加层段（先把右栏滚到底，证明是这个点击拉回来的）
		var side := _find("DetailScroll") as ScrollContainer
		if side != null:
			side.scroll_vertical = int(side.get_v_scroll_bar().max_value)
			await _frames(6)
		var saw_head := _in_view(_find("FloorHead"))
		var cut2 := _find("Cutaway")
		var ghost_r: Rect2 = cut2.zone_rect("ghost", 2) if cut2 != null else Rect2()
		_check("1/3 层楼的剖视图量得到 3 层未建虚影", ghost_r.size.x > 0.0)
		if ghost_r.size.x > 0.0:
			_click(cut2, ghost_r.get_center())
			await _frames(12)
			var focus := _panel.get_meta("last_focus", {}) as Dictionary
			_check("点未建层虚影＝右栏滚到加层段（点前不在视野 → 点后在视野）",
					not saw_head and _in_view(_find("FloorHead"))
					and String(focus.get("kind", "")) == "floor")
			await _shot("11c_ghost_floor_focus")
	_panel.set_tab("haul")
	await _stable()
	await _shot("12_haul")
	# 对比：样板跑到 12 时后产地堆已有数、半成品有行——同样的注脚应自动收起（不占位、不残影）
	var late_note := _find("Empty_buffers") as Control
	_check("跑起来后「产地场地堆」注脚自动收起（场地堆有数＝%s）" % (
			"注脚已藏" if late_note != null and not late_note.is_visible_in_tree() else "注脚还在"),
			late_note != null and not late_note.is_visible_in_tree() and int(_buffers_sum()) > 0)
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
		# 锁卡三件：题＝页名（红）· 理由＝状态词 · 钮「去任命」；点钮＝切组织页选中该槽
		var locked_state := Gate.tab_state(_api, "prod")
		var dest: Dictionary = locked_state.get("dest", {})
		var veil := _find("Veil") as Control
		var veil_title := _child(veil, "Title") as Label
		var veil_reason := _child(veil, "Reason") as Label
		var veil_go := _child(veil, "Go") as Button
		_check("锁页遮罩：题「%s」· 理由「%s」· 钮「%s」" % [
				veil_title.text if veil_title != null else "无",
				veil_reason.text if veil_reason != null else "无",
				veil_go.text if veil_go != null else "无"],
				veil != null and veil.visible and veil_title != null and veil_title.text == "生产"
				and veil_reason != null and veil_reason.text == String(locked_state["reason"])
				and veil_go != null and veil_go.text == "去任命"
				and veil_go.tooltip_text.contains("在编即解锁"))
		# 点击链⑦：点锁页签＝行内提示只出状态词（整句进悬停），淡去前抓图
		var tab_strip := _find("TabStrip") as Control
		_click(tab_strip, Vector2(TabStrip.TAB_W * Gate.tab_index("prod") + 20.0, 20.0))
		await _frames(2)
		var notice := _find("Notice") as Label
		_check("点锁页签＝行内提示只出状态词「%s」" % (notice.text if notice != null else "无"),
				notice != null and notice.text == String(locked_state["reason"])
				and not notice.text.contains("——") and notice.tooltip_text == String(locked_state["why"]))
		await _shot("15_locked_tab_notice")
		# 点击链⑧：点遮罩「去任命」＝切到组织页并选中该槽
		_click(veil_go)
		await _frames(8)
		_check("点遮罩「去任命」＝切组织页并选中该槽（%s·%s）" % [
				String(_panel.selection.get("org", "")), String(_panel.selection.get("slot", ""))],
				_panel.current_tab_id() == "org"
				and String(_panel.selection.get("org", "")) == String(dest.get("org", ""))
				and String(_panel.selection.get("slot", "")) == String(dest.get("slot", "")))


# ───────────────────────── 驱动 ─────────────────────────

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## 让面板落定：强制刷新 + 等布局 + 等页面的淡入走完（T_PANEL × 1.5，否则出图带着半透明的旧页快照）。
func _stable() -> void:
	_panel.request_refresh()
	await _frames(20)


func _find(node_name: String) -> Control:
	return _panel.find_child(node_name, true, false) as Control


## 注脚行 Empty_<id> 里的两件：State 状态词 / Go 去向钮
func _child(parent: Control, node_name: String) -> Control:
	return parent.find_child(node_name, true, false) as Control if parent != null else null


func _tab(_tab_id: String) -> Control:
	return _find("TabStrip")


func _row(org_id: String, slot_name: String) -> Control:
	return _find("Slot_%s_%s" % [org_id, slot_name])


func _first_of(template: String) -> String:
	for oid in _api.get_order():
		if String(_api.get_org(String(oid)).get("template", "")) == template:
			return String(oid)
	return ""


## 右栏清单里第一条以 why_prefix 开头的行 key（"资源不足：" / "未解锁："），没有返回空。
func _first_next_key(why_prefix: String) -> String:
	for row_v in NextRows.rows(_api, NextRows.DEFAULT_SIDE):
		var row: Dictionary = row_v
		if String(row["why"]).begins_with(why_prefix):
			return String(row["key"])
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


## 键盘 ESC 走真输入管线（Input.parse_input_event → `_input` → GUI → `_unhandled_input`），
## 与玩家按键同一条链：页面先经 escape_handler 逐级消费，没消费完才关窗。
## 早先这里直投面板 _unhandled_input，是因为带窗出图下合成的 ESC 按下事件到不了面板——
## O6a 查明是 DevSceneEscape 单例（autoload）在 `_input` 层抢去弹「回主菜单」：
## 它的让位判据按基类文件名认窗口（ends_with("stick_window.gd")），漏掉所有子类
## （聚落面板是 settlement_panel.gd），已改为按 StickWindow 类型认。
func _press_esc() -> void:
	var ev := InputEventKey.new()
	ev.keycode = KEY_ESCAPE
	ev.physical_keycode = KEY_ESCAPE
	ev.pressed = true
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _hint_text() -> String:
	var hint := _find("PageHint") as Label   # 顶栏另有一枚 Hint，建造页提示行点名 PageHint
	return hint.text if hint != null else ""


## 把街滚到某块居中（与左栏点行时的 reveal 同一口径），返回它此刻是否在滚动区的视野里。
## 街景条的块多半在视野外（楼多过一屏）：不先滚过去，按块的坐标点出去会落到滚动区外面。
func _show_block(strip: Control, r: Rect2) -> bool:
	var scroll := strip.get_parent() as ScrollContainer
	scroll.scroll_horizontal = clampi(int(r.get_center().x - scroll.size.x * 0.5), 0,
			int(scroll.get_h_scroll_bar().max_value))
	await _frames(6)
	return scroll.get_global_rect().has_point(strip.get_global_transform() * r.get_center())


## 名为 row_name 的行里名为 label_name 的标签
func _label_in(row_name: String, label_name: String) -> Label:
	var row := _find(row_name)
	if row == null or row.get_node_or_null(label_name) == null:
		return null
	return row.get_node(label_name) as Label


## 控件（或它的中心）此刻在右栏滚动区的视野里
func _in_view(control: Control) -> bool:
	var scroll := _find("DetailScroll") as ScrollContainer
	return control != null and scroll != null \
			and scroll.get_global_rect().has_point(control.get_global_rect().get_center())


## 在办的新楼施工单 [{type, side, …}]（队列序）
func _shell_orders() -> Array:
	var out: Array = []
	for o in _api.get_build_orders():
		if String(o.get("kind", "")) == "shell":
			out.append(o)
	return out


## 产地场地堆合计（判空态注脚该不该在：0 ＝三块空板之一）
func _buffers_sum() -> float:
	var sum := 0.0
	for key in _api.get_buffers():
		sum += float(_api.get_buffers()[key])
	return sum


func _check(what: String, ok: bool) -> void:
	_checks += 1
	if not ok:
		_fails += 1
	print("[OK]  " if ok else "[FAIL]", " ", what)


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


## 只存某控件区域（1:1 原像素，不缩放）：对话判读局部（闪光行 / 置灰右栏）用，避免整页缩到看不清。
func _shot_region(shot_name: String, control: Control) -> void:
	if control == null or not is_instance_valid(control):
		push_error("[OrgCivicShots] 局部截图目标缺失：%s" % shot_name)
		return
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var scale := Vector2(img.get_size()) / get_viewport().get_visible_rect().size
	var r := control.get_global_rect()
	var src := Rect2i(Vector2i((r.position * scale).floor()), Vector2i((r.size * scale).floor()))
	src = src.intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	if src.size.x < 4 or src.size.y < 4:
		push_error("[OrgCivicShots] 局部截图区域为空：%s -> %s" % [shot_name, str(src)])
		return
	var path := "%s%s.png" % [_out_dir, shot_name]
	img.get_region(src).save_png(path)
	print("[OrgCivicShots] %s -> %s (%dx%d)" % [shot_name, path, src.size.x, src.size.y])
