extends RefCounted
## 对话/提示数据表的纯算法层（world 内部）：JSON 装载、条件行筛选、键位占位渲染。
##
## 数据文件：
##   - config/dialogues/street_npcs.json（城街人物：身份 + 状态台词）
##   - config/dialogues/beginner_tips.json（一次性新手提示）
##
## 本类不碰场景树/autoload——服务层注入 flags 与键位解析 Callable，
## 单测直接 new() 静态调用（tests/unit/test_dialogue_catalog.gd）。

## 台词占位语法：{key:<InputMap 动作名>} → 当前绑定展示键名
const KEY_TOKEN := "{key:"
## 一次对话最多展示的台词行数（身份介绍另计）
const MAX_LINES := 4
## 新手提示触发点白名单（数据写错时装载期报错，运行时零猜测）
const TIP_TRIGGERS: Array[String] = [
	"street_enter", "settlement_panel", "hire_candidate", "expedition",
]


## 装载 JSON；结构不符返回空字典并 push_error（启动即红，不静默降级）。
static func load_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("[DialogueCatalog] 打不开数据表: %s" % path)
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if parsed == null or not (parsed is Dictionary):
		push_error("[DialogueCatalog] JSON 解析失败或根不是对象: %s" % path)
		return {}
	return parsed as Dictionary


## 装载城街人物表（npcs 数组）；逐项校验 id/name/identity/lines。
static func load_npcs(path: String) -> Array:
	var data := load_json(path)
	var raw: Variant = data.get("npcs", null)
	if raw == null or not (raw is Array):
		push_error("[DialogueCatalog] 缺少 npcs 数组: %s" % path)
		return []
	var out: Array = []
	for item: Variant in raw:
		if not (item is Dictionary):
			continue
		var npc: Dictionary = item
		if String(npc.get("id", "")).is_empty() or String(npc.get("name", "")).is_empty():
			push_error("[DialogueCatalog] 人物缺 id/name: %s" % path)
			continue
		if (npc.get("lines", []) as Array).is_empty():
			push_error("[DialogueCatalog] 人物缺台词: %s" % String(npc.get("id", "")))
			continue
		out.append(npc)
	return out


## 装载新手提示表；校验 id 唯一与 trigger 白名单。
static func load_tips(path: String) -> Array:
	var data := load_json(path)
	var raw: Variant = data.get("tips", null)
	if raw == null or not (raw is Array):
		push_error("[DialogueCatalog] 缺少 tips 数组: %s" % path)
		return []
	var out: Array = []
	var seen: Dictionary = {}
	for item: Variant in raw:
		if not (item is Dictionary):
			continue
		var tip: Dictionary = item
		var id := String(tip.get("id", ""))
		var trigger := String(tip.get("trigger", ""))
		if id.is_empty() or seen.has(id):
			push_error("[DialogueCatalog] 提示缺 id 或 id 重复: %s" % id)
			continue
		if not TIP_TRIGGERS.has(trigger):
			push_error("[DialogueCatalog] 提示 %s 的触发点未知: %s" % [id, trigger])
			continue
		seen[id] = true
		out.append(tip)
	return out


## 按 id 找人（未命中返回空字典）。
static func find_npc(npcs: Array, npc_id: String) -> Dictionary:
	for item: Variant in npcs:
		if item is Dictionary and String((item as Dictionary).get("id", "")) == npc_id:
			return item as Dictionary
	return {}


## 取某触发点的全部提示。
static func tips_for_trigger(tips: Array, trigger: String) -> Array:
	var out: Array = []
	for item: Variant in tips:
		if item is Dictionary and String((item as Dictionary).get("trigger", "")) == trigger:
			out.append(item)
	return out


## 单行条件是否命中：requires 全真 + forbids 全假。缺省视为无条件命中。
static func line_matches(line: Dictionary, flags: Dictionary) -> bool:
	for key: Variant in (line.get("requires", []) as Array):
		if not bool(flags.get(String(key), false)):
			return false
	for key: Variant in (line.get("forbids", []) as Array):
		if bool(flags.get(String(key), false)):
			return false
	return true


## 选台词：按声明顺序取前 limit 条命中行；不足 2 行补数据表里的兜底行（若有）。
## 返回 Array[String]，长度 2~MAX_LINES（数据合理时）。
static func select_lines(npc: Dictionary, flags: Dictionary, limit: int = MAX_LINES) -> Array:
	var out: Array = []
	for item: Variant in (npc.get("lines", []) as Array):
		if not (item is Dictionary):
			continue
		var line: Dictionary = item
		if not line_matches(line, flags):
			continue
		out.append(String(line.get("text", "")))
		if out.size() >= limit:
			break
	if out.size() < 2:
		for text: Variant in (npc.get("fallback_lines", []) as Array):
			out.append(String(text))
			if out.size() >= 2:
				break
	if out.size() < 2:
		out.append("……")
	return out


## 渲染 {key:<动作名>}：key_hint = Callable(action: String) -> String。
## 解析器无效/为空时回退空串，由调用方决定补默认键名（不硬编码具体键）。
static func render_text(text: String, key_hint: Callable) -> String:
	var out := text
	var cursor := 0
	var guard := 0
	while guard < 32:
		guard += 1
		var start := out.find(KEY_TOKEN, cursor)
		if start < 0:
			break
		var end := out.find("}", start)
		if end < 0:
			break
		var action := out.substr(start + KEY_TOKEN.length(),
				end - start - KEY_TOKEN.length())
		var hint := ""
		if key_hint.is_valid():
			var got: Variant = key_hint.call(action)
			hint = String(got) if got != null else ""
		out = out.substr(0, start) + hint + out.substr(end + 1)
		cursor = start + hint.length()
	return out
