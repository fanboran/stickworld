class_name PublicLayerPanel
extends StickWindow
## 城镇公共层面板（O3）：AI 城里的打工/交易。数据/规则在 world 的
## PublicLayerService；本面板只渲染 + 转发动作（不直接读经济/世界状态）。
##
## 进入 AI 城按 C 打开；自己的聚落/荒野不开（服务层拒绝并提示）。

var service: Node = null


func setup(svc: Node) -> void:
	service = svc
	window_size = Vector2(720, 620)
	window_title = "城镇公共层"
	behavior = StickWindow.Behavior.FLOATING
	_build_window()
	if service != null and service.has_signal("changed"):
		service.changed.connect(_refresh)


func _build_content() -> void:
	_refresh()


func _refresh() -> void:
	if _body == null:
		return
	for c in _body.get_children():
		c.queue_free()
	if service == null:
		return
	var view: Dictionary = service.get_view()
	StickKit.label(_body, "%s · %s · %s" % [
		str(view.get("city_name", "城镇")), str(view.get("faction", "")),
		str(view.get("owner_label", ""))], StickKit.LabelKind.SECTION)
	StickKit.label(_body, "铜币 %d｜人望 %d｜当前 %s" % [
		int(view.get("coin", 0)), int(view.get("renown", 0)),
		str(view.get("where", ""))], StickKit.LabelKind.HINT)

	StickKit.separator(_body)
	StickKit.label(_body, "打工（按游戏时间推进；离开城镇会放弃）", StickKit.LabelKind.SECTION)
	var active: Dictionary = view.get("active", {})
	if not active.is_empty():
		var ar := StickKit.row(_body, 8)
		StickKit.label(ar, "%s · 剩余 %.1f 小时" % [
			str(active.get("title", "工作")), float(view.get("remaining", 0.0))],
			StickKit.LabelKind.BODY)
		StickKit.auto_button(ar, "放弃", func() -> void: service.drop_job(),
				StickKit.ButtonKind.NORMAL, 24.0)
	else:
		for job_v in view.get("jobs", []):
			var job: Dictionary = job_v
			var row := StickKit.row(_body, 8)
			StickKit.label(row, "%s｜%d 小时｜铜币 %d｜人望 +%d" % [
				str(job.get("title", "")), int(job.get("hours", 0)),
				int(job.get("pay", 0)), int(job.get("renown", 0))],
				StickKit.LabelKind.BODY)
			StickKit.label(row, str(job.get("desc", "")), StickKit.LabelKind.HINT)
			StickKit.auto_button(row, "开工",
					func() -> void: service.start_job(String(job.get("id", ""))),
					StickKit.ButtonKind.ACCENT, 24.0)
		if (view.get("jobs", []) as Array).is_empty():
			StickKit.label(_body, "今日没有招工（明日再来）", StickKit.LabelKind.HINT)

	StickKit.separator(_body)
	StickKit.label(_body, "交易（城价买入 / 六折卖出；一单位）", StickKit.LabelKind.SECTION)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 4)
	_body.add_child(grid)
	for g_v in view.get("prices", []):
		var g: Dictionary = g_v
		var gid := String(g.get("id", ""))
		StickKit.label(grid, String(g.get("name", gid)), StickKit.LabelKind.BODY)
		StickKit.label(grid, "价 %d｜存 %d" % [
			int(g.get("price", 0)), int(g.get("stock", 0))], StickKit.LabelKind.HINT)
		StickKit.auto_button(grid, "买", func() -> void: service.buy(gid),
				StickKit.ButtonKind.NORMAL, 22.0)
		StickKit.auto_button(grid, "卖", func() -> void: service.sell(gid),
				StickKit.ButtonKind.NORMAL, 22.0)

	StickKit.separator(_body)
	var foot := StickKit.row(_body, 8)
	StickKit.label(foot, "打工/交易都记入玩家聚落账本；城镇指挥权仍归城主。",
			StickKit.LabelKind.HINT)
	StickKit.auto_button(foot, "关闭", close, StickKit.ButtonKind.NORMAL, 24.0)
