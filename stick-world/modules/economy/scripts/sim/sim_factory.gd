class_name SimFactory
extends RefCounted
## 工厂工序推进子域（从 sim_production 拆出，行数棘轮 + 单一职责）。
##
## 规则：工序只由**同名槽位**在编的人推动；设备/手艺/WIP/库存门逐工序判；
## 产出受分类库容钳制；风箱/上料/鼓风提速；输入优先扣库存，WIP 链按设置
## 选择"铁锭优先/铁水优先"。采集/停摆/库存目标查询仍归 SimProduction。

const DB := preload("res://modules/economy/scripts/economy_db.gd")
const SimGearQualityScript := preload("res://modules/economy/scripts/sim/sim_gear_quality.gd")


static func advance(state, dt: float, mult: float, flow: Dictionary) -> Dictionary:
	# 本拍真正加工过的组织。全城净流量会混入同名工坊和后续消耗，不能代替该凭据。
	var worked := {}
	for oid in state.order:
		var o: Dictionary = state.orgs.get(oid, {})
		var steps: Array = o.get("steps", [])
		if steps.is_empty():
			continue
		if state.members_of(o) <= 0:
			continue
		for i in steps.size():
			var st: Dictionary = steps[i]
			# 工序必须由**同名槽位**的人推动：空槽 = 该工序停着，不拿别的槽
			# 的人凑数（否则"只派锯解"会连刨光一起转，木材永远为 0）。
			var step_name := String(st.get("name", ""))
			var slot: Dictionary = (o.get("slots", {}) as Dictionary).get(step_name, {})
			var persons: Array = slot.get("persons", [])
			if persons.is_empty():
				continue
			if SimProduction.step_target_hit(state, o, st):
				continue
			if not SimProduction._step_runnable(state, o, st):
				continue
			var want: float = float(state.knobs.get("craft", 0.6)) \
					* SimProduction.attr_mult(state, persons, "cft") * float(persons.size()) * mult * dt
			var out_city: Dictionary = st.get("out_city", {})
			if not out_city.is_empty():
				var unit := 0.0
				for goods_id in out_city:
					unit += float(out_city[goods_id])
				var category := String(DB.category_of(String(out_city.keys()[0])))
				if unit > 0.0:
					want = minf(want, state.category_room(category) / unit)
			if step_name == "熔炼" and _slot_count(o, "风箱") > 0 and state.org_equip(o, "风箱"):
				want *= 1.2
			if step_name == "冶炼":
				if _slot_count(o, "上料") > 0:
					want *= 1.2
				if _slot_count(o, "鼓风") > 0:
					want *= 1.2
			var produced := 0.0
			var in_city: Dictionary = st.get("in_city", {})
			if not in_city.is_empty():
				var can: float = want
				for goods_id in in_city:
					can = minf(can, state.stock(String(goods_id)) / float(in_city[goods_id]))
				if can > 0.0:
					for goods_id in in_city:
						var used: float = float(in_city[goods_id]) * can
						state.add_stock(String(goods_id), -used)
						flow[String(goods_id)] = float(flow.get(String(goods_id), 0.0)) - used
					produced = can
			var wip_in := String(st.get("wip_in", ""))
			if not wip_in.is_empty():
				var inner := 0.0
				var outer := 0.0
				var alt: Dictionary = st.get("alt_city", {})
				var ingot_first := String(o.get("settings", {}).get("锻打原料", "")) == "铁锭优先" and not alt.is_empty()
				if ingot_first:
					var can_out: float = want
					for goods_id in alt:
						can_out = minf(can_out, state.stock(String(goods_id)) / float(alt[goods_id]))
					if can_out > 0.0:
						for goods_id in alt:
							var used: float = float(alt[goods_id]) * can_out
							state.add_stock(String(goods_id), -used)
							flow[String(goods_id)] = float(flow.get(String(goods_id), 0.0)) - used
						outer = can_out
					inner = minf(want - outer, SimProduction._wip_of(state, o, wip_in))
					SimProduction._add_wip(state, o, wip_in, -inner)
				else:
					inner = minf(want, SimProduction._wip_of(state, o, wip_in))
					SimProduction._add_wip(state, o, wip_in, -inner)
					if not alt.is_empty():
						var can_out: float = minf(want - inner, _alt_can(state, alt))
						if can_out > 0.0:
							for goods_id in alt:
								var used: float = float(alt[goods_id]) * can_out
								state.add_stock(String(goods_id), -used)
								flow[String(goods_id)] = float(flow.get(String(goods_id), 0.0)) - used
							outer = can_out
				produced = inner + outer
			if produced <= 0.0:
				continue
			if not worked.has(oid):
				worked[oid] = {"steps": {}, "rates": {}}
			worked[oid].steps[step_name] = true
			var wip_out := String(st.get("wip", ""))
			if not wip_out.is_empty():
				SimProduction._add_wip(state, o, wip_out, produced)
			elif not out_city.is_empty():
				for goods_id in out_city:
					var added := float(out_city[goods_id]) * produced
					state.add_stock(String(goods_id), added)
					# 同拍出库或后道消耗不抹掉这一道的实际产量，数值按游戏小时归一。
					var rates: Dictionary = worked[oid].rates
					rates[goods_id] = float(rates.get(goods_id, 0.0)) + added / dt
					flow[String(goods_id)] = float(flow.get(String(goods_id), 0.0)) + added
					# 装备货物：按本批材料配比/工序质量记品质台账（出库戳记的真相源）
					SimGearQualityScript.note_produced(state, o, st, persons,
							String(goods_id), added)
	return worked


static func _alt_can(state, alt: Dictionary) -> float:
	var can := INF
	for goods_id in alt:
		can = minf(can, state.stock(String(goods_id)) / float(alt[goods_id]))
	return can if can != INF else 0.0


static func _slot_count(org_data: Dictionary, slot_name: String) -> int:
	return (org_data.get("slots", {}).get(slot_name, {}).get("persons", []) as Array).size()
