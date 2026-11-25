extends SceneTree
## 护甲产线端到端样板（dev 工装，不进 CI）：采集→纤维/兽皮→布/皮革→军械坊→护甲出库。
## 运行：godot --headless --path stick-world --script res://tests/dev/armor_chain_e2e.gd
##
## 链路：树林伐木（副产兽皮）/ 耕地农作 → 运输队回运 → 木器坊搓绳（绳+纤维副产）
## → 军械坊织造/鞣制（布/皮革）→ 裁缝/缝甲/制环/铆接（四档护甲）→ 出库实例化
## （货物 → items 装备 def + 品质台账戳记）。
## 金属原料（铁锭/铁板/铁钉）按既有冶炼/锻造链自举本金入仓，非本样板范围；
## 军械坊 HD-2D 外观/装配复用 smithy 家族，归城市线·视觉线，不在经济侧。

const StateScript := preload("res://modules/economy/scripts/settlement_state.gd")
const Sim := preload("res://modules/economy/scripts/settlement_sim.gd")
const Orgs := preload("res://modules/economy/scripts/sim/sim_orgs.gd")
const SimProduction := preload("res://modules/economy/scripts/sim/sim_production.gd")
const SimGearQuality := preload("res://modules/economy/scripts/sim/sim_gear_quality.gd")
const ItemsApiScript := preload("res://modules/items/api.gd")

const RUN_HOURS := 360


func _init() -> void:
	var s = StateScript.new()
	Sim.reset(s, 2026)
	# 补人口：开局 10 人不够 18 个岗位（采集/运输/搓绳/军械坊六工位）
	for i in 14:
		Orgs.add_person_raw(s, "村民")
	# 收货全开：三线产地堆都回运（hide/fiber 不在收货开关册，默认放行）
	s.intake = {"log": true, "iron_ore": true, "crops": true}
	# ── 建筑（设备随实例预置）──
	# 三座仓库：金属本金与产物都在 mat/prod 分类，库容 = 600×仓库数——
	# 仓库不足时分类库容钳制会真实停线（钳制本身工作正常，别把它当 bug）
	for i in 3:
		s.buildings["warehouse"] = s.buildings.get("warehouse", []) + [{
			"id": "b90w%02d" % i, "type": "warehouse", "storeys": 1,
			"interior": {}, "org_id": "", "operational": true,
		}]
	s.buildings["armorer"] = [{
		"id": "b901", "type": "armorer", "storeys": 1,
		"interior": {"织机": true, "裁缝台": true, "鞣制池": true, "制环钳": true, "铆接台": true},
		"org_id": "", "operational": true,
	}]
	s.buildings["woodshop"] = [{
		"id": "b902", "type": "woodshop", "storeys": 1,
		"interior": {"搓绳架": true}, "org_id": "", "operational": true,
	}]
	# ── 组织 ──
	var lumber := Orgs.add_org_raw(s, "lumber_team", "伐木队")
	var farm := Orgs.add_org_raw(s, "farming_team", "农垦队")
	var haul := Orgs.add_org_raw(s, "transport_team", "运输队")
	var store := Orgs.add_org_raw(s, "warehouse_office", "库务所")
	haul.slots["库管"]["institution"] = String(store.get("id", ""))
	var shop := Orgs.add_org_raw(s, "woodcraft_shop", "木器坊")
	var armorer := Orgs.add_org_raw(s, "armorer_shop", "军械坊")
	# ── 派人 ──
	_staff(s, lumber, "伐木队长", 1)
	_staff(s, lumber, "伐木", 2)
	_staff(s, farm, "耕作队长", 1)
	_staff(s, farm, "耕作", 2)
	_staff(s, store, "收发", 1)
	_staff(s, haul, "搬运", 3)
	_staff(s, shop, "搓绳", 1)
	_staff(s, armorer, "织造", 1)
	_staff(s, armorer, "裁缝", 1)
	_staff(s, armorer, "鞣制", 1)
	_staff(s, armorer, "缝甲", 1)
	_staff(s, armorer, "制环", 1)
	_staff(s, armorer, "铆接", 1)
	# 金属两岗补锻造手艺（末道手艺门槛；样本人口随机出生不保证会）
	for fn in (armorer.get("slots", {}) as Dictionary):
		for pid in (armorer.slots[fn].get("persons", []) as Array):
			var p: Dictionary = s.person(String(pid))
			if not (p.get("skills", []) as Array).has("锻造"):
				(p["skills"] as Array).append("锻造")
	# 金属原料自举本金（既有冶炼/锻造链产出，见铁匠铺/冶炼坊既有工序；
	# 给足 360h 用量，让四档全程在线——本金耗尽即真实缺料停摆）
	s.add_stock("iron_ingot", 500.0)
	s.add_stock("iron_plate", 380.0)
	s.add_stock("nail", 700.0)

	print("== 护甲产线端到端（%d 时，seed 2026）==" % RUN_HOURS)
	print("   （布/皮革/纤维被下游工序 1:1 即时吞掉，库存贴近 0 是稳态不是断线；")
	print("    板甲 80 封顶 = 军械坊库存目标「满80」只停铆接线，其余三线继续转）")
	var marks := [24, 72, 120, 200, 360]
	var titles := {24: "+24h 采集起步", 72: "+72h 采集累积", 120: "+120h 回运/搓绳",
			200: "+200h 军械坊运转", 360: "+360h 收官"}
	var next_mark := 0
	var prev := _armor_reads(s)
	for h in range(1, RUN_HOURS + 1):
		Sim.advance(s, 1.0)
		if next_mark < marks.size() and h == marks[next_mark]:
			_snapshot(s, String(titles[marks[next_mark]]), prev)
			prev = _armor_reads(s)
			next_mark += 1
	# 停摆自检
	var stall := SimProduction.stall_info(s, armorer)
	print("[停摆检查] 军械坊: %s" % ("运转中" if stall.is_empty() else stall))
	_outbound(s)
	quit(0)


## 四档库存读数（区间增量用）
func _armor_reads(s) -> Dictionary:
	return {"robe": s.stock("cloth_robe"), "vest": s.stock("leather_vest"),
			"mail": s.stock("chain_mail"), "plate": s.stock("plate_armor")}


## 从待业池派人上岗（put_person 内部自行摘取，这里每次取新鲜池首）
func _staff(s, org: Dictionary, fn: String, n: int) -> void:
	for i in n:
		var pool: Array = s.idle_people()
		if pool.is_empty():
			return
		Orgs.put_person(s, String(org.get("id", "")), fn, String(pool[0].get("id", "")))


func _snapshot(s, title: String, prev: Dictionary = {}) -> void:
	print("-- %s (t=%dh) --" % [title, int(s.hours)])
	print("  产地堆: 树林|原木=%.1f 树林|兽皮=%.1f 耕地|农作物=%.1f 耕地|茅草=%.1f" % [
		float(s.buffers.get("树林|log", 0.0)), float(s.buffers.get("树林|hide", 0.0)),
		float(s.buffers.get("耕地|crops", 0.0)), float(s.buffers.get("耕地|thatch", 0.0))])
	print("  仓库: 兽皮=%.1f 农作物=%.1f 绳索=%.1f 纤维=%.1f" % [
		s.stock("hide"), s.stock("crops"), s.stock("rope"), s.stock("fiber")])
	print("  军械坊上游: 布=%.1f 皮革=%.1f（贴 0=随产随耗）" % [
		s.stock("cloth"), s.stock("leather")])
	if prev.is_empty():
		print("  护甲四档: 布袍=%.1f 皮甲=%.1f 锁子甲=%.1f 板甲=%.1f" % [
			s.stock("cloth_robe"), s.stock("leather_vest"), s.stock("chain_mail"),
			s.stock("plate_armor")])
	else:
		print("  护甲四档: 布袍=%.1f(+%.1f) 皮甲=%.1f(+%.1f) 锁子甲=%.1f(+%.1f) 板甲=%.1f(+%.1f)" % [
			s.stock("cloth_robe"), s.stock("cloth_robe") - float(prev.get("robe", 0.0)),
			s.stock("leather_vest"), s.stock("leather_vest") - float(prev.get("vest", 0.0)),
			s.stock("chain_mail"), s.stock("chain_mail") - float(prev.get("mail", 0.0)),
			s.stock("plate_armor"), s.stock("plate_armor") - float(prev.get("plate", 0.0))])


## 出库实例化：每档取一件，打印 货物→def→材质档→品质
func _outbound(s) -> void:
	print("-- 出库实例化（军需领用，低品质先出）--")
	var tier_names := {1: "布", 2: "皮", 3: "锁子", 4: "板"}
	var qual_names := {1: "普通", 2: "精良", 3: "上乘"}
	for goods_id in ["cloth_robe", "leather_vest", "chain_mail", "plate_armor"]:
		if s.stock(String(goods_id)) < 1.0:
			print("  %s: 库存不足，跳过" % goods_id)
			continue
		var qual: int = SimGearQuality.take_one(s, String(goods_id))
		s.add_stock(String(goods_id), -1.0)
		var def_id: StringName = ItemsApiScript.item_id_for_goods(goods_id)
		var d: ItemDef = ItemDB.get_def(def_id)
		var tier := ItemsApiScript.armor_visual_tier(def_id)
		print("  %s → %s「%s」材质档=%d(%s) 减伤=%.2f 品质=%d(%s) → 可装备 loadout[armor_chest]" % [
			goods_id, def_id, d.display_name, tier, tier_names.get(tier, "?"),
			d.stat("damage_reduction", 0.0), qual, qual_names.get(qual, "?")])
