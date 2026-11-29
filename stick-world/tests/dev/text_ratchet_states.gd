extends RefCounted
## 界面文字量棘轮的界面态清单——每项 = 一个可达界面态 + 到达配方。
##
## 到达配方一律照搬现成出图工装（tests/dev/ 各 *_shot.gd）里那几行构造：同一批
## preload、同一夹具入口（EconomyAPI.setup/load_demo、UIAPI.open_codex 等）、同一落位
## 路径（UiRoot → ModalOverlay 槽）。不做点击链（不驱动鼠标），因为量的是「面上常驻
## 文字」，悬停态与瞬时反馈不属常驻口径。
##
## 每个 build 签名：func(driver: Node, parent: Node) -> bool
##   返回 false = 这个态到不了（缺工装 / 夹具断言过期），采集器记 SKIP、不写基线。
## `settle` = 建完后额外等待秒数（面板淡入 / 布局收敛），默认 0.4。

const UiRootScene := preload("res://modules/ui_global/scenes/ui_root.tscn")
const EconomyApi := preload("res://modules/economy/api.gd")
const SettlementPanel := preload("res://modules/economy/ui/settlement_panel.gd")
const SkillLedgerPanel := preload("res://modules/skill/ui/skill_ledger_panel.gd")
const InvScreenScript := preload("res://modules/inventory/ui/inventory_screen.gd")
const PlayerInventoryScript := preload("res://modules/inventory/scripts/player_inventory.gd")


## 背包窗口服务桩（InventoryScreen 只消费 service.inventory）
class FakeService extends Node:
	var inventory: RefCounted = null


## 态清单（顺序即输出 JSON 顺序；基线按 id 比对）
static func registry() -> Array:
	return [
		{"id": "main_menu", "settle": 0.5, "build": main_menu,
			"note": "主菜单整屏（标题 + 6 菜单词 + 版本角标）"},
		{"id": "settle_org_start", "settle": 1.9, "build": settle_org_start, "skip": ["GlobalHUD"],
			"note": "聚落面板·组织页开局态（EconomyAPI.setup 空聚落）"},
		{"id": "inventory_overview", "settle": 0.5, "build": inventory_overview,
			"note": "背包·角色屏总览态（纸娃娃 + 列表 + 右栏空态）"},
		{"id": "codex_goods", "settle": 0.5, "build": codex_goods, "skip": ["GlobalHUD"],
			"note": "图鉴·物品页（UIAPI.open_codex + _set_section(goods)）"},
		{"id": "skill_ledger", "settle": 0.5, "build": skill_ledger, "skip": ["GlobalHUD"],
			"note": "技能台账（真实面板 + 聚落人口 provider）"},
	]


# ─────────────────────────── 通用构造 ───────────────────────────

static func _ui_root(parent: Node) -> CanvasLayer:
	var ui: CanvasLayer = UiRootScene.instantiate()
	parent.add_child(ui)
	return ui


static func _modal(ui: CanvasLayer) -> Control:
	return ui.get_node_or_null("ModalOverlay") as Control


# ─────────────────────────── 各态到达 ───────────────────────────

static func main_menu(_driver: Node, parent: Node) -> bool:
	var scene := load("res://modules/ui_global/scenes/menus/main_menu.tscn") as PackedScene
	if scene == null:
		return false
	parent.add_child(scene.instantiate())
	await driver_wait(0.2)
	return true


static func settle_org_start(_driver: Node, parent: Node) -> bool:
	var ui := _ui_root(parent)
	var api: Node = EconomyApi.new()
	api.name = "EconomyAPI"
	parent.add_child(api)
	api.setup(20261124)
	var fake := Node.new()
	fake.name = "FakeGameRoot"
	fake.set_meta("api", api)
	parent.add_child(fake)
	var panel: Control = UIKit.full_rect(SettlementPanel, "SettlementPanel")
	ui.add_to_slot("ModalOverlay", panel)
	panel.setup(fake)
	panel.open()
	panel.set_tab("org")
	await driver_wait(0.2)
	return true


static func inventory_overview(_driver: Node, parent: Node) -> bool:
	var svc := FakeService.new()
	parent.add_child(svc)
	svc.inventory = PlayerInventoryScript.new()
	_seed_inventory(svc.inventory)
	var screen: Control = InvScreenScript.new()
	parent.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.setup(null, svc)
	screen.open()
	await driver_wait(0.2)
	return true


static func codex_goods(_driver: Node, parent: Node) -> bool:
	var ui := _ui_root(parent)
	await driver_wait(0.2)
	var modal := _modal(ui)
	if modal == null:
		return false
	UIAPI.open_codex(modal)
	await driver_wait(0.2)
	var panel := ui.find_child("CodexPanel", true, false)
	if panel == null:
		return false
	panel.call("_set_section", "goods")
	await driver_wait(0.1)
	return true


static func skill_ledger(_driver: Node, parent: Node) -> bool:
	var ui := _ui_root(parent)
	var api: Node = EconomyApi.new()
	api.name = "EconomyAPI"
	parent.add_child(api)
	api.load_demo()
	await driver_wait(0.1)
	var modal := _modal(ui)
	if modal == null:
		return false
	var panel: Control = UIKit.full_rect(SkillLedgerPanel, "SkillLedgerPanel")
	panel.setup(Callable(api, "get_people"))
	UIAPI.present_empire_screen(modal, panel)
	await driver_wait(0.2)
	return true


## 等两帧（构造里插 await 用；采集器的 settle 会再等更长）
static func driver_wait(_sec: float) -> void:
	await Engine.get_main_loop().process_frame


# ─────────────────────────── 夹具（照 equip_items_shot.gd）───────────────────────────

static func _seed_inventory(inv) -> void:
	for pair: Array in [
		[&"wpn_sword_001", 3], [&"wpn_sword_001", 1], [&"wpn_spear_001", 2],
		[&"wpn_bow_001", 1], [&"wpn_pickaxe_001", 1], [&"wpn_staff_001", 1],
		[&"wpn_axe_001", 1], [&"wpn_hammer_001", 1], [&"wpn_halberd_001", 1],
		[&"wpn_crossbow_001", 1], [&"wpn_sling_001", 1],
		[&"shd_wood_001", 2], [&"shd_wood_001", 1],
		[&"arm_head_leather", 2], [&"arm_chest_mail", 3], [&"arm_legs_cloth", 1],
		[&"arm_shoulder_leather", 1], [&"arm_hands_mail", 1], [&"arm_feet_leather", 1],
		[&"arm_back_leather", 1],
		[&"arm_head_mail", 1], [&"arm_chest_leather", 1], [&"arm_chest_plate", 1],
		[&"arm_legs_mail", 1], [&"arm_head_cloth_hood", 1], [&"arm_shoulder_cloth_cape", 1],
		[&"arm_back_leather_quiver", 1],
	]:
		inv.add_item(pair[0], 1, pair[1])
	for pair: Array in [
		[&"ammo_arrow_001", 50], [&"con_bandage", 5], [&"mat_stone", 32], [&"mat_iron", 8],
		[&"con_coin", 86],
	]:
		inv.add_item(pair[0], pair[1])
	for pair: Array in [
		[&"wpn_sword_001", 3], [&"shd_wood_001", 2], [&"arm_head_leather", 2],
		[&"arm_chest_mail", 3], [&"arm_legs_cloth", 1], [&"arm_shoulder_leather", 1],
		[&"arm_hands_mail", 1], [&"arm_feet_leather", 1], [&"arm_back_leather", 1],
	]:
		inv.equip_from_backpack(pair[0], pair[1])
	var hotbar: Array[StringName] = [
		&"wpn_sword_001", &"wpn_spear_001", &"wpn_bow_001",
		&"wpn_pickaxe_001", &"wpn_staff_001", &"con_bandage",
		&"wpn_axe_001", &"wpn_hammer_001", &"wpn_halberd_001", &"wpn_crossbow_001",
	]
	for i in hotbar.size():
		inv.hotbar_assign(i, hotbar[i])
