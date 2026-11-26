class_name ItemSlotWidget
extends Control
## 物品格子控件 —— 背包格 / 装备槽 / Hotbar 格 / 动作格四种模式共用。
##
## 自绘 sketch 风格：手绘方框（低频扰动沸腾）+ 图标 + 数量角标 + 品质标记 +
## 格下槽名/按键 caption。图标缺省时按物品大类程序绘简笔（护甲按材质档取色，
## 与火柴人身上的皮肤调色板同源——背包里和身上看到的是同一个颜色）；装备槽
## 空着时画该部位的淡影（一眼看出这里该穿什么）。换装时 flash() 让格子闪一下
## （穿上/卸下的即时反馈）。

enum Mode { BACKPACK, EQUIP, HOTBAR_ITEM, ACTION }

const CELL: float = 52.0
const CAPTION_H: float = 15.0
## 换装高亮时长（秒）
const FLASH_S: float = 0.45

## 动作格图标（图标管线成品，母题中文名）；缺图回退 null 走程序简笔
const ACTION_ICONS := {
	"interact": "res://assets/icons/按按钮小手_64.png",
	"inventory": "res://assets/icons/背包_64.png",
}
## 无贴图物品的简笔线色
const GLYPH_INK := Color(0.85, 0.82, 0.75, 0.8)

## 动作格贴图缓存：进程级常驻（仅 ACTION_ICONS 里那几张 64px 图标，按 action_id
## 一张一份），不随格子释放——格子随背包界面反复重建，缓存跟着格子走等于每次
## 重新 load。无外部引用，脚本卸载即释放。
static var _action_tex_cache: Dictionary = {}

signal slot_left(widget: ItemSlotWidget)
signal slot_right(widget: ItemSlotWidget)
signal action_pressed(widget: ItemSlotWidget)

var mode: int = Mode.BACKPACK
## 背包格下标；EQUIP 模式 = PlayerInventory.SlotType
var slot_index: int = -1
## 显示的物品堆（null = 空格）；赋值即重绘，换装/拾取后无需等 wobble 周期才刷新
var stack: ItemStack = null:
	set(v):
		stack = v
		queue_redraw()
## 格下按键标注（空 = 无 caption，控件高度收回到 CELL）。
## 高度必须把 caption 行算进最小尺寸：caption 画在 CELL 下方，若控件仍只报
## CELL 高，VBox 会按 52px 排下一格，下一格的底把上一格的 caption 盖掉
##（背包装备竖排「头/胸/腿」三格实测看不到标注）。
var caption: String = "":
	set(v):
		caption = v
		custom_minimum_size = Vector2(CELL, CELL + (CAPTION_H if has_caption() else 0.0))
		update_minimum_size()
		queue_redraw()
## 高亮描边（Hotbar 镜像行 / 可装备提示）
var highlight: bool = false:
	set(v):
		highlight = v
		queue_redraw()
## 锁定（双手武器锁副手：画斜杠）
var locked: bool = false:
	set(v):
		locked = v
		queue_redraw()
## ACTION 模式：interact / unstuck / inventory
var action_id: String = ""
## 空槽淡影画的物品大类（ItemDef.Category；-1 = 不画）。纸娃娃的装备槽设成
## 该部位的护甲类别，空着时也知道这里穿什么。
var ghost_category: int = -1:
	set(v):
		ghost_category = v
		queue_redraw()
## 悬停是否弹原生 tooltip（背包界面用右侧详情卡代替，关掉免得两处抢眼）
var show_tooltip: bool = true
## 换装高亮强度 0~1（>0 = 描边与底色向琥珀靠拢；flash() 起播）
var _flash: float = 0.0:
	set(v):
		_flash = v
		queue_redraw()

var _seed: int = 0
var _wobble_timer: float = 0.0
var _hovering: bool = false


func _init(p_mode: int = Mode.BACKPACK) -> void:
	mode = p_mode
	_seed = randi()
	custom_minimum_size = Vector2(CELL, CELL)
	mouse_filter = Control.MOUSE_FILTER_STOP


func _ready() -> void:
	mouse_entered.connect(_on_hover.bind(true))
	mouse_exited.connect(_on_hover.bind(false))


## 换装即时反馈：格子闪一下（描边转琥珀、底色泛琥珀，FLASH_S 内衰减）。
func flash() -> void:
	_flash = 1.0
	var tw := create_tween()
	tw.tween_property(self, "_flash", 0.0, FLASH_S)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_wobble_timer += delta
	if _wobble_timer >= SketchDraw.WOBBLE_INTERVAL:
		_wobble_timer = 0.0
		_seed = randi()
		queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()


func has_caption() -> bool:
	return not caption.is_empty()


func _on_hover(v: bool) -> void:
	_hovering = v
	queue_redraw()
	if not show_tooltip:
		return
	if v and stack != null:
		var def: ItemDef = stack.def()
		if def != null:
			tooltip_text = ItemPresenter.tooltip_text(def, stack.qual)
			return
	tooltip_text = ""


func gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				if mode == Mode.ACTION:
					action_pressed.emit(self)
				else:
					slot_left.emit(self)
				accept_event()
			MOUSE_BUTTON_RIGHT:
				if mode != Mode.ACTION:
					slot_right.emit(self)
					accept_event()


# ─────────────────────────────── 自绘 ────────────────────────────────

func _draw() -> void:
	var cell_rect := Rect2(Vector2.ZERO, Vector2(CELL, CELL))
	# 底 + 描边（悬停加亮；高亮琥珀；锁定灰暗；换装闪烁压过一切）
	var fill: Color = Color(0.0, 0.0, 0.0, 0.42)
	var border: Color = StickTokens.BORDER
	if locked:
		border = Color(StickTokens.BORDER, 0.5).darkened(0.2)
	elif highlight:
		border = Color(StickTokens.ACCENT, 0.85)
	elif _hovering:
		border = StickTokens.BORDER_STRONG
	if _flash > 0.0:
		border = Color(StickTokens.ACCENT, 0.85)
		fill = Color(StickTokens.ACCENT, 0.30 * _flash)
	SketchDraw.draw_panel(self, cell_rect, _seed, fill, border)
	if locked:
		# 双手锁：对角斜杠两道
		var c: Color = Color(StickTokens.DANGER, 0.55)
		draw_line(Vector2(10, 8), Vector2(CELL - 10, CELL - 8), c, 2.0)
		draw_line(Vector2(CELL - 10, 8), Vector2(10, CELL - 8), c, 2.0)
	_draw_content(cell_rect)
	_draw_quality_pips()
	# 数量角标（右下）
	if stack != null and not stack.is_empty() and stack.count > 1:
		var num := str(stack.count)
		var f: Font = SketchFonts.hand()
		var ts := f.get_string_size(num, HORIZONTAL_ALIGNMENT_RIGHT, -1, StickTokens.FONT_TINY)
		var r := Rect2(Vector2(CELL - ts.x - 6, CELL - ts.y - 5), ts + Vector2(8, 4))
		draw_rect(r, Color(0, 0, 0, 0.55))
		draw_string(f, r.position + Vector2(4, ts.y), num,
				HORIZONTAL_ALIGNMENT_LEFT, -1, StickTokens.FONT_TINY, StickTokens.TEXT)
	# caption（格子下方，居中）
	if has_caption():
		var font: Font = SketchFonts.hand()
		var size := StickTokens.FONT_TINY
		var ts2 := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_CENTER, -1, size)
		var cap_col: Color = Color(StickTokens.ACCENT, 0.9) \
				if (highlight or _flash > 0.0) else StickTokens.TEXT_DIM
		draw_string(font, Vector2((CELL - ts2.x) * 0.5, CELL + size + 2), caption,
				HORIZONTAL_ALIGNMENT_LEFT, -1, size, cap_col)


func _draw_content(cell_rect: Rect2) -> void:
	if mode == Mode.ACTION:
		_draw_action_icon()
		return
	if stack == null or stack.is_empty():
		# 空装备槽：淡影标出这个部位穿什么
		if ghost_category >= 0:
			draw_category_glyph(self, ghost_category, cell_rect, Color(StickTokens.TEXT_FAINT, 0.55))
		return
	var def: ItemDef = stack.def()
	if def == null:
		return
	draw_item(self, def, cell_rect.grow(-5.0))


## 品质标记：左上角品质色小点（精良 2 点 / 上乘 3 点；普通不画，保持界面干净）。
## 装备槽（EQUIP）额外在左下角写品质名（普通/精良/上乘），背包/Hotbar 由列表行
## 与 tooltip 承担名称。
func _draw_quality_pips() -> void:
	if stack == null or stack.is_empty():
		return
	var def: ItemDef = stack.def()
	draw_quality_pips(self, def, stack.qual, Vector2(5.0, 5.0))
	if def == null or not def.is_equipment() or mode != Mode.EQUIP:
		return
	var q: int = ItemQuality.normalize(stack.qual)
	var font: Font = SketchFonts.hand()
	draw_string(font, Vector2(5.0, CELL - 6.0), ItemQuality.name_of(q),
			HORIZONTAL_ALIGNMENT_LEFT, -1, StickTokens.FONT_TINY, StickTokens.quality_color(q))


## 材质取色（护甲简笔图标用）：与火柴人皮肤同一份调色板（stick_rig 的
## ARMOR_SCRIPT.PALETTE，经 StickRigAPI 取用），在黑玻璃上提亮一档保证可读。
## 非护甲回落通用线色。
static func material_ink(def: ItemDef) -> Color:
	var tier: int = ItemsAPI.armor_visual_tier(def.id)
	if tier <= ItemsAPI.ARMOR_TIER_NONE:
		return GLYPH_INK
	var pal: Dictionary = StickRigAPI.ARMOR_SCRIPT.PALETTE
	return (pal[tier]["base"] as Color).lightened(0.22)


## 把一件物品画进 rect（居中）：有贴图等比缩放，无贴图走程序简笔。
## 格子与列表行共用——背包列表里的图标和装备槽里的是同一画法。
static func draw_item(c: CanvasItem, def: ItemDef, rect: Rect2) -> void:
	if def == null:
		return
	if def.icon != null:
		var tex_size: Vector2 = def.icon.get_size()
		var scale: float = minf(rect.size.x / tex_size.x, rect.size.y / tex_size.y)
		var dst_size := tex_size * scale
		c.draw_texture_rect(def.icon, Rect2(rect.get_center() - dst_size * 0.5, dst_size), false)
	else:
		draw_category_glyph(c, def.category, rect, material_ink(def))


## 品质色点（左上角横排：精良 2 点 / 上乘 3 点；普通不画，保持界面干净）。
## 品质名真相源 = ItemQuality；颜色 = StickTokens.QUALITY_COLORS。
static func draw_quality_pips(c: CanvasItem, def: ItemDef, qual: int, at: Vector2) -> void:
	if def == null or not def.is_equipment():
		return
	var q: int = ItemQuality.normalize(qual)
	var col: Color = StickTokens.quality_color(q)
	for i in q - 1:
		c.draw_rect(Rect2(at + Vector2(float(i) * 7.0, 0.0), Vector2(4.0, 4.0)), col)


## 无贴图物品的程序简笔占位（护甲/消耗品/背部件；武器盾都有战斗贴图）。
## 简笔按 42px 格设计，按目标格子等比缩放。ink = 线色（护甲按材质档取色；
## 空槽淡影用极淡的正文色）。
static func draw_category_glyph(c: CanvasItem, category: int, r: Rect2,
		ink: Color = GLYPH_INK) -> void:
	var k: float = clampf(minf(r.size.x, r.size.y) / 42.0, 0.6, 1.2)
	var m: Vector2 = r.get_center()
	var xf := Transform2D(0.0, m).scaled(Vector2(k, k))
	var w: float = maxf(2.0 * k, 1.5)
	match category:
		ItemDef.Category.WEAPON:
			# 剑身斜置 + 护格 + 剑柄（主手）
			c.draw_line(xf * Vector2(-11, 11), xf * Vector2(8, -8), ink, 3.0 * k)
			c.draw_line(xf * Vector2(8, -8), xf * Vector2(11, -11), ink, 2.0 * k)
			c.draw_line(xf * Vector2(-4, 1), xf * Vector2(1, 6), ink, w)
			c.draw_line(xf * Vector2(-9, 6), xf * Vector2(-6, 9), ink, 3.0 * k)
		ItemDef.Category.SHIELD:
			# 盾面（上沿平、下收成盾尖）
			var shield := xf * PackedVector2Array([
				Vector2(-11, -10), Vector2(11, -10), Vector2(10, 3), Vector2(0, 13), Vector2(-10, 3),
			])
			c.draw_polyline(shield + PackedVector2Array([shield[0]]), ink, w, true)
		ItemDef.Category.ARMOR_HEAD:
			# 半圆盔 + 盔沿
			c.draw_arc(m + Vector2(0, 3) * k, 12.0 * k, PI, TAU, 12, ink, w)
			c.draw_line(xf * Vector2(-14, 3), xf * Vector2(14, 3), ink, w)
		ItemDef.Category.ARMOR_CHEST:
			# 背心梯形
			var pts := xf * PackedVector2Array([
				Vector2(-10, -13), Vector2(10, -13), Vector2(14, 13), Vector2(-14, 13),
			])
			c.draw_colored_polygon(pts, Color(ink, 0.16))
			c.draw_polyline(pts + PackedVector2Array([pts[0]]), ink, w, true)
		ItemDef.Category.ARMOR_LEGS:
			# 双护胫
			c.draw_line(xf * Vector2(-6, -13), xf * Vector2(-6, 13), ink, w)
			c.draw_line(xf * Vector2(6, -13), xf * Vector2(6, 13), ink, w)
			c.draw_line(xf * Vector2(-12, -13), xf * Vector2(0, -13), ink, w)
			c.draw_line(xf * Vector2(0, -13), xf * Vector2(12, -13), ink, w)
		ItemDef.Category.ARMOR_SHOULDER:
			# 斜置圆头护垫（护肩）
			c.draw_line(xf * Vector2(-9, -8), xf * Vector2(9, 8), ink, 7.0 * k)
		ItemDef.Category.ARMOR_HANDS:
			# 袖口方框 + 中缝（护腕）
			c.draw_rect(Rect2(xf * Vector2(-10, -8), Vector2(20, 16) * k), ink, false, w)
			c.draw_line(xf * Vector2(-10, 0), xf * Vector2(10, 0), ink, w)
		ItemDef.Category.ARMOR_FEET:
			# 靴筒 + 鞋头 + 鞋底轮廓（靴）
			c.draw_polyline(xf * PackedVector2Array([
				Vector2(-5, -12), Vector2(-5, 6), Vector2(9, 6),
				Vector2(11, 12), Vector2(-10, 12), Vector2(-10, 0),
			]), ink, w, true)
		ItemDef.Category.BACK:
			# 背包方身 + 盖缝 + 提手（背包/箭袋）
			c.draw_rect(Rect2(xf * Vector2(-9, -6), Vector2(18, 18) * k), ink, false, w)
			c.draw_line(xf * Vector2(-9, 0), xf * Vector2(9, 0), ink, w)
			c.draw_arc(m + Vector2(0, -6) * k, 5.0 * k, PI, TAU, 8, ink, w)
		ItemDef.Category.CONSUMABLE:
			# 医疗十字
			c.draw_rect(Rect2(xf * Vector2(-3, -11), Vector2(6, 22) * k), ink)
			c.draw_rect(Rect2(xf * Vector2(-11, -3), Vector2(22, 6) * k), ink)
		ItemDef.Category.AMMO:
			# 箭杆 + 箭头 + 尾羽（弹药简笔）
			c.draw_line(xf * Vector2(-11, 11), xf * Vector2(9, -9), ink, w)
			c.draw_line(xf * Vector2(9, -9), xf * Vector2(2, -12), ink, w)
			c.draw_line(xf * Vector2(9, -9), xf * Vector2(12, -2), ink, w)
			c.draw_line(xf * Vector2(-11, 11), xf * Vector2(-13, 5), ink, w)
			c.draw_line(xf * Vector2(-11, 11), xf * Vector2(-5, 13), ink, w)
		_:
			# 材料/未知：菱形
			var dia := xf * PackedVector2Array([
				Vector2(0, -12), Vector2(12, 0), Vector2(0, 12), Vector2(-12, 0),
			])
			c.draw_polyline(dia + PackedVector2Array([dia[0]]), ink, w, true)


## 动作格图标：图标管线成品贴图（按 action_id 查表，静态缓存）；缺图画空框
func _draw_action_icon() -> void:
	if not _action_tex_cache.has(action_id):
		var path: String = ACTION_ICONS.get(action_id, "")
		_action_tex_cache[action_id] = load(path) if ResourceLoader.exists(path) else null
	var tex: Texture2D = _action_tex_cache[action_id]
	if tex != null:
		var tex_size: Vector2 = tex.get_size()
		var s: float = minf(42.0 / tex_size.x, 42.0 / tex_size.y)
		var dst := Vector2(CELL, CELL) * 0.5 - tex_size * s * 0.5
		draw_texture_rect(tex, Rect2(dst, tex_size * s), false)
		return
	var c := Vector2(CELL * 0.5, CELL * 0.5)
	var ink: Color = Color(0.85, 0.82, 0.75, 0.9)
	draw_rect(Rect2(c + Vector2(-10, -10), Vector2(20, 20)), ink, false, 2.0)
