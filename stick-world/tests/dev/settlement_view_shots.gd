extends Node
## settlement_view_shots.gd —— 聚落管理面板五视图验收出图（tests/dev 工装）。
##
## 职责：造一份完全体样板经济（EconomyAPI.load_demo），把面板五个视图各切一遍
## （组织 / 生产 / 城市 / 库存 / 总览），等过渡落定后各截一张 1920×1080。
## 场景即真相：UIRoot 场景装配 + SettlementPanel 走 UIKit.full_rect 进 ModalOverlay 槽
## （与 world 的 economy_bootstrap 同路）；本脚本只造状态、切页、拍照，不驱动鼠标。
##
## 固定跑法（带窗——headless 是哑渲染截不出图；经 tools/dev/shot.sh 起在不可见桌面上，静音、不占屏、不抢焦点）::
##   bash tools/dev/shot.sh res://tests/dev/settlement_view_shots.tscn -- [--out=<绝对目录>] [--scroll=<px>] [--state=<态>]
## `--scroll` 用于长页下半段（生产页锻造坊 10 道工序一屏截不下）：同一视图出顶部与
## 滚动后各一张，两目录对照看。
## `--state` 换夹具（空态走查用）：demo＝样板 t=0（现有夹具，全建齐但还没产出）/ live＝样板推进 24 时
## （跑起来了）/ start＝刚开局（`setup`，只有组织页开）/ dept＝只建了生产局（`setup` + 生产局成编制）/
## bare＝开局只把「运输」「情报」槽派了人（两页解锁但没有对应的队 / 局——空态最全的样子）。
## 非 demo 态里被门控锁住的页照样跳过（页签点不进去，锁因在页签行内提示里），不算失败。
##
## 产物：仓库根 temp/shots_org/<序号_视图>.png（gitignored；在 res:// 之外，不生 .import），
## 每张打一行绝对路径。
##
## 冒烟（--smoke，配 --headless）：不出图，只把五个视图各建一遍——单测不装配宿主与
## 各页视图脚本，这里补「五个视图都建得出内容」这一道：页空 / 页被锁 / 内核未初始化
## 任一出现＝退出码 1（脚本层报错看进程输出里的 SCRIPT ERROR）。

const OUT_DEFAULT := "res://../temp/shots_org"
const SIZE := Vector2i(1920, 1080)
## 出图清单（顺序即页签序）；tab = 页签 id（settlement_gate.TABS）
const SHOTS := [
	{"tab": "org", "name": "01_org"},
	{"tab": "prod", "name": "02_production"},
	{"tab": "build", "name": "03_city"},
	{"tab": "haul", "name": "04_stock"},
	{"tab": "intel", "name": "05_overview"},
]
## 首开落定：顶栏操作位首见淡入（T_PANEL×2）+ 页签条解锁度收敛（≈1s）
const SETTLE_OPEN := 1.6
## 切页落定：旧页快照交叉淡出（T_PANEL×1.5）+ 活绑定回填（节拍 0.1s）
const SETTLE_TAB := 0.8

const UiRootScene := preload("res://modules/ui_global/scenes/ui_root.tscn")
const PanelScript := preload("res://modules/economy/ui/settlement_panel.gd")
const ApiScript := preload("res://modules/economy/api.gd")
const Gate := preload("res://modules/economy/ui/settlement_gate.gd")

var _out_dir := ""
var _smoke := false
## 夹具态：demo / live / start / dept（见头注）
var _state := "demo"
## 页面纵向滚动位置（px；0 = 顶部）。生产页的工序卡随工序数变长（锻造坊 10 道），
## 一屏截不下时用 `--scroll=N` 出下半段，验收时上下两张一起看。
var _scroll_px := 0
var _api: Node = null
var _panel: Control = null
var _fails: Array[String] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_parse_args()
	var shots := 0
	if not _smoke:
		await _ensure_window_px(SIZE)
	await _settle(0.3)
	var ui: CanvasLayer = UiRootScene.instantiate()
	add_child(ui)
	await _settle(0.3)
	_api = ApiScript.new()
	_api.name = "EconomyAPI"
	add_child(_api)
	_load_state()
	var fake := Node.new()
	fake.name = "FakeGameRoot"
	fake.set_meta("api", _api)
	add_child(fake)
	_panel = UIKit.full_rect(PanelScript, "SettlementPanel")
	ui.add_to_slot("ModalOverlay", _panel)
	_panel.setup(fake)
	_panel.open()
	await _settle(SETTLE_OPEN)
	for shot: Dictionary in SHOTS:
		shots += await _shoot(String(shot["tab"]), String(shot["name"]))
	if _fails.is_empty():
		print("[SettlementViewShots] %s %d / %d 个视图正常 -> %s" % [
				"冒烟通过" if _smoke else "出图完成", shots, SHOTS.size(), _out_dir])
		get_tree().quit(0)
	else:
		for f in _fails:
			push_error("[SettlementViewShots] " + f)
		get_tree().quit(1)


func _parse_args() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out_dir = a.get_slice("=", 1)
		elif a.begins_with("--scroll="):
			_scroll_px = int(a.get_slice("=", 1))
		elif a.begins_with("--state="):
			_state = a.get_slice("=", 1)
		elif a == "--smoke":
			_smoke = true
	if _out_dir.is_empty():
		_out_dir = OUT_DEFAULT
	_out_dir = ProjectSettings.globalize_path(_out_dir).replace("\\", "/")
	if not _smoke:
		DirAccess.make_dir_recursive_absolute(_out_dir)


## 夹具：五种态见头注。dept 走真链路（任命根组织「生产」槽 → 下达筹建 → 推进 3.5 时成编制），
## 与 org_civic_shots 的开局段同一路径——只改组织态、不动建筑，生产页因此是「有局没有线」；
## bare 只派「运输」「情报」两槽（两页解锁、队 / 局都没有），是空态最全的样子。
func _load_state() -> void:
	match _state:
		"start":
			_api.setup(20261124)
		"dept":
			_api.setup(20261124)
			_api.put_best("o001", "生产")
			_api.start_org_task("o001", "生产", "production_bureau")
			_api.advance(3.5)
		"bare":
			# 只派岗、不筹建：两页解锁，但运输队 / 情报局都不存在——空态最全的样子
			_api.setup(20261124)
			_api.put_best("o001", "运输")
			_api.put_best("o001", "情报")
		"live":
			_api.load_demo()
			_api.advance(24.0)
		_:
			_api.load_demo()


## 单个视图：页签须已解锁 → 切页 → 等落定 → 验页面建出内容 →（带窗）拍照。
## 非 demo 态里锁着的页点不进去（页签只在原位提示原因），不出图也不记失败——「为什么空、去哪开」
## 由页签的行内提示承担；demo / live 态锁页才是异常。
## 返回 1 = 正常出图 / 冒烟通过；0 = 没出图（锁页跳过或记了失败）——末行「N / M 个视图正常」只数 1。
func _shoot(tab_id: String, shot_name: String) -> int:
	var state: Dictionary = Gate.tab_state(_api, tab_id)
	if not bool(state["unlocked"]):
		if _state in ["demo", "live"]:
			_fails.append("%s 页未解锁，无法出图：%s" % [tab_id, String(state.get("reason", ""))])
			return 0
		print("[SettlementViewShots] %s 页上锁（%s），跳过出图" % [tab_id, String(state.get("reason", ""))])
		return 0
	_panel.set_tab(tab_id)
	await _settle(SETTLE_TAB)
	var page: Control = _panel.find_child("Page", true, false) as Control
	var veil: Control = _panel.find_child("Veil", true, false) as Control
	if page == null or page.get_child_count() == 0:
		_fails.append("%s 页建不出内容（Page 为空）" % tab_id)
		return 0
	if veil != null and veil.visible:
		_fails.append("%s 页被锁页蒙版盖住" % tab_id)
		return 0
	if _smoke:
		print("[SettlementViewShots] 冒烟 %s 页节点 %d" % [tab_id, page.get_child_count()])
		return 1
	if _scroll_px > 0:
		for sc in page.find_children("*", "ScrollContainer", true, false):
			(sc as ScrollContainer).scroll_vertical = _scroll_px
		await _settle(0.2)   # 让滚动先落到下一帧再截
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img.get_width() != SIZE.x or img.get_height() != SIZE.y:
		_fails.append("%s 截图像素 %d×%d，不是 %d×%d" % [shot_name, img.get_width(), img.get_height(), SIZE.x, SIZE.y])
		return 0
	var path := _out_dir.path_join(shot_name + ".png")
	var err := img.save_png(path)
	if err != OK:
		_fails.append("%s 写盘失败（err=%d）" % [path, err])
		return 0
	print("[SettlementViewShots] %s -> %s" % [shot_name, path])
	return 1


func _settle(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


## 把窗口内容区钉到目标像素（验收图须精确 1920×1080）：先按目标设窗，再按
## 实测视口与窗口尺寸差（标题栏等装饰）补差重设。
func _ensure_window_px(target: Vector2i) -> void:
	get_window().mode = Window.MODE_WINDOWED
	DisplayServer.window_set_size(target)
	await _settle(0.25)
	var vp := Vector2i(get_viewport().get_visible_rect().size)
	if vp != target:
		DisplayServer.window_set_size(Vector2i(DisplayServer.window_get_size()) + target - vp)
		await _settle(0.25)
