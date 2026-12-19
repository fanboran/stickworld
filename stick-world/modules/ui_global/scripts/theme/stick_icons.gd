class_name StickIcons
extends RefCounted
## 图标注册表 —— 图标管线成品的运行时取图入口。
##
## 来源：图标库成品由可选图标建模模块 tools/optional/icon_modeling（3D 渲染 → LUT 量化到
## CONTENT_PALETTE（§2.6）→ 描边/超分 → 64px 成品）或 AI 生图派生入库；
## 文件名即中文母题名：AI 128px 成品在 `assets/icons/ai/<名>_128.png`，
## 原 64px 成品在 `assets/icons/<名>_64.png`。
## 取图优先 AI 128px，缺失时回退 64px。
## 本表只做两件事：语义 id → 母题名映射 + 带缓存的取图；缺图回退 null 并告警一次。
##
## 用法：`icon.texture = StickIcons.tex(&"短剑")`；HUD 快捷栏/资源条/工作区按钮
## 的母题映射集中在各使用处的数据表里（icons 键写母题中文名，本类只管加载）。

const DIR := "res://assets/icons/"
const AI_DIR := "res://assets/icons/ai/"

## 语义 id → 母题名（母题名 = 成品文件名，不含尺寸后缀）。
## 只登记跨模块复用的固定语义；场景级映射写在各场景数据表。
const SEMANTIC: Dictionary = {
	&"res_gold": &"金币",
	&"res_diamond": &"钻石",
	&"res_wood": &"板条箱",
	&"res_stone": &"石料",
	&"res_metal": &"铁砧",
	&"res_metal_ore": &"铁砧",
}

## 经济货物 id → 物品外观。缺少对应图形时由调用方保留货名。
const GOODS := {
	"log": &"原木", "iron_ore": &"矿石", "crops": &"麦穗", "thatch": &"茅草",
	"stone": &"石料", "gold_ore": &"金砂", "diamond": &"钻石",
	"timber": &"木材", "charcoal": &"木炭", "plank": &"木板", "beam": &"木梁",
	"shingle": &"木瓦", "door": &"木门", "window": &"窗扇", "iron_ingot": &"铁锭",
	"nail": &"铁钉", "iron_plate": &"铁板", "iron_spearhead": &"铁矛头",
	"iron_arrowhead": &"铁箭头", "horseshoe": &"马蹄铁",
	"rope": &"绳索", "thread": &"线", "cloth": &"布", "bandage": &"绷带", "sack": &"麻袋",
	"handcart": &"手推车", "iron_sword": &"短剑", "potion": &"药瓶", "iron_spear": &"长矛",
	"wood_bow": &"弓箭", "iron_axe": &"斧头", "iron_hammer": &"锻造锤",
	"iron_halberd": &"长戟", "wood_crossbow": &"弩", "rope_sling": &"弹弓",
	"wood_shield": &"圆盾", "cloth_robe": &"布衣", "leather_vest": &"皮甲",
	"chain_mail": &"锁子甲", "plate_armor": &"甲片",
}

## 进程级贴图与缺图告警缓存，测试销毁时统一复位。
static var _cache: Dictionary = {}
static var _warned: Dictionary = {}


## 复位图标静态缓存（仅测试 teardown 调用；下次按需重载，运行时语义不变）
static func reset_static_caches() -> void:
	_cache.clear()
	_warned.clear()


## 按母题名取图标贴图（优先 AI 128px，缺失回退 64px）；均缺失返回 null
static func tex(motif: StringName) -> Texture2D:
	if _cache.has(motif):
		return _cache[motif]
	var path := ""
	var ai_path := "%s%s_128.png" % [AI_DIR, motif]
	if ResourceLoader.exists(ai_path):
		path = ai_path
	else:
		var fallback_path := "%s%s_64.png" % [DIR, motif]
		if ResourceLoader.exists(fallback_path):
			path = fallback_path
	if path.is_empty():
		if not _warned.has(motif):
			_warned[motif] = true
			push_warning("[StickIcons] 图标缺失：%s（检查 assets/icons/ai/ 与 assets/icons/ 管线成品名）" % motif)
		return null
	var t: Texture2D = load(path)
	_cache[motif] = t
	return t


## 按语义 id 取图标（走 SEMANTIC 映射）；未登记返回 null
static func semantic(id: StringName) -> Texture2D:
	return tex(SEMANTIC.get(id, id))


## 分类前缀图标入口（技能/特质/属性/地标/组织界面）：有分类 AI 成品即取，缺失时回退给定母题
static func categorized(category_zh: String, name_zh: String, fallback_motif: StringName = &"") -> Texture2D:
	var key := StringName("%s_%s" % [category_zh, name_zh])
	var ai_path := "%s%s_128.png" % [AI_DIR, key]
	if ResourceLoader.exists(ai_path):
		return tex(key)
	return tex(fallback_motif) if not fallback_motif.is_empty() else null


static func goods(id: String) -> StringName:
	return GOODS.get(id, &"")
