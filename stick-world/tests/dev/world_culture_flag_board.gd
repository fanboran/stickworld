extends Control
## 旗帜图板（tests/dev 工装，交付物「10 王国旗帜图组」的出图板）：把王国表 + 旗帜图集排成一屏——
## 每家一张卡：旗（放大）+ 国名 + 徽记释义 + 主辅色色块与色值 + 地块归属。
## 由 world_culture_shots.gd 的 flags 组经 UIKit.full_rect() 建成全屏根后捕图（1920×1080）。
## 表缺失时画一行提示（不崩）。

const Kingdoms := preload("res://modules/world_map/scripts/style/map_style_kingdoms.gd")

const BG := Color("5E707C")
const CARD := Color("F4EFE4")
const CARD_INK := Color("1F3347")
const TITLE := Color("FFFFFF")
const SUB := Color("4A5560")
const COLS := 5
const CARD_SIZE := Vector2(352.0, 440.0)
const GAP := 24.0
const FLAG_SCALE := 2.4


func ready_board() -> void:
	# 等图集贴图 + 手写字体就绪一帧
	await get_tree().process_frame
	queue_redraw()


func _draw() -> void:
	var size := get_size()
	draw_rect(Rect2(Vector2.ZERO, size), BG, true)
	var font := SketchFonts.hand()
	var ks: Array = Kingdoms.kingdoms()
	if ks.is_empty():
		draw_string(font, Vector2(40.0, 80.0), "王国表缺失：modules/world_map/data/kingdoms.json",
				HORIZONTAL_ALIGNMENT_LEFT, -1, 32, TITLE)
		return
	draw_string(font, Vector2(40.0, 58.0), "十大王国 · 旗帜 / 徽记 / 主辅色（提案/待定）",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 40, TITLE)
	draw_string(font, Vector2(40.0, 84.0), "真相源 modules/world_map/data/kingdoms.json；图集由 tools/worldgen/style/flag_bake.py 按表绘制",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 18, SUB)
	var tex: Texture2D = Kingdoms.atlas()
	var origin := Vector2((size.x - (COLS * CARD_SIZE.x + (COLS - 1) * GAP)) * 0.5, 108.0)
	for i in ks.size():
		var kd: Dictionary = ks[i]
		var at := origin + Vector2(CARD_SIZE.x + GAP, CARD_SIZE.y + 12.0) * Vector2(float(i % COLS), float(i / COLS))
		draw_rect(Rect2(at, CARD_SIZE), CARD, true)
		draw_rect(Rect2(at, CARD_SIZE), CARD_INK, false, 3.0)
		var cx := at.x + CARD_SIZE.x * 0.5
		var primary := Color.html(str(kd.get("primary", "#808080")))
		var secondary := Color.html(str(kd.get("secondary", "#808080")))
		# 主色竖条 + 旗
		draw_rect(Rect2(at + Vector2(0.0, 0.0), Vector2(CARD_SIZE.x, 10.0)), primary, true)
		if tex != null:
			var cell := Kingdoms.atlas_region(i)
			var flag := cell.size * FLAG_SCALE
			draw_texture_rect_region(tex, Rect2(Vector2(cx - flag.x * 0.5, at.y + 34.0), flag), cell)
		draw_string(font, Vector2(at.x, at.y + 300.0), str(kd.get("name", "")),
				HORIZONTAL_ALIGNMENT_CENTER, CARD_SIZE.x, 36, CARD_INK)
		draw_string(font, Vector2(at.x, at.y + 336.0), str(kd.get("emblem_text", "")),
				HORIZONTAL_ALIGNMENT_CENTER, CARD_SIZE.x, 17, SUB)
		# 主辅色色块 + 色值
		var chip_y := at.y + 352.0
		_chip(Vector2(at.x + 28.0, chip_y), primary, str(kd.get("primary", "")), font)
		_chip(Vector2(at.x + 190.0, chip_y), secondary, str(kd.get("secondary", "")), font)
		var regions: Array = kd.get("regions", [])
		# GDScript 无列表推导，标签用循环拼
		var labels := []
		for r in regions:
			labels.append("region_%03d" % int(r))
		var where := "源流带（无固定地块）" if regions.is_empty() else "地块 " + ", ".join(labels)
		draw_string(font, Vector2(at.x, at.y + 418.0), where, HORIZONTAL_ALIGNMENT_CENTER, CARD_SIZE.x, 16, SUB)


func _chip(at: Vector2, col: Color, text: String, font: Font) -> void:
	var rect := Rect2(at, Vector2(134.0, 30.0))
	draw_rect(rect, col, true)
	draw_rect(rect, CARD_INK, false, 2.0)
	var ink := Color(0.1, 0.1, 0.1) if col.get_luminance() > 0.5 else Color(1.0, 1.0, 1.0)
	draw_string(font, at + Vector2(8.0, 21.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, ink)
