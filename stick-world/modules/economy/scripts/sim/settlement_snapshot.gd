extends RefCounted
## 聚落模拟权威状态快照与哈希（确定性回放契约载体）。
##
## 契约见 docs/技术/架构/数据与契约/模拟表现分层契约.md §五。
## 快照只收模拟权威域字段：不含 feed/snapshot/rates 等呈报/派生表现字段，
## 也不含 unlock_checker 运行期注入。哈希用规范字节编码：
## - Dictionary 按键字典序排序后再编码（与字典插入序无关）
## - int 与整数值 float 归一编码（JSON 存档往返后同哈希）
## - 非整 float 按 IEEE754 位编码；String 带长度前缀；Array 保持原顺序

const SNAPSHOT_SCHEMA: int = 2

## 模拟权威字段（顺序即快照 schema；改字段须同步契约文档与往返用例）
const SNAPSHOT_KEYS: Array[String] = [
	"hours", "seq", "people", "orgs", "order", "stocks", "gear_quality",
	"buffers", "haul_jobs", "wip", "buildings", "city_left", "city_right", "city_satellite",
	"build_orders", "org_tasks", "wear", "research_prog", "renown", "renown_tier",
	"hire_candidate", "hire_cooldown", "intake", "knobs", "seed", "origin",
	"mobilized", "auto_cooldown", "pop_cooldown",
]


## 冻结当前模拟状态的规范快照（深拷贝；不含表现/派生字段）。
static func capture(state) -> Dictionary:
	var out: Dictionary = {"schema": SNAPSHOT_SCHEMA}
	for key in SNAPSHOT_KEYS:
		out[key] = _copy_value(state.get(key))
	for person in out.people:
		person.erase("entity_id")
	return out


## 当前模拟状态的 SHA-256 十六进制摘要。
static func hash_state(state) -> String:
	return hash_value(capture(state))


## 任意快照值的规范 SHA-256 摘要。
static func hash_value(value: Variant) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	_feed(ctx, value)
	return ctx.finish().hex_encode()


static func _copy_value(v: Variant) -> Variant:
	if v is Array:
		return (v as Array).duplicate(true)
	if v is Dictionary:
		return (v as Dictionary).duplicate(true)
	return v


static func _feed(ctx: HashingContext, v: Variant) -> void:
	if v == null:
		ctx.update("N".to_utf8_buffer())
	elif v is bool:
		ctx.update(("B1" if v else "B0").to_utf8_buffer())
	elif v is int:
		_feed_int(ctx, int(v))
	elif v is float:
		var f: float = v
		if is_nan(f) or is_inf(f):
			_feed_text(ctx, "X", str(f))
		elif f == floor(f) and absf(f) <= 9007199254740992.0:
			_feed_int(ctx, int(f))
		else:
			ctx.update("F".to_utf8_buffer())
			ctx.update(var_to_bytes(f))
	elif v is String or v is StringName:
		_feed_text(ctx, "S", String(v))
	elif v is Array:
		var arr: Array = v
		ctx.update("A".to_utf8_buffer())
		ctx.update(var_to_bytes(arr.size()))
		for item in arr:
			_feed(ctx, item)
	elif v is PackedByteArray or v is PackedInt32Array or v is PackedFloat32Array \
			or v is PackedStringArray or v is PackedFloat64Array or v is PackedInt64Array:
		var arr2: Array = []
		for item in v:
			arr2.append(item)
		_feed(ctx, arr2)
	elif v is Dictionary:
		var d: Dictionary = v
		var keys: Array = []
		for k in d.keys():
			keys.append(str(k))
		keys.sort()
		ctx.update("D".to_utf8_buffer())
		ctx.update(var_to_bytes(keys.size()))
		for k in keys:
			_feed_text(ctx, "K", k)
			_feed(ctx, d[k])
	else:
		_feed_text(ctx, "U", str(v))


static func _feed_int(ctx: HashingContext, i: int) -> void:
	ctx.update("I".to_utf8_buffer())
	ctx.update(var_to_bytes(i))


static func _feed_text(ctx: HashingContext, tag: String, text: String) -> void:
	var bytes := text.to_utf8_buffer()
	ctx.update(tag.to_utf8_buffer())
	ctx.update(var_to_bytes(bytes.size()))
	if bytes.size() > 0:
		ctx.update(bytes)
