extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费；独立跑无消费者）
signal test_done(code: int)
## 集成测试：容器窗口（ContainerScreen）与统一模态栈（UIModalStack）的配合。
##
## 背景：EU-4 的出图自检台与字号单测都是裸树（没有 UIRoot / 模态栈），栈这条路
## 当时是临时脚本核对的，本套件把它固化。夹具 = 真实 UIModalStack + 假 UIRoot
## （ContainerScreen 经 "ui_root" group 通道定位它拿栈）；容器屏裸造、
## setup(null, svc)，服务桩照 tests/unit/test_inventory_ui_tokens.gd 的 FakeService
## ——裸桩不桥接 bag 信号，这里照 InventoryService.setup 补
## bag.contents_changed → inventory_changed 转发桥，窗外改背包才有刷新锚点。
##
## 运行：
##   godot --headless --path stick-world res://tests/integration/test_container_modal_stack.tscn -- --fresh-start
##
## 覆盖（container_screen.gd 头注「与模态栈的契约」）：
##   1. open_with 后栈顶层是它、屏可见（拿到栈就 push 到 CONTAINER 层）
##   2. 合成点击关窗钮 → 屏不可见、栈里不再有它（关窗钮走栈退层）
##   3. 栈顶 handle_escape() → 同上（ESC 由栈退栈，pop 调本窗的 close）
##   4. 先压下层模态再 open_with → 容器屏在下层之上（栈序，下层被盖住）
##   5. 窗外改背包（bag 变动经桥发 inventory_changed）→ 帧末两栏列表跟着刷

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const TestHelpers := preload("res://tests/core/test_helpers.gd")
const ContainerScreenScript := preload("res://modules/inventory/ui/container_screen.gd")
const PlayerInventoryScript := preload("res://modules/inventory/scripts/player_inventory.gd")
const ItemContainerScript := preload("res://modules/items/core/item_container.gd")
const ModalStackScript := preload("res://modules/ui_global/scripts/ui_modal_stack.gd")

const LAYER_CONTAINER: int = ModalStackScript.Layer.CONTAINER
const LAYER_INVENTORY: int = ModalStackScript.Layer.INVENTORY
## 两栏（工装 find_row / column_head 指定查哪一栏）
var Col: Dictionary = ContainerScreenScript.Column


## 背包窗口服务桩（ContainerScreen 只消费 service.inventory，同字号单测）
class FakeService extends Node:
	var inventory: RefCounted = null


## 假 UIRoot：ContainerScreen 经 group "ui_root" 找它拿模态栈（真 UIRoot 最小替身）
class FakeUiRoot extends Node:
	var stack: UIModalStack = null
	func get_modal_stack() -> UIModalStack:
		return stack


var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("容器×模态栈: open_with 入栈并在栈顶、屏可见", _test_open_with_pushes_top, true)
	_runner.add_test("容器×模态栈: 合成点击关窗钮退栈关窗", _test_close_button_click, true)
	_runner.add_test("容器×模态栈: 栈顶 handle_escape 退栈关窗", _test_escape_pops_top, true)
	_runner.add_test("容器×模态栈: 容器屏压住下层模态（栈序）", _test_container_over_lower_modal, true)
	_runner.add_test("容器×模态栈: 窗外改背包 → 帧末两栏跟着刷", _test_outside_bag_change_refreshes, true)
	_run_tests_async()


func _run_tests_async() -> void:
	await _runner.run_async()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


# ─────────────────────────────── 夹具 ────────────────────────────────

## 一条用例一套夹具（tests/README 硬规矩：用例自建自毁）。节点全登记 track_node，
## 用例结束由 runner 逆序释放——夹具不跨用例残留，group 通道不会被上个用例污染。
## 播种：背包 {石头 1, 绷带 2} = 2 项；外部容器 {绷带 4} = 1 项。
func _fixture() -> Dictionary:
	var ui_root := FakeUiRoot.new()
	add_child(ui_root)
	ui_root.add_to_group("ui_root")
	var stack: UIModalStack = ModalStackScript.new()
	ui_root.add_child(stack)
	ui_root.stack = stack
	var svc := FakeService.new()
	add_child(svc)
	svc.inventory = PlayerInventoryScript.new()
	svc.inventory.add_item(&"mat_stone", 1)
	svc.inventory.add_item(&"con_bandage", 2)
	_bridge_bag_signals(svc)
	var external: ItemContainer = ItemContainerScript.new()
	external.add(&"con_bandage", 4)
	var screen: Control = ContainerScreenScript.new()
	add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.setup(null, svc)
	_runner.track_node(ui_root)
	_runner.track_node(svc)
	_runner.track_node(screen)
	_runner.track_resource(external)
	return {
		"stack": stack, "svc": svc, "inventory": svc.inventory,
		"external": external, "screen": screen,
	}


## 照 InventoryService._on_bag_contents_changed 的转发桥：裸桩没有它，bag 的改动
## 不会变成 inventory_changed（真游戏里桥挂在服务上）
func _bridge_bag_signals(svc: FakeService) -> void:
	(svc.inventory.bag as Object).connect("contents_changed",
			func() -> void: (svc.inventory as Object).emit_signal("inventory_changed"))


## 真实 GUI 分发路径的合成点击（Viewport.push_input → 命中控件），不碰系统鼠标。
## 先推一帧鼠标移动：真实点击前指针必先到位，且 BaseButton 只有 hovering 才在
## 抬起时发 pressed（没悬停历史 = 点了也不响）。
func _click(at: Vector2) -> void:
	var move := InputEventMouseMotion.new()
	move.position = at
	move.global_position = at
	get_viewport().push_input(move, true)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = at
	press.global_position = at
	get_viewport().push_input(press, true)
	var release: InputEventMouseButton = press.duplicate()
	release.pressed = false
	get_viewport().push_input(release, true)


## 某栏栏头件数文案（"N 项" / 空）
func _count(screen: Control, column: int) -> String:
	return (screen.column_head(column)[1] as Label).text


## 把指针推到控件中心并报是否悬停命中（等布局稳定的判据：rect 早于父链布局
## 完成就有尺寸，钮心悬停命中才算几何真的就位）
func _hover_center(c: Control) -> bool:
	var at: Vector2 = c.get_global_rect().get_center()
	var mm := InputEventMouseMotion.new()
	mm.position = at
	mm.global_position = at
	get_viewport().push_input(mm, true)
	return c.is_hovered()


# ─────────────────────────────── ① open_with 入栈 ────────────────────────────────

func _test_open_with_pushes_top() -> void:
	var f := _fixture()
	var screen: Control = f.screen
	var stack: UIModalStack = f.stack
	_runner.assert_false(screen.visible, "前置：装配后窗口应藏着")
	screen.open_with(f.external, "村口仓库")
	_runner.assert_true(stack.top() == screen, "open_with 后栈顶层应是容器屏")
	_runner.assert_equal(stack.top_layer(), LAYER_CONTAINER, "顶层键应是 CONTAINER")
	_runner.assert_true(screen.visible, "open_with 后屏应可见")
	stack.clear()


# ─────────────────────────────── ② 合成点击关窗钮 ────────────────────────────────

func _test_close_button_click() -> void:
	var f := _fixture()
	var screen: Control = f.screen
	var stack: UIModalStack = f.stack
	screen.open_with(f.external, "村口仓库")
	var btn: Button = screen.close_button()
	var laid_out: bool = await TestHelpers.await_condition(
			func() -> bool: return _hover_center(btn), 2.0, "关窗钮布局就位")
	_runner.assert_true(laid_out, "关窗钮心应悬停命中（布局就位，点击才有落点）")
	_click(btn.get_global_rect().get_center())
	var closed: bool = await TestHelpers.await_condition(
			func() -> bool: return not stack.is_any_open(), 2.0, "合成点击关窗钮退栈")
	_runner.assert_true(closed, "点击关窗钮应退栈关窗")
	_runner.assert_false(screen.is_open(), "点击后屏应不可见")
	_runner.assert_false(stack.is_open(LAYER_CONTAINER), "栈里不应再有容器屏")
	stack.clear()


# ─────────────────────────────── ③ 栈顶 ESC ────────────────────────────────

func _test_escape_pops_top() -> void:
	var f := _fixture()
	var screen: Control = f.screen
	var stack: UIModalStack = f.stack
	screen.open_with(f.external, "村口仓库")
	_runner.assert_true(stack.is_open(LAYER_CONTAINER), "前置：容器屏应在栈中")
	var handled: bool = stack.handle_escape()
	_runner.assert_true(handled, "栈顶是容器屏时 handle_escape 应消费")
	_runner.assert_false(screen.is_open(), "ESC 后屏应不可见")
	_runner.assert_false(stack.is_open(LAYER_CONTAINER), "ESC 后栈里不应再有容器屏")
	_runner.assert_false(stack.is_any_open(), "栈应退空")


# ─────────────────────────────── ④ 栈序：容器压住下层 ────────────────────────────────

func _test_container_over_lower_modal() -> void:
	var f := _fixture()
	var screen: Control = f.screen
	var stack: UIModalStack = f.stack
	var lower := Control.new()
	add_child(lower)
	stack.push(lower, LAYER_INVENTORY)
	_runner.assert_true(stack.is_open(LAYER_INVENTORY), "前置：下层模态应已入栈")
	_runner.assert_true(lower.visible, "前置：下层模态应可见")
	screen.open_with(f.external, "翻检遗物")
	_runner.assert_true(stack.top() == screen, "容器屏应在下层模态之上（栈顶）")
	_runner.assert_equal(stack.get_entry(LAYER_INVENTORY), lower, "下层模态应仍在栈中")
	_runner.assert_false(lower.visible, "容器屏入栈应盖住下层模态（防双重遮罩）")
	_runner.assert_true(screen.visible, "容器屏应可见")
	stack.clear()


# ─────────────────────────────── ⑤ 窗外改背包跟着刷 ────────────────────────────────

func _test_outside_bag_change_refreshes() -> void:
	var f := _fixture()
	var screen: Control = f.screen
	var stack: UIModalStack = f.stack
	screen.open_with(f.external, "村口仓库")
	_runner.assert_equal(_count(screen, Col.CONTAINER), "1 项", "前置：容器栏应 1 项（绷带）")
	_runner.assert_equal(_count(screen, Col.BAG), "2 项", "前置：背包栏应 2 项（石头/绷带）")
	# 窗外改动：外部容器直接 add（不经窗口无信号），背包 add_item 经桥发 inventory_changed。
	# 两侧都添新 def（条目数才变：往既有堆上并数量不减项数）
	f.external.add(&"mat_stone", 3)
	f.inventory.add_item(&"mat_iron", 5)
	_runner.assert_equal(_count(screen, Col.BAG), "2 项", "窗外改动合并到帧末一刷，当帧还没刷")
	var refreshed: bool = await TestHelpers.await_condition(
			func() -> bool: return _count(screen, Col.BAG) == "3 项", 2.0, "背包栏帧末跟着刷")
	_runner.assert_true(refreshed, "窗外改背包 → 背包栏跟着刷（铁料入列 → 3 项）")
	_runner.assert_equal(_count(screen, Col.CONTAINER), "2 项", "容器栏同一刷跟着重建（石头入列 → 2 项）")
	_runner.assert_not_null(screen.find_row(&"mat_stone", 1, Col.CONTAINER), "容器栏列表应有石头行")
	_runner.assert_not_null(screen.find_row(&"mat_iron", 1, Col.BAG), "背包栏列表应有铁料行")
	stack.clear()
