extends Control
## 门控页签条（模拟台裁决43）：页签常驻占位——锁页不消失，只压暗加锁标。
##
## 过渡：解锁度 _mix 逐帧向目标收敛（解锁/上锁都走渐变，不闪跳），解锁瞬间起一次
## 琥珀扫光；页签矩形恒定不变，解锁不会挤动相邻页签。
## 示因：悬停出提示（锁页＝状态词 + 去组织页哪个槽；开页＝谁在编 + 角标原因）；
## 点锁页发 locked_pressed（不切页）。
## 页签角标（settlement_gate.tab_badges）：各页的要紧数——红＝停摆 / 堵 / 缺料缺工，
## 琥珀＝新呈报（关键数），中性＝在办施工数；悬停见逐条原因。
## 选中页签＝琥珀马克笔底线（当前页被上锁时转红——页面盖锁卡不强行跳走）。

signal tab_selected(tab_id: String)
signal locked_pressed(tab_id: String)

const Gate := preload("res://modules/economy/ui/settlement_gate.gd")
const Draw := preload("res://modules/economy/ui/settlement_draw.gd")

## 页签高：与 BTN_H_LG 同档（44）——大按钮高 / 大图标按钮的标准高度；页签名走卡片标题档
## （FONT_HUD 伪粗，行高 18）配 22 的母题图标，上下各留约 11。
const TAB_H := 44.0
## 页签宽：五个页签常驻一行（名 2 字 + 图标 22 + 角标「建N·缺料」放得下），锁页只压暗不消失
const TAB_W := 176.0
## 解锁收敛速率（指数收敛系数/秒；≈0.3s 走完 95%）；上锁慢一拍，读得清变化
const BLEND_UNLOCK := 10.0
const BLEND_LOCK := 5.0
## 解锁扫光衰减（每秒）
const FLASH_DECAY := 1.6
const ICON_SIZE := 22.0

var _states: Array = []
var _badges: Array = []
var _notes: Array = []
var _mix: Array = []
var _flash: Array = []
var _hover := -1
var _current := 0
var _primed := false
var _boil := SketchBoil.new()   # boiling 相位（种子+节拍公共件，_draw 读 _boil.phase）


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(Gate.TABS.size() * TAB_W, TAB_H)
	_states = Gate.TABS.map(func(_t): return {"unlocked": false, "reason": "", "why": "", "dest": {}, "who": ""})
	_badges = Gate.TABS.map(func(_t): return "")
	_notes = Gate.TABS.map(func(_t): return PackedStringArray())
	_mix = Gate.TABS.map(func(_t): return 0.0)
	_flash = Gate.TABS.map(func(_t): return 0.0)


func _ready() -> void:
	_boil.reset()
	# 构建期已喂过状态（宿主 setup 先于入树）：首次直接落位，开窗不播过渡
	for i in _mix.size():
		_mix[i] = 1.0 if bool(_states[i].get("unlocked", false)) else 0.0
	mouse_exited.connect(func() -> void:
		_hover = -1
		queue_redraw())


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var redraw := _boil.tick(delta)
	for i in _mix.size():
		var target := 1.0 if bool(_states[i].get("unlocked", false)) else 0.0
		if not is_equal_approx(_mix[i], target):
			var rate: float = BLEND_UNLOCK if target > _mix[i] else BLEND_LOCK
			_mix[i] = lerpf(_mix[i], target, 1.0 - exp(-rate * delta))
			if absf(float(_mix[i]) - target) < 0.004:
				_mix[i] = target
			redraw = true
		if float(_flash[i]) > 0.0:
			_flash[i] = maxf(0.0, float(_flash[i]) - FLASH_DECAY * delta)
			redraw = true
	if redraw:
		queue_redraw()


## 刷新门控状态（宿主每拍调）。解锁沿（锁→开）起一次扫光；徽标与悬停注解同步。
func set_states(states: Array, badges: Array = [], notes: Array = []) -> void:
	for i in mini(states.size(), _states.size()):
		var now := bool(states[i].get("unlocked", false))
		var was := bool(_states[i].get("unlocked", false))
		_states[i] = states[i]
		if now and not was and _primed:
			_flash[i] = 1.0
		_primed = true
		if i < badges.size():
			_badges[i] = String(badges[i])
		if i < notes.size():
			_notes[i] = notes[i]
	queue_redraw()


func current_tab() -> String:
	return String(Gate.TABS[_current]["id"])


func set_current(tab_id: String) -> void:
	_current = Gate.tab_index(tab_id)
	queue_redraw()


func _tab_rect(i: int) -> Rect2:
	return Rect2(Vector2(float(i) * TAB_W, 1.0), Vector2(TAB_W - 4.0, TAB_H - 2.0))


func _tab_at(pos: Vector2) -> int:
	var i := int(pos.x / TAB_W)
	return i if i >= 0 and i < Gate.TABS.size() else -1


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			var i := _tab_at(event.position)
			if i >= 0:
				_activate(i)
		accept_event()
	elif event is InputEventMouseMotion:
		var i := _tab_at(event.position)
		if i != _hover:
			_hover = i
			queue_redraw()


func _activate(i: int) -> void:
	var tab_id := String(Gate.TABS[i]["id"])
	if bool(_states[i].get("unlocked", false)):
		set_current(tab_id)
		tab_selected.emit(tab_id)
	else:
		locked_pressed.emit(tab_id)


func _get_tooltip(at_position: Vector2) -> String:
	var i := _tab_at(at_position)
	if i < 0:
		return ""
	var tab: Dictionary = Gate.TABS[i]
	var s: Dictionary = _states[i]
	var lines := PackedStringArray()
	if bool(s.get("unlocked", false)):
		lines.append(String(tab.get("hint", "")))
		lines.append("在编：%s" % String(s.get("who", "")))
	else:
		# 锁页：状态词 + 去处两行；原整句与「现：谁」不再常驻（悬停在页签上只为判去不去）
		lines.append(String(s.get("reason", "")))
		var dest: Dictionary = s.get("dest", {})
		lines.append("去组织页「%s」槽" % String(dest.get("slot", "")))
	for note in (_notes[i] as PackedStringArray):
		lines.append(String(note))
	return "\n".join(lines)


func _draw() -> void:
	for i in Gate.TABS.size():
		var r := _tab_rect(i)
		var mix := float(_mix[i])
		var selected := i == _current
		var hot := i == _hover
		var flash := float(_flash[i])
		# 解锁扫光：琥珀底由亮到灭
		if flash > 0.0:
			SketchDraw.draw_panel(self, r, _boil.phase + i * 17,
					Color(StickTokens.ACCENT, 0.26 * flash), Color.TRANSPARENT, 0.0, 5.0)
		var outline := Color(1.0, 1.0, 1.0, StickTokens.BORDER_STRONG.a if hot else lerpf(0.14, 0.30, mix))
		if selected:
			outline = Color(1.0, 1.0, 1.0, 0.38)
		SketchDraw.draw_panel(self, r, _boil.phase + i * 17,
				Color(1.0, 1.0, 1.0, 0.05) if hot else Color.TRANSPARENT, outline,
				SketchDraw.OUTLINE_WIDTH, 5.0)
		var cy := r.get_center().y
		# 母题图标：锁页压暗
		var tex: Texture2D = StickIcons.tex(StringName(String(Gate.TABS[i].get("icon", ""))))
		if tex != null:
			var ir := Rect2(r.position.x + 13.0, cy - ICON_SIZE * 0.5, ICON_SIZE, ICON_SIZE)
			draw_texture_rect(tex, ir, false, Color(1.0, 1.0, 1.0, lerpf(0.2, 0.95, mix)))
		# 页签名（卡片标题档，伪粗）
		Draw.text_b(self, Vector2(r.position.x + 13.0 + ICON_SIZE + 7.0, r.position.y),
				String(Gate.TABS[i]["label"]), Draw.FS_CARD, Color(StickTokens.TEXT, lerpf(0.3, 1.0, mix)), r.size.y)
		# 锁标：解锁渐变中缩小淡出
		if mix < 0.995:
			Draw.glyph_lock(self, Vector2(r.end.x - 17.0, cy + 1.0), 7.0 - 2.5 * mix,
					Color(StickTokens.TEXT, 0.75 * (1.0 - mix)))
		else:
			_draw_badge(i, r)
		# 选中：马克笔底线（当前页被上锁时转红——缺人在编）
		if selected:
			var line_color := Color(StickTokens.ACCENT, 0.95) if mix > 0.5 else Color(StickTokens.DANGER, 0.9)
			var y := r.end.y - 0.75
			SketchDraw.draw_wavy_line(self, Vector2(r.position.x + 2.5, y), Vector2(r.end.x - 2.5, y),
					_boil.phase + 53, line_color, 2.4)


## 页签角标：语义段（停 / 堵 / 缺）红底小签，关键数（新）琥珀小签，在办数（建）中性字。
## 「建2·缺料」拆成「建2」+「·缺料」两段各上各的色。
func _draw_badge(i: int, r: Rect2) -> void:
	var badge := String(_badges[i])
	if badge.is_empty():
		return
	var x := r.end.x - 13.0
	var parts: PackedStringArray = badge.split("·")
	for j in range(parts.size() - 1, -1, -1):
		var part := String(parts[j])
		var shown := part if j == parts.size() - 1 else part + "·"   # 右起画：前段带尾点
		var w := Draw.text_w(shown, Draw.FS_AUX)
		var color := _badge_color(part)
		if color == StickTokens.TEXT_DIM:
			Draw.text_r(self, x, r.position.y, shown, Draw.FS_AUX, color, r.size.y)
			x -= w + 3.0
		else:
			# 角标小签高 22：辅助字号（行高 13）上下各留 4.5
			var cr := Rect2(Vector2(x - w - 5.0, r.get_center().y - 11.0), Vector2(w + 10.0, 22.0))
			Draw.chip(self, cr, _boil.phase + i * 29, color, 0.16, 0.6)
			Draw.text_r(self, x - 5.0, cr.position.y, part, Draw.FS_AUX, color, cr.size.y)
			x = cr.position.x - 3.0


static func _badge_color(part: String) -> Color:
	if part.begins_with("停") or part.begins_with("堵") or part.begins_with("缺"):
		return StickTokens.DANGER
	if part.begins_with("新"):
		return StickTokens.ACCENT
	return StickTokens.TEXT_DIM
