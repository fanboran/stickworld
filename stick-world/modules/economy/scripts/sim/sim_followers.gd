class_name SimFollowers
extends RefCounted
## 追随者三机制（蓝图 §3.9）：自然吸引（床位移民）之外的「雇佣」与「人望」。
##
## - 雇佣：每 CANDIDATE_INTERVAL 游戏小时，若床位有余，聚落门口出现一名候选；
##   付铜币将其纳入人口（技能/属性随候选定），钱货两清。
## - 人望：做事/占领累积 renown，越过阈值时出现「慕名来投」候选（cost=0），
##   同一阈值只触发一次（renown_tier 记账）。
## - 自然吸引仍归 SimPopulation（空床来投），本域不重复。
##
## 候选不是人口——未雇佣前不占床位、不参与生产；婉拒后过一段时间再来。

const SimRng := preload("res://modules/economy/scripts/sim/sim_rng.gd")

const CANDIDATE_INTERVAL_HOURS := 6.0
const HIRE_BASE_COST := 24
const HIRE_SKILL_COST := 12
## 人望阈值：越过即触发一次慕名来投（索引即 renown_tier）
const RENOWN_THRESHOLDS: Array[int] = [8, 20, 40]
const CANDIDATE_ARTS: Array[String] = ["木工", "锻造", "冶炼", "制药", "识字"]

## 独特命名追随者（剧情人物机制位先行；人名/技能为 AI 提案，待剧情批次定稿）。
## 键 = 人望阈值档位（1 起，对应 RENOWN_THRESHOLDS 索引+1）。
const UNIQUE_NPCS := {
	1: {"id": "unique_smith_zhou", "name": "周铁匠",
		"skills": ["锻造", "冶炼"], "attrs": {"str": 7, "int": 5, "agi": 5, "cft": 8, "cmd": 5}},
	2: {"id": "unique_herbalist_lin", "name": "林药师",
		"skills": ["制药", "识字"], "attrs": {"str": 4, "int": 8, "agi": 5, "cft": 6, "cmd": 4}},
	3: {"id": "unique_veteran_oneeye", "name": "独眼老兵",
		"skills": ["锻造"], "attrs": {"str": 8, "int": 5, "agi": 6, "cft": 5, "cmd": 8}},
}


static func advance(state, dt: float) -> void:
	if dt <= 0.0:
		return
	state.hire_cooldown = maxf(0.0, float(state.hire_cooldown) - dt)
	if not state.hire_candidate.is_empty():
		return
	if state.hire_cooldown > 0.0:
		return
	if state.population() >= state.housing_cap():
		return
	_spawn_candidate(state, false)
	state.hire_cooldown = CANDIDATE_INTERVAL_HOURS


## 雇佣当前候选：床位/铜币双闸；成功后候选入人口、扣钱。
static func hire(state) -> Dictionary:
	if state.hire_candidate.is_empty():
		return {"ok": false, "reason": "当前无人求见"}
	if state.population() >= state.housing_cap():
		return {"ok": false, "reason": "床位不足，先建民居"}
	var c: Dictionary = state.hire_candidate
	var cost := int(c.get("cost", 0))
	if state.stock("coin") < float(cost):
		return {"ok": false, "reason": "铜币不足（需 %d）" % cost}
	var person: Dictionary = SimOrgs.add_person_raw(state, String(c.get("name", "追随者")), {
		"attr": c.get("attrs", {}),
		"skills": c.get("skills", []),
	})
	if not String(c.get("unique_id", "")).is_empty():
		person["unique_id"] = String(c["unique_id"])
	state.add_stock("coin", -float(cost))
	state.hire_candidate = {}
	state.hire_cooldown = CANDIDATE_INTERVAL_HOURS
	state.feed.append({"t": state.hours,
		"text": "雇佣追随者：%s 入伙（%s；付铜币 %d）" % [
			String(person.get("name", "")), _skills_text(person), cost],
		"level": "good"})
	return {"ok": true, "person": person}


static func dismiss(state) -> void:
	if state.hire_candidate.is_empty():
		return
	var name := String(state.hire_candidate.get("name", "候选"))
	state.hire_candidate = {}
	state.hire_cooldown = CANDIDATE_INTERVAL_HOURS * 0.5
	state.feed.append({"t": state.hours, "text": "婉拒了 %s 的求见" % name, "level": "info"})


## 人望增加；越过阈值时安排慕名来投（已有候选则等下一个刷新窗口）。
static func add_renown(state, amount: int) -> void:
	if amount <= 0:
		return
	state.renown = int(state.renown) + amount
	while int(state.renown_tier) < RENOWN_THRESHOLDS.size() \
			and int(state.renown) >= RENOWN_THRESHOLDS[int(state.renown_tier)]:
		# 没床位时先不消耗阈值：等民居建好、人望仍达标时再触发
		if state.hire_candidate.is_empty() and state.population() >= state.housing_cap():
			break
		state.renown_tier = int(state.renown_tier) + 1
		var threshold := RENOWN_THRESHOLDS[int(state.renown_tier) - 1]
		state.feed.append({"t": state.hours,
			"text": "人望升至 %d：有人在聚落门口慕名求见" % threshold, "level": "good"})
		if state.hire_candidate.is_empty():
			_spawn_candidate(state, true)


static func _spawn_candidate(state, from_renown: bool) -> void:
	state.seq["candidate"] = int(state.seq.get("candidate", 0)) + 1
	var n := int(state.seq["candidate"])
	var rng := SimRng.follower(state.seed, n, state.hours)
	var unique: Dictionary = UNIQUE_NPCS.get(int(state.renown_tier), {}) if from_renown else {}
	if not unique.is_empty() and _unique_present(state, String(unique.get("id", ""))):
		unique = {}
	var art: String = CANDIDATE_ARTS[rng.randi_range(0, CANDIDATE_ARTS.size() - 1)]
	var skills: Array = (unique.get("skills", [art]) as Array).duplicate()
	if unique.is_empty() and (from_renown or rng.randf() < 0.25):
		var second: String = CANDIDATE_ARTS[rng.randi_range(0, CANDIDATE_ARTS.size() - 1)]
		if second != art:
			skills.append(second)
	var attrs := {}
	if not unique.is_empty():
		attrs = (unique.get("attrs", {}) as Dictionary).duplicate()
	else:
		for key in ["str", "int", "agi", "cft", "cmd"]:
			attrs[key] = rng.randi_range(4, 7)
	var cost := 0 if from_renown else HIRE_BASE_COST + HIRE_SKILL_COST * skills.size()
	var name := String(unique.get("name", "慕名者")) if not unique.is_empty() 			else ("慕名者" if from_renown else "游荡者")
	state.hire_candidate = {
		"name": name, "attrs": attrs, "skills": skills,
		"cost": cost, "renown": from_renown,
		"unique_id": String(unique.get("id", "")),
	}
	state.feed.append({"t": state.hours,
		"text": "%s求见：%s｜%s（%s）" % [
			name, _skills_text({"skills": skills}),
			"慕名而来，愿追随你" if from_renown else "愿受雇佣",
			"免费" if cost == 0 else "铜币 %d" % cost],
		"level": "good"})


static func _unique_present(state, unique_id: String) -> bool:
	if unique_id.is_empty():
		return false
	for p in state.people:
		if String(p.get("unique_id", "")) == unique_id:
			return true
	return false


static func _skills_text(person: Dictionary) -> String:
	var skills: Array = person.get("skills", [])
	if skills.is_empty():
		return "无手艺"
	return "会" + "/".join(skills)
