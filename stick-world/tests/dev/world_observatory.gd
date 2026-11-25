extends Node
## 世界观测台（dev 工装，M2 观测侧）—— headless/实机打印「活的账面世界」：
##   总政权数 / 总城数 / 总人口 / 总守军 + 人口 Top 10 政权（城数·人口·守军·都城）。
##
## 数据链与战略图 UI 同源：WorldStateView 只读视图聚合 WorldState 两域（本工装
## preload new 独立实例、不碰 autoload；实机 UI 走 /root/WorldState 同一套真值）。
##
## 跑法：
##   godot --headless --path stick-world res://tests/dev/world_observatory.tscn
## 可选环境变量 WORLD_OBS_DAYS=N：开局后先快进 N 日账面 tick（WorldLedger 日推进）
## 再观测——对比两天的输出即可验证账面活着（人口/守军/档位随天数变化）。
## 退出码恒 0：观测工装只打印不断言（判失败归自动化测试）。

const ScriptWS := preload("res://core/autoload/world_state.gd")
const ScriptLedger := preload("res://core/entities/world_ledger.gd")


func _ready() -> void:
	var ws := ScriptWS.new()
	var t0 := Time.get_ticks_msec()
	ws.start_new_run()
	var build_ms := Time.get_ticks_msec() - t0
	# 可选快进：N 日账面 tick（离屏城推进，玩家壳 0 城自然不参与）
	var days := maxi(int(OS.get_environment("WORLD_OBS_DAYS")), 0)
	for i in days:
		ScriptLedger.advance_day(ws)
	var view := WorldStateView.new().bind(ws)
	var world := view.world_summary()
	print("=== 世界观测台（开局 + %d 日）===" % days)
	print("[总量] 政权 %d | 城 %d | 人口 %d | 守军 %d（构建 %d ms）"
			% [world["n_factions"], world["n_cities"],
			world["total_population"], world["total_garrison"], build_ms])
	var top: Array = view.top_factions(10)
	print("[人口 Top 10 政权]")
	for row in top:
		var cap := str(row["capital_settlement_id"])
		print("  %-14s %-6s%s | 都 %s%s"
				% [str(row["state_id"]), str(row["name"]),
				WorldStateView.faction_stats_line(row),
				cap if not cap.is_empty() else "—",
				"（玩家）" if bool(row["is_player"]) else ""])
	print("[用法] WORLD_OBS_DAYS=N 快进 N 日对比曲线；战略图 UI（tooltip/政权面板/详情）同源消费")
	get_tree().quit(0)
