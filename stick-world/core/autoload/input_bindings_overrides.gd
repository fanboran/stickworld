class_name InputBindingsOverrides
extends RefCounted
## 按键绑定原语 + 玩家改键覆盖层子域（InputBindings 的子域助手，无 autoload 依赖）。
##
## 职责：
##   1. 绑定原语：键名/鼠标名解析 → InputEvent；bind 字典 → 展示键名（含中文键名）
##   2. 覆盖层仓储：user:// ConfigFile 读写（action → binds 全量替换；空数组=解绑）
##   3. 合并与查询：基础表 + 覆盖层 → 生效数据；动作绑定/同域冲突/事件捕获
## 装载器（InputBindings autoload）只做缓存、InputMap 注册与改绑编排。
##
## bind 三形态与语义见 core/autoload/input_bindings.gd 头注。

## find_keycode_from_string 解析不了的键名 → Key 枚举常量直取
## （实测 META/PRINTSCREEN/KP_* 无名可查，2026-09 无头验证）。
const _KEY_OVERRIDES: Dictionary = {
	"META": KEY_META,
	"PRINTSCREEN": KEY_PRINT,
	"KP_DIVIDE": KEY_KP_DIVIDE,
	"KP_MULTIPLY": KEY_KP_MULTIPLY,
	"KP_SUBTRACT": KEY_KP_SUBTRACT,
	"KP_ADD": KEY_KP_ADD,
	"KP_ENTER": KEY_KP_ENTER,
	"KP_0": KEY_KP_0, "KP_1": KEY_KP_1, "KP_2": KEY_KP_2, "KP_3": KEY_KP_3,
	"KP_4": KEY_KP_4, "KP_5": KEY_KP_5, "KP_6": KEY_KP_6, "KP_7": KEY_KP_7,
	"KP_8": KEY_KP_8, "KP_9": KEY_KP_9,
	"KP_DOT": KEY_KP_PERIOD,
}

## 鼠标按钮名 → Godot MouseButton 枚举值（展示层与绑定层共用）
const MOUSE_IDS: Dictionary = {
	"LEFT": MOUSE_BUTTON_LEFT,
	"RIGHT": MOUSE_BUTTON_RIGHT,
	"MIDDLE": MOUSE_BUTTON_MIDDLE,
	"WHEEL_UP": MOUSE_BUTTON_WHEEL_UP,
	"WHEEL_DOWN": MOUSE_BUTTON_WHEEL_DOWN,
	"XBUTTON1": MOUSE_BUTTON_XBUTTON1,
	"XBUTTON2": MOUSE_BUTTON_XBUTTON2,
}

## 鼠标按钮名 → 展示名（提示文案用）
const MOUSE_DISPLAY: Dictionary = {
	"LEFT": "左键", "RIGHT": "右键", "MIDDLE": "中键",
	"WHEEL_UP": "滚轮上", "WHEEL_DOWN": "滚轮下",
	"XBUTTON1": "侧键·后", "XBUTTON2": "侧键·前",
}

## 键名 → 展示形式（单字符原样；方向键用箭头、常见键中文化；其余取引擎展示串）
const _KEY_DISPLAY_ZH: Dictionary = {
	"UP": "↑", "DOWN": "↓", "LEFT": "←", "RIGHT": "→",
	"SPACE": "空格", "TAB": "Tab", "ENTER": "回车", "BACKSPACE": "退格",
	"ESCAPE": "Esc", "DELETE": "Del", "INSERT": "Ins", "CAPSLOCK": "Caps",
	"PAGEUP": "PgUp", "PAGEDOWN": "PgDn", "HOME": "Home", "END": "End",
	"SHIFT": "Shift", "CTRL": "Ctrl", "ALT": "Alt", "META": "Meta",
}

const OVERRIDE_SECTION := "binds"
const OVERRIDE_KEY := "actions"


# ───────────────────────────── 绑定原语 ─────────────────────────────

## 键名 → Godot Key 枚举值；解析失败返回 KEY_NONE(0)。
## 单字符字母/数字直取字符码（KEY_A=65 起，与 find_keycode_from_string 同值）。
static func resolve_key(code: String) -> int:
	if code.length() == 1:
		var c: String = code[0]
		if (c >= "0" and c <= "9") or (c >= "A" and c <= "Z") or (c >= "a" and c <= "z"):
			return c.unicode_at(0)
	if _KEY_OVERRIDES.has(code):
		return int(_KEY_OVERRIDES[code])
	return OS.find_keycode_from_string(code)


## 鼠标按钮名 → MouseButton 枚举值（未知返回 0）。
static func mouse_id(id: String) -> int:
	return int(MOUSE_IDS.get(id, 0))


## bind 字典 → InputEvent（keycode / physical_keycode / mouse + 修饰键）。
## 形态非法返回 null。
static func build_bind_event(bind: Dictionary) -> InputEvent:
	if bind.has("mouse"):
		var mb := InputEventMouseButton.new()
		mb.button_index = mouse_id(String(bind["mouse"])) as MouseButton
		if mb.button_index == 0:
			return null
		return mb
	var ev := InputEventKey.new()
	var code: int = 0
	if bind.has("physical"):
		code = resolve_key(String(bind["physical"]))
		if code != 0:
			ev.physical_keycode = code as Key
	elif bind.has("key"):
		code = resolve_key(String(bind["key"]))
		if code != 0:
			ev.keycode = code as Key
	else:
		return null
	if code == 0:
		push_warning("[InputBindings] 绑定键名解析失败: %s" % bind)
		return null
	for m: String in bind.get("mods", []):
		match m:
			"CTRL": ev.ctrl_pressed = true
			"META": ev.meta_pressed = true
			"ALT": ev.alt_pressed = true
			"SHIFT": ev.shift_pressed = true
	return ev


## 单个绑定 → 展示键名（改键面板/提示文案共用）。
static func bind_hint(bind: Dictionary) -> String:
	if bind.is_empty():
		return "—"
	if bind.has("mouse"):
		return String(MOUSE_DISPLAY.get(String(bind["mouse"]), String(bind["mouse"])))
	var key: String = String(bind.get("physical", bind.get("key", "")))
	var prefix := ""
	for m: String in bind.get("mods", []):
		prefix += m.to_lower().capitalize() + "+"
	return prefix + _key_display(key)


static func _key_display(code: String) -> String:
	if code.length() == 1:
		return code
	if _KEY_DISPLAY_ZH.has(code.to_upper()):
		return String(_KEY_DISPLAY_ZH[code.to_upper()])
	var resolved := resolve_key(code)
	if resolved == 0:
		return code
	var s := OS.get_keycode_string(resolved)
	return s if not s.is_empty() else code


# ───────────────────────── 覆盖层合并与查询 ─────────────────────────

## 基础表 + 覆盖层 → 生效数据（不改入参）。
static func merge(base: Dictionary, overrides: Dictionary) -> Dictionary:
	if overrides.is_empty():
		return base
	var out := base.duplicate(true)
	for a: Dictionary in out.get("actions", []):
		var action := String(a.get("action", ""))
		if overrides.has(action):
			a["binds"] = (overrides[action] as Array).duplicate(true)
	return out


## 动作当前生效绑定（data 为合并后数据；未知动作空数组）。
static func binds_of(data: Dictionary, action: String) -> Array:
	for a: Dictionary in data.get("actions", []):
		if String(a.get("action", "")) == action:
			return a.get("binds", [])
	return []


## 动作基础表默认绑定（base 为未合并数据；未知动作空数组）。
static func base_binds(base: Dictionary, action: String) -> Array:
	return binds_of(base, action)


## 读取覆盖层（校验 bind 形态；空数组合法 = 有意解绑；坏文件告警后按无覆盖）。
static func read_overrides(path: String) -> Dictionary:
	if path.is_empty() or not FileAccess.file_exists(path):
		return {}
	var cf := ConfigFile.new()
	if cf.load(path) != OK:
		push_warning("[InputBindings] 改键覆盖表读取失败: %s" % path)
		return {}
	var raw: Variant = cf.get_value(OVERRIDE_SECTION, OVERRIDE_KEY, {})
	if not (raw is Dictionary):
		return {}
	var out: Dictionary = {}
	for action_v: Variant in (raw as Dictionary).keys():
		var action := String(action_v)
		var binds_v: Variant = (raw as Dictionary)[action_v]
		if action.is_empty() or not (binds_v is Array):
			continue
		var clean: Array = []
		for bind_v: Variant in binds_v:
			if bind_v is Dictionary and build_bind_event(bind_v as Dictionary) != null:
				clean.append((bind_v as Dictionary).duplicate(true))
		out[action] = clean
	return out


## 写覆盖层（保留文件中未来其他节）。
static func write_overrides(path: String, overrides: Dictionary) -> void:
	var cf := ConfigFile.new()
	if FileAccess.file_exists(path):
		cf.load(path)
	cf.set_value(OVERRIDE_SECTION, OVERRIDE_KEY, overrides)
	var err := cf.save(path)
	if err != OK:
		push_error("[InputBindings] 改键覆盖表保存失败(%d): %s" % [err, path])


## 新绑定在同域内会撞到的其他动作（跨域同键是模式态常态，不算冲突）。
static func conflicting_actions(data: Dictionary, action: String, bind: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var target := build_bind_event(bind)
	if target == null:
		return out
	var meta := {}
	for a: Dictionary in data.get("actions", []):
		if String(a.get("action", "")) == action:
			meta = a
			break
	var domain := String(meta.get("domain", ""))
	for a: Dictionary in data.get("actions", []):
		var other := String(a.get("action", ""))
		if other == action or String(a.get("domain", "")) != domain:
			continue
		for b: Dictionary in a.get("binds", []):
			if same_event(target, build_bind_event(b)):
				out.append(other)
				break
	return out


# ───────────────────────────── 事件捕获 ─────────────────────────────

## InputEvent → bind 字典（捕获态用；ESC/无键码/抬起事件返回空）。
## 键盘取物理键位（位置语义，与玩法键一致）+ 当前修饰键。
static func event_to_bind(event: InputEvent) -> Dictionary:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			return {}
		for id: String in MOUSE_IDS:
			if int(MOUSE_IDS[id]) == int(mb.button_index):
				return {"mouse": id}
		return {}
	if event is InputEventKey:
		var ke := event as InputEventKey
		if not ke.pressed or ke.echo:
			return {}
		var code := int(ke.physical_keycode)
		if code == 0:
			code = int(ke.keycode)
		var name := _keycode_name(code)
		if name.is_empty():
			return {}
		var bind := {"physical": name}
		var mods: Array = []
		if ke.ctrl_pressed:
			mods.append("CTRL")
		if ke.alt_pressed:
			mods.append("ALT")
		if ke.shift_pressed:
			mods.append("SHIFT")
		if ke.meta_pressed:
			mods.append("META")
		if not mods.is_empty():
			bind["mods"] = mods
		return bind
	return {}


## 键码 → 可被 resolve_key 反解的键名（引擎展示串；解析不了返回空）。
static func _keycode_name(code: int) -> String:
	if code == 0:
		return ""
	var s := OS.get_keycode_string(code as Key)
	return s if not s.is_empty() and resolve_key(s) != 0 else ""


## 两个 InputEvent 是否是同一绑定（键码/鼠标键 + 修饰键全等）。
static func same_event(a: InputEvent, b: InputEvent) -> bool:
	if a == null or b == null or a.get_class() != b.get_class():
		return false
	if a is InputEventMouseButton:
		return (a as InputEventMouseButton).button_index == (b as InputEventMouseButton).button_index
	if a is InputEventKey:
		var ka := a as InputEventKey
		var kb := b as InputEventKey
		var ca: int = int(ka.physical_keycode) if ka.physical_keycode != 0 else int(ka.keycode)
		var cb: int = int(kb.physical_keycode) if kb.physical_keycode != 0 else int(kb.keycode)
		return ca == cb and ka.ctrl_pressed == kb.ctrl_pressed \
				and ka.alt_pressed == kb.alt_pressed \
				and ka.shift_pressed == kb.shift_pressed \
				and ka.meta_pressed == kb.meta_pressed
	return false
