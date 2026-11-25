class_name StickWindow
extends Control
## 非模态浮动窗口基类 —— 4 种弹窗行为模板之一（FLOATING / DOCK / POPOVER）。
##
## 与 StickScreen（排他模态）相对：**本类不画全屏遮罩**、不挡游戏、可与其他页面元素交互。
## 行为（PanelBehavior 见 docs/技术/UI/弹窗与模态.md §五）：
##   FLOATING  可拖动标题栏、位置自由（编制管理、工具窗）
##   DOCK      固定停靠屏幕角落（建造菜单）
##   POPOVER   跟随锚点弹出、点击面板外自动关闭（下拉/选择器/提示）
##
## 子类：设 window_size / window_title / behavior → _build_window() → _build_content() 填内容。
## ESC 关闭自身（handled，不触发 GameRoot 暂停菜单）。

enum Behavior { FLOATING, DOCK, POPOVER }

# ─────────────────────────────── 参数 ────────────────────────────────
@export var window_size := Vector2(640, 480)
@export var window_title := ""
@export var behavior := Behavior.FLOATING
## POPOVER 锚点（屏幕坐标）
@export var anchor_pos := Vector2(200, 200)
## DOCK 停靠角（默认右上；四角可选，停靠后统一夹进安全矩形避让常驻 HUD）
@export var dock_corner := StickKit.Corner.TOP_RIGHT

# ─────────────────────────────── 内部节点 ────────────────────────────────
var _panel: PanelContainer = null
## 标题栏文字（子类可经 set_title 动态改，如对话窗显示当前人物名）
var _title_label: Label = null
## 内容区（子类往这里加控件）
var _body: VBoxContainer = null

var _dragging := false
var _drag_offset := Vector2.ZERO


func _ready() -> void:
	visible = false


## 构建窗口骨架（无遮罩、可交互、FLOATING 可拖动标题栏）
func _build_window() -> void:
	# 根不拦截鼠标 → 面板外事件穿透到游戏（可交互）
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel = StickKit.panel(self, SketchPanel.Tone.DARK)  # 内部已挂载
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.custom_minimum_size = window_size
	_position_panel()
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	_panel.add_child(vbox)
	# 标题栏（拖动把手 + 关闭）：与 StickScreen 同档标题字号（FONT_TITLE），
	# 浮动窗口的标题也是"面板大标题"，不因载体不同降成正文尺寸
	var title_bar := HBoxContainer.new()
	title_bar.custom_minimum_size = Vector2(0, 34)
	vbox.add_child(title_bar)
	var title := Label.new()
	title.text = window_title
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", StickTokens.FONT_TITLE)
	title_bar.add_child(title)
	_title_label = title
	if behavior == Behavior.FLOATING:
		title_bar.gui_input.connect(_on_title_input)
	var close_btn := StickKit.auto_button(title_bar, "✕", close,
			StickKit.ButtonKind.NORMAL, 30.0)
	close_btn.custom_minimum_size = Vector2(30, 30)
	# 内容区
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 8)
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_body)
	_build_content()


## 子类实现：往 _body 添加内容
func _build_content() -> void:
	pass


## 初始定位（FLOATING 居中；DOCK 停靠；POPOVER 锚点）
## 三种行为一律夹进安全矩形（HUD 顶栏/材料条/底栏避让），
## 防"弹窗盖住常驻 HUD 按钮"（StickKit.safe_rect 单一真相源，见 docs/技术/UI/布局规则与AI自检.md）。
## DOCK 也夹紧：角落停靠只定"贴哪条边"，HUD 预留区（如底部模式面板 88px、
## 顶部时钟区）由安全矩形统一推开——停靠角与 HUD 防撞不必二选一。
func _position_panel() -> void:
	var vp := get_viewport().get_visible_rect() if get_viewport() != null else Rect2(0, 0, 1920, 1080)
	match behavior:
		Behavior.DOCK:
			# 纯 position 停靠（不设 anchor）：后续 _clamp_into_safe_rect 也是
			# position 语义，避免 anchor 与 position setter 混用失效（布局规则 §9.1）
			var m := StickTokens.SCREEN_MARGIN
			match dock_corner:
				StickKit.Corner.TOP_LEFT:
					_panel.position = Vector2(m, m)
				StickKit.Corner.TOP_RIGHT:
					_panel.position = Vector2(vp.size.x - window_size.x - m, m)
				StickKit.Corner.BOTTOM_LEFT:
					_panel.position = Vector2(m, vp.size.y - window_size.y - m)
				_:
					_panel.position = Vector2(vp.size.x - window_size.x - m, vp.size.y - window_size.y - m)
		Behavior.POPOVER:
			_panel.position = anchor_pos
		_:
			_panel.position = vp.size * 0.5 - window_size * 0.5
	# 尺寸定稿后（首次布局/resize）再夹一次，确保真实面板尺寸也落在安全区内
	if not _panel.resized.is_connected(_clamp_into_safe_rect):
		_panel.resized.connect(_clamp_into_safe_rect)
	_clamp_into_safe_rect()


## 把面板矩形夹进安全矩形（FLOATING/POPOVER）。拖动不触发（只监听 resized）。
func _clamp_into_safe_rect() -> void:
	if _panel == null or not is_instance_valid(_panel):
		return
	_panel.position = StickKit.clamp_to_safe_rect(self, Rect2(_panel.position, _panel.size)).position


# ─────────────────────────────── 拖动（FLOATING）────────────────────────────────

func _on_title_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_dragging = true
			_drag_offset = get_viewport().get_mouse_position() - _panel.position
		else:
			_dragging = false
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _dragging:
		_panel.position = get_viewport().get_mouse_position() - _drag_offset
		get_viewport().set_input_as_handled()


# ─────────────────────────────── 开关 ────────────────────────────────

## 动态改标题（标题栏在 _build_window 时已建好；未建时只更新字段，构建时生效）
func set_title(text: String) -> void:
	window_title = text
	if _title_label != null and is_instance_valid(_title_label):
		_title_label.text = text


func open() -> void:
	visible = true


func close() -> void:
	visible = false


func toggle() -> void:
	if visible:
		close()
	else:
		open()


func is_open() -> bool:
	return visible


## ESC 关闭自身；POPOVER 点击面板外关闭。均消费（不触发 GameRoot 暂停菜单）。
## **必须检查 visible**：本节点常驻场景树（如编制窗口挂 ModalOverlay），隐藏时若仍消费
## ESC 会把 GameRoot 的暂停菜单 ESC 吞掉（子节点 _unhandled_input 先于根节点执行）。
func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.is_echo() and event.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()
		return
	if behavior == Behavior.POPOVER and event is InputEventMouseButton and event.pressed:
		if not _panel.get_global_rect().has_point(get_viewport().get_mouse_position()):
			close()
