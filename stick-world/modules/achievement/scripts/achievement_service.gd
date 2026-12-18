extends Node
## 成就解锁服务 —— 订阅现有 EventBus/WorldState 事件做条件评估与幂等解锁。
##
## 事件面（零跨模块 get_node）：
##   - EventBus：territory_captured / battle_settled / user_control_started
##   - economy api（group economy_api，鸭型 connect）：settlement_founded /
##     building_completed / organization_ready / feed_posted（科研院出技能计数，
##     呈报行文本含「科研院」与「研究出」——经济内核无专项信号的现行口径）
##   - WorldState 账面：人口/城市数/统一解锁位（world_victory_service 的
##     grant_unlock("world_unified")）
## 解锁动作：AchievementAPI.unlock（幂等）→ 通知 feed 播报 + 叙事档案信件入册。
## 图章墙入口：向 UIAPI 登记预设 "collection" 的接管工厂（顶栏/K 键自动路由真面板）。
## 装配：AchievementAPI.mount(root)（幂等，组内查重）。

const WALL_SCRIPT: GDScript = preload("res://modules/achievement/ui/achievement_wall_panel.gd")
const CONDITIONS := preload("res://modules/achievement/scripts/achievement_conditions.gd")

## 图章获得信件的署名（通用描述性称谓口径）
const STAMP_SENDER := "图章册"

var _root: Node = null
var _econ_pending := true   ## economy api 晚装配补挂标记（挂上即停）


func setup(root: Node) -> void:
	_root = root
	add_to_group("achievement_service")
	var bus := get_node_or_null("/root/EventBus")
	if bus != null:
		if bus.has_signal("territory_captured"):
			bus.territory_captured.connect(_on_territory_captured)
		if bus.has_signal("battle_settled"):
			bus.battle_settled.connect(_on_battle_settled)
		if bus.has_signal("user_control_started"):
			bus.user_control_started.connect(_on_user_control_started)
		if bus.has_signal("game_loaded"):
			bus.game_loaded.connect(_on_game_loaded)
	# 图章墙接管顶栏/快捷键的 "collection" 预设（未装配环境回退占位内容）
	UIAPI.register_empire_panel_opener(self, "collection", _open_wall)
	_evaluate()


func _process(_delta: float) -> void:
	if _econ_pending:
		_connect_economy()


func _on_game_loaded(_slot: int) -> void:
	# 读档恢复记录/计数器后重估一次（条件已成立但未解锁的旧档补解锁，幂等）
	_evaluate()


func _connect_economy() -> void:
	var tree := get_tree()
	if tree == null:
		return
	var econ: Node = tree.get_first_node_in_group("economy_api")
	if econ == null:
		return
	for sig: String in ["settlement_founded", "building_completed", "organization_ready"]:
		if econ.has_signal(sig) and not econ.is_connected(sig, _econ_tick):
			econ.connect(sig, _econ_tick)
	if econ.has_signal("feed_posted") and not econ.feed_posted.is_connected(_on_econ_feed):
		econ.feed_posted.connect(_on_econ_feed)
	_econ_pending = false


## 经济侧通用节拍（聚落/建筑/组织事件 → 重估；信号签名不一，收宽容参数）
func _econ_tick(_a: Variant = null, _b: Variant = null) -> void:
	_evaluate()


# ─────────────────────────── 事件计数 ────────────────────────────

func _on_territory_captured(_settlement_id: String, _from: String, to: String) -> void:
	if to == "player":
		AchievementAPI.increment_counter("captures")
	_evaluate()


func _on_battle_settled(_battle_id: String, summary: Dictionary) -> void:
	if str(summary.get("player_faction", "")) != "player":
		return
	if bool(summary.get("player_wins", false)):
		AchievementAPI.increment_counter("battle_wins")
	_evaluate()


func _on_user_control_started(_entity = null) -> void:
	if AchievementAPI.get_counter("takeover") == 0:
		AchievementAPI.increment_counter("takeover")
	_evaluate()


## 经济呈报流：科研院出技能计数（文本口径见类头）+ 通用重估节拍
func _on_econ_feed(text: String, _level: String) -> void:
	if text.begins_with("科研院") and text.contains("研究出"):
		AchievementAPI.increment_counter("research_done")
	_evaluate()


# ─────────────────────────── 条件评估与解锁 ────────────────────────────

## 全表重估（幂等解锁；15 枚量级，事件驱动的全表扫无性能压力）
func _evaluate() -> void:
	var ctx := _build_context()
	for def: Dictionary in AchievementAPI.get_achievement_defs():
		var cond := String(def.get("cond", ""))
		if not CONDITIONS.KNOWN_CONDS.has(cond):
			continue
		var def_id := String(def.get("id", ""))
		if def_id.is_empty() or AchievementAPI.is_unlocked(def_id):
			continue
		if not CONDITIONS.evaluate(cond, int(def.get("threshold", 1)), ctx):
			continue
		var r: Dictionary = AchievementAPI.unlock(def_id, ctx)
		if bool(r.get("ok", false)) and not bool(r.get("already", false)):
			_announce(def, int(ctx.get("day", 0)))


## 组装评估上下文：计数器（随档）+ WorldState 账面 + economy 鸭型查询
func _build_context() -> Dictionary:
	var econ: Node = null
	var tree := get_tree()
	if tree != null:
		econ = tree.get_first_node_in_group("economy_api")
	var ctx: Dictionary = {
		"day": _current_day(),
		"captures": AchievementAPI.get_counter("captures"),
		"battle_wins": AchievementAPI.get_counter("battle_wins"),
		"takeover": AchievementAPI.get_counter("takeover") > 0,
		"settlements_founded": AchievementAPI.get_counter("settlements_founded"),
		"buildings_built": AchievementAPI.get_counter("buildings_built"),
		"research_done": AchievementAPI.get_counter("research_done"),
		"population": 0,
		"iron_swords": 0,
		"cities_owned": 0,
		"standing_army": false,
		"forge_ready": false,
		"world_unified": WorldState != null and WorldState.has_unlock("world_unified"),
		"stamps": AchievementAPI.get_records().size(),
	}
	if WorldState != null:
		ctx["population"] = WorldState.faction_population("player")
		ctx["cities_owned"] = WorldState.get_faction_cities("player").size()
	if econ != null and econ.get("state") != null:
		_fill_economy(ctx, econ.get("state"))
	return ctx


## economy 聚落账面 → 上下文（鸭型：方法缺失即保持默认）
func _fill_economy(ctx: Dictionary, st: Variant) -> void:
	if st.has_method("stock"):
		ctx["iron_swords"] = int(st.stock("iron_sword"))
	if not st.has_method("first_org_of_template"):
		return
	var army: Dictionary = st.first_org_of_template("standing_army")
	ctx["standing_army"] = not army.is_empty() \
			and not ((army.get("slots", {}).get("军事", {}).get("persons", []) as Array).is_empty())
	var forge: Dictionary = st.first_org_of_template("smithy_shop")
	if forge.is_empty():
		return
	ctx["forge_ready"] = bool(st.org_equip(forge, "熔炉")) if st.has_method("org_equip") else true


## 解锁播报：通知 feed + 叙事档案信件（图章附带获得时刻的历史记录，07 §四）
func _announce(def: Dictionary, day: int) -> void:
	var name_zh := String(def.get("name_zh", def.get("id", "")))
	var bus := get_node_or_null("/root/EventBus")
	if bus != null and bus.has_signal("ui_notification"):
		bus.ui_notification.emit("图章", "获得图章：%s" % name_zh, "good")
	UIAPI.narrative_push(UIAPI.NARRATIVE_LETTER, "图章入册：%s" % name_zh,
			"%s 已入册。\n\n条件：%s\n获得时刻：第 %d 天。" % [
				name_zh, String(def.get("condition_desc", "")), day],
			{"sender": STAMP_SENDER, "day": day,
			"meta": {"achievement_id": String(def.get("id", ""))}})


func _current_day() -> int:
	if WorldState == null:
		return 0
	return int(WorldState.game_time / 24.0) + 1


# ─────────────────────────── 图章墙入口（接管 collection 预设） ────────────────────────────

func _open_wall(layer: Control) -> Control:
	var panel: Control = UIKit.full_rect(WALL_SCRIPT, "AchievementWallPanel")
	return UIAPI.present_empire_screen(layer, panel)
