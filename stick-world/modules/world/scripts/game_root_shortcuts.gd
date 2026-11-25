extends RefCounted
## GameRoot 快捷键/模态助手 —— 无 class_name（经 game_root.gd const preload 引用）。
##
## 职责域：
##   快捷键全分派（动作表驱动：存读档/面板开关/快捷栏/暂停/ESC——绑定见
##   assets/config/input_actions.json）→ handle_shortcuts
##   ESC 统一模态栈逐层退栈（接管让位/暂停菜单兜底；战略图已并入层键）→ _handle_escape
##   模态面板开关公共路径（背包/设置菜单）→ toggle_inventory /
##   toggle_settings_menu / _toggle_modal_panel
##   Hotbar 物品格转发与帝国面板 → _use_hotbar_slot / _open_placeholder_panel
##
## 设计：面板/服务引用（_inventory_screen / _settings_menu_panel /
## _pause_menu_panel / inventory_service 等）全部留在宿主 GameRoot，本助手只承载
## 逻辑，经 _host 回引读写；宿主保留同名薄壳转发（ShortcutGate 转发与测试直调
## 的签名不变）。

var _host: GameRoot


func _init(host: GameRoot) -> void:
	_host = host


## 快捷键总入口（由子节点 ShortcutGate 转发，暂停期照常触发；宿主节点自身
## PAUSABLE，引擎暂停期 _unhandled_input 不再触发，故不经标准回调接入口）。
## 键判定走 InputBindings 动作表（assets/config/input_actions.json），
## is_action_pressed 默认过滤键盘重复(echo)——按住 E/空格等不再连发切换。
## ESC 例外保持裸键码（模态栈语义，自带 echo 过滤）。
func handle_shortcuts(event: InputEvent) -> void:
	# ── 滚轮（先于键盘过滤；09 文档 §二创始人定稿：接管态滚轮默认=切武器，
	#    Shift+滚轮=缩放放行给相机；非接管滚轮全放行=战略层缩放现状）──
	if event is InputEventMouseButton and event.pressed \
			and (event.button_index == MOUSE_BUTTON_WHEEL_UP \
			or event.button_index == MOUSE_BUTTON_WHEEL_DOWN):
		if _is_user_control_mode() and not event.shift_pressed:
			var dir: int = 1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1
			if _host.inventory_service != null \
					and _host.inventory_service.has_method("cycle_weapon"):
				_host.inventory_service.cycle_weapon(dir)
			_host.get_viewport().set_input_as_handled()
		return
	if not (event is InputEventKey) or not event.pressed:
		return
	var ek: InputEventKey = event as InputEventKey
	# F5 快速保存到槽位 0
	if event.is_action_pressed("common/quick_save"):
		_host.quick_save()
		_host.get_viewport().set_input_as_handled()
	# F9 快速读取槽位 0
	elif event.is_action_pressed("common/quick_load"):
		_host.quick_load()
		_host.get_viewport().set_input_as_handled()
	# Ctrl+S 打开/关闭存档面板
	elif event.is_action_pressed("common/save_panel"):
		_host.toggle_save_panel()
		_host.get_viewport().set_input_as_handled()
	# 功能面板快捷键（K/O/J/I/L → 真面板；未登记环境回退占位）
	elif event.is_action_pressed("world/panel_tech"):
		_open_placeholder_panel("tech_tree")
		_host.get_viewport().set_input_as_handled()
	elif event.is_action_pressed("world/panel_empire"):
		_open_placeholder_panel("empire_overview")
		_host.get_viewport().set_input_as_handled()
	elif event.is_action_pressed("world/panel_collection"):
		_open_placeholder_panel("collection")
		_host.get_viewport().set_input_as_handled()
	elif event.is_action_pressed("world/panel_codex"):
		_open_placeholder_panel("codex")
		_host.get_viewport().set_input_as_handled()
	elif event.is_action_pressed("world/panel_logistics"):
		_open_placeholder_panel("logistics")
		_host.get_viewport().set_input_as_handled()
	# V 开/关战报编年史
	elif event.is_action_pressed("world/panel_chronicle"):
		var cp: Control = _host.get_tree().get_first_node_in_group("chronicle_panel")
		if cp != null:
			if cp.visible:
				cp.close()
			else:
				cp.open()
		_host.get_viewport().set_input_as_handled()
	# C 开/关城镇公共层（AI 城打工/交易；非 AI 城由服务层提示拒绝）
	elif event.is_action_pressed("world/panel_town"):
		var pub: Node = _host.get_tree().get_first_node_in_group("public_layer_service")
		if pub != null and pub.has_method("toggle_panel"):
			pub.toggle_panel()
		_host.get_viewport().set_input_as_handled()
	# B 开/关聚落管理面板（经济内核正片操作面）
	elif event.is_action_pressed("world/panel_settlement"):
		var sp: Control = _host.get_tree().get_first_node_in_group("settlement_panel")
		if sp != null:
			if sp.visible:
				sp.close()
			else:
				sp.open()
				_notify_beginner_tip("settlement_panel")
		_host.get_viewport().set_input_as_handled()
	# E 开关背包（背包装备系统；其他模态打开时让位给 ESC 栈）
	elif event.is_action_pressed("world/open_inventory"):
		toggle_inventory()
		_host.get_viewport().set_input_as_handled()
	# 数字 1-9/0：使用 Hotbar 指派格（武器=换装/消耗品=使用；同 Hotbar 点击）
	elif event.is_action_pressed("world/hotbar_1"):
		_use_hotbar_slot(0)
		_host.get_viewport().set_input_as_handled()
	elif event.is_action_pressed("world/hotbar_2"):
		_use_hotbar_slot(1)
		_host.get_viewport().set_input_as_handled()
	elif event.is_action_pressed("world/hotbar_3"):
		_use_hotbar_slot(2)
		_host.get_viewport().set_input_as_handled()
	elif event.is_action_pressed("world/hotbar_4"):
		_use_hotbar_slot(3)
		_host.get_viewport().set_input_as_handled()
	elif event.is_action_pressed("world/hotbar_5"):
		_use_hotbar_slot(4)
		_host.get_viewport().set_input_as_handled()
	elif event.is_action_pressed("world/hotbar_6"):
		_use_hotbar_slot(5)
		_host.get_viewport().set_input_as_handled()
	elif event.is_action_pressed("world/hotbar_7"):
		_use_hotbar_slot(6)
		_host.get_viewport().set_input_as_handled()
	elif event.is_action_pressed("world/hotbar_8"):
		_use_hotbar_slot(7)
		_host.get_viewport().set_input_as_handled()
	elif event.is_action_pressed("world/hotbar_9"):
		_use_hotbar_slot(8)
		_host.get_viewport().set_input_as_handled()
	elif event.is_action_pressed("world/hotbar_0"):
		_use_hotbar_slot(9)
		_host.get_viewport().set_input_as_handled()
	# 空格切换暂停（Demo：战斗自动暂停后的直觉恢复键；模态打开时 ESC 栈优先，
	# 空格仅在世界层生效）
	elif event.is_action_pressed("common/toggle_pause"):
		if TimeManager != null:
			TimeManager.toggle_pause()
		_host.get_viewport().set_input_as_handled()
	# ESC：统一模态/暂停菜单栈控制（见 _handle_escape）
	elif ek.keycode == KEY_ESCAPE and not ek.is_echo():
		if _handle_escape():
			_host.get_viewport().set_input_as_handled()


## 是否处于 User Control 模式（滚轮切武器的门禁）
func _is_user_control_mode() -> bool:
	return _host.input_dispatcher != null \
			and _host.input_dispatcher.get_mode() == PlayerControlAPI.Mode.USER_CONTROL


## 打开/关闭设置菜单（左上角齿轮按钮 / 暂停菜单「设置」调用）。
## 经模态栈开合（层键 SETTINGS）；无栈环境回退面板自身 toggle。
func toggle_settings_menu() -> void:
	if _host._settings_menu_panel == null:
		return
	var stack := _get_modal_stack()
	if stack != null:
		if stack.is_open(UIModalStack.Layer.SETTINGS):
			stack.pop(UIModalStack.Layer.SETTINGS)
		else:
			stack.push(_host._settings_menu_panel, UIModalStack.Layer.SETTINGS)
	elif _host._settings_menu_panel.has_method("toggle"):
		_host._settings_menu_panel.toggle()


## 开关背包界面（E 键）：开着则关；其他模态开着则让位（ESC 先退栈）；
## 无模态则压栈打开（自动暂停 + 遮罩）。Hotbar 的 E 动作格同路。
func toggle_inventory() -> void:
	_toggle_modal_panel(_host._inventory_screen, UIModalStack.Layer.INVENTORY)


## 模态面板开关公共路径：开着关 / 其他模态开着让位 / 压栈打开
func _toggle_modal_panel(panel: Control, layer: int) -> void:
	if panel == null:
		return
	var stack := _get_modal_stack()
	if panel.is_open():
		if stack != null:
			stack.pop(layer)
		else:
			panel.close()
		return
	if stack != null:
		if stack.is_any_open():
			return
		stack.push(panel, layer)
	else:
		panel.open()


## 使用 Hotbar 指派格（数字键 1-9/0；转发背包服务：武器=换装、消耗品=使用）
func _use_hotbar_slot(index: int) -> void:
	if _host.inventory_service != null and _host.inventory_service.has_method("use_hotbar_slot"):
		_host.inventory_service.use_hotbar_slot(index)


## 打开帝国功能面板（预设 id 经 UIAPI 接管路由到业务模块真面板；
## 未登记环境回退 ui_global 占位内容）。快捷键（K/O/J/L）与顶栏共用此入口。
func _open_placeholder_panel(preset_id: String) -> void:
	if _host.ui_root == null:
		return
	var overlay: Control = _host.ui_root.get_slot("ModalOverlay")
	if overlay == null:
		return
	UIPlaceholderPanel.open_panel(overlay, preset_id)


## ESC 语义（统一模态栈逐层退栈）：有模态 → 退栈顶（设置→关设置、确认框→取消、
## 占位面板→关面板，逐层返回）；无模态 → 开暂停菜单。User Control 模式返回 false
## （ESC 留给退出接管，不消费）。返回是否已消费事件。
func _handle_escape() -> bool:
	if _host.input_dispatcher != null and _host.input_dispatcher.get_mode() == PlayerControlAPI.Mode.USER_CONTROL:
		return false
	# 模态栈统一退栈（强弱分级/战略图层键都归栈：强模态屏蔽、战略图自带下钻语义）
	var stack := _get_modal_stack()
	if stack != null and stack.handle_escape():
		return true
	# 无模态 → 开暂停菜单
	if _host._pause_menu_panel != null:
		if stack != null:
			stack.push(_host._pause_menu_panel, UIModalStack.Layer.PAUSE_MENU)
		else:
			_host._pause_menu_panel.open()
	return true


## 新手提示触发通知（提示服务按组挂载；未装配环境静默跳过，快捷键不因缺服务报错）
func _notify_beginner_tip(trigger: String) -> void:
	var tips: Node = _host.get_tree().get_first_node_in_group("beginner_tips_service")
	if tips != null and tips.has_method("notify_trigger"):
		tips.notify_trigger(trigger)


## 取 UIRoot 统一模态栈（无则 null）
func _get_modal_stack() -> UIModalStack:
	if _host.ui_root == null:
		return null
	return _host.ui_root.get_modal_stack()
