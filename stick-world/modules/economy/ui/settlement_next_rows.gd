extends RefCounted
## 建造页右栏「下一步能建」的行模型（纯读 economy api，零副作用）：把新楼候选与现有楼的扩建翻成
## 「做什么 / 已满足或缺什么 / 点了动哪座」的清单行。
##
## 拦拒判据不在这里另写——一律调 CityModel.blocked（→ SimConstruction.build_blocked，解锁 id 已译成展示名）。
## 行序稳定、不按状态重排（面板逐拍活刷新，行一跳位鼠标底下的那一行就换了）：新楼按建筑表序，
## 其后是现有楼的加层（全部并成一行）、软装（按街序楼型一行）——同型多座取第一座办得动的
## （落在哪座写进悬停与提示）。
## 缺料的整句列全缺项；行里放不下退「缺 前几样（带数量）等 N 样」再退「缺 N 样料」，整句给悬停。
## 办不动的行点得过去：缺料行切到运输页看库存与缺口，未解锁行切到组织页选中能筹建它的入口
## （行里同时带 type，去处由 unlock_target 查）。
## 到顶的楼、装齐的楼不出行——那是「现在有什么」，在左栏。

const CityModel := preload("res://modules/economy/ui/settlement_city_model.gd")
const Overview := preload("res://modules/economy/ui/settlement_city_overview.gd")
const Model := preload("res://modules/economy/ui/settlement_model.gd")
const Draw := preload("res://modules/economy/ui/settlement_draw.gd")

## 没点扩建位时新楼落到哪一端（与 api.queue_shell 的默认端一致）
const DEFAULT_SIDE := "右"
## 卫星区端的拒因（CityModel.anchor_valid：卫星区只收仓库）
const SATELLITE_ONLY := "卫星区只收仓库"
## 建筑门禁 id → 父组织里能筹建它的 host 槽（未解锁行的去处；UNLOCK_NAMES 是展示名，
## 与槽名并非一一对应——「医药」的槽叫「制药」）。查不到的走已建成的该组织卡。
const UNLOCK_SLOTS := {
	"tech_smithing": "锻造", "tech_medicine": "制药", "tech_education": "教育", "tech_military_1": "军事",
}
const SIDE_LABELS := {"左": "左翼端", "右": "右翼端", "矿卫": "卫星区"}


## 新楼的候选定义：api 候选表（建筑表序；仓库这类预置但建得的类型由 API 负责在列）。
static func shell_defs(api) -> Array:
	return api.get_build_candidates()


## 未解锁行的去处 {org, slot}：优先选中父组织里能筹建它的 host 槽（操作条里有「筹建 锻造坊」一类的
## 候选），那里是把门禁对应的组织建出来的入口；槽不存在时退到已建成的该组织卡（看它缺什么）。
## 开局阶段上级组织还没建出来时返回 {}——调用处只留行内提示，不硬跳一张空页。
static func unlock_target(api, btype: String) -> Dictionary:
	var def: Dictionary = CityModel.DB.get_building(btype)
	var slot := String(UNLOCK_SLOTS.get(String(def.get("unlock", "")), ""))
	if not slot.is_empty():
		for oid_v in api.get_order():
			var org: Dictionary = api.get_org(String(oid_v))
			if (org.get("slots", {}) as Dictionary).has(slot):
				return {"org": String(oid_v), "slot": slot}
	for oid_v in api.get_order():
		var org2: Dictionary = api.get_org(String(oid_v))
		var tpl: Dictionary = CityModel.DB.get_org(String(org2.get("template", "")))
		if String(tpl.get("bldg", "")) == btype:
			return {"org": String(oid_v), "slot": ""}
	return {}


## 全部清单行 [{key, name, kind, status: [自长到短的几句], tone, can, why, act, type, idx, item, tip}]。
## side = 点开的扩建位（空 = 没点开，新楼落默认端）。
static func rows(api, side: String = DEFAULT_SIDE) -> Array:
	var out: Array = []
	for def_v in shell_defs(api):
		out.append(_shell_row(api, side, def_v as Dictionary))
	var floor_row := _floor_row(api)
	if not floor_row.is_empty():
		out.append(floor_row)
	for btype_v in _street_types(api):
		var item_row := _interior_row(api, String(btype_v))
		if not item_row.is_empty():
			out.append(item_row)
	return out


## 栏头的三格计数：现在办得动的 / 缺料的 / 未解锁的（其余拒因不单列）
static func tally(list: Array) -> Dictionary:
	var out := {"can": 0, "lack": 0, "locked": 0}
	for row_v in list:
		var row: Dictionary = row_v
		if bool(row["can"]):
			out["can"] = int(out["can"]) + 1
		elif String(row["why"]).begins_with("资源不足："):
			out["lack"] = int(out["lack"]) + 1
		elif String(row["why"]).begins_with("未解锁："):
			out["locked"] = int(out["locked"]) + 1
	return out


## 街序里出现过的楼型（与左栏表、街景条同一份街序，取首次出现）
static func _street_types(api) -> Array:
	var out: Array = []
	for b in Overview.buildings(api):
		if not out.has(String(b["type"])):
			out.append(String(b["type"]))
	return out


static func _base(act: String, btype: String, idx: int, item: String) -> Dictionary:
	return {"act": act, "type": btype, "idx": idx, "item": item, "key": "%s_%s" % [act, btype],
		"name": "", "kind": "", "status": ["已满足"], "tone": StickTokens.SUCCESS, "can": true, "why": "", "tip": ""}


## 新楼一行：能不能建看落点收不收（卫星区只收仓库）与 build_blocked；悬停给壳体 / 料单 / 工序链 / 落点。
static func _shell_row(api, side: String, def: Dictionary) -> Dictionary:
	var btype := String(def.get("id", ""))
	var name := String(def.get("name_zh", btype))
	var why := SATELLITE_ONLY if not CityModel.anchor_valid(btype, side) \
			else CityModel.blocked(api, "shell", btype, "", -1)
	var row := _base("shell", btype, -1, "")
	row["name"] = name
	row["kind"] = "新座"
	_apply(row, api, why, _cost(api, "shell", btype, ""), ["已满足"])
	var have: int = api.state.buildings_of_type(btype).size()
	var head := "%s｜%s" % [name, CityModel.shell_text(def)]
	if have > 0:
		head += "｜已有 %d 座" % have
	var lines := PackedStringArray([head, String(def.get("desc", ""))])
	lines.append_array(_plan_lines(api, "shell", btype, ""))
	if not why.is_empty():
		lines.append_array(_why_lines(why))
	else:
		lines.append("点「建」＝落到%s，%d 道工序逐环节扣料（料不齐的环节等料）" % [side_label(side),
				CityModel.plan_of(api, "shell", btype).size()])
	row["tip"] = "\n".join(lines)
	return row


## 加层一行（全部现有楼并成一行）：没到层数上限、也没在加的座里，取街序上第一座办得动的；都办不动时
## 取第一座缺料的（缺料比未解锁该先报——料是玩家现在就能去凑的），逐座的拒因给悬停。
## 一型一行时样板里有十二行「加层 缺 2木梁」，把办得动的行埋掉；哪座楼能加在左栏「可扩建」一格。
static func _floor_row(api) -> Dictionary:
	var picks: Array = []   # [{type, idx, why, storeys, cap}]，街序
	for b in Overview.buildings(api):
		var btype := String(b["type"])
		var idx := int(b["idx"])
		var def: Dictionary = CityModel.DB.get_building(btype)
		var inst: Dictionary = api.state.building(btype, idx)
		var storeys := maxi(1, int(inst.get("storeys", 1)))
		if storeys >= CityModel.floor_cap(def) or not CityModel.floor_order_on(api, btype, idx).is_empty():
			continue
		picks.append({"type": btype, "idx": idx, "why": CityModel.blocked(api, "floor", btype, "", idx),
			"storeys": storeys, "cap": CityModel.floor_cap(def)})
	if picks.is_empty():
		return {}
	var best: Dictionary = picks[0]
	for p_v in picks:
		var p: Dictionary = p_v
		var why := String(p["why"])
		if why.is_empty():
			best = p
			break
		# 办得动 > 缺料 > 其余（未解锁…），同级取街序靠前的
		if why.begins_with("资源不足：") and not String(best["why"]).begins_with("资源不足："):
			best = p
	var btype2 := String(best["type"])
	var idx2 := int(best["idx"])
	var row := _base("floor", btype2, idx2, "")
	row["key"] = "floor_all"
	row["name"] = "现有楼"
	row["kind"] = "加层"
	_apply(row, api, String(best["why"]), _cost(api, "floor", btype2, ""),
			["已满足 · %d 座可加" % picks.size(), "已满足"])
	var lines := PackedStringArray(["现有楼加层｜%d 座没到上限、也没在加（街序）" % picks.size()])
	for q_v in picks:
		var q: Dictionary = q_v
		lines.append("%s（%d/%d 层）：%s" % [Overview.display_name(api, String(q["type"]), int(q["idx"])),
				int(q["storeys"]), int(q["cap"]), String(q["why"]) if not String(q["why"]).is_empty() else "可加"])
	lines.append_array(_plan_lines(api, "floor", btype2, ""))
	var why2 := String(best["why"])
	if not why2.is_empty():
		lines.append_array(_why_lines(why2))
	else:
		lines.append("点「加层」＝给街序上第一座办得动的加一层：%s（%d 层加到 %d 层），六环节逐环节扣料" % [
				Overview.display_name(api, btype2, idx2), int(best["storeys"]), int(best["storeys"]) + 1])
	row["tip"] = "\n".join(lines)
	return row


## 软装一行（每种楼型）：目录序里第一对「没装、没在装」的（座, 设备）；全装齐＝不出行。
## 同型多座里优先挑办得动的那一座（前一座室内格满了，后一座还装得下）。
static func _interior_row(api, btype: String) -> Dictionary:
	var def: Dictionary = CityModel.DB.get_building(btype)
	var insts: Array = api.state.buildings_of_type(btype)
	var pick := {}
	var stop := false
	for i in insts.size():
		var inst: Dictionary = insts[i]
		var pending: Dictionary = CityModel.interior_orders_on(api, btype, i)
		for entry_v in (def.get("interior", []) as Array):
			var entry: Dictionary = entry_v
			var item := String(entry.get("item", ""))
			if item.is_empty() or (inst.get("interior", {}) as Dictionary).has(item) or pending.has(item):
				continue
			var why := CityModel.blocked(api, "interior", btype, item, i)
			if pick.is_empty() or (why.is_empty() and not String(pick["why"]).is_empty()):
				pick = {"idx": i, "item": item, "why": why, "w": int(entry.get("w", 1))}
			if why.is_empty():
				stop = true
				break
		if stop:
			break
	if pick.is_empty():
		return {}
	var idx := int(pick["idx"])
	var item := String(pick["item"])
	var row := _base("interior", btype, idx, item)
	row["name"] = String(def.get("name_zh", btype))
	row["kind"] = "装 " + item
	_apply(row, api, String(pick["why"]), _cost(api, "interior", btype, item), ["已满足"])
	var lines := PackedStringArray(["%s｜装 %s｜占 %d 格｜室内格 %d/%d" % [Overview.display_name(api, btype, idx),
			item, int(pick["w"]), CityModel.interior_used(api, btype, idx), CityModel.interior_cap(api, btype, idx)]])
	lines.append_array(_plan_lines(api, "interior", btype, item))
	var why2 := String(pick["why"])
	if not why2.is_empty():
		lines.append_array(_why_lines(why2))
	else:
		lines.append("点「装」＝给这一座装 %s：%d 道工序逐环节扣料" % [item,
				CityModel.plan_of(api, "interior", btype, item).size()])
	row["tip"] = "\n".join(lines)
	return row


# ───────────────────────── 文案 ─────────────────────────

## 状态格与字色（写回 row）：能开工＝绿字写 ok 句；缺料＝红字先写缺哪几样；未解锁 / 落点不收＝淡字；
## 其余拒因红字写整句，放不下退第一个分句号之前。
static func _apply(row: Dictionary, api, why: String, cost: Dictionary, ok_variants: Array) -> void:
	row["why"] = why
	row["can"] = why.is_empty()
	if why.is_empty():
		row["status"] = ok_variants
		row["tone"] = StickTokens.SUCCESS
	elif why.begins_with("资源不足："):
		row["status"] = lack_variants(Model.shortage_text(api, cost), why)
		row["tone"] = StickTokens.DANGER
	elif why.begins_with("未解锁：") or why == SATELLITE_ONLY:
		row["status"] = [why]
		row["tone"] = StickTokens.TEXT_DIM
	else:
		row["status"] = [why, Draw.gist(why)]
		row["tone"] = StickTokens.TEXT


## 缺料的几句（自长到短）：整句「缺 6木梁 4木瓦 2铁钉 2绳索」→ 带数量的前几样加「等 N 样」（一次少列一样）
## → 「缺 4 样料」。带数量的前几样比只留名字的长，但多说了缺多少。lack 为空（按理不该：拦因说缺料）时退拦因原句。
static func lack_variants(lack: String, fallback: String) -> Array:
	if lack.is_empty():
		return [fallback]
	var items := lack.trim_prefix("缺 ").split(" ", false)
	if items.is_empty():
		return [lack]
	var out: Array = [lack]
	for k in range(items.size() - 1, 0, -1):
		out.append("缺 %s 等%d样" % [" ".join(items.slice(0, k)), items.size()])
	out.append("缺 %d 样料" % items.size())
	return out


## 拒因在悬停里的两行：整句，外加怎么办（缺料点行去运输页看库存；未解锁点行去组织页看筹建入口）
static func _why_lines(why: String) -> PackedStringArray:
	var hint := ""
	if why.begins_with("资源不足："):
		hint = "缺料：点这一行到运输页看库存与缺口；料齐了这一行就能开工"
	elif why.begins_with("未解锁："):
		hint = "未解锁：点这一行到组织页对应槽看筹建入口；门禁随聚落的阶段目标发放（任务面板左上角）"
	elif why == SATELLITE_ONLY:
		hint = "卫星区只收仓库：换点左翼端 / 右翼端建别的楼"
	return PackedStringArray(["建不了：" + why, hint]) if not hint.is_empty() else PackedStringArray(["建不了：" + why])


static func side_label(side: String) -> String:
	return String(SIDE_LABELS.get(side, side))


static func _cost(api, kind: String, btype: String, item: String) -> Dictionary:
	return CityModel.plan_total(CityModel.plan_of(api, kind, btype, item)).get("cost", {})


## 一张施工单的料单 / 工序链 / 各工种工作量（悬停里的三行；与施工队列条、加层步进条同一份 plan）
static func _plan_lines(api, kind: String, btype: String, item: String) -> PackedStringArray:
	var phases: Array = CityModel.plan_of(api, kind, btype, item)
	var bill: Dictionary = CityModel.plan_total(phases)
	var by_trade := {}
	var chain := PackedStringArray()
	for ph_v in phases:
		var ph: Dictionary = ph_v
		var trade := String(ph.get("trade", ""))
		chain.append(String(ph.get("name", "")))
		by_trade[trade] = float(by_trade.get(trade, 0.0)) + float(ph.get("vol", 0.0))
	var trades := PackedStringArray()
	for t in by_trade:
		trades.append("%s %d" % [String(t), int(float(by_trade[t]))])
	var lines := PackedStringArray(["料单合计：料 %s｜工作量 %d" % [Model.cost_text(bill.get("cost", {})),
			int(float(bill.get("vol", 0.0)))], "工序链：" + "→".join(chain)])
	if not trades.is_empty():
		lines.append("各工种工作量——" + " / ".join(trades) + "；时长＝工作量÷作队出力")
	return lines
