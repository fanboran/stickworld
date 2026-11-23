extends RefCounted
## ai_stuck_watchdog.gd —— AIController 卡死看门狗子域助手（自宿主下沉，行数棘轮口径）。
##
## 语义（对齐缺陷表 9h「全员卡死」）：O(1) 只记上次采样位置 + 累计计时，
## 不扫描邻居/列表——逐单位每拍调用零额外分配。判定 = 有移动意图（实体速度
## 超阈值）但窗口内净位移低于下限（意图在跑、实际钉死——典型于互相对穿卡位/
## 分离力对冲）。触发动作：战斗中重进 attack（enter 清目标/持瞄 → 下一拍重选
## 目标）+ 一次短分离推力（随机方向覆盖行为层意图，行为下一拍收回控制权）；
## 号令行军等非战斗行为只推力不清令（号令是玩家意图不归看门狗撤）。
## 无意图（站桩输出/硬直/待命）即清零重计——不误伤合法静止。
##
## 纪律：状态（_wd_*）随逻辑迁入本助手；宿主 ai_controller 保留 `_watchdog_tick`
## 薄壳（一行转发）。时钟（_world_time）/实体/状态机/命运骰经 _ai 回引读取。

## 宿主 AIController 回引（禁类型标注防循环 preload）
var _ai = null
## 窗口累计计时（s）
var _wd_timer: float = 0.0
## 窗口起点位置（进入有意图态时采样；窗口到期时与此比较算净位移）
var _wd_last_pos: Vector2 = Vector2.ZERO
## 分离推力截止时刻（_ai._world_time 时钟；推力期内每拍覆盖行为层移动意图）
var _wd_nudge_until: float = -1.0e9
## 分离推力方向（触发时随机掷一次，短窗内恒定）
var _wd_nudge_dir: Vector2 = Vector2.ZERO


func _init(ai) -> void:
	_ai = ai


## 每 AI 拍推进（决策之后跑：触发时的分离推力覆盖行为层本拍移动意图）
func tick(delta: float) -> void:
	var profile: Dictionary = _ai._get_behavior_profile()
	if not bool(profile.get("stuck_watchdog_enabled", true)):
		return
	# 分离推力期内先覆盖移动意图（本拍行为层已跑完，这里最后写=生效）
	if _ai._world_time < _wd_nudge_until:
		if _ai._entity.has_method("ai_move"):
			_ai._entity.ai_move(_wd_nudge_dir, false)
	var pos: Vector2 = _ai._entity.global_position
	var intent_min: float = maxf(float(profile.get("stuck_watchdog_intent_speed", 10.0)), 0.1)
	if _ai._entity.velocity.length_squared() < intent_min * intent_min:
		_wd_timer = 0.0
		_wd_last_pos = pos
		return
	if _wd_timer <= 0.0:
		_wd_last_pos = pos
	_wd_timer += delta
	if _wd_timer < maxf(float(profile.get("stuck_watchdog_window", 2.0)), 0.1):
		return
	_wd_timer = 0.0
	var drift: float = pos.distance_to(_wd_last_pos)
	_wd_last_pos = pos
	if drift >= float(profile.get("stuck_watchdog_min_drift", 12.0)):
		return  # 窗口内确实挪动了：不算卡死
	_break(profile, pos)


## 卡死触发处置：换目标（战斗中重进 attack）+ 分离推力 + 可关调试日志。
func _break(profile: Dictionary, pos: Vector2) -> void:
	_wd_nudge_dir = Vector2(_ai._dice_range(-1.0, 1.0), _ai._dice_range(-1.0, 1.0)).normalized()
	_wd_nudge_until = _ai._world_time + 0.25
	if _ai._state_machine != null and _ai._state_machine.get_current_behavior_name() == "attack":
		# 打通态卡死：重进 attack 保留 forced_target（否则 enter 清目标后自由选敌，
		# 拦路者插叙失效）；自由战斗卡死维持原样（enter 清目标 = 换目标）
		var p: Dictionary = {"forced_target": _ai._breach_target} if _ai.is_breach_engaged() else {}
		_ai._state_machine.travel("attack", p)  # enter 清 _target/_aim → 下一拍重选目标
	if bool(profile.get("stuck_watchdog_log", true)):
		var behavior: String = _ai._state_machine.get_current_behavior_name() \
				if _ai._state_machine != null else "?"
		print("[AIController] 卡死看门狗触发: pos=%v 行为=%s 换目标+分离推力" % [pos, behavior])
