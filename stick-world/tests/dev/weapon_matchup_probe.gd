extends Node
## 武器对照实验（headless 工装，非 CI）：同兵力不同武器的战果对照——
## 每场两侧等人数混战到收束，打印存活/用时。战斗平衡表「实测对照」段的数据源
## （理论矩阵见 docs/项目/交接/战斗平衡表.md，本探针跑真场景验证差异化生效）。
##
## 用法：
##   godot --headless --path stick-world --audio-driver Dummy \
##         res://tests/dev/weapon_matchup_probe.tscn
## 输出：[MATCHUP] 行逐场战果 + [MATCHUP-DONE] 收尾（无失败码——探针只测差异
## 方向不判对错：戟多目标应快于剑对剑基线、斧锤应慢速重击高战损等，人工判读）。

const _GameRootScene: PackedScene = preload("res://modules/world/scenes/game_root.tscn")
const _StickmanScene: PackedScene = preload("res://modules/units/scenes/stickman_entity.tscn")

## 对照场次：[攻方武器列表, 守方武器列表, 标签]（武器 = WeaponType 枚举值）
const MATCHUPS: Array = [
	[[0, 0, 0, 0, 0], [0, 0, 0, 0, 0], "剑5 vs 剑5（对称基线）"],
	[[7, 7, 7, 7, 7], [0, 0, 0, 0, 0], "斧5 vs 剑5（慢速重击对均衡）"],
	[[8, 8, 8, 8, 8], [0, 0, 0, 0, 0], "锤5 vs 剑5（眩晕连锁对均衡）"],
	[[9, 9, 9, 9, 9], [0, 0, 0, 0, 0], "戟5 vs 剑5（横扫对均衡）"],
	[[1, 1, 1, 1, 1], [0, 0, 0, 0, 0], "矛5 vs 剑5（长距拒马对均衡）"],
	[[0, 0, 0, 0, 10], [0, 0, 0, 0, 0], "剑4+弩1 vs 剑5（穿甲远程混编）"],
	[[10, 10, 10, 10, 10], [0, 0, 0, 0, 0], "弩5 vs 剑5（纯穿甲远程）"],
]
## 单场收束超时（s）：超时按剩余兵力判（BattleInstance duration_limit 语义）
const ROUND_LIMIT: float = 60.0

var _game_root: Node = null


func _ready() -> void:
	_run()


func _run() -> void:
	_game_root = _GameRootScene.instantiate()
	add_child(_game_root)
	for i in 1800:
		if _game_root.get("_boot_world_phase") == false and _game_root.get_current_map() != null:
			break
		await get_tree().process_frame
	var loader: Node = _game_root.get("scene_loader")
	if loader != null and loader.has_method("load_map"):
		loader.load_map("battlefield")
	for i in 300:
		await get_tree().process_frame
	var map: Node2D = _game_root.get_current_map()
	if map == null:
		push_error("[Matchup] 地图未加载")
		get_tree().quit(1)
		return

	for m in MATCHUPS:
		var result: Dictionary = await _run_round(map, m[0], m[1], m[2])
		print("[MATCHUP] %s → 攻存 %d / 守存 %d（时长 %.1fs）" % [
				m[2], result["atk"], result["def"], result["dur"]])
	print("[MATCHUP-DONE] 对照实验收尾")
	get_tree().quit(0)


## 跑一场：清场 → 出生 → 开战 → 收束 → 清场，返回战果摘要
func _run_round(map: Node2D, atk_weapons: Array, def_weapons: Array, label: String) -> Dictionary:
	# 清场（上一轮尸体/弹体）
	for e in map.get_entities():
		if is_instance_valid(e):
			e.queue_free()
	for i in 3:
		await get_tree().process_frame
	var mid_x: float = (map.map_left + map.map_right) * 0.5
	var spawn_y: float = map.ground_y + 32.0 * 24.0
	var atk: Array = []
	var def: Array = []
	for i in atk_weapons.size():
		var u := _spawn_unit(map, Vector2(mid_x - 330.0 - float(i / 3) * 60.0,
				spawn_y + float(i % 3) * 90.0), int(atk_weapons[i]))
		if u != null:
			atk.append(u)
	for i in def_weapons.size():
		var u2 := _spawn_unit(map, Vector2(mid_x + 330.0 + float(i / 3) * 60.0,
				spawn_y + float(i % 3) * 90.0), int(def_weapons[i]))
		if u2 != null:
			def.append(u2)
	var battle: Node = _game_root.start_test_battle(atk, def)
	if battle == null:
		push_error("[Matchup] 开战失败: %s" % label)
		return {"atk": -1, "def": -1, "dur": 0.0}
	battle.set("duration_limit", ROUND_LIMIT)
	if TimeManager != null and TimeManager.is_paused():
		TimeManager.set_speed(TimeManager.Speed.X1)
	# 收束等待（战斗实例结束即 queue_free——引用失效即收束；时长循环内跟踪，
	# 释放后 get_duration 不可查，兜底值只补极端帧）
	var dur: float = 0.0
	while is_instance_valid(battle) and battle.is_active():
		dur = float(battle.get_duration())
		await get_tree().create_timer(0.5).timeout
	return {"atk": _alive_of(atk), "def": _alive_of(def), "dur": dur}


func _alive_of(units: Array) -> int:
	var n: int = 0
	for u in units:
		if is_instance_valid(u) and not u.is_dead():
			n += 1
	return n


func _spawn_unit(map: Node2D, pos: Vector2, wtype: int) -> Node2D:
	var e: Node2D = map.spawn_entity(_StickmanScene, pos)
	if e == null:
		return null
	if e.get("foot_offset") != null \
			and not (e.has_method("is_on_billboard_map") and e.is_on_billboard_map()):
		e.global_position.y = pos.y - e.foot_offset
	if e.has_method("set_user_controlled"):
		e.set_user_controlled(false)
	var wm: Node = e.get_node_or_null("WeaponMount")
	if wm != null:
		wm.weapon_type = wtype
	var hc = e.get("health_component")
	if hc != null and float(hc.get("hp")) <= 0.0:
		hc.set("hp", hc.get("max_hp"))
	return e
