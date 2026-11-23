class_name CampaignSmoke
extends RefCounted
## 导出包全流程冒烟驱动（`--smoke-campaign` 自定义参数）。
##
## 用途：`tools/dev/export_full_flow.sh` 导出 Windows 包后，从主菜单经
## `MainMenuDev.apply_smoke_if_requested` 直接新开局（部落出身），本驱动挂在
## 真 GameRoot 内等待「主菜单 → 新游戏 → 地图/经济就绪」，成功写 PASS 结果文件
## 并以 0 退出；超时/条件不满足写 FAIL 并以 1 退出——导出脚本据此非零退出。
##
## 设计约束：
##   - 只在显式传参时挂载，正常游玩零行为（同 MainMenuDev 冒烟先例）；
##   - 不修改玩法逻辑，只做只读查询 + 退出码；
##   - 结果同时落盘（user://campaign_smoke_result.txt）与 stdout：Windows
##     导出模板是 GUI 子系统，stdout 在部分环境不可见，文件是权威判据。
##
## 验收口径（最小链路）：主菜单能起 → 新游戏能装出地图 → 玩家实体在场 →
## 聚落经济内核 is_initialized + 出生 tribal + 人口 > 0 + 市政厅存在。

const ARG := "--smoke-campaign"
const TIMEOUT_SEC := 240.0
const RESULT_PATH := "user://campaign_smoke_result.txt"

## 仅在带 --smoke-campaign 参数时把驱动挂到组合根（幂等）。
static func attach_if_requested(root: Node) -> void:
	if root == null or not OS.get_cmdline_user_args().has(ARG):
		return
	if root.get_node_or_null(^"CampaignSmokeDriver") != null:
		return
	var driver := Driver.new()
	driver.name = "CampaignSmokeDriver"
	root.add_child(driver)


## 驱动节点：轮询到「新游戏经济就绪」即写结果并退出进程。
class Driver extends Node:
	var _last_reason := "尚未开始轮询"
	var _elapsed := 0.0

	func _ready() -> void:
		_run()

	func _run() -> void:
		var root: Node = get_parent()
		var deadline: int = Time.get_ticks_msec() + int(TIMEOUT_SEC * 1000.0)
		while Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
			_elapsed += get_process_delta_time()
			if root == null or not is_instance_valid(root):
				_last_reason = "GameRoot 已失效"
				continue
			var map: Variant = root.call("get_current_map") if root.has_method("get_current_map") else null
			if map == null:
				_last_reason = "当前地图未加载"
				continue
			# 等 boot 协程真正收尾（_boot_world_phase=false 在 map_loaded 末尾）：
			# 提前退出会释放仍在跑的装配协程，headless 下表现为退出期段错误。
			if root.get("_boot_world_phase") != false:
				_last_reason = "世界生成/装配未完成"
				continue
			var api: Node = get_tree().get_first_node_in_group("economy_api")
			if api == null:
				_last_reason = "EconomyAPI 未挂载"
				continue
			if not bool(api.call("is_initialized")):
				_last_reason = "经济内核尚未初始化"
				continue
			var player: Variant = root.call("get_player_entity") if root.has_method("get_player_entity") else null
			if player == null:
				_last_reason = "玩家实体未生成"
				continue
			var origin := String(api.call("get_origin"))
			var population := int(api.call("get_population"))
			if origin != "tribal":
				_last_reason = "出身非 tribal（实为 %s）" % origin
				continue
			if population <= 0:
				_last_reason = "聚落人口为零"
				continue
			# 市政厅 = 部落预置聚落落成（聚落经济初始化判据）
			var buildings: Dictionary = api.call("get_buildings")
			var halls: Array = buildings.get("town_hall", [])
			if halls.is_empty():
				_last_reason = "聚落市政厅未落成"
				continue
			_pass(root, api, origin, population)
			return
		_fail(root)

	func _pass(root: Node, api: Node, origin: String, population: int) -> void:
		var loader: Variant = root.get("scene_loader")
		var map_id := "?"
		if loader is Node and (loader as Node).has_method("get_current_map_id"):
			map_id = String((loader as Node).call("get_current_map_id"))
		var hours := float(api.call("get_hours"))
		var detail := "map=%s origin=%s population=%d hours=%.2f elapsed=%.1fs" % [
				map_id, origin, population, hours, _elapsed]
		_emit_result("PASS", detail)
		print("[SmokeCampaign] PASS %s" % detail)
		await _teardown_and_quit(0)

	func _fail(root: Node) -> void:
		var detail := "timeout=%.0fs last=%s root_valid=%s" % [
				TIMEOUT_SEC, _last_reason, str(root != null and is_instance_valid(root))]
		_emit_result("FAIL", detail)
		push_error("[SmokeCampaign] FAIL %s" % detail)
		print("[SmokeCampaign] FAIL %s" % detail)
		await _teardown_and_quit(1)

	## 先卸组合根再退出：headless 下直接 quit 会让世界子树在引擎退出清理期
	## 崩溃（exit 139 掩盖真实判定）；与测试套件“先 free GameRoot 再 quit”同口径。
	## 本驱动挂在 GameRoot 下——自由前先把自己挪到场景树根，否则随宿主一起被
	## 释放、await 永不恢复（表现为进程挂死）。
	func _teardown_and_quit(code: int) -> void:
		# 停声部（SFX + BGM/声场）：headless 退出期音频线程是已知段错误源
		# （测试套件 TestRunner.stop_audio_voices 同口径）。
		if AudioManager != null and AudioManager.has_method("stop_all_sfx"):
			AudioManager.stop_all_sfx()
		if MusicDirector != null and MusicDirector.has_method("stop_all"):
			MusicDirector.stop_all(0.0)
		var root: Node = get_parent()
		var tree := get_tree()
		if root != null and is_instance_valid(root) and root != tree.root:
			root.remove_child(self)
			tree.root.add_child(self)
			# 同步释放（测试套件同款 remove_child + free）：queue_free 会拖到
			# 引擎 quit 清理期，headless 下世界子树与渲染资源交错释放会段错误。
			if tree.current_scene == root:
				tree.current_scene = null
			root.free()
			await tree.process_frame
			await tree.process_frame
		SketchTextures.reset_static_caches()
		SketchStyle.reset_static_caches()
		SketchButton.reset_static_caches()
		SketchPanel.reset_static_caches()
		tree.quit(code)

	func _emit_result(verdict: String, detail: String) -> void:
		var f := FileAccess.open(RESULT_PATH, FileAccess.WRITE)
		if f == null:
			push_warning("[SmokeCampaign] 结果文件写入失败：%s" % RESULT_PATH)
			return
		f.store_string("%s %s at=%s\n" % [verdict, detail,
				Time.get_datetime_string_from_system(false, true)])
		f.close()
		print("[SmokeCampaign] result_path=%s" % ProjectSettings.globalize_path(RESULT_PATH))
