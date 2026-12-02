extends Node
## gate_travel_flow.gd —— 城门旅行的运行时编排（GameRoot 常驻子节点，跨图不随地图释放）。
##
## 把「确认目的地 → 淡出 + 路线卡 → SceneLoader 换图 → 淡入 → 解锁」串成一条链，
## 与 travel_flow_state.gd（纯状态机）分工：状态/方向契约在状态机，节奏与场景
## 交互在本类。挂在 GameRoot 下而不是地图下——换图时旧图会 queue_free，挂地图上
## 的协程会随节点一起死掉，淡入与解锁就永远走不到。
##
## 过渡复用 MapTransitionOverlay（travel_started/travel_completed 的既有黑场）：
## 编排期间置 orchestrated，屏蔽遮罩自己的信号驱动淡入淡出，节奏完全由本类掌握；
## 普通旅行（战略图快速旅行等）不经过本类时，遮罩行为与原来一致。
##
## 输入锁：淡出前把 InputDispatcher 切到 UI 模式（无 handler = 释放玩家接管），
## 到达淡入结束后恢复出发前模式。换图失败时同时恢复旧图与输入模式，选项框重新
## 可弹（rearm）。

const StateScript := preload("res://modules/world/scripts/travel/travel_flow_state.gd")
const OVERLAY_NAME := "MapTransition"
## 淡出/路线卡/淡入时长（秒）；路线卡在同步换图期间保持上屏，就是玩家看到的过渡画面
const FADE_OUT_SEC := 0.22
const CARD_HOLD_SEC := 0.14
const ARRIVE_HOLD_SEC := 0.08
const FADE_IN_SEC := 0.38

## 过渡卡上屏（dev 走查截图锚点；同步换图前最后一帧可见）
signal transition_shown(to_map_id: String)
## 一趟结束：ok=false 时玩家仍在原图原位置，输入已恢复
signal travel_finished(ok: bool, to_map_id: String)

var _root: Node = null
var _state: Variant = null
var _busy: bool = false


func setup(root: Node) -> void:
	_root = root
	_state = StateScript.new()


## 供 dev 走查/单测读状态（返回状态机对象，调用方只读 phase 等字段）
func get_state() -> RefCounted:
	return _state


func is_busy() -> bool:
	return _busy


## 城门选项确认入口。返回 false = 正在另一趟旅行中或状态非法（调用方不淡出）。
## from_label = 出发地显示名（到达后目的地城门框"回 <出发地>"用；可空）
func start(exit_side: int, target_map_id: String, target_label: String,
		mode: int = WorldAPI.TravelMode.TELEPORT, from_label: String = "") -> bool:
	if _root == null or _busy:
		return false
	var sl: Node = _root.get("scene_loader")
	if sl == null or not sl.has_method("travel_to_map"):
		return false
	var from_id := String(sl.get("current_map_id"))
	# 上一趟已到站：先复位再开下一趟（同一状态对象复用）
	if _state.phase == StateScript.Phase.ARRIVED or _state.phase == StateScript.Phase.CANCELLED \
			or _state.phase == StateScript.Phase.FAILED:
		_state.reset()
	if not _state.open(exit_side, from_id):
		return false
	if not _state.choose(target_map_id, target_label):
		return false
	_busy = true
	_run(exit_side, target_map_id, target_label, mode, from_id, from_label)
	return true


func _run(exit_side: int, target_map_id: String, target_label: String, mode: int,
		from_id: String, from_label: String) -> void:
	var sl: Node = _root.get("scene_loader")
	var prev_mode := _input_mode()
	_set_input_mode(PlayerControlAPI.Mode.UI)
	var overlay: Node = _find_overlay()
	if overlay != null and overlay.has_method("fade_to_black"):
		await overlay.fade_to_black(FADE_OUT_SEC)
	if overlay != null and overlay.has_method("set_route_card"):
		overlay.set_route_card(_route_text(target_label, exit_side))
	await _wait(CARD_HOLD_SEC)
	transition_shown.emit(target_map_id)
	if not _state.begin_transit():
		await _unlock(prev_mode, overlay)
		_busy = false
		travel_finished.emit(false, target_map_id)
		return
	# 目标图/进图侧已经由状态机在 choose 时定下；SceneLoader 只负责换图 + 落点提示
	var new_map: Node2D = sl.travel_to_map(target_map_id, mode, int(_state.entry_side), {
		"spawn_hint": "gate",
		"gate_from_map": from_id,
		"gate_from_label": from_label,
		"gate_exit_side": exit_side,
	})
	if new_map == null:
		var reason := "换图失败（%s 未注册或实例化失败）" % target_map_id
		_state.fail(reason)
		push_warning("[GateTravelFlow] " + reason)
		_rearm_prompt()
		await _unlock(prev_mode, overlay)
		_busy = false
		travel_finished.emit(false, target_map_id)
		return
	var arrived_id := String(sl.get("current_map_id"))
	if not _state.arrive(arrived_id):
		push_warning("[GateTravelFlow] " + _state.fail_reason)
	# 玩家实体由 GameRoot 的 map_loaded 编排同步 spawn（bake 等 await 在其后），
	# 走到这里玩家应已就位；朝向由 map_flow 按落点写。
	await _wait(ARRIVE_HOLD_SEC)
	if overlay != null and overlay.has_method("clear_route_card"):
		overlay.clear_route_card()
	if overlay != null and overlay.has_method("fade_from_black"):
		await overlay.fade_from_black(FADE_IN_SEC)
	_set_input_mode(prev_mode)
	_busy = false
	travel_finished.emit(true, arrived_id)


## 路线卡文字：目的地名 + 行进方向箭头（文字最少化，只留名字和方向）
func _route_text(label: String, exit_side: int) -> String:
	var name := label if not label.is_empty() else ""
	if exit_side == WorldAPI.EntrySide.LEFT:
		return "← %s" % name
	return "%s →" % name


func _find_overlay() -> Node:
	if _root == null:
		return null
	return _root.get_node_or_null(OVERLAY_NAME)


func _input_mode() -> int:
	var disp: Node = _root.get("input_dispatcher") if _root != null else null
	if disp != null and disp.has_method("get_mode"):
		return int(disp.get_mode())
	return PlayerControlAPI.Mode.EXPLORE


func _set_input_mode(mode: int) -> void:
	var disp: Node = _root.get("input_dispatcher") if _root != null else null
	if disp != null and disp.has_method("set_mode"):
		disp.set_mode(mode)


## 失败回退：淡回旧图并恢复输入；选项框重新可弹（玩家还在触发带里时能重试）
func _unlock(prev_mode: int, overlay: Node) -> void:
	if overlay != null and overlay.has_method("clear_route_card"):
		overlay.clear_route_card()
	if overlay != null and overlay.has_method("fade_from_black"):
		await overlay.fade_from_black(FADE_IN_SEC)
	_set_input_mode(prev_mode)


func _rearm_prompt() -> void:
	if _root == null:
		return
	var map: Node = _root.get_current_map() if _root.has_method("get_current_map") else null
	if map == null:
		return
	var prompt: Node = map.get_node_or_null("GatePrompt")
	if prompt != null and prompt.has_method("rearm"):
		prompt.rearm()


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout
