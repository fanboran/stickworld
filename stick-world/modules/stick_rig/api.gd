class_name StickRigAPI
extends RefCounted
## stick_rig 模块对外契约（L1 渲染基础设施——火柴人唯一视觉骨架）。
##
## 模块边界：骨骼 / 动画 / 描边 / 头顶血条 / crowd 批量渲染 / 武器挂接表现，全部归本模块。
## 实体侧（units）持有数据与状态机，渲染走本模块（AGENTS.md 核心指令 6：HD-2D billboard
## 骨架是火柴人唯一视觉骨架，角色随身视觉一律随骨架做）。
##
## 跨模块取脚本/场景一律走本文件常量；禁止 preload 本模块 scripts/ 内部文件
## （tools/audit_deps.py 越界 preload 棘轮按此口径计数）。tests/tools 等仓级脚本
## 不受模块审计约束，可直连内部路径。
##
## 鸭子契约（无类型依赖的运行时协作，节点名/属性名即契约）：
## - crowd_renderer：按名探查实体子树 HealthBar / WeaponMount / OutlineGroup/StickmanRig，
##   经 has_method / get 读状态（见 crowd_renderer.gd 文件头）；
## - health_bar_indicator：实体 health 组件的 damaged/healed/died 信号 + max_hp 属性，
##   骨架节点路径 RigHost/OutlineGroup/StickmanRig；
## - 骨架动画驱动：rig.play(名) / set_anim_speed / notify_pose_dirty 等（见 stickman_rig.gd）。

## 动画库脚本（StickmanAnims：动画名/变体池/WEAPON_ATTACK_ANIM 单一真相源）
const ANIMS_SCRIPT: GDScript = preload("res://modules/stick_rig/scripts/stickman_anims.gd")
## 头顶血条脚本（HealthBarIndicator：HP 显示 + crowd GPU 烘制参数）
const HEALTH_BAR_SCRIPT: GDScript = preload("res://modules/stick_rig/scripts/health_bar_indicator.gd")
## 描边脚本（StickmanOutline：CanvasGroup 双 pass 描边，HD-2D billboard 消费）
## crowd 批量渲染器脚本（远景单位合批；combat BattleInstance 与 units 装配消费）
const CROWD_RENDERER_SCRIPT: GDScript = preload("res://modules/stick_rig/scripts/crowd_renderer.gd")
## 骨架定义脚本（StickmanSkeleton：骨骼拓扑/部件参数/颜色与描边常量）
const SKELETON_SCRIPT: GDScript = preload("res://modules/stick_rig/scripts/stickman_skeleton.gd")
## 描边宽度口径（2D/HD-2D 共用的屏宽下限、世界宽锚与换档滞回）
const OUTLINE_PROFILE_SCRIPT: GDScript = preload("res://modules/stick_rig/scripts/stick_outline_profile.gd")
## 武器挂载/握点视觉规格（2D 实体、裸骨架、HD-2D 镜像共用）
const WEAPON_SCRIPT: GDScript = preload("res://modules/stick_rig/scripts/stickman_weapon.gd")
## 装备皮肤脚本（StickmanArmor：护甲/头盔分档程序化部件 + atlas 规格；units 喂 spec，
## hd2d 关节烘焙链申报格位——跨模块消费一律经本常量）
const ARMOR_SCRIPT: GDScript = preload("res://modules/stick_rig/scripts/stickman_armor.gd")
## crowd 预烘库（部件 4 桶表/骨骼拓扑——hd2d 直渲桶与 crowd 共用的部件数学）
const CROWD_BAKE_SCRIPT: GDScript = preload("res://modules/stick_rig/scripts/crowd_renderer_bake.gd")
## 批渲染骨架脚本（StickmanBatchRig：wobble 网格/静态网格与常量，直渲血条桶消费）
const CROWD_BATCH_RIG_SCRIPT: GDScript = preload("res://modules/stick_rig/scripts/stickman_batch_rig.gd")
## 骨架场景路径（StickmanRig 根；实体场景与 HD-2D billboard 共用的唯一骨架实例源）
const RIG_SCENE_PATH: String = "res://modules/stick_rig/scenes/stickman_test.tscn"
## 程序化姿态求值器（完整运动学内核编排根；character 的 V2 近景逐单位实例化）
const POSE_SOLVER_SCRIPT: GDScript = preload("res://modules/stick_rig/scripts/character/character_pose_solver.gd")


## 武器类型枚举（装备状态的数值口径；units WeaponMount 与 hd2d billboard 镜像共用——
## 真相源在此，WeaponMount 经 const 转发保持旧引用点不变）。
## 0~6 为既有段；战斗线新增武器按枚举序追加在 NONE 之后（7~11）——NONE=6 的
## 序列化值不得移位（已存档的装备记录按整数落库）。
## 新武器（斧/锤/戟/弩/投石索）各有专属组件场景与贴图，见 WEAPON_SCENE_PATHS。
enum WeaponType { SWORD, SPEAR, BOW, PICKAXE, STAFF, MERIC, NONE,
		AXE, HAMMER, HALBERD, CROSSBOW, SLING }

## 武器表现组件场景路径（既有五件贴图由 tools/baking/extract_weapons.gd 从解包图集裁剪；
## 战斗线新增五件由 tools/dev/weapon_sprites.py 用代码绘制——美术语言同源：
## 纯黑杆身 + 灰钢头件、无描边无渐变）。
## 消费方（weapon_mount 等）经本组常量取路径，不在自己文件里持有跨模块字面量。
const WEAPON_SWORD_PATH: String = "res://modules/stick_rig/scenes/components/weapon_sword.tscn"
const WEAPON_SPEAR_PATH: String = "res://modules/stick_rig/scenes/components/weapon_spear.tscn"
const WEAPON_BOW_PATH: String = "res://modules/stick_rig/scenes/components/weapon_bow.tscn"
const WEAPON_PICKAXE_PATH: String = "res://modules/stick_rig/scenes/components/weapon_pickaxe.tscn"
const WEAPON_MAGICSTAFF_PATH: String = "res://modules/stick_rig/scenes/components/weapon_magicstaff.tscn"
const WEAPON_MERICSTAFF_PATH: String = "res://modules/stick_rig/scenes/components/weapon_mericstaff.tscn"
const WEAPON_SHIELD_PATH: String = "res://modules/stick_rig/scenes/components/weapon_shield.tscn"
const WEAPON_AXE_PATH: String = "res://modules/stick_rig/scenes/components/weapon_axe.tscn"
const WEAPON_HAMMER_PATH: String = "res://modules/stick_rig/scenes/components/weapon_hammer.tscn"
const WEAPON_HALBERD_PATH: String = "res://modules/stick_rig/scenes/components/weapon_halberd.tscn"
const WEAPON_CROSSBOW_PATH: String = "res://modules/stick_rig/scenes/components/weapon_crossbow.tscn"
const WEAPON_SLING_PATH: String = "res://modules/stick_rig/scenes/components/weapon_sling.tscn"

## 武器类型 -> 武器表现组件场景路径
## 一件武器一套组件场景（贴图 / 握点 / 姿态各自独立）；新增五件的姿态追平各自的
## 占位动画源（斧/锤←镐、戟←矛、弩/投石索←弓：动画仍是占位，见
## stickman_anims_weapons.gd），场景头注写明姿态与握点的由来。
const WEAPON_SCENE_PATHS: Dictionary = {
	WeaponType.SWORD: WEAPON_SWORD_PATH,
	WeaponType.SPEAR: WEAPON_SPEAR_PATH,
	WeaponType.BOW: WEAPON_BOW_PATH,
	WeaponType.PICKAXE: WEAPON_PICKAXE_PATH,
	WeaponType.STAFF: WEAPON_MAGICSTAFF_PATH,
	WeaponType.MERIC: WEAPON_MERICSTAFF_PATH,
	WeaponType.AXE: WEAPON_AXE_PATH,
	WeaponType.HAMMER: WEAPON_HAMMER_PATH,
	WeaponType.HALBERD: WEAPON_HALBERD_PATH,
	WeaponType.CROSSBOW: WEAPON_CROSSBOW_PATH,
	WeaponType.SLING: WEAPON_SLING_PATH,
}

## 武器视觉规格（贴图 / 握点 / Sprite 变换）查表：供 V2 合批渲染器等
## 跨模块消费方按武器语义取，避免在自己文件里写跨模块贴图路径。
static func weapon_visual(kind: String) -> Dictionary:
	var path: String = ""
	match kind:
		"sword": path = WEAPON_SWORD_PATH
		"spear": path = WEAPON_SPEAR_PATH
		"pickaxe": path = WEAPON_PICKAXE_PATH
		"staff": path = WEAPON_MAGICSTAFF_PATH
		"bow": path = WEAPON_BOW_PATH
		"shield": path = WEAPON_SHIELD_PATH
		_: path = WEAPON_SWORD_PATH
	return WEAPON_SCRIPT.visual_spec(load(path) as PackedScene)


## 弹体贴图（箭 = 既有解包图集裁剪；弩矢 / 石弹由 tools/dev/weapon_sprites.py
## 程序绘制）。弹体场景在 units，贴图归本模块资产——units 侧经本组常量取，
## 不在自己文件里持有跨模块资源路径（audit_deps 越界 preload 口径）。
const PROJECTILE_ARROW_TEX: Texture2D = preload("res://modules/stick_rig/assets/textures/weapons/arrow.png")
const PROJECTILE_BOLT_TEX: Texture2D = preload("res://modules/stick_rig/assets/textures/weapons/crossbow_bolt.png")
const PROJECTILE_STONE_TEX: Texture2D = preload("res://modules/stick_rig/assets/textures/weapons/sling_stone.png")
