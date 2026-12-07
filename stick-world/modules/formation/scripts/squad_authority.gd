extends RefCounted
## 权威值域助手 —— 从 formation_system.gd 拆出的权威值评分内核与跳槽参数调度子域。
##
## 覆盖：评分内核（get_squad_authority / should_switch_squad / org_data 归一化取数）、
## 跳槽参数装载与调参（AUTHORITY_DEFAULTS ← config/ai/formation_authority.tres）、
## 状态快照（get_authority_switch_state）与扫描节拍驱动（tick_authority_switch）。
## 换班行为评估（evaluate_switches/错峰相位）在 squad_authority_market.gd，两侧共用宿主。
##
## 纪律：AUTHORITY_* 常量、AUTHORITY_DEFAULTS 与全部 _authority_* 状态留宿主，
## 经 _host 读写；本类无自持状态。

const ScriptSquadSnapshot := preload("res://modules/formation/scripts/squad_snapshot.gd")

var _host


func _init(host) -> void:
	_host = host


## 组织数据归一化查询（权威值三计价项的统一取数口）：
## organization_api.get_organization 的生产形态是 {ok, data} 包装（api → manager），
## 而单测桩常直接返回裸组织数据字典。本口两种形态都接受：有 ok+data 键则解包 data
## （ok=false 视为无数据），否则裸字典原样返回；缺载/查询不可用返回 {}。
## 归一化理由：调用点只有权威值计价与骨干守卫，把形态差异收敛在一个取数口，
## api 未来若退回裸数据形态，生产路径不需要改动。
func org_data(org_id: String) -> Dictionary:
	if _host._org_api == null or not _host._org_api.has_method("get_organization"):
		return {}
	var raw: Dictionary = _host._org_api.get_organization(org_id)
	if raw.is_empty():
		return {}
	if raw.has("ok") and raw.has("data"):
		if not bool(raw.get("ok", false)):
			return {}
		var data: Variant = raw.get("data", {})
		return data if data is Dictionary else {}
	return raw


## 小队权威值评分（R4 择班内核）：班长在场 1.0 + 组织指挥官在册 0.5 + 班长被玩家接管
## 0.2；组织查询不可用（_org_api 缺载/无该方法）时跳过指挥官项；小队不存在返回 -INF
##（调用方以"可入"语义处理无班情况）。
func get_squad_authority(squad_id: String) -> float:
	if not _host._squads.has(squad_id):
		return -INF
	var squad: Dictionary = _host._squads[squad_id]
	var score: float = 0.0
	var leader: Node = squad.get("leader", null)
	if leader != null and is_instance_valid(leader):
		score += _host.AUTHORITY_LEADER_BASE
		if leader.has_method("is_user_controlled") and leader.is_user_controlled():
			score += _host.AUTHORITY_PLAYER_BONUS
	var org: Dictionary = org_data(squad_id)
	if not org.is_empty() and str(org.get("commander_id", "")) != "":
		score += _host.AUTHORITY_COMMANDER_BONUS
	return score


## 换班判定（R4 滞回）：候选班权威须高出当前班 authority_margin 以上才值得换；
## 当前无班（current_authority = -INF）时任何候选班都值得进（-INF + margin 仍为
## -INF，浮点语义天然成立，无需特判）。
func should_switch_squad(current_authority: float, candidate_authority: float) -> bool:
	return candidate_authority > current_authority + _host.AUTHORITY_MARGIN


## 装载跳槽参数（setup 调用）：代码默认 ← BalanceConfig ai.formation_authority.global
## 行覆盖（只认默认键防错字；缺载安全回退代码默认）。循环内核见 squad_snapshot.load_overrides。
func load_authority_params() -> void:
	_host._authority_params = ScriptSquadSnapshot.load_overrides(
			_host.AUTHORITY_DEFAULTS.duplicate(true), "ai.formation_authority.global")


## 测试/调参出口：合并覆盖跳槽参数（不改 BalanceConfig）。
func set_authority_params(params: Dictionary) -> void:
	for k in params.keys():
		if _host._authority_params.has(k):
			_host._authority_params[k] = params[k]


## 跳槽状态快照（调试/UI/测试观测位）。前五项为运行态计数，后段为档案实值只读镜像
## （UI 数值单一真相源：候选半径/冷却等直接取自装载后的 _authority_params，不再让
## UI 端镜像常量与档案脱钩；键缺失时回落 AUTHORITY_DEFAULTS 同值，出口恒有值）。
func get_authority_switch_state() -> Dictionary:
	return {
		"enabled": bool(_host._authority_params.get("authority_switch_enabled", false)),
		"clock": _host._authority_clock,
		"evaluated_last": _host._authority_last_eval_count,
		"registered": _host._authority_next_eval.size(),
		"cooling": _host._authority_cooldown_until.size(),
		# ── 档案实值只读镜像（参数出口）──
		"candidate_radius": float(_host._authority_params.get("authority_candidate_radius", 800.0)),
		"cooldown": float(_host._authority_params.get("authority_switch_cooldown", 20.0)),
		"scan_interval": float(_host._authority_params.get("authority_scan_interval", 0.5)),
		"eval_interval": float(_host._authority_params.get("authority_eval_interval", 2.0)),
		"player_squad_bonus": float(_host._authority_params.get("authority_player_squad_bonus", 0.2)),
		"stay_in_player_squad_bonus": float(_host._authority_params.get("authority_stay_in_player_squad_bonus", 0.5)),
		"leader_release_threshold": float(_host._authority_params.get("authority_leader_release_threshold", 0.3)),
		"max_switches_per_squad_tick": int(_host._authority_params.get("authority_max_switches_per_squad_tick", 1)),
	}


## 跳槽评估节拍驱动（_process 调用）：按 authority_scan_interval 累积每拍扫描到期单位；
## 开关关闭直接返回（不累积时钟 = 零开销零行为，零回归基线）。评估内核在拆分助手。
func tick_authority_switch(delta: float) -> void:
	if not bool(_host._authority_params.get("authority_switch_enabled", false)):
		return
	if _host._squads.is_empty():
		return
	_host._authority_scan_timer += delta
	var beat: float = maxf(float(_host._authority_params.get("authority_scan_interval", 0.5)), 0.05)
	if _host._authority_scan_timer < beat:
		return
	_host._authority_scan_timer = 0.0
	_host._authority_clock += beat
	if _host._authority_market != null:
		_host._authority_market.evaluate_switches(beat)
