class_name SimResearch
extends RefCounted
## 科研子域：科研院把"新技能"长在实验员本人身上（科技系统 §三 研究线）。
##
## 规则：
##   - 书院 ≥1 座、科研院驻院、书架/实验台到位、课题管理有人；
##   - 实验员按 int 属性贡献研究进度（现实/游戏时间经 sim_delta 折算）；
##   - 进度满 PROGRESS_PER_SKILL 后，从聚落尚缺的制造技能里取一项，教给
##     一名已会识字的实验员（技能二元、无熟练度；不写全局科技进度条）。
##   - 全员都会/无人可教时进度封顶，不再产出（防 feed 刷屏）。
##
## 与训练营的分工：训练营按"训练目标"给个体刷属性/技能；科研院产出的是
## 聚落原本没有的技能，再经训练/带徒扩散（扩散机制见科技系统 §三）。

const PREREQ_SKILL := "识字"
## 可研究的制造技能（顺序即优先：先补生产链缺口）
const RESEARCH_ARTS: Array[String] = ["木工", "锻造", "冶炼", "制药"]
## 每项技能所需研究进度（实验员·小时；int 属性经 attr_mult 修正）
const PROGRESS_PER_SKILL := 120.0


static func advance(state, dt: float, mult: float) -> void:
	var academy: Dictionary = state.first_org_of_template("research_academy")
	if academy.is_empty():
		return
	if (academy.get("slots", {}).get("课题管理", {}).get("persons", []) as Array).is_empty():
		return
	if not state.org_equip(academy, "实验台") or not state.org_equip(academy, "书架"):
		return
	var experimenters := _literate_experimenters(state, academy)
	if experimenters.is_empty():
		return
	state.research_prog = float(state.research_prog) + dt * mult \
			* float(experimenters.size()) * _int_mult(state, experimenters)
	while float(state.research_prog) >= PROGRESS_PER_SKILL:
		var art := _next_missing_art(state)
		if art.is_empty():
			state.research_prog = PROGRESS_PER_SKILL
			return
		var learner := _pick_learner(state, experimenters, art)
		if learner.is_empty():
			state.research_prog = PROGRESS_PER_SKILL
			return
		state.research_prog = float(state.research_prog) - PROGRESS_PER_SKILL
		var skills: Array = learner.get("skills", [])
		skills.append(art)
		learner["skills"] = skills
		state.feed.append({
			"t": state.hours,
			"text": "科研院：%s 研究出「%s」——技能长在本人身上（可带徒/训练扩散）" % [
				String(learner.get("name", "研究员")), art],
			"level": "good",
		})


## 研究进度（0~PROGRESS_PER_SKILL；UI/调试读）
static func progress_of(state) -> float:
	return clampf(float(state.research_prog), 0.0, PROGRESS_PER_SKILL)


static func _literate_experimenters(state, academy: Dictionary) -> Array:
	var out: Array = []
	for pid in (academy.get("slots", {}).get("实验", {}).get("persons", []) as Array):
		var p: Dictionary = state.person(String(pid))
		if p.is_empty():
			continue
		if (p.get("skills", []) as Array).has(PREREQ_SKILL):
			out.append(p)
	return out


static func _int_mult(state, persons: Array) -> float:
	var total := 0.0
	var count := 0
	for p in persons:
		total += float((p.get("attrs", {}) as Dictionary).get("int", 5))
		count += 1
	if count == 0:
		return 1.0
	return 0.7 + 0.06 * (total / float(count))


## 聚落尚缺的制造技能：按 RESEARCH_ARTS 顺序取第一项"无人会"。
static func _next_missing_art(state) -> String:
	for art in RESEARCH_ARTS:
		if not _settlement_has_art(state, art):
			return art
	return ""


static func _settlement_has_art(state, art: String) -> bool:
	for p in state.people:
		if (p.get("skills", []) as Array).has(art):
			return true
	return false


## 选一个还不会该技能、但会识字的实验员（int 最高者；同分取先入队者）。
static func _pick_learner(state, experimenters: Array, art: String) -> Dictionary:
	var best: Dictionary = {}
	var best_int := -1.0
	for p in experimenters:
		if (p.get("skills", []) as Array).has(art):
			continue
		var iv: float = float((p.get("attrs", {}) as Dictionary).get("int", 0))
		if iv > best_int:
			best_int = iv
			best = p
	return best
