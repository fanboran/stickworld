extends Node
## dev 工装：物品品质三档出图（背包品质分条 + 装备槽品质名 + 容器/仓库品质行）。
## 运行（带窗，1920×1080）：
##   godot --path stick-world --resolution 1920x1080 --audio-driver Dummy \
##         --position -3200,-2000 res://tests/dev/item_quality_shot.tscn
## 产物：temp/item_quality_inventory.png / temp/item_quality_container.png

const InvScreenScript := preload("res://modules/inventory/ui/inventory_screen.gd")
const ContainerScreenScript := preload("res://modules/inventory/ui/container_screen.gd")
const PlayerInventoryScript := preload("res://modules/inventory/scripts/player_inventory.gd")
const ItemContainerScript := preload("res://modules/items/core/item_container.gd")

const OUT_DIR := "res://../temp"
const SHOT_INVENTORY := OUT_DIR + "/item_quality_inventory.png"
const SHOT_CONTAINER := OUT_DIR + "/item_quality_container.png"

## 背包窗口服务桩（InventoryScreen 只消费 service.inventory）
class FakeService extends Node:
	var inventory: RefCounted = null


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	# 按基准画布 1920×1080 出图（不放大内容缩放：一放大逻辑画布就缩到 1280×720，
	# 场景化的大面板装不下，出图被裁）。界面字号本身够读；要更清的大图后期放大。
	get_window().size = Vector2i(1920, 1080)
	var svc := FakeService.new()
	svc.inventory = PlayerInventoryScript.new()
	add_child(svc)
	_seed_inventory(svc.inventory)
	var inv_screen := _shot_inventory(svc)
	await _wait_frames(6)
	_save(SHOT_INVENTORY)
	inv_screen.visible = false
	var container_screen := _shot_container(svc)
	await _wait_frames(6)
	_save(SHOT_CONTAINER)
	container_screen.visible = false
	get_tree().quit(0)


func _save(path: String) -> void:
	var img: Image = get_viewport().get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(path))
	print("SHOT-SAVED ", ProjectSettings.globalize_path(path), " ", img.get_size(),
			" window=", get_window().size)


## 背包/装备夹具：同 def 多品质分条 + 五槽品质色
func _seed_inventory(inv) -> void:
	# 武器：普通/精良/上乘三把铁剑（装备上乘，背包留普通+精良两条）
	for q in [1, 2, 3]:
		inv.add_item(&"wpn_sword_001", 1, q)
	inv.add_item(&"wpn_spear_001", 1, 2)
	# 盾：普通 + 精良（装精良）
	inv.add_item(&"shd_wood_001", 1, 1)
	inv.add_item(&"shd_wood_001", 1, 2)
	# 护甲：头/胸/腿三档品质混搭（背包再留一条同 def 普通行）
	inv.add_item(&"arm_head_leather", 1, 1)
	inv.add_item(&"arm_head_leather", 1, 2)
	inv.add_item(&"arm_chest_mail", 1, 3)
	inv.add_item(&"arm_legs_cloth", 1, 1)
	inv.add_item(&"ammo_arrow_001", 37)
	inv.add_item(&"con_bandage", 5)
	inv.add_item(&"mat_stone", 32)
	# 装备：上乘铁剑 / 精良木盾 / 精良皮盔 / 上乘锁子甲 / 普通布腿带
	inv.equip_from_backpack(&"wpn_sword_001", 3)
	inv.equip_from_backpack(&"shd_wood_001", 2)
	inv.equip_from_backpack(&"arm_head_leather", 2)
	inv.equip_from_backpack(&"arm_chest_mail", 3)
	inv.equip_from_backpack(&"arm_legs_cloth", 1)


func _shot_inventory(svc) -> Control:
	var screen: Control = InvScreenScript.new()
	add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.setup(null, svc)
	screen.open()
	screen.call("refresh")
	print("INVENTORY-SCREEN-READY")
	return screen


func _shot_container(svc) -> Control:
	var external := ItemContainerScript.new()
	external.add(&"wpn_sword_001", 1, 1)
	external.add(&"wpn_sword_001", 1, 2)
	external.add(&"wpn_sword_001", 1, 3)
	external.add(&"shd_wood_001", 1, 3)
	external.add(&"arm_chest_mail", 1, 2)
	external.add(&"mat_stone", 20)
	external.add(&"con_bandage", 4)
	var screen: Control = ContainerScreenScript.new()
	add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.setup(null, svc)
	screen.open_with(external, "村口仓库")
	print("CONTAINER-SCREEN-READY")
	return screen


func _wait_frames(n: int) -> void:
	for i in n:
		await RenderingServer.frame_post_draw
