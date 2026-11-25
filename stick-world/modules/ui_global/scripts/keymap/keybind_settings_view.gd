class_name KeybindSettingsView
extends VBoxContainer
## 设置·按键页 —— 按域列出全部动作，点绑定格进入「按任意键」捕获态改绑。
##
## 数据源 = InputBindings（assets/config/input_actions.json + user:// 覆盖层）。
## 改绑即时生效：InputBindings.rebind 写覆盖层并重注册该动作 InputMap；
## 键鼠说明图/提示文案读同一份合并数据，因此自动跟上。
##
## 交互：
##   - 点绑定格 → 格子变琥珀「按键…」；按任意键/鼠标键替换该位，ESC 取消捕获
##   - 同域撞键 → 提示横幅列出冲突（跨域同键是模式态常态，不报）
##   - 行尾「重置」恢复该动作默认绑定；底部「全部恢复默认」清空覆盖层
## 捕获走 _input（先于游戏 _unhandled_input），并 set_input_as_handled，
## 确保绑定 Q/F 等动作键时不会顺带触发玩法快捷键。

const Bindings := preload("res://core/autoload/input_bindings.gd")
const Registry := preload("res://modules/ui_global/scripts/keymap/key_binding_registry.gd")
const Tokens := preload("res://modules/ui_global/scripts/theme/stick_tokens.gd")

const BIND_BTN_W := 128.0

var _capture_action: String = ""
var _capture_index: int = -1
var _capture_button: Button = null


func _ready() -> void:
	add_theme_constant_override("separation", 6)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rebuild()


func _rebuild() -> void:
	for c in get_children():
		c.queue_free()
	_capture_action = ""
	_capture_index = -1
	_capture_button = null
	var d := Bindings.data()
	StickKit.label(self, "点击按键格后按任意键改绑；ESC 取消捕获。改键即时生效并自动保存。",
			StickKit.LabelKind.HINT)
	_add_conflict_banner(d)
	for domain: Dictionary in Registry.domains(d):
		var domain_id := String(domain.get("id", ""))
		var actions := _actions_of(d, domain_id)
		if actions.is_empty():
			continue
		StickKit.label(self, String(domain.get("title", domain_id)), StickKit.LabelKind.SECTION)
		for a: Dictionary in actions:
			_add_action_row(a, String(domain.get("color", "amber")))
	_add_footer()


func _actions_of(d: Dictionary, domain_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for a: Dictionary in d.get("actions", []):
		if String(a.get("domain", "")) == domain_id:
			out.append(a)
	return out


## 冲突横幅：同域同键多动作（现网数据应恒零；玩家改键撞车时出现）。
func _add_conflict_banner(d: Dictionary) -> void:
	var conflicts := Registry.find_conflicts(d)
	if conflicts.is_empty():
		return
	var names: Array[String] = []
	for c: Dictionary in conflicts:
		names.append("%s（%s）" % [String(c.get("code", "")), "、".join(c.get("labels", []))])
	var box := StickKit.panel(self)
	var l := StickKit.label(box, "按键冲突：%s。同域动作共用一键会在同一模式下同时触发，建议改开。" \
			% "；".join(names.slice(0, 3)), StickKit.LabelKind.HINT, Tokens.WARN)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func _add_action_row(a: Dictionary, color_id: String) -> void:
	var action := String(a.get("action", ""))
	var row := StickKit.row(self, 8)
	var dot := ColorRect.new()
	dot.color = Tokens.content_color(StringName(color_id))
	dot.custom_minimum_size = Vector2(4, 18)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(dot)
	var name_l := Label.new()
	name_l.text = String(a.get("label", action))
	name_l.custom_minimum_size = Vector2(84, 0)
	name_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var note := String(a.get("note", ""))
	if not note.is_empty():
		row.tooltip_text = note
		name_l.tooltip_text = note
	row.add_child(name_l)
	# 中间栏：功能说明（暗色小字，截断防撑破行；完整文案在 tooltip）
	var note_l := Label.new()
	note_l.text = note
	note_l.modulate = Tokens.TEXT_DIM
	note_l.add_theme_font_size_override("font_size", Tokens.FONT_HINT)
	note_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	note_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	note_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	note_l.tooltip_text = note
	row.add_child(note_l)
	var binds: Array = a.get("binds", [])
	if binds.is_empty():
		StickKit.label(row, "（未绑定）", StickKit.LabelKind.HINT, Tokens.DANGER)
	for i in binds.size():
		var bind: Dictionary = binds[i]
		var btn := StickKit.auto_button(row, Bindings.bind_hint(bind),
				Callable(), StickKit.ButtonKind.NORMAL, Tokens.BTN_H)
		btn.custom_minimum_size = Vector2(BIND_BTN_W, Tokens.BTN_H)
		btn.tooltip_text = note
		btn.pressed.connect(_start_capture.bind(action, i, btn))
	if Bindings.is_overridden(action):
		var reset := StickKit.auto_button(row, "重置",
				_reset_action.bind(action), StickKit.ButtonKind.NORMAL, Tokens.BTN_H)
		reset.custom_minimum_size = Vector2(56, Tokens.BTN_H)


func _add_footer() -> void:
	var row := StickKit.row(self, 8)
	StickKit.auto_button(row, "全部恢复默认按键", _reset_all, StickKit.ButtonKind.NORMAL, Tokens.BTN_H)


# ─────────────────────────────── 捕获 / 提交 ───────────────────────────────

func _start_capture(action: String, index: int, btn: Button) -> void:
	_capture_action = action
	_capture_index = index
	_capture_button = btn
	if btn != null:
		btn.text = "按键…"
		(btn as SketchButton).kind = SketchButton.Kind.ACCENT


func _cancel_capture() -> void:
	if _capture_button != null and is_instance_valid(_capture_button):
		_capture_button.text = Bindings.bind_hint(_current_bind(_capture_action, _capture_index))
		(_capture_button as SketchButton).kind = SketchButton.Kind.DARK
	_capture_action = ""
	_capture_index = -1
	_capture_button = null


func _current_bind(action: String, index: int) -> Dictionary:
	var binds := Bindings.binds_of(action)
	if index < 0 or index >= binds.size():
		return {}
	return binds[index]


func _input(event: InputEvent) -> void:
	if _capture_action.is_empty():
		return
	# ESC 永远用于取消捕获（ESC 本身保持裸键码退栈语义，不入动作表）
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo \
				and (ke.physical_keycode == KEY_ESCAPE or ke.keycode == KEY_ESCAPE):
			_cancel_capture()
			get_viewport().set_input_as_handled()
			return
	if not (event is InputEventKey or event is InputEventMouseButton):
		return
	var bind := Bindings.event_to_bind(event)
	if bind.is_empty():
		return
	get_viewport().set_input_as_handled()
	var action := _capture_action
	var index := _capture_index
	var conflicts := Bindings.conflicting_actions(action, bind)
	if not InputBindings.rebind(action, index, bind):
		StickKit.toast(self, "改绑失败：无法解析该输入", "error")
		_cancel_capture()
		return
	_rebuild()
	if conflicts.is_empty():
		StickKit.toast(self, "已改绑为 %s" % Bindings.bind_hint(bind), "info")
	else:
		StickKit.toast(self, "已改绑为 %s；同域冲突：%s" % [
				Bindings.bind_hint(bind), "、".join(conflicts)], "warn")


func _reset_action(action: String) -> void:
	if InputBindings.reset_action(action):
		_rebuild()
		StickKit.toast(self, "已恢复默认按键", "info")


func _reset_all() -> void:
	InputBindings.reset_all_bindings()
	_rebuild()
	StickKit.toast(self, "全部按键已恢复默认", "info")
