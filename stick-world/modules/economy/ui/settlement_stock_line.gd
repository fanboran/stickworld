extends Control
## 顶栏库存小字行（单控件自绘，辅助字号一行）：「名 存量」逐项横排，悬停单项见净流量与说明。
##
## HUD 资源条已常显存量——面板顶栏只留面板上下文（时 / 人口 / 床位 / 待业），库存压成
## 这一行小字（面板是库存的全量出口，明细在运输页）。有进出的项带一枚中性小箭头
## （▲ 进 ▼ 出），数字留给悬停——不占语义色位。

const DB := preload("res://modules/economy/scripts/economy_db.gd")
const Draw := preload("res://modules/economy/ui/settlement_draw.gd")

## 行高：辅助字号（FONT_HINT，行高 13）上下各留 4.5——一行不可点的提示小字，不是清单行，
## 不占 ROW_H；与 30 高的操作位按钮同排时在行内居中。
const H := 22.0
## 项间距（间距系统 4 / 6 / 8 / 12 / 16 五档之外的单项留白：小字行要靠它分组）
const GAP := 20.0
## 顶栏常显的货物：原料 + 自举主力材料 + 铜币（全量在运输页）
const KEYS: Array[String] = ["log", "iron_ore", "crops", "thatch", "timber", "plank", "iron_ingot", "coin"]

var panel: Control = null
var _zones: Array = []   # [{rect, tip}]


func _init(p: Control) -> void:
	panel = p
	name = "StockLine"
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(0, H)


func _ready() -> void:
	panel.bind(queue_redraw)


func _get_tooltip(at_position: Vector2) -> String:
	for z in _zones:
		if (z["rect"] as Rect2).has_point(at_position):
			return String(z["tip"])
	return "库存存量（小字一行，明细与流量在运输页）——悬停单项见净流量"


func _draw() -> void:
	_zones.clear()
	var api: Node = panel.api
	var x := 0.0
	Draw.text(self, Vector2(x, 0.0), "库存", Draw.FS_AUX, StickTokens.TEXT_FAINT, H)
	x += Draw.text_w("库存", Draw.FS_AUX) + GAP
	for gid in KEYS:
		var start := x
		var motif := StickIcons.goods(gid)
		var icon := StickIcons.tex(motif) if not motif.is_empty() else null
		if icon != null:
			draw_texture_rect(icon, Rect2(x, 1.0, 20.0, 20.0), false)
			x += 24.0
		var amount := float(api.get_stocks().get(gid, 0.0))
		var rate := float(api.get_rates().get(gid, 0.0))
		var label := "%s %d" % [DB.goods_name(gid), int(amount)]
		var w := Draw.text_w(label, Draw.FS_AUX)
		Draw.text(self, Vector2(x, 0.0), label, Draw.FS_AUX, StickTokens.TEXT_DIM, H)
		var end := x + w
		# 进出小箭头：中性色，只提示「这项有流量，悬停看数」
		if absf(rate) > 0.01:
			var up := rate > 0.0
			var c := Vector2(end + 6.5, H * 0.5 + (0.4 if up else -0.4))
			var tip_y := -3.2 if up else 3.2
			var base_y := 2.6 if up else -2.6
			draw_colored_polygon(PackedVector2Array([c + Vector2(0.0, tip_y), c + Vector2(-2.8, base_y),
					c + Vector2(2.8, base_y)]), StickTokens.TEXT_FAINT)
			end += 12.0
		var desc := String(DB.get_goods(gid).get("desc", ""))
		_zones.append({"rect": Rect2(Vector2(start - 3.0, 0.0), Vector2(end - start + 6.0, H)),
				"tip": "%s %d｜净流量 %+.1f/时%s" % [DB.goods_name(gid), int(amount), rate,
						"\n" + desc if not desc.is_empty() else ""]})
		x = end + GAP
