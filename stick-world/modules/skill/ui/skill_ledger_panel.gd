class_name SkillLedgerPanel
extends StickScreen
## 技能台账（K · world/panel_tech）—— 技能本位的正片只读面。
##
## 技能=长在具体人身上的手艺（制造/使用/组织三类，会/不会二元）；"聚落会什么"
## 是台账派生查询，不做科技树。数据源：
##   - SkillAPI 定义表 + 习得记录（谁在何时、跟谁学会）
##   - 注入的聚落人口 provider（economy API 的 people）——经济侧 arts（木工/锻造/
##     冶炼/制药…）与技能定义同名即视为掌握，两套台账在展示层合成一张名单
## 本面板只读，不改任何玩法状态。生存期由 EMPIRE_PANEL 模态栈管理。

## 技能名（name_zh）→ 聚落里会它的人名（provider 返回 [{id,name,skills}]）
var _people_provider: Callable = Callable()
var _category: String = "全部"
var _list: VBoxContainer = null
var _summary: Label = null


func setup(people_provider: Callable = Callable()) -> void:
	_people_provider = people_provider
	panel_size = Vector2(800, 660)
	panel_title = "技能台账"
	bg_alpha = 0.62
	# 构建由 present_empire_screen 统一调用（与占位/成就墙同一路径，避免重复建窗）


func _build_content() -> void:
	StickKit.label(_body, "技能长在人身上：会与不会二元，知识随人走。组织需要什么手艺，就看台账里谁真的会。",
			StickKit.LabelKind.HINT)
	var tabs := StickKit.row(_body, 8)
	for category in ["全部", "制造", "使用", "组织"]:
		var sid: String = String(category)
		StickKit.auto_button(tabs, category, _set_category.bind(sid),
				StickKit.ButtonKind.ACCENT if sid == _category else StickKit.ButtonKind.NORMAL, 28.0)
	_summary = StickKit.label(_body, "", StickKit.LabelKind.BODY)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_list)
	StickKit.auto_button(_footer, "关闭（ESC）", close, StickKit.ButtonKind.NORMAL, 26.0)
	_refresh()


func _set_category(category: String) -> void:
	_category = category
	_build_screen_again()


## 页签高亮重建（StickScreen 的 body 内容整体重建；代价可接受——只读小面板）
func _build_screen_again() -> void:
	for c in _body.get_children():
		c.queue_free()
	for c in _footer.get_children():
		c.queue_free()
	_build_content()


func _refresh() -> void:
	if _list == null:
		return
	for c in _list.get_children():
		c.queue_free()
	var defs: Array = SkillAPI.get_skills()
	var people: Array = _people() if _people_provider.is_valid() else []
	var known_names := _known_names(people)
	var shown := 0
	var holders_total := 0
	for row_v in defs:
		var row: Dictionary = row_v
		var category := String(row.get("category", ""))
		if _category != "全部" and category != _category:
			continue
		shown += 1
		var skill_id := String(row.get("id", ""))
		var name := String(row.get("name_zh", skill_id))
		var holders := _holders(skill_id, name, people, known_names)
		for display_name in holders:
			holders_total += int(holders[display_name])
		var card := StickKit.panel(_list)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 2)
		card.add_child(box)
		var head := StickKit.row(box, 8)
		StickKit.label(head, name, StickKit.LabelKind.SECTION)
		StickKit.label(head, category, StickKit.LabelKind.HINT)
		var desc := String(row.get("description", ""))
		if not desc.is_empty():
			StickKit.label(box, desc, StickKit.LabelKind.BODY)
		if holders.is_empty():
			StickKit.label(box, "尚未有人掌握——科研院可产出新技能（识字者任实验员），训练营可师徒相授。",
					StickKit.LabelKind.HINT)
		else:
			var parts: Array[String] = []
			for display_name in holders:
				var count := int(holders[display_name])
				parts.append(String(display_name) if count <= 1 else "%s ×%d" % [display_name, count])
			StickKit.label(box, "掌握者：%s" % "、".join(parts), StickKit.LabelKind.HINT,
					StickTokens.ACCENT)
	if shown == 0:
		StickKit.label(_list, "本类暂无技能定义", StickKit.LabelKind.HINT)
	_summary.text = "当前 %s：%d 项技能 · 在册掌握人次 %d · 聚落人口 %d" % [
			_category, shown, holders_total, people.size()]


func _people() -> Array:
	var out: Variant = _people_provider.call()
	return out if out is Array else []


## 聚落里所有出现过的技能名（economy arts，展示层并表用）
func _known_names(people: Array) -> Dictionary:
	var names: Dictionary = {}
	for p_v in people:
		if not (p_v is Dictionary):
			continue
		for s in (p_v as Dictionary).get("skills", []):
			names[String(s)] = true
	return names


## 某项技能的掌握者 {显示名: 人数}——SkillAPI 记录持有人 + 聚落里同名技能者，
## 按显示名归并（同名村民显示为「村民 ×8」）。
func _holders(skill_id: String, name: String, people: Array, known_names: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var id_to_name := {}
	for p_v in people:
		if p_v is Dictionary:
			var p: Dictionary = p_v
			id_to_name[String(p.get("id", ""))] = String(p.get("name", "村民"))
	for holder_v in SkillAPI.holders_of(skill_id):
		var holder := String(holder_v)
		var display := String(id_to_name.get(holder, holder))
		if not display.is_empty():
			out[display] = int(out.get(display, 0)) + 1
	if known_names.has(name):
		for p_v in people:
			if not (p_v is Dictionary):
				continue
			var p: Dictionary = p_v
			if (p.get("skills", []) as Array).has(name):
				var display := String(p.get("name", "村民"))
				out[display] = int(out.get(display, 0)) + 1
	return out

## 覆盖 StickScreen：帝国面板为瞬态（每次打开新建），关闭即销毁，不残留隐藏实例
func close() -> void:
	super.close()
	queue_free()
