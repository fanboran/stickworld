extends Node
## 经济反馈服务 —— 把经济域信号转成玩家可感知的即时反馈（通知 + 音效）。
##
## 为什么存在：经济信号（建造完成/组织就绪/生产停摆/士兵入列/聚落建立）此前
## 只有内部消费（军事服务/成就/叙事档案），玩家在场景里看不到"刚才发生了什么"——
## 核心循环缺回声。本服务是唯一转发点：文案统一在这里生成，节流也在这里。
##
## 节流口径：
## - 停摆：按 (org_id + reason) 60s 去重（同因不重复刷）；
## - 建造/组织：同类 1.5s 窗口合并计数（首条即时，窗口到期补"另有 N 座"），
##   防样板批量落成刷屏；
## - 士兵入列：5s 窗口合并（"新兵入列 ×N"）。

## 停摆去重冷却（秒）：同一组织同一原因不重复提示
const STALL_COOLDOWN := 60.0
## 同类事件合并窗口（秒）：窗口内后续事件不即时发，到期合并补报
const MERGE_WINDOW := 1.5
## 士兵入列合并窗口（秒）：训练营连续出人时合并
const SOLDIER_WINDOW := 5.0

var _api: Node = null
## 停摆去重表：key = org_id|reason，value = 上次提示时刻（秒）
var _stall_seen: Dictionary = {}
## 合并缓冲：kind -> {title, body, extra, until}
var _pending: Dictionary = {}


## 组合根装配入口：按 group 找经济 API（与 economy_bootstrap 的既有口径一致）
func setup(root: Node) -> void:
	if root == null:
		return
	setup_api(root.get_tree().get_first_node_in_group("economy_api"))


## 测试/装配注入点（重复注入同一 API 幂等）
func setup_api(api: Node) -> void:
	if api == null or _api == api:
		return
	_api = api
	if _api.has_signal("building_completed"):
		_api.building_completed.connect(_on_building_completed)
	if _api.has_signal("organization_ready"):
		_api.organization_ready.connect(_on_organization_ready)
	if _api.has_signal("production_stalled"):
		_api.production_stalled.connect(_on_production_stalled)
	if _api.has_signal("production_resumed"):
		_api.production_resumed.connect(_on_production_resumed)
	if _api.has_signal("soldier_ready"):
		_api.soldier_ready.connect(_on_soldier_ready)
	if _api.has_signal("settlement_founded"):
		_api.settlement_founded.connect(_on_settlement_founded)


func _process(_delta: float) -> void:
	if _pending.is_empty():
		return
	var now := Time.get_ticks_msec() / 1000.0
	for kind in _pending.keys():
		var p: Dictionary = _pending[kind]
		if now >= float(p.get("until", 0.0)):
			_pending.erase(kind)
			var extra: int = int(p.get("count", 1)) - 1
			if extra > 0:
				_toast(String(p.get("title", "")),
						"%s（另有 %d 处）" % [String(p.get("body", "")), extra],
						String(p.get("level", "info")))


# ─────────────────────────────── 信号处理 ────────────────────────────────

func _on_building_completed(_building_id: String, building_type: String) -> void:
	var bname := _building_name(building_type)
	_emit_merged("build:" + building_type, "建造完成", bname + " 落成", "good")
	AudioManager.play_event("build_complete")


func _on_organization_ready(_org_id: String, template: String) -> void:
	var oname := _org_name(template)
	_emit_merged("org:" + template, "组织就绪", oname + " 已建成编制", "good")
	AudioManager.play_event("build_upgraded")


func _on_production_stalled(org_id: String, reason: String) -> void:
	var key: String = org_id + "|" + reason
	var now := Time.get_ticks_msec() / 1000.0
	if _stall_seen.has(key) and now - float(_stall_seen[key]) < STALL_COOLDOWN:
		return
	_stall_seen[key] = now
	_toast("生产停摆", "%s：%s" % [_org_name_by_id(org_id), reason], "warn")


func _on_production_resumed(org_id: String) -> void:
	# 同拍多坊开机只响一次，静音时仍有首条和合并回执。
	if not _pending.has("resume"):
		AudioManager.play_event("ui_confirm")
	_emit_merged("resume", "工坊复工", _org_name_by_id(org_id), "good")


func _on_soldier_ready(_person_id: String) -> void:
	_emit_merged("soldier", "新兵入列", "一名士兵完成训练与换装", "info", SOLDIER_WINDOW)


func _on_settlement_founded() -> void:
	_toast("聚落建立", "你的第一个聚落落成了——帝国从这里开始生长", "good")
	AudioManager.play_event("quest_done")


# ─────────────────────────────── 工具 ────────────────────────────────

## 首条即时提示，窗口内同类合并（到期由 _process 补报"另有 N 处"）
func _emit_merged(kind: String, title: String, body: String, level: String,
		window: float = MERGE_WINDOW) -> void:
	if _pending.has(kind):
		var p: Dictionary = _pending[kind]
		p["count"] = int(p.get("count", 1)) + 1
		return
	_pending[kind] = {"title": title, "body": body, "level": level,
			"count": 1, "until": Time.get_ticks_msec() / 1000.0 + window}
	_toast(title, body, level)


func _toast(title: String, body: String, level: String) -> void:
	if EventBus != null and EventBus.has_signal("ui_notification"):
		EventBus.ui_notification.emit(title, body, level)


func _building_name(building_type: String) -> String:
	if _api != null and _api.has_method("get_def_name"):
		return String(_api.get_def_name("building", building_type))
	return building_type


func _org_name(template: String) -> String:
	if _api != null and _api.has_method("get_def_name"):
		return String(_api.get_def_name("org", template))
	return template


func _org_name_by_id(org_id: String) -> String:
	if _api != null and _api.has_method("get_org"):
		var o: Dictionary = _api.get_org(org_id)
		var tpl := String(o.get("template", ""))
		if not tpl.is_empty():
			return _org_name(tpl)
	return org_id
