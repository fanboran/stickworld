extends Node
## 界面文字量棘轮采集器（tests/dev 工装）——逐界面态数「面上常驻的可见文字」，落 JSON
## 供 tools/dev/text_ratchet.py 与基线比较。判据同 docs/设计/UI/01-设计语言.md §1.7。
##
## 跑法（默认无窗；渲染后才填内容的态也照走，布局不依赖出图）::
##   "$G" --headless --path stick-world res://tests/dev/text_ratchet.tscn -- \
##       [--out=<json 绝对路径>] [--states=<id1,id2,…>] [--list]
##
## 文字块与字数口径（与两份审计报告同源，见 docs/项目/审计/文字量审计-*.md §〇）：
##   · 一个独立成块的可见文字 = 一个块；数字、名称、状态词也算块。
##   · 字数 = 去掉空白（半角空格 / 全角空格 / 换行 / 制表）后的字符数，标点算字。
##   · 同构重复行天然按块计：每行是独立控件，逐块求和不做去重。
##
## 「可见」判据（四道）：
##   1. is_visible_in_tree()：自身与全部祖先都 visible。
##   2. 沿祖先链的 modulate.a 乘积 > 0.05（窗口淡入淡出到接近透明时不算）。
##   3. get_global_rect() 的宽高都 > 0.5px。
##   4. 与各层祖先的裁切矩形（ScrollContainer / clip_contents 的 Control）求交后
##      面积 > 1px²——被滚动区裁到框外的行不算常驻。
##
## 文字载体：Label / Button（含 SketchButton 等子类）/ OptionButton / CheckBox /
## RichTextLabel / LineEdit（有字取字，无字取 placeholder_text）/ TabBar 各页签标题 /
## TabContainer 各页签标题 / Tree 的可见条目各列文字。
## 局限（写进 docs/技术/教程/界面文字量棘轮.md）：直接 draw_string 画的字遍历不到——
## 战略图城市名 / 王国名牌（modules/world_map）、聚落剖视图与街景条部分标注
## （modules/economy/ui/settlement_draw.gd）、指挥链板自绘文字等不在量数内。
##
## Tooltip / placeholder 悬停内容不算常驻：只读控件面上的字，不读 tooltip_text。

const StatesScript := preload("res://tests/dev/text_ratchet_states.gd")

## 可见判据阈值
const ALPHA_MIN := 0.05
const MIN_SIDE := 0.5
const MIN_CLIP_AREA := 1.0

var _out_path := "res://temp/text_ratchet.json"
var _only: PackedStringArray = PackedStringArray()
var _state_root: Node = null
## 诊断：--dump 打印每个 Control 的可见/alpha/裁切判定（排查「为什么这行没量到」）
var _dump := false
## 当前态要跳过的子树名（registry 的 skip）：面板态跳过 GlobalHUD，与审计口径一致——
## HUD 的常驻字归 HUD 态自己量，不在每个面板屏里重复计一遍。
var _skip_names: PackedStringArray = PackedStringArray()


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var list_only := false
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out_path = a.get_slice("=", 1)
		elif a.begins_with("--states="):
			_only = a.get_slice("=", 1).split(",", false)
		elif a == "--list":
			list_only = true
		elif a == "--dump":
			_dump = true
	var reg := StatesScript.registry()
	if list_only:
		for e: Dictionary in reg:
			print(String(e["id"]))
		get_tree().quit(0)
		return
	get_window().size = Vector2i(1920, 1080)
	_state_root = Node.new()
	_state_root.name = "StateRoot"
	add_child(_state_root)
	var results := {}
	var failed: Array[String] = []
	for e: Dictionary in reg:
		var id := String(e["id"])
		if not _only.is_empty() and not _match_only(id):
			continue
		_reset()
		var ok: bool = await _build(e)
		if not ok:
			failed.append(id)
			print("[TextRatchet] SKIP %s（到达不了）" % id)
			continue
		var m := _measure()
		results[id] = m
		print("[TextRatchet] %-28s blocks=%-4d chars=%d" % [id, int(m["blocks"]), int(m["chars"])])
	var payload := {
		"version": 1,
		"note": "界面文字量基线：由 tools/dev/text_ratchet.py 维护；blocks=可见文字块数，chars=去空白字符数",
		"states": results,
	}
	var path := ProjectSettings.globalize_path(_out_path)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("[TextRatchet] 写不了 %s" % path)
		get_tree().quit(2)
		return
	f.store_string(JSON.stringify(payload, "  ", true))
	f.close()
	print("[TextRatchet] JSON -> %s（%d 态，跳过 %d）" % [path, results.size(), failed.size()])
	get_tree().quit(0)


## --states 的过滤是子串匹配（与 tools/dev/text_ratchet.py 的 --only 语义一致：
## `--states=settle` 跑全部 settle_* 态）
func _match_only(id: String) -> bool:
	for pat in _only:
		if id.contains(pat):
			return true
	return false


## 建当前态：失败返回 false（不硬凑，回执里报原因）。
func _build(e: Dictionary) -> bool:
	var callable: Callable = e["build"]
	_skip_names = PackedStringArray(e.get("skip", []))
	# 固定随机种子：demo 夹具（load_demo）按 RNG 分配属性/手艺，不钉种子则同态两跑
	# 的「掌握者 ×N」「在册掌握人次」会变——基线就失去意义。
	seed(20261124)
	var ok: bool = await callable.call(self, _state_root)
	if not ok:
		return false
	await get_tree().create_timer(float(e.get("settle", 0.4))).timeout
	# 两帧布局回填：容器排完 → 子控件尺寸落定
	for i in 3:
		await get_tree().process_frame
	return true


func _reset() -> void:
	for c in _state_root.get_children():
		_state_root.remove_child(c)
		c.queue_free()
	await get_tree().process_frame


# ─────────────────────────── 量数 ───────────────────────────

func _measure() -> Dictionary:
	var texts: Array = []
	_walk(_state_root, 1.0, Rect2(), texts)
	var chars := 0
	for t: Dictionary in texts:
		chars += int(t["n"])
	return {"blocks": texts.size(), "chars": chars, "texts": texts}


## 深度优先；alpha = 祖先链 modulate.a 乘积，clip = 祖先裁切矩形交集（零尺寸 = 未裁）。
func _walk(node: Node, alpha: float, clip: Rect2, out: Array) -> void:
	if node != _state_root and _skip_names.has(String(node.name)):
		return
	var a := alpha
	if node is CanvasItem:
		var ci := node as CanvasItem
		if not ci.visible:
			if _dump and node is Control and _is_text_carrier(node as Control):
				print("  [hidden] %s %s text=%s" % [node.get_class(), node.name,
						_peek_text(node as Control).left(40)])
			return
		a *= ci.modulate.a
	var c := node as Control
	if c != null:
		if c.clip_contents or c is ScrollContainer:
			var r := c.get_global_rect()
			clip = r if clip.size == Vector2.ZERO else clip.intersection(r)
			if _dump:
				print("  [clip] %s %s -> %s" % [c.name, r, clip])
			if clip.size.x <= 0.0 or clip.size.y <= 0.0:
				return
		if a > ALPHA_MIN:
			if _dump and _is_text_carrier(c):
				print("  [seen] %s %s a=%.2f text=%s" % [c.get_class(), c.name,
						a, _peek_text(c).left(40)])
			elif _dump:
				print("  [ctrl] %s %s %s" % [c.get_class(), c.name, c.get_global_rect()])
			_collect(c, a, clip, out)
		elif _dump and _is_text_carrier(c):
			print("  [alpha-skip] %s %s a=%.2f" % [c.get_class(), c.name, a])
	for child in node.get_children():
		_walk(child, a, clip, out)


func _collect(c: Control, _a: float, clip: Rect2, out: Array) -> void:
	var r := c.get_global_rect()
	if r.size.x <= MIN_SIDE or r.size.y <= MIN_SIDE:
		return
	if clip.size != Vector2.ZERO:
		var inter := clip.intersection(r)
		if inter.size.x <= 0.0 or inter.size.y <= 0.0 or inter.get_area() <= MIN_CLIP_AREA:
			return
	if c is TabBar:
		_tab_bar(c as TabBar, out)
	elif c is TabContainer:
		_tab_container(c as TabContainer, out)
	elif c is Tree:
		_tree(c as Tree, out)
	elif c is OptionButton:
		var ob := c as OptionButton
		var idx := ob.selected
		if idx >= 0 and idx < ob.item_count:
			_add(out, ob.get_item_text(idx))
		else:
			_add(out, ob.text)
	elif c is Label:
		_add(out, (c as Label).text)
	elif c is Button:
		_add(out, (c as Button).text)
	elif c is RichTextLabel:
		_add(out, (c as RichTextLabel).get_parsed_text())
	elif c is LineEdit:
		var le := c as LineEdit
		_add(out, le.text if not le.text.is_empty() else le.placeholder_text)


func _tab_bar(bar: TabBar, out: Array) -> void:
	for i in bar.tab_count:
		if bar.is_tab_hidden(i) or bar.is_tab_disabled(i):
			continue
		if bar.get_tab_rect(i).size.x <= MIN_SIDE:
			continue
		_add(out, bar.get_tab_title(i))


func _tab_container(tc: TabContainer, out: Array) -> void:
	for i in tc.get_tab_count():
		if tc.is_tab_hidden(i):
			continue
		_add(out, tc.get_tab_title(i))


## Tree：可见条目 × 各列文字（每格一块）。折叠的子树不展开。
func _tree(tree: Tree, out: Array) -> void:
	var root := tree.get_root()
	if root == null:
		return
	for item in root.get_children():
		_tree_item(item, tree.columns, out)


func _tree_item(item: TreeItem, columns: int, out: Array) -> void:
	if not item.visible:
		return
	for col in columns:
		_add(out, item.get_text(col))
	if not item.collapsed:
		for child in item.get_children():
			_tree_item(child, columns, out)


func _add(out: Array, text: String) -> void:
	var n := _chars(text)
	if n <= 0:
		return
	out.append({"t": text, "n": n})


## 诊断用：该 Control 是否带文字（判据同 _collect 的载体表）
func _is_text_carrier(c: Control) -> bool:
	return c is Label or c is Button or c is RichTextLabel or c is LineEdit \
			or c is TabBar or c is TabContainer or c is Tree


## 诊断用：控件面上的字（不判可见）
func _peek_text(c: Control) -> String:
	if c is Button:
		return (c as Button).text
	if c is Label:
		return (c as Label).text
	if c is LineEdit:
		return (c as LineEdit).text + (c as LineEdit).placeholder_text
	if c is RichTextLabel:
		return (c as RichTextLabel).get_parsed_text()
	return ""


## 去空白后的字符数（标点算字）
static func _chars(text: String) -> int:
	var count := 0
	for i in text.length():
		var ch := text[i]
		if ch == " " or ch == "\u3000" or ch == "\n" or ch == "\t" or ch == "\r":
			continue
		count += 1
	return count
