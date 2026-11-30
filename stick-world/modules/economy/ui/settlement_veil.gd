extends RefCounted
## 聚落面板·锁页蒙版：当前页在编被撤走时不强行跳页，盖一张锁卡——页名（红）+
## 锁因状态词 + 「去任命」钮（直达该槽；原整句与「在编即解锁」在钮悬停）。
## 蒙版只在「当前页被上锁」时出现，页面压暗留在原位。
## 节点名 Veil / Title / Reason / Go 是工装与合规单测的读取点，改名同批改工装。
## 去处的判据在 settlement_gate.slot_dest（tab_state.dest），此处只负责落位与文案。

const TypeFace := preload("res://modules/economy/ui/settlement_type.gd")
const Focus := preload("res://modules/economy/ui/settlement_focus.gd")


## 建蒙版（挂在页面区最上层）：Veil > CenterContainer > StickPanel > Title / Reason / Go。
static func build(panel: Control) -> Control:
	var veil := ColorRect.new()
	veil.name = "Veil"
	veil.color = Color(StickTokens.WINDOW_BG, 0.9)
	veil.visible = false
	veil.mouse_filter = Control.MOUSE_FILTER_STOP
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	veil.add_child(center)
	var card := StickKit.panel(center, SketchPanel.Tone.DARK)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	card.add_child(box)
	TypeFace.label(box, "", TypeFace.Kind.CARD, StickTokens.DANGER, "Title")
	var reason := TypeFace.label(box, "", TypeFace.Kind.BODY, Color.TRANSPARENT, "Reason")
	reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var btn := TypeFace.button(box, "去任命", func() -> void:
		var dest: Dictionary = veil.get_meta("dest", {})
		if not dest.is_empty():
			Focus.goto_org_slot(panel, String(dest["org"]), String(dest.get("slot", "")))
	, StickKit.ButtonKind.ACCENT, TypeFace.BTN_H)
	btn.name = "Go"
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	return veil


## 回填锁卡：Title = 页名（红）；Reason = 状态词；Go 的去处在 dest，悬停 = 原整句 + 在编即解锁。
static func update(veil: Control, tab_label: String, state: Dictionary) -> void:
	(veil.find_child("Title", true, false) as Label).text = tab_label
	(veil.find_child("Reason", true, false) as Label).text = String(state.get("reason", ""))
	veil.set_meta("dest", state.get("dest", {}))
	(veil.find_child("Go", true, false) as Button).tooltip_text = "%s\n在编即解锁" % String(state.get("why", ""))
