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
	# 城市名是页面的"这是哪"主信息（SECTION 琥珀），政权/城主退到 HINT 同行，
	# 不再三项等重地串成一句。
	var city_row := StickKit.row(_body, 8)
	StickKit.label(city_row, str(view.get("city_name", "城镇")), StickKit.LabelKind.SECTION)
	StickKit.label(city_row, "%s · %s" % [
		str(view.get("faction", "")), str(view.get("owner_label", ""))],
		StickKit.LabelKind.HINT)
	StickKit.label(_body, "铜币 %d｜人望 %d｜当前 %s" % [
		int(view.get("coin", 0)), int(view.get("renown", 0)),
		str(view.get("where", ""))], StickKit.LabelKind.HINT)

	StickKit.separator(_body)
	StickKit.label(_body, "打工（按游戏时间推进；离开城镇会放弃）", StickKit.LabelKind.SECTION)
	var active: Dictionary = view.get("active", {})
	if not active.is_empty():
		var ar := StickKit.row(_body, 8)
		var active_l := StickKit.label(ar, "%s · 剩余 %.1f 小时" % [
			str(active.get("title", "工作")), float(view.get("remaining", 0.0))],
			StickKit.LabelKind.BODY)
		active_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		StickKit.auto_button(ar, "放弃", func() -> void: service.drop_job(),
				StickKit.ButtonKind.NORMAL, 24.0)
	else:
		for job_v in view.get("jobs", []):
			var job: Dictionary = job_v
			var row := StickKit.row(_body, 10)
			# 条件/报酬一行、说明一行：旧实现四条信息 + 说明 + 按钮全塞一个 HBox，
			# 文字挤成一条，按钮被说明顶到中间。
			var col := VBoxContainer.new()
			col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			col.add_theme_constant_override("separation", 2)
			row.add_child(col)
			StickKit.label(col, "%s｜%d 小时｜铜币 %d｜人望 +%d" % [
				str(job.get("title", "")), int(job.get("hours", 0)),
				int(job.get("pay", 0)), int(job.get("renown", 0))],
				StickKit.LabelKind.BODY)
			StickKit.label(col, str(job.get("desc", "")), StickKit.LabelKind.HINT)
			var take := StickKit.auto_button(row, "开工",
					func() -> void: service.start_job(String(job.get("id", ""))),
					StickKit.ButtonKind.ACCENT, 24.0)
			take.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		if (view.get("jobs", []) as Array).is_empty():
			StickKit.label(_body, "今日没有招工（明日再来）", StickKit.LabelKind.HINT)

	StickKit.separator(_body)
	StickKit.label(_body, "交易（城价买入 / 六折卖出；一单位）", StickKit.LabelKind.SECTION)
	# 8 列 = 两组「名称｜价存｜买｜卖」并排；旧 4 列只用到面板左半，右侧空着
	var grid := GridContainer.new()
	grid.columns = 8
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 4)
	_body.add_child(grid)
	for g_v in view.get("prices", []):
		var g: Dictionary = g_v
		var gid := String(g.get("id", ""))
		var name_l := StickKit.label(grid, String(g.get("name", gid)), StickKit.LabelKind.BODY)
		name_l.custom_minimum_size = Vector2(72, 0)
		var price_l := StickKit.label(grid, "价 %d｜存 %d" % [
			int(g.get("price", 0)), int(g.get("stock", 0))], StickKit.LabelKind.HINT)
		price_l.custom_minimum_size = Vector2(88, 0)
		StickKit.auto_button(grid, "买", func() -> void: service.buy(gid),
				StickKit.ButtonKind.NORMAL, 22.0)
		StickKit.auto_button(grid, "卖", func() -> void: service.sell(gid),
				StickKit.ButtonKind.NORMAL, 22.0)

	StickKit.separator(_body)
	var foot := StickKit.row(_body, 8)
	var foot_hint := StickKit.label(foot, "打工/交易都记入玩家聚落账本；城镇指挥权仍归城主。",
			StickKit.LabelKind.HINT)
	foot_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	StickKit.auto_button(foot, "关闭", close, StickKit.ButtonKind.NORMAL, 24.0)
