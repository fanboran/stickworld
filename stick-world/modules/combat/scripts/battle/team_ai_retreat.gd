extends RefCounted
## TeamAi 撤仗子域（C5）：力量跌破初始基线且敌方仍占优 → 全阵营 RETREAT(withdraw)。
##
## 判定与窗口状态自持；号令下发经宿主 _order_emitter.issue_retreat（players
## 手动保护期仍由 emitter 避让）。本类只被 TeamAi.stance_update 调用。

## 占位阈值：力量跌破初始 35% 且敌方 > 本方 1.2 倍；窗口 15s
const RETREAT_RATIO: float = 0.20
const RETREAT_ENEMY_RATIO: float = 1.2
const RETREAT_WINDOW: float = 15.0

var _host: Variant = null
var _retreating: bool = false
var _retreat_until: float = -1.0e9


func setup(host: Variant) -> void:
	_host = host


## 每拍决策：true = 撤仗窗口/撤仗令已处理，调用方跳过姿态决策。
func tick() -> bool:
	if _retreating:
		if _host._now() < _retreat_until:
			return true
		_retreating = false
	if should_retreat():
		_retreating = true
		_retreat_until = _host._now() + RETREAT_WINDOW
		_host._order_emitter.issue_retreat({"retreat_mode": "withdraw"})
		return true
	return false


func should_retreat() -> bool:
	if _host._stance == _host.STANCE_GARRISON:
		return false
	# 驻守触发（近敌且己方已崩）优先：RALLY 收缩比撤退更保守，不抢姿态机语义。
	if _host.we_have_no_defenders_and_the_enemy_units_are_close():
		return false
	if _host._initial_own_strength <= 0.0 or _host._enemy_strength <= 0.0:
		return false
	var ratio: float = _host._own_strength / _host._initial_own_strength
	return ratio < RETREAT_RATIO and _host._own_strength < _host._enemy_strength * RETREAT_ENEMY_RATIO


func is_retreating() -> bool:
	return _retreating and _host._now() < _retreat_until
