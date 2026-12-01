extends RefCounted
## travel_flow_state.gd —— 城门旅行状态机（纯逻辑，不碰场景树）。
##
## 城门链的语义在这里收口，运行时编排（gate_travel_flow.gd）与单测共用同一份：
##   PROMPT   —— 玩家站在城门触发带内，选项框已弹（还没选目的地）
##   DEPARTING—— 已确认目的地，淡出与路线卡阶段
##   TRANSIT  —— SceneLoader 换图进行中（同步加载，期间禁止再操作）
##   ARRIVED  —— 新图就位、玩家已落在城门内侧
##   CANCELLED—— 玩家收起选项框（留在原地，不换图）
##   FAILED   —— 换图失败（旧图保留，调用方负责淡回与解锁）
##
## 方向契约（与 SceneLoader entry_side 同口径，EntrySide.LEFT = 西侧/左缘）：
##   从本图东门（RIGHT）出去 → 目标图从西缘进（LEFT）→ 落在目标图西城门内侧；
##   回程从目标图西门（LEFT）出去 → 回原图东缘进（RIGHT）→ 回到原来那道东门。
## 所以「出门侧」与「进图侧」恒为相反侧；来路门 = 进图侧对应的城门。
##
## 约定：本类不读全局 class_name（headless 单测直接 preload），EntrySide 数值
## 由 WorldAPI 定义（LEFT=0 / RIGHT=1），方向换算只用这两值。

const ENTRY_LEFT := 0    # WorldAPI.EntrySide.LEFT
const ENTRY_RIGHT := 1   # WorldAPI.EntrySide.RIGHT

enum Phase {
	IDLE,
	PROMPT,
	DEPARTING,
	TRANSIT,
	ARRIVED,
	CANCELLED,
	FAILED,
}

var phase: int = Phase.IDLE
## 出发图（换图前记下，回程上下文与失败回退都用它）
var from_map_id: String = ""
## 目标图
var to_map_id: String = ""
## 目的地显示名（路线卡用；空 = 回退 map_id）
var to_label: String = ""
## 玩家从本图哪道城门出去（EntrySide.LEFT = 西门，RIGHT = 东门）
var exit_side: int = ENTRY_LEFT
## 目标图进图侧（恒 = 出门侧的反侧）
var entry_side: int = ENTRY_RIGHT
## 失败原因（FAILED 时有值）
var fail_reason: String = ""


## 打开选项框（玩家进入城门触发带）。只允许从空闲/上一趟终点重新开始。
func open(exit_side_in: int, from_map_id_in: String) -> bool:
	if not _is_restartable():
		return false
	if exit_side_in != ENTRY_LEFT and exit_side_in != ENTRY_RIGHT:
		return false
	phase = Phase.PROMPT
	from_map_id = from_map_id_in
	to_map_id = ""
	to_label = ""
	exit_side = exit_side_in
	entry_side = entry_side_for_exit(exit_side_in)
	fail_reason = ""
	return true


## 确认目的地：PROMPT → DEPARTING，并锁定进图侧。
func choose(target_map_id: String, label: String) -> bool:
	if phase != Phase.PROMPT:
		return false
	if target_map_id.is_empty():
		return false
	to_map_id = target_map_id
	to_label = label if not label.is_empty() else target_map_id
	entry_side = entry_side_for_exit(exit_side)
	phase = Phase.DEPARTING
	return true


## 开始换图（淡出完成、路线卡已上屏之后）。
func begin_transit() -> bool:
	if phase != Phase.DEPARTING:
		return false
	phase = Phase.TRANSIT
	return true


## 到达校验：目标图必须与确认时一致，否则按失败收口。
func arrive(arrived_map_id: String) -> bool:
	if phase != Phase.TRANSIT:
		return false
	if arrived_map_id != to_map_id:
		fail_reason = "到达图不符（期望 %s，实得 %s）" % [to_map_id, arrived_map_id]
		phase = Phase.FAILED
		return false
	phase = Phase.ARRIVED
	return true


## 玩家收起选项框：不换图，停在原地。
func cancel() -> bool:
	if phase != Phase.PROMPT:
		return false
	phase = Phase.CANCELLED
	return true


## 任一行进态失败（换图失败/到达不符之外的异常也走这里）。
func fail(reason: String) -> bool:
	if phase == Phase.IDLE or phase == Phase.ARRIVED \
			or phase == Phase.CANCELLED or phase == Phase.FAILED:
		return false
	fail_reason = reason
	phase = Phase.FAILED
	return true


## 来路门侧（本图哪道城门是刚才进来的那道；无来路上下文返回 0）。
## 到达侧 = 进图侧对应的城门：LEFT 进图 → 西门（-1），RIGHT 进图 → 东门（+1）。
func return_gate_side() -> int:
	if phase != Phase.ARRIVED:
		return 0
	return gate_side_for_entry(entry_side)


## 回程应从本图哪侧出门（= 来路门）；回程的进图侧由 entry_side_for_exit 再取反，
## 正好落回出发图原来的那道门。
func return_exit_side() -> int:
	var g := return_gate_side()
	if g < 0:
		return ENTRY_LEFT
	if g > 0:
		return ENTRY_RIGHT
	return -1


## 复位到空闲（下一次 open 之前调用；便于运行时复用同一个状态对象）。
func reset() -> void:
	phase = Phase.IDLE
	from_map_id = ""
	to_map_id = ""
	to_label = ""
	exit_side = ENTRY_LEFT
	entry_side = ENTRY_RIGHT
	fail_reason = ""


## 出门侧 → 进图侧（恒相反）。
static func entry_side_for_exit(exit_side_in: int) -> int:
	return ENTRY_RIGHT if exit_side_in == ENTRY_LEFT else ENTRY_LEFT


## 进图侧 → 城门侧（-1 西 / +1 东）。
static func gate_side_for_entry(entry_side_in: int) -> int:
	return -1 if entry_side_in == ENTRY_LEFT else 1


func _is_restartable() -> bool:
	return phase == Phase.IDLE or phase == Phase.ARRIVED \
			or phase == Phase.CANCELLED or phase == Phase.FAILED
