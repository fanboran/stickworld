extends RefCounted
## 班名册域助手 —— 从 formation_system.gd 拆出的班（小队）名册子域。
##
## 覆盖：班创建/解散/成员增删、身份查询（unit<->squad 反查、名称/规模）、
## 每帧死亡清理扫描、组织侧补位回写（commander_assigned）。
##
## 纪律：_squads/_unit_to_squad/_squad_counter 全部留宿主，经 _host 动态回引
## 读写（状态唯一真相源在宿主）；本类无自持状态。军衔联动（_recompute_unit_rank）、
## 编队槽位（_assign_formation_slots）、征用互斥（_requisition_unit）、火力组/
## 排聚合清理都走宿主壳。

var _host  ## 宿主 FormationSystem（动态回引；状态唯一真相源在宿主）


func _init(host) -> void:
	_host = host


## 创建小队。units 为 StickmanEntity 节点数组。返回 squad_id（失败返回 ""）。
## preset_id 指定编制预设（如 fp_combat_squad / fp_builder_crew / fp_worker_crew），
## 决定组织标签、成员职责范围（work_types）与成员角色（role）。
## parent_id 指定挂载的上级组织（须 tier==2，如把排挂到某个连下；默认 "" = 独立根），
## 层级校验由组织模块把关，不衔接时创建失败返回 ""。
## 已在其他小队中的单位会先被移出。
func create_squad(units: Array, squad_name: String = "", preset_id: String = "", parent_id: String = "") -> String:
	if _host._org_api == null:
		push_warning("[FormationSystem] organization_api 未注入")
		return ""
	# 过滤有效单位（存活）
	var valid_units: Array = []
	for u in units:
		if not is_instance_valid(u):
			continue
		if u.has_method("is_dead") and u.is_dead():
			continue
		valid_units.append(u)
	if valid_units.is_empty():
		push_warning("[FormationSystem] 无有效单位，无法创建小队")
		return ""
	# 班编制口径（军衔重排）：8~12 人小班、硬顶 15——超编告警不强拆（纪律由调用方保证）
	if valid_units.size() > _host.SQUAD_SIZE_HARD_CAP:
		push_warning("[FormationSystem] 班超编：%d 人 > 硬顶 %d（8~12 人小班口径）"
				% [valid_units.size(), _host.SQUAD_SIZE_HARD_CAP])
	# 解析预设（缺省用宿主默认预设，保持旧行为）
	var preset: Dictionary = _host._resolve_preset(preset_id if not preset_id.is_empty() else _host.DEFAULT_PRESET_ID)
	# 已在其他小队的单位先移出
	for u in valid_units:
		_remove_unit_from_squad(u)
	# 创建 L1 组织（标签来自预设；parent_id 非空时挂到指定上级组织）
	_host._squad_counter += 1
	var name_str: String = squad_name if not squad_name.is_empty() else "squad_%d" % _host._squad_counter
	var result: Dictionary = _host._org_api.create_organization(name_str, preset["tag"], _host.SQUAD_TIER, parent_id)
	if not result.get("ok", false):
		push_warning("[FormationSystem] 创建组织失败: %s" % result.get("error", ""))
		return ""
	var squad_id: String = result["data"]["org_id"]
	# 将单位分配到组织，写入角色
	var work_types: Array = (preset["work_types"] as Array).duplicate()
	for u in valid_units:
		var sid: String = str(u.get_instance_id())
		_host._org_api.assign_stickman(squad_id, sid, preset["default_role"])
		if u.has_method("set_role"):
			u.set_role(preset["default_role"])
		_host._requisition_unit(u)  # 编队征用互斥（批次 4）：在岗村民入伍即离岗
		_host._unit_to_squad[u.get_instance_id()] = squad_id
	# 本地追踪
	_host._squads[squad_id] = {
		"units": valid_units.duplicate(),
		"leader": null,
		"preset_id": preset["id"],
		"work_types": work_types,
		"role": preset["default_role"],
		"name": name_str,
		"follow_player": false,
		"follow_squad_id": "",
		"follow_gap": 0.0,
		"slots": {},
		# 伤亡上报挂点状态（§4.4）：累计死亡数 + 跌破沿首次已报标记
		"casualty_dead": 0,
		"casualty_reported": false,
	}
	# 编队槽位初始分配（11b）
	_host._assign_formation_slots(squad_id)
	# 发射信号
	var unit_ids: Array = []
	for u in valid_units:
		unit_ids.append(u.get_instance_id())
	_host.squad_created.emit(squad_id, unit_ids)
	if EventBus != null and EventBus.has_signal("squad_created"):
		EventBus.squad_created.emit(squad_id, unit_ids)
	return squad_id


## 解散小队。
func disband_squad(squad_id: String) -> void:
	if not _host._squads.has(squad_id):
		return
	var squad: Dictionary = _host._squads[squad_id]
	# 火力组先散（组是班内子集，班亡组不存；成员映射逐组清）
	for ft_id_v in _host.get_squad_fireteams(squad_id):
		_host.disband_fireteam(String(ft_id_v))
	# 清除单位映射与编队派生角色（2026-08 审计修复：disband 也要清 role，与 disband_all_squads 一致）
	for u in squad["units"]:
		if is_instance_valid(u):
			_host._unit_to_squad.erase(u.get_instance_id())
			if u.has_method("set_role"):
				u.set_role("")
	# 解散组织
	if _host._org_api != null and _host._org_api.has_method("disband_organization"):
		_host._org_api.disband_organization(squad_id)
	# 排聚合层清理：班离排（排内班空则自动解散排）
	_host._remove_squad_from_platoon(squad_id)
	# 移除本地追踪
	_host._squads.erase(squad_id)
	_host._squad_targets.erase(squad_id)
	_host.squad_disbanded.emit(squad_id)


## 解散全部小队并清空本地状态（跨图携带前、快照导出后调用：避免旧图实体 freed 残留引用）。
func disband_all_squads() -> void:
	for squad_id in _host._squads.keys():
		var squad: Dictionary = _host._squads[squad_id]
		for u in squad["units"]:
			if is_instance_valid(u):
				_host._unit_to_squad.erase(u.get_instance_id())
				if u.has_method("set_role"):
					u.set_role("")
		if _host._org_api != null and _host._org_api.has_method("disband_organization"):
			_host._org_api.disband_organization(squad_id)
		_host.squad_disbanded.emit(squad_id)
	_host._squads.clear()
	_host._unit_to_squad.clear()
	# 排聚合层一并清空（排是战斗域本地聚合，跨图携带只走班快照）
	_host._platoons.clear()
	_host._squad_to_platoon.clear()
	# 火力组层一并清空（同口径：班内指挥分组不跨图携带）
	_host._fireteams.clear()
	_host._unit_to_fireteam.clear()


## 读档清场：disband_all_squads 的"不触组织侧"变体（读档完整性批次，save_handler
## 存档恢复编排专用）。mid-session 读档时 game_loaded 已把 WorldState 容器覆盖为
## 档内组织，而班 id = 组织 id 必然与旧班撞车——若经 disband_organization 解散旧班，
## 会把档内组织从容器反注销（组织链断，编队恢复整批跳过）。本方法只清班/排/火力组
## 本地态并广播 squad_disbanded，组织账面交由编排中随后的 OrganizationApi 收编
## （restore_from_world）整体覆盖：旧班对应的旧组织随工作集清空消亡，无需逐个解散。
func clear_squads_for_load() -> void:
	for squad_id in _host._squads.keys():
		var squad: Dictionary = _host._squads[squad_id]
		for u in squad["units"]:
			if is_instance_valid(u):
				_host._unit_to_squad.erase(u.get_instance_id())
				if u.has_method("set_role"):
					u.set_role("")
		_host.squad_disbanded.emit(squad_id)
	_host._squads.clear()
	_host._unit_to_squad.clear()
	_host._platoons.clear()
	_host._squad_to_platoon.clear()
	_host._fireteams.clear()
	_host._unit_to_fireteam.clear()


## 任命小队长（班长，rank 1）。返回是否成功。
func assign_leader(squad_id: String, leader: Node) -> bool:
	if not _host._squads.has(squad_id):
		push_warning("[FormationSystem] 小队不存在: %s" % squad_id)
		return false
	if not is_instance_valid(leader):
		return false
	# 必须是小队成员
	if leader not in _host._squads[squad_id]["units"]:
		push_warning("[FormationSystem] 任命失败：单位不在该小队中")
		return false
	# 设置组织指挥官
	if _host._org_api != null and _host._org_api.has_method("assign_commander"):
		_host._org_api.assign_commander(squad_id, str(leader.get_instance_id()))
	# 军衔联动：换班长时旧班长削秩、新班长写 rank 1（按现任职务统一重算防错档）
	var old: Node = _host._squads[squad_id]["leader"]
	if old != null and is_instance_valid(old) and old != leader:
		_host._recompute_unit_rank(old)
	_host._squads[squad_id]["leader"] = leader
	_host._recompute_unit_rank(leader)
	if EventBus != null and EventBus.has_signal("commander_assigned"):
		EventBus.commander_assigned.emit(squad_id, leader.get_instance_id())
	return true


## 将单位加入已有小队。
func add_unit(squad_id: String, unit: Node) -> bool:
	if not _host._squads.has(squad_id):
		return false
	if not is_instance_valid(unit):
		return false
	if unit.has_method("is_dead") and unit.is_dead():
		return false
	# 先从当前小队移出
	_remove_unit_from_squad(unit)
	# 加入组织
	if _host._org_api != null and _host._org_api.has_method("assign_stickman"):
		_host._org_api.assign_stickman(squad_id, str(unit.get_instance_id()), _host._squads[squad_id]["role"])
	if unit.has_method("set_role"):
		unit.set_role(_host._squads[squad_id]["role"])
	_host._requisition_unit(unit)  # 编队征用互斥（批次 4）：在岗村民入伍即离岗
	_host._squads[squad_id]["units"].append(unit)
	_host._unit_to_squad[unit.get_instance_id()] = squad_id
	# 入队补位（11b）：槽位随成员数重算
	_host._assign_formation_slots(squad_id)
	return true


## 将单位从小队移除。
func remove_unit(unit: Node) -> void:
	_remove_unit_from_squad(unit)


func get_squad_units(squad_id: String) -> Array:
	if not _host._squads.has(squad_id):
		return []
	return (_host._squads[squad_id]["units"] as Array).duplicate()


func get_squad_leader(squad_id: String) -> Node:
	if not _host._squads.has(squad_id):
		return null
	return _host._squads[squad_id]["leader"]


func get_unit_squad(unit: Node) -> String:
	if unit == null or not is_instance_valid(unit):
		return ""
	return _host._unit_to_squad.get(unit.get_instance_id(), "")


func get_all_squads() -> Array:
	return _host._squads.keys()


func get_squad_count() -> int:
	return _host._squads.size()


func is_in_squad(unit: Node) -> bool:
	return get_unit_squad(unit) != ""


func get_squad_size(squad_id: String) -> int:
	if not _host._squads.has(squad_id):
		return 0
	return _host._squads[squad_id]["units"].size()


## 获取小队名称。
func get_squad_name(squad_id: String) -> String:
	if not _host._squads.has(squad_id):
		return ""
	return _host._squads[squad_id]["name"]


## 将单位从其当前小队中移除（如有）
func _remove_unit_from_squad(unit: Node) -> void:
	if unit == null or not is_instance_valid(unit):
		return
	var iid: int = unit.get_instance_id()
	var squad_id: String = _host._unit_to_squad.get(iid, "")
	if squad_id == "":
		return
	if not _host._squads.has(squad_id):
		_host._unit_to_squad.erase(iid)
		return
	var squad: Dictionary = _host._squads[squad_id]
	(squad["units"] as Array).erase(unit)
	_host._unit_to_squad.erase(iid)
	_host._remove_unit_from_fireteam(unit)  # 离班即离组（火力组是班内子集）
	if squad["leader"] == unit:
		squad["leader"] = null
	# 排长被移出其班 = 卸任（手动移编非阵亡，不发缺口信号，可另行任命）
	for pid_v in _host._platoons.keys():
		if _host._platoons[pid_v].get("leader") == unit:
			_host._platoons[pid_v]["leader"] = null
	_host._recompute_unit_rank(unit)
	# 清除编队派生角色
	if unit.has_method("set_role"):
		unit.set_role("")
	# 同步到组织模块
	if _host._org_api != null and _host._org_api.has_method("remove_stickman"):
		_host._org_api.remove_stickman(squad_id, str(iid))
	# 离队补位（11b）：原小队槽位随成员数重算
	_host._assign_formation_slots(squad_id)


## 每帧死亡/释放清理（宿主 _process 调）：移除死亡成员、空小队自动解散；
## 掉员自动补位（11b：槽位随成员数重算，后列补前列空缺——FilterDownARandomRow 等价）。
func cleanup_dead_units() -> void:
	if _host._squads.is_empty():
		return
	var to_disband: Array = []
	for squad_id in _host._squads.keys():
		var squad: Dictionary = _host._squads[squad_id]
		var units: Array = squad["units"]
		var changed: bool = false
		var i: int = units.size() - 1
		while i >= 0:
			var u = units[i]
			# 防御：实例已释放（如跨图销毁）时无法读取 iid，整体解散兜底
			if not is_instance_valid(u):
				to_disband.append(squad_id)
				break
			if u.has_method("is_dead") and u.is_dead():
				_host._unit_to_squad.erase(u.get_instance_id())
				_host._remove_unit_from_fireteam(u)  # 阵亡即离组（组随成员阵亡收缩）
				units.remove_at(i)
				changed = true
				# 伤亡上报挂点（§4.4）：每次死亡评估一次存活比（跌破沿只报首次，档位门控归组织侧）
				squad["casualty_dead"] = int(squad.get("casualty_dead", 0)) + 1
				_host._evaluate_casualty_report(squad_id)
				# 同步组织模块：移除死亡单位（2026-08 修复：原实现仅本地移除，org.personnel 失步）
				# 补位引擎内聚在 manager.remove_stickman——死者是指挥官时自动补位并经
				# commander_assigned 信号回写 squad.leader（本文件 setup 订阅），零新增死亡挂点
				if _host._org_api != null and _host._org_api.has_method("remove_stickman"):
					_host._org_api.remove_stickman(squad_id, str(u.get_instance_id()))
				if squad["leader"] == u:
					squad["leader"] = null
					# 同步解除指挥官
					if _host._org_api != null and _host._org_api.has_method("remove_commander"):
						_host._org_api.remove_commander(squad_id)
				# 排长阵亡核对（军衔重排）：排长死亡 = 该排指挥链缺口（无补位无继任，
				# 该排班集火号令中断，到战斗结束）
				_host._check_platoon_leader_death(u)
				# 清除编队派生角色（单位仍有效时）
				if u.has_method("set_role"):
					u.set_role("")
			i -= 1
		if units.is_empty():
			to_disband.append(squad_id)
		elif changed:
			# 掉员自动补位（11b）：槽位随成员数重算，后列补前列空缺
			# （FilterDownARandomRow 等价：列数收缩不留空列）
			_host._assign_formation_slots(squad_id)
	for sid in to_disband:
		disband_squad(sid)


## 组织侧补位成功 → 回写本地 squad.leader（§4.3.1）：org_id ∈ 本地 _squads 时
## 按 instance_id 找回实体（有效性校验 + 成员校验）。
## assign_leader 自身也发 commander_assigned，此时回写为幂等（同一实体）。
func on_commander_assigned(org_id: String, unit_id: int) -> void:
	if not _host._squads.has(org_id):
		return
	var unit: Node = instance_from_id(unit_id)
	if unit == null or not is_instance_valid(unit):
		return
	if unit not in _host._squads[org_id]["units"]:
		return
	_host._squads[org_id]["leader"] = unit
	# 补位即班长轮转（军衔重排）：接任者写 rank 1（免费无缝轮转的组织侧实现）
	_host._recompute_unit_rank(unit)
