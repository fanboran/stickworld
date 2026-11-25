extends Node
## InputBindings（L0 自动加载）—— 按键绑定的单一真相源装载器。
## 无 class_name（与 autoload 同名会 Parse Error；静态方法经 preload 调用，
## 运行时实例经单例名 InputBindings 访问）。
##
## 数据 = assets/config/input_actions.json（域/动作/标注/绑定）；启动时把全部动作
## 注册进引擎 InputMap，代码侧一律 event.is_action_pressed(...) / Input.is_action_pressed(...)
## 查询动作名，不再裸比较键码。展示层（键鼠说明图/提示文案）从同一份 JSON 取标注。
##
## 绑定语义（三种 bind 形态）：
##   {"physical": "W"}    位置语义（玩法键：WASD/QEZ/数字行/非字符键…）
##                         → InputEventKey.physical_keycode，非美式布局（AZERTY 等）按位置命中
##   {"key": "S", "mods": ["CTRL"]}  标签语义（带修饰键的快捷键）
##                         → InputEventKey.keycode + 修饰键状态
##   {"mouse": "LEFT"}     鼠标键 → InputEventMouseButton
##
## ESC 例外：模态栈逐层退栈语义分散在多个控制器，保持裸键码比较（各入口自带
## echo 过滤），不入动作表。
## echo：InputEvent.is_action_pressed 默认 allow_echo=false → 键盘重复自动过滤，
## 切换型热键无按住连发风险；轮询侧 Input.is_action_just_pressed 同理只响一次。
##
## 重绑定覆盖层：玩家改键存 user://input_overrides.cfg（ConfigFile，action → binds
## 全量替换基础表该动作的绑定；空数组 = 有意清空）。启动 reload 时合并后注册，
## 展示侧 data() 同样返回合并结果，因此键鼠说明图/提示文案自动跟上玩家改键。
## 改键即时落盘并重注册该动作的 InputMap，消费侧零改动。
## 绑定原语与覆盖层仓储在子域 InputBindingsOverrides，本类只做缓存/注册/编排。

const Overrides := preload("res://core/autoload/input_bindings_overrides.gd")

const ACTIONS_PATH := "res://assets/config/input_actions.json"
const OVERRIDE_PATH := "user://input_overrides.cfg"

## 展示层兼容出口（KeyBindingRegistry 等经本类取表）
const MOUSE_IDS: Dictionary = Overrides.MOUSE_IDS
const MOUSE_DISPLAY: Dictionary = Overrides.MOUSE_DISPLAY

static var _data: Dictionary = {}
static var _overrides: Dictionary = {}
static var _override_path: String = OVERRIDE_PATH


func _ready() -> void:
	reload()


## 重新装载 JSON 并全量重注册 InputMap（幂等：已存在的动作先擦除再注册）。
## 返回注册的绑定事件数；数据异常返回 -1 并 push_error（启动即红）。
func reload() -> int:
	_data = _load_merged()
	if _data.is_empty():
		push_error("[InputBindings] 动作表装载失败: %s" % ACTIONS_PATH)
		return -1
	return register_all(_data)


## 解析后的完整数据 {domains, actions}（首次访问自动装载；静态可测）。
## 含玩家覆盖层：展示侧读到的就是当前生效绑定。
static func data() -> Dictionary:
	if _data.is_empty():
		_data = _load_merged()
	return _data


## 基础表 + 覆盖层合并装载（并同步静态缓存）。
static func _load_merged() -> Dictionary:
	var base := _parse(ACTIONS_PATH)
	_overrides = Overrides.read_overrides(_override_path)
	if base.is_empty():
		return {}
	return Overrides.merge(base, _overrides)


## 仅测试工装：换覆盖层路径并清空内存态（避免测试污染真实 user:// 改键）。
static func set_override_path_for_tests(path: String) -> void:
	_override_path = path
	_overrides = {}
	_data = {}


# ─────────────────────────── 绑定原语（委托子域） ───────────────────────────

## 键名 → Godot Key 枚举值；解析失败返回 KEY_NONE(0)。
static func resolve_key(code: String) -> int:
	return Overrides.resolve_key(code)


## 鼠标按钮名 → MouseButton 枚举值（未知返回 0）。
static func mouse_id(id: String) -> int:
	return Overrides.mouse_id(id)


## bind 字典 → InputEvent（keycode / physical_keycode / mouse + 修饰键）。
static func build_bind_event(bind: Dictionary) -> InputEvent:
	return Overrides.build_bind_event(bind)


## 单个绑定 → 展示键名（改键面板/提示文案共用）。
static func bind_hint(bind: Dictionary) -> String:
	return Overrides.bind_hint(bind)


## InputEvent → bind 字典（捕获态用；ESC/无键码/抬起事件返回空）。
static func event_to_bind(event: InputEvent) -> Dictionary:
	return Overrides.event_to_bind(event)


# ─────────────────────────── 装载 / 查询 ───────────────────────────

## 全量注册进 InputMap（幂等）。返回注册的绑定事件数。
static func register_all(d: Dictionary) -> int:
	var n: int = 0
	for a: Dictionary in d.get("actions", []):
		var action := String(a.get("action", ""))
		if action.is_empty():
			continue
		_register_action(action, a.get("binds", []))
		n += InputMap.action_get_events(action).size()
	return n


## 动作名 → 动作元数据（label/note/domain/binds；未知返回空字典）。
static func action_meta(action: String) -> Dictionary:
	for a: Dictionary in data().get("actions", []):
		if String(a.get("action", "")) == action:
			return a
	return {}


## 动作名 → 首个绑定的展示键名（"F" / "Ctrl+S" / "左键" / "滚轮上"；未知返回 ""）。
static func action_key_hint(action: String) -> String:
	var binds := binds_of(action)
	if binds.is_empty():
		return ""
	return bind_hint(binds[0])


## 动作当前生效的绑定（含覆盖层；未知动作空数组）。
static func binds_of(action: String) -> Array:
	return Overrides.binds_of(data(), action)


## 动作的基础表默认绑定（不含覆盖层）。
static func default_binds(action: String) -> Array:
	return Overrides.base_binds(_parse(ACTIONS_PATH), action)


## 该动作是否有玩家覆盖。
static func is_overridden(action: String) -> bool:
	data()
	return _overrides.has(action)


## 新绑定在同域内会撞到的其他动作（跨域同键是模式态常态，不算冲突）。
static func conflicting_actions(action: String, bind: Dictionary) -> Array[String]:
	return Overrides.conflicting_actions(data(), action, bind)


# ─────────────────────────── 运行时改绑（设置面板消费） ───────────────────────────

## 改绑单个绑定位（index 越界则追加）。成功返回 true：内存合并、写盘、
## 该动作 InputMap 重注册一次完成，其余动作不受影响。
func rebind(action: String, bind_index: int, bind: Dictionary) -> bool:
	if action.is_empty() or build_bind_event(bind) == null:
		return false
	var binds: Array = binds_of(action).duplicate(true)
	if binds.is_empty() and bind_index > 0:
		return false
	if bind_index < 0 or bind_index >= binds.size():
		binds.append(bind.duplicate(true))
	else:
		binds[bind_index] = bind.duplicate(true)
	return _commit_override(action, binds)


## 清空某绑定位（全部清空 = 动作无绑定；允许有意解绑）。
func unbind(action: String, bind_index: int) -> bool:
	var binds: Array = binds_of(action).duplicate(true)
	if bind_index < 0 or bind_index >= binds.size():
		return false
	binds.remove_at(bind_index)
	return _commit_override(action, binds)


## 恢复单个动作的默认绑定。
func reset_action(action: String) -> bool:
	if not _overrides.has(action):
		return false
	_overrides.erase(action)
	Overrides.write_overrides(_override_path, _overrides)
	_data = _load_merged()
	_register_action(action, default_binds(action))
	return true


## 清空全部覆盖（所有动作恢复基础表绑定）。
func reset_all_bindings() -> void:
	_overrides = {}
	Overrides.write_overrides(_override_path, _overrides)
	_data = _load_merged()
	register_all(_data)


func _commit_override(action: String, binds: Array) -> bool:
	_overrides[action] = binds
	Overrides.write_overrides(_override_path, _overrides)
	_data = _load_merged()
	_register_action(action, binds)
	return true


static func _register_action(action: String, binds: Array) -> void:
	if InputMap.has_action(action):
		InputMap.erase_action(action)
	InputMap.add_action(action)
	for bind: Dictionary in binds:
		var ev := build_bind_event(bind)
		if ev != null:
			InputMap.action_add_event(action, ev)


static func _parse(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("[InputBindings] 打不开动作表: %s" % path)
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if parsed == null or not (parsed is Dictionary) \
			or not (parsed as Dictionary).has("domains") \
			or not (parsed as Dictionary).has("actions"):
		push_error("[InputBindings] 动作表 JSON 结构不符: %s" % path)
		return {}
	return parsed
