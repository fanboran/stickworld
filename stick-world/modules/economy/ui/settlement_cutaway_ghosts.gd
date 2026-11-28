extends RefCounted
## 剖视图的态与虚影（只读，零副作用）：设备块按所辖工序态取色、未建层（虚影）行模型与命中几何。
##
## 态与色只取 settlement_city_model.step_state / step_state_color——故障判定不在这里另写一份，
## 剖视图与「产线配置」行永远说同一件事。
## 虚影层 = 已建层之上的层（含加层在办的那一层）：层数上限内每层都占一行，玩家在剖视图上
## 直接看到「这栋还能长几层」，点一行即滚到右栏加层段。

const CityModel := preload("res://modules/economy/ui/settlement_city_model.gd")
const DB := preload("res://modules/economy/scripts/economy_db.gd")

## 停摆态：设备块描红边、填充压暗。歇线（target）是决策不是故障，不在停摆列（只压暗）。
const STALL_CODES: Array[String] = ["no_building", "no_worker", "no_input", "no_equip", "no_art",
		"wip_full"]
## 停摆 / 歇线的填充压暗量（保留设备本体色相，只降亮——一眼看出「这台的活没在走」）
const DIM := 0.55


## 设备所辖的工序（steps 序；同一设备可带多道——铁砧带锻打 / 制矛 / 制斧 / 制锤 / 制戟）。
## 风箱 / 床铺这类陈设 → []。
static func steps_of_equip(org: Dictionary, item: String) -> Array:
	var out: Array = []
	for st in (org.get("steps", []) as Array):
		if String((st as Dictionary).get("equip", "")) == item:
			out.append(st)
	return out


## 设备所辖的第一道工序（悬停里报设备效果用；风箱 / 床铺这类陈设 → {}）。
static func step_of_equip(org: Dictionary, item: String) -> Dictionary:
	var steps := steps_of_equip(org, item)
	return steps[0] if not steps.is_empty() else {}


## 设备块态码（"" = 不是工序设备）。态本身只由 CityModel.step_state 判，这里只做聚合——
## 一台设备带多道工序时按「设备有没有在动」说：
##   · 任一道在转 → running（设备确实在出活，不因为另一道停着就标红）；
##   · 都不在转 → 任一道停摆就取第一道停摆工序的原因（描红），全都歇线才记 target（只压暗）。
## 只看第一道会在共用设备上说错：锻打撤了人、制矛在转的铁砧被标成停摆；反之锻打在转、
## 制戟缺料时也该显示运转——停的是那道工序，「产线配置」行上有红字。
static func device_code(api, org: Dictionary, item: String) -> String:
	var steps := steps_of_equip(org, item)
	if steps.is_empty() or org.is_empty():
		return ""
	var stall := ""
	var rest := ""
	for st in steps:
		var code := String(CityModel.step_state(api, org, st))
		if code == "running":
			return "running"
		if stall.is_empty() and is_stall(code):
			stall = code
		if rest.is_empty():
			rest = code
	return stall if not stall.is_empty() else rest


## 点设备块该定位到的工序：设备停摆时是第一道停摆工序（红字的出处），否则是第一道工序；
## 陈设 → {}（不定位）。
static func focus_step_of_equip(api, org: Dictionary, item: String) -> Dictionary:
	var steps := steps_of_equip(org, item)
	for st in steps:
		var code := String(CityModel.step_state(api, org, st))
		if is_stall(code):
			return st
	return steps[0] if not steps.is_empty() else {}


static func is_stall(code: String) -> bool:
	return STALL_CODES.has(code)


## 设备块描边色：停摆＝红（step_state_color 取色），其余（运转 / 歇线 / 陈设）不描红。
static func device_border(code: String) -> Color:
	return CityModel.step_state_color(code) if is_stall(code) else Color.TRANSPARENT


## 设备块填充：停摆 / 歇线压暗；运转（或陈设）用本体色。
static func device_fill(code: String, tone: Color) -> Color:
	if code.is_empty() or code == "running":
		return tone
	return tone.darkened(DIM)


## 悬停里的一句态文案（接在设备名与效果之后）：空 = 不是工序设备。
static func state_note(code: String) -> String:
	if code.is_empty():
		return ""
	return "状态：%s" % String(CityModel.STEP_STATE.get(code, code))


## 行模型（顶行在上，row 从 0 起）：[{row, f, kind, label, tip, ratio}]，kind = built / pending / ghost。
## 行数取「已建层数」与「层数上限」的较大者：上限内每一层都有位置，已建之上画虚影。
static func rows(api, btype: String, idx: int) -> Array:
	var inst: Dictionary = api.state.building(btype, idx)
	if inst.is_empty():
		return []
	var def: Dictionary = DB.get_building(btype)
	var storeys := maxi(1, int(inst.get("storeys", 1)))
	var cap := CityModel.floor_cap(def)
	var order := CityModel.floor_order_on(api, btype, idx)
	var top := maxi(storeys, cap)
	if not order.is_empty():
		top = maxi(top, storeys + 1)   # 上限已满仍有一单在办（异常态）：也给施工层留一行
	var out: Array = []
	for f in range(top - 1, -1, -1):
		var row := {"row": top - 1 - f, "f": f, "kind": "built", "label": _floor_label(f),
				"tip": "", "ratio": 0.0}
		if f == storeys and not order.is_empty():
			var ratio := clampf(float(order.get("done", 0.0)) / maxf(1.0, float(order.get("vol", 1.0))),
					0.0, 1.0)
			row["kind"] = "pending"
			row["label"] = "加层施工 %d%%" % int(ratio * 100.0)
			row["tip"] = "加层施工 %d%%——点此看右栏的加层进度" % int(ratio * 100.0)
			row["ratio"] = ratio
		elif f >= storeys:
			row["kind"] = "ghost"
			row["label"] = "%d 层 · 未建" % (f + 1)
			row["tip"] = "第 %d 层 · 未建（本座上限 %d 层）——点此看右栏加层段" % [f + 1, cap]
		out.append(row)
	return out


## 未建层数（已建之上、含加层在办那一层）：上限 − 已建；上限已满 = 0。
static func ghost_count(api, btype: String, idx: int) -> int:
	var n := 0
	for r in rows(api, btype, idx):
		if String(r["kind"]) != "built":
			n += 1
	return n


## 一行（层名列 + 内构格区整条）的纵向范围：row 从顶数，几何与结算同源。
static func row_band(row: int, head_h: float, cell_h: float, gap: float) -> Dictionary:
	return {"y": head_h + float(row) * (cell_h * 2.0 + gap), "h": cell_h * 2.0}


## 虚影行的可点矩形（整行宽、含层名列）：绘制登记命中区与点击定位共用。
static func row_rect(row: int, width: float, head_h: float, cell_h: float, gap: float) -> Rect2:
	var band := row_band(row, head_h, cell_h, gap)
	return Rect2(Vector2(0.0, float(band["y"])), Vector2(width, float(band["h"])))


## 已建层的层名（与剖视既有排字同口径：地面层 / N层）。
static func _floor_label(f: int) -> String:
	return "地面层" if f == 0 else "%d层" % (f + 1)
