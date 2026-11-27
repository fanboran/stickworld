class_name ContainerScreen
extends Control
## 容器交互窗口（翻包「翻检遗物」/ 村仓「村口仓库」共用；UIModalStack.Layer.CONTAINER 同类单例）。
##
## 左栏 = 外部容器（ItemContainer 实例：尸体遗物是内存容器，村仓是 RegionStorage 视图，由
## open_with 注入，窗口标题随实例），右栏 = 玩家背包。两栏是同一张表：按分类分块（ItemGroup），
## 行用背包屏同一个场景（item_row.tscn）。点选经 ItemTransfer 原子转移——左键转 1 件、右键
## 整类转完；目标按单类 max_stack 截断，余量留源容器（列表制两侧都不出错态）。
## 分组与排序、行内文案全部取自 ItemPresenter（与背包界面同源）。
##
## 布局：骨架与全部几何声明在 container_screen.tscn（UI 布局单一真相源，与背包屏同一规格：
## 遮罩 → 占屏 80%×85% 的居中大面板 → 标题栏 / 操作提示 / 两栏）；本脚本只实例化分类块与行、
## 往场景里声明好的节点填内容。全屏根由装配器经 UIKit.full_rect() 创建
## （modules/inventory/setup.gd）。字号与颜色一律取 StickTokens（.tscn 引用不了常量，进树时
## 贴到 Label 上）。面板与按钮全是手绘控件族；本窗没有主行动钮，琥珀实底钮 0 个。
## 刷新：开窗、每次转移之后两栏一起重读；背包在窗外被改动（快捷键在暂停期照常触发，
## 如数字键用掉消耗品）时订阅 inventory_changed 跟着刷，同背包屏。
##
## 与模态栈（UIModalStack）的契约：是个 CanvasItem、有 open / close。open_with 拿到栈就 push
## 到 CONTAINER 层（屏不可见时栈调 open；同层同类单例，开新容器替换旧绑定），拿不到栈
## （裸树 / 工装）就直接 open。ESC 由栈退栈（调本窗的 close）。关窗钮走栈：拿到栈就 pop
## 该层，拿不到就 close。

## 两栏骨架场景
const LAYOUT_SCENE: PackedScene = preload("res://modules/inventory/ui/container_screen.tscn")
const ROW_SCENE: PackedScene = preload("res://modules/inventory/ui/item_row.tscn")
const GROUP_SCENE: PackedScene = preload("res://modules/inventory/ui/item_group.tscn")

## 两栏（工装经 find_row / column_head 指定查哪一栏）
enum Column { CONTAINER, BAG }

# 骨架场景里的节点路径（相对骨架根）
const _P_DIM := "Dim"
const _P_TITLE := "Panel/Frame/TitleBar/Title"
const _P_CLOSE := "Panel/Frame/TitleBar/CloseButton"
const _P_HINT := "Panel/Frame/Hint"
const _COLUMN_ROOTS: Array[String] = [
	"Panel/Frame/Columns/Left",
	"Panel/Frame/Columns/Right",
]


## 一栏的列表件（节点来自骨架场景，栏名写死在场景里）。两栏各一份，下标 = Column。
class _Column:
	## 这一栏的行 → 玩家背包（容器栏）；false = 行 → 外部容器（背包栏）
	var to_player: bool = false
	## 该栏此刻的行（重建时整批换掉；工装 find_row 用）
	var rows: Array[ItemRow] = []
	var scroll: ScrollContainer = null
	var list: VBoxContainer = null
	var count: Label = null
	var empty: Label = null


var _inv: PlayerInventory = null
var _external: ItemContainer = null
var _layout: Control = null
var _title: Label = null
var _columns: Array[_Column] = []
## 帧末那一刷是否还挂着（refresh 自己清掉：转移后立刻刷过，帧末那次就落空）
var _refresh_queued: bool = false


func _ready() -> void:
	# 模态骨架自声明 ALWAYS：窗口打开即暂停，面板要在总闸落下后仍可交互
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_build_layout()


## 装配入口（setup.gd / 工装：先挂树再调）
func setup(_game_root: Node, service: Node) -> void:
	_inv = service.inventory
	_build_layout()
	_inv.inventory_changed.connect(queue_refresh)


# ─────────────────────────────── 开关 ────────────────────────────────

## 打开并绑定外部容器（同类单例：开新容器替换旧绑定）
func open_with(external: ItemContainer, title: String) -> void:
	_external = external
	_title.text = title
	refresh()
	var stack := _modal_stack()
	if stack != null:
		stack.push(self, UIModalStack.Layer.CONTAINER)
	else:
		open()


func open() -> void:
	visible = true


func close() -> void:
	_external = null
	visible = false


func is_open() -> bool:
	return visible


# ─────────────────────────────── 骨架 ────────────────────────────────

## 实例化两栏骨架并接线（幂等：_ready 与 setup 谁先到都只建一次）
func _build_layout() -> void:
	if _layout != null:
		return
	_layout = LAYOUT_SCENE.instantiate() as Control
	_layout.name = "Layout"
	add_child(_layout)
	_title = _layout.get_node(_P_TITLE) as Label
	for i in _COLUMN_ROOTS.size():
		var col := _Column.new()
		col.to_player = i == Column.CONTAINER
		col.count = _layout.get_node(_COLUMN_ROOTS[i] + "/Head/Count")
		col.scroll = _layout.get_node(_COLUMN_ROOTS[i] + "/Scroll")
		col.list = _layout.get_node(_COLUMN_ROOTS[i] + "/Scroll/List")
		col.empty = _layout.get_node(_COLUMN_ROOTS[i] + "/Empty")
		_columns.append(col)
	_type_labels()
	var close_button := _layout.get_node(_P_CLOSE) as Button
	close_button.pressed.connect(_on_close_pressed)
	InvUiType.button_feel(close_button, true)


## 场景里写死的那些字：字号与颜色从 Token 贴（与背包屏同一套档位）
func _type_labels() -> void:
	InvUiType.label(_title, StickTokens.FONT_TITLE)
	InvUiType.label(_layout.get_node(_P_HINT) as Label, StickTokens.FONT_HINT, StickTokens.TEXT_DIM)
	for i in _columns.size():
		InvUiType.label(_layout.get_node(_COLUMN_ROOTS[i] + "/Head/ColTitle") as Label,
				StickTokens.FONT_SECTION)
		InvUiType.label(_columns[i].count, StickTokens.FONT_BODY, StickTokens.TEXT_DIM)
		InvUiType.label(_columns[i].empty, StickTokens.FONT_HINT, StickTokens.TEXT_DIM)


## 关窗钮：走栈退层（栈簿记与真实显隐同步，pop 会调本窗的 close）；没有栈（裸树 / 工装）
## 或本窗不在该层时直接关——钮点下去窗口必须关得掉
func _on_close_pressed() -> void:
	var stack := _modal_stack()
	if stack != null:
		stack.pop(UIModalStack.Layer.CONTAINER)
	if is_open():
		close()


# ─────────────────────────────── 刷新 ────────────────────────────────

## 背包在窗外被改动：合并到帧末一刷；窗关着时不刷（开窗必刷）
func queue_refresh() -> void:
	if not visible or _refresh_queued:
		return
	_refresh_queued = true
	_flush_refresh.call_deferred()


func _flush_refresh() -> void:
	if _refresh_queued:
		refresh()


## 两栏一起重读：开窗、每次转移之后（转完两栏一起刷新）、背包在窗外被改动
func refresh() -> void:
	_refresh_queued = false
	if _inv == null:
		return
	_rebuild_column(_columns[Column.CONTAINER], _external)
	_rebuild_column(_columns[Column.BAG], _inv.bag)


## 一栏列表重建：按 分组 → 部位 → 材质 → 名称 → 品质 排成一张表（排序与分组在
## ItemPresenter），分类块标题带件数。栏头件数 = 条目数（同背包屏）；空栏收起滚动区、
## 改显示「空空如也」。
func _rebuild_column(col: _Column, container: ItemContainer) -> void:
	col.rows.clear()
	for child in col.list.get_children():
		col.list.remove_child(child)
		child.queue_free()
	var entries: Array = [] if container == null else ItemPresenter.sort_entries(container.entries())
	col.count.text = "" if entries.is_empty() else "%d 项" % entries.size()
	col.scroll.visible = not entries.is_empty()
	col.empty.visible = entries.is_empty()
	if entries.is_empty():
		return
	var counts: Dictionary = {}
	for e: Dictionary in entries:
		var g: int = ItemPresenter.group_index((e["def"] as ItemDef).category)
		counts[g] = int(counts.get(g, 0)) + 1
	var group: ItemGroup = null
	var last_group: int = -1
	for e: Dictionary in entries:
		var def: ItemDef = e["def"]
		var g: int = ItemPresenter.group_index(def.category)
		if g != last_group:
			group = GROUP_SCENE.instantiate() as ItemGroup
			col.list.add_child(group)
			group.set_title("%s（%d）" % [ItemPresenter.group_name(def.category), counts[g]])
			last_group = g
		col.rows.append(_make_row(group.rows_box(), e, col))


## 造一行并接上转移：左键转 1 件、右键转该行这一堆（整类）。方向看行在哪一栏
func _make_row(box: VBoxContainer, e: Dictionary, col: _Column) -> ItemRow:
	var qual: int = int(e.get("qual", ItemQuality.NORMAL))
	var count: int = int(e["count"])
	var row: ItemRow = ROW_SCENE.instantiate() as ItemRow
	box.add_child(row)
	row.setup(e["def_id"], qual, count)
	row.left_clicked.connect(_on_transfer.bind(1, col))
	row.right_clicked.connect(_on_transfer.bind(qual, count, col))
	return row


# ─────────────────────────────── 转移 ────────────────────────────────

## 转移 count 件 (def_id, qual)：容器栏的行 → 玩家背包，背包栏的行 → 外部容器。
## 目标满了转不动 = 拒绝音；转动了 = 点击音（即时反馈）。转完两栏一起重读。
func _on_transfer(def_id: StringName, qual: int, count: int, col: _Column) -> void:
	if _external == null or _inv == null:
		return
	var left: int = 0
	if col.to_player:
		left = ItemTransfer.move(_external, _inv.bag, def_id, count, qual)
	else:
		left = ItemTransfer.move(_inv.bag, _external, def_id, count, qual)
	InvUiType.sfx("ui_click" if left < count else "ui_denied")
	refresh()


# ─────────────────────────────── 工装入口 ────────────────────────────────

## 某一栏列表里 (def_id, qual) 那一行（找不到返回 null；工装用）
func find_row(def_id: StringName, qual: int, column: int = Column.CONTAINER) -> ItemRow:
	for row in _columns[column].rows:
		if row.def_id == def_id and row.qual == qual:
			return row
	return null


## 某一栏的栏头 [栏名 Label, 件数 Label]（工装用）
func column_head(column: int) -> Array:
	return [_layout.get_node(_COLUMN_ROOTS[column] + "/Head/ColTitle"), _columns[column].count]


## 遮罩（工装用：验窗口带遮罩且铺满视口）
func dim() -> Control:
	return _layout.get_node(_P_DIM) as Control


## 关闭钮（工装用真实点击关窗）
func close_button() -> Button:
	return _layout.get_node(_P_CLOSE) as Button


# ─────────────────────────────── 内部 ────────────────────────────────

func _modal_stack() -> UIModalStack:
	# UIRoot 经注册 group 通道定位（勿全树扫描）；无 UIRoot（裸树/测试）走空值分支
	var tree := get_tree()
	if tree == null:
		return null
	var ui_root: Node = tree.get_first_node_in_group("ui_root")
	if ui_root != null and ui_root.has_method("get_modal_stack"):
		return ui_root.get_modal_stack()
	return null
