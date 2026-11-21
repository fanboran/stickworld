class_name OriginSelectPanel
extends StickWindow
## 新游戏出身选择（三出身开局 O2 先行版）。
##
## 完整版蓝图 §3.9：该溜子 / 部落首领 / 城邦平民，同一张世界、同一套规则，
## 出身只决定初始条件与起步玩法。本面板只选出身并写 WorldState.player_origin，
## 具体初始条件由 economy SettlementSim.reset(origin) 构建。
##
## 城邦平民的「AI 城公共层打工/交易」尚未实装（先行版 = 带手艺出城自立），
## 面板文案如实标注，待公共层批次补。

const OPTIONS := [
	{"id": "tribal", "title": "部落首领",
		"desc": "荒野小聚落 + 人口。市政厅/仓库各一座、10 人起步，慢热经营。",
		"note": "推荐首次游玩"},
	{"id": "drifter", "title": "该溜子",
		"desc": "无地流浪者 + 3 个帮手。没有城，先按 B 打开聚落管理「建立聚落」，快节奏。",
		"note": "高自由度 · 前期压力大"},
	{"id": "townsman", "title": "城邦平民（先行版）",
		"desc": "带手艺出城自立：6 人、技能集中、资源略多；AI 城打工/交易公共层待后续批次。",
		"note": "技能流 · 公共层未实装"},
]

var _callback: Callable = Callable()


func setup(on_selected: Callable) -> void:
	_callback = on_selected
	window_size = Vector2(640, 430)
	window_title = "选择出身"
	behavior = StickWindow.Behavior.FLOATING
	_build_window()
	open()


func _build_content() -> void:
	StickKit.label(_body, "同一张世界，不同的起点。出身只决定初始条件，不锁后续玩法。",
			StickKit.LabelKind.HINT)
	for opt in OPTIONS:
		var card := StickKit.panel(_body)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 2)
		card.add_child(box)
		var head := StickKit.row(box, 8)
		StickKit.label(head, String(opt["title"]), StickKit.LabelKind.SECTION)
		var note := StickKit.label(head, String(opt["note"]), StickKit.LabelKind.HINT)
		note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		StickKit.auto_button(head, "选择", func() -> void: _choose(String(opt["id"])),
				StickKit.ButtonKind.ACCENT, 26.0)
		StickKit.label(box, String(opt["desc"]), StickKit.LabelKind.BODY)
	var foot := StickKit.row(_body, 8)
	StickKit.auto_button(foot, "取消", close, StickKit.ButtonKind.NORMAL, 26.0)


func _choose(origin: String) -> void:
	close()
	if _callback.is_valid():
		_callback.call(origin)
