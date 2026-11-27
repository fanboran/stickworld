extends Control
## 旗帜图板（tests/dev 工装，交付物「十王国旗帜图组」的出图板）：把王国表 + 旗帜图集排成一屏——
## 每家一张卡：旗（放大看局部）+ 地图实寸小样 + 国名 + 徽记释义 + 旗形·分格 + 主辅色色块与色值 + 地块归属。
## 由 world_culture_shots.gd 的 flags 组经 UIKit.full_rect() 建成全屏根后捕图（1920×1080）。
## 表缺失时画一行提示（不崩）。
##
## 版式规矩：
## · 标题里的国数取表里的行数，与卡片数天然一致；
## · 副标题紧贴卡片上方（卡片顶 = 副标题基线 + 间距），不会被卡片压住；
## · 卡片里的字先量宽再落笔——地块归属行超宽就按逗号折行（最多两行），两行仍放不下降到 FONT_HINT，
##   不许被卡片边裁断。

const Kingdoms := preload("res://modules/world_map/scripts/style/map_style_kingdoms.gd")

const BG := Color("5E707C")
const CARD := Color("F4EFE4")
const CARD_INK := Color("1F3347")
const TITLE := Color("FFFFFF")
const SUB := Color("4A5560")
## 副标题落在深色底上，用与卡内小字（SUB）不同的浅色才读得出
const SUB_ON_BG := Color("D8E1E7")
## 实寸小样的衬底：近似战略图地表的中灰绿——旗在地图上就是压在这种底色上的
const SWATCH := Color("8FA08A")

const COLS := 5
const CARD_SIZE := Vector2(352.0, 470.0)
const GAP := Vector2(24.0, 14.0)
## 卡片顶的 y；上方留给标题（基线 58）与副标题（基线 = 卡片顶 - SUB_GAP）
const CARDS_TOP := 112.0
const SUB_GAP := 14.0
const FLAG_SCALE := 2.4
## 战略图上旗面的屏幕宽恒定 44 像素（MapStyleKingdoms.FLAG_W）：图板按实寸对照，另并排放一张 1.5 倍的
const MAP_FLAG_W := 44.0
const REGION_LINES := 2

## 表里 shape / band 的取值 → 图板上的叫法（取值词汇见 tools/worldgen/style/flag_bake.py 头注）
const SHAPE_NAMES := {
	"rectangle": "长方旗", "swallowtail": "燕尾旗", "doubletail": "双燕尾旗", "pointed": "尖角旗",
}
const BAND_NAMES := {
	"none": "不分格", "cross": "偏旗杆十字", "chevron": "山形带", "dune": "横分·沙丘托", "waves": "浪底",
	"bend": "斜分", "pale": "旗杆竖带", "pale_fly": "竖分", "chief": "旗顶带", "canton": "旗角方",
	"bordure": "边框", "roundel": "圆徽",
}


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
	draw_string(font, Vector2(40.0, 58.0), "%s · 旗帜 / 徽记 / 主辅色（提案/待定）" % _count_title(ks.size()),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 40, TITLE)
	var origin := Vector2((size.x - (COLS * CARD_SIZE.x + (COLS - 1) * GAP.x)) * 0.5, CARDS_TOP)
	draw_string(font, Vector2(origin.x, origin.y - SUB_GAP),
			"真相源 modules/world_map/data/kingdoms.json；图集由 tools/worldgen/style/flag_bake.py 按表绘制（旗形 × 分格 × 徽记，手绘墨线）",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 16, SUB_ON_BG)
	var tex: Texture2D = Kingdoms.atlas()
	for i in ks.size():
		var col := float(i % COLS)
		var row := floori(float(i) / float(COLS))
		_card(i, ks[i], origin + Vector2(CARD_SIZE.x + GAP.x, CARD_SIZE.y + GAP.y) * Vector2(col, float(row)), tex, font)


## 标题里的国数：十家写设定里的叫法「十大王国」，别的数照实写
func _count_title(n: int) -> String:
	return "十大王国" if n == 10 else "%d 个王国" % n


func _card(i: int, kd: Dictionary, at: Vector2, tex: Texture2D, font: Font) -> void:
	draw_rect(Rect2(at, CARD_SIZE), CARD, true)
	draw_rect(Rect2(at, CARD_SIZE), CARD_INK, false, 3.0)
	var cx := at.x + CARD_SIZE.x * 0.5
	var primary := Color.html(str(kd.get("primary", "#808080")))
	var secondary := Color.html(str(kd.get("secondary", "#808080")))
	# 主色横条 + 旗
	draw_rect(Rect2(at, Vector2(CARD_SIZE.x, 10.0)), primary, true)
	var cell := Kingdoms.atlas_region(i)
	if tex != null:
		var flag := cell.size * FLAG_SCALE
		draw_texture_rect_region(tex, Rect2(Vector2(cx - flag.x * 0.5, at.y + 26.0), flag), cell)
		# 地图实寸小样：衬底条上一张 1:1、一张 1.5 倍
		var swatch := Rect2(at + Vector2(112.0, 250.0), Vector2(CARD_SIZE.x - 136.0, 44.0))
		draw_rect(swatch, SWATCH, true)
		var one := Vector2(MAP_FLAG_W, MAP_FLAG_W * cell.size.y / cell.size.x)
		draw_texture_rect_region(tex, Rect2(swatch.position + Vector2(8.0, (swatch.size.y - one.y) * 0.5), one), cell)
		var bigger := one * 1.5
		draw_texture_rect_region(tex, Rect2(swatch.position + Vector2(66.0, (swatch.size.y - bigger.y) * 0.5), bigger), cell)
	draw_string(font, Vector2(at.x + 24.0, at.y + 277.0), "地图实寸", HORIZONTAL_ALIGNMENT_LEFT, 80.0, StickTokens.FONT_HINT, SUB)
	draw_string(font, Vector2(at.x, at.y + 328.0), str(kd.get("name", "")),
			HORIZONTAL_ALIGNMENT_CENTER, CARD_SIZE.x, 36, CARD_INK)
	draw_string(font, Vector2(at.x, at.y + 356.0), str(kd.get("emblem_text", "")),
			HORIZONTAL_ALIGNMENT_CENTER, CARD_SIZE.x, 17, SUB)
	draw_string(font, Vector2(at.x, at.y + 377.0), _grammar(kd),
			HORIZONTAL_ALIGNMENT_CENTER, CARD_SIZE.x, StickTokens.FONT_SECTION, SUB)
	# 主辅色色块 + 色值
	var chip_y := at.y + 390.0
	_chip(Vector2(at.x + 28.0, chip_y), primary, str(kd.get("primary", "")), font)
	_chip(Vector2(at.x + 190.0, chip_y), secondary, str(kd.get("secondary", "")), font)
	# 地块归属：超宽折行，不许裁断
	var regions: Array = kd.get("regions", [])
	var labels := []
	for r in regions:
		labels.append("region_%03d" % int(r))
	var where := "源流带（无固定地块）" if regions.is_empty() else "地块 " + ", ".join(labels)
	_draw_regions(font, Rect2(at.x + 16.0, at.y + 422.0, CARD_SIZE.x - 32.0, 40.0), where)


## 「旗形 · 分格」一行：表里取值翻译成叫法，没登记的取值原样显示
func _grammar(kd: Dictionary) -> String:
	var parts := []
	for key in ["shape", "band"]:
		var names: Dictionary = SHAPE_NAMES if key == "shape" else BAND_NAMES
		var words := []
		for token in str(kd.get(key, "")).split("+"):
			words.append(str(names.get(token, token)))
		parts.append(" · ".join(words))
	return "旗形 %s ｜ 分格 %s" % [parts[0], parts[1]]


## 地块归属行：先按 16 号折行；超过 REGION_LINES 行就降到提示字号再折。行居中、逐行下排
func _draw_regions(font: Font, box: Rect2, text: String) -> void:
	var font_size := 16
	var lines := _wrap(font, text, font_size, box.size.x)
	if lines.size() > REGION_LINES:
		font_size = StickTokens.FONT_HINT
		lines = _wrap(font, text, font_size, box.size.x)
	var step := float(font_size) + 3.0
	var top := box.position.y + font.get_ascent(font_size)
	for j in lines.size():
		draw_string(font, Vector2(box.position.x, top + step * float(j)), lines[j],
				HORIZONTAL_ALIGNMENT_CENTER, box.size.x, font_size, SUB)


## 按逗号处贪心折行：每行都不超 max_w（落笔前先量宽）
func _wrap(font: Font, text: String, font_size: int, max_w: float) -> PackedStringArray:
	var out := PackedStringArray()
	var line := ""
	for token in text.split(", "):
		var cand := token if line.is_empty() else line + ", " + token
		if not line.is_empty() and font.get_string_size(cand, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > max_w:
			out.append(line)
			line = token
		else:
			line = cand
	if not line.is_empty():
		out.append(line)
	return out


func _chip(at: Vector2, col: Color, text: String, font: Font) -> void:
	var rect := Rect2(at, Vector2(134.0, 30.0))
	draw_rect(rect, col, true)
	draw_rect(rect, CARD_INK, false, 2.0)
	var ink := Color(0.1, 0.1, 0.1) if col.get_luminance() > 0.5 else Color(1.0, 1.0, 1.0)
	draw_string(font, at + Vector2(8.0, 21.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, ink)
