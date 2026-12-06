class_name StickmanWeapon
extends RefCounted
## 火柴人武器挂载与视觉规格的唯一真相源。
##
## 武器场景里 GripPoint 记的是「手抓在贴图哪个点」。它必须先经 Sprite 的
## 缩放与旋转映射到武器根空间，再取负作为武器根相对手骨的偏移。
## 2D 实体、裸骨架审查台、HD-2D 镜像一律走本文件的 visual_spec /
## mount_to_bone，不允许再复制一份公式——历史上三份公式各自漂移，
## 同一把剑在不同视图会飘到肩旁。

const Skeleton := preload("res://modules/stick_rig/scripts/stickman_skeleton.gd")

const DEFAULT_WEAPON_PATH := "res://modules/stick_rig/scenes/components/weapon_sword.tscn"
## 与 weapon_equip._mount_one 的游戏内层级契约一致：盖住身体、仍受带层遮挡。
const WEAPON_Z_INDEX := 7


## 解析武器场景的视觉规格（不挂节点、不进场景树）。
## 返回空字典表示场景不符合武器组件契约。
## offset = 武器根相对手骨原点的位移；sprite_transform = HD-2D 折算用。
static func visual_spec(scene: PackedScene) -> Dictionary:
	if scene == null:
		return {}
	var probe: Node2D = scene.instantiate() as Node2D
	if probe == null:
		return {}
	var grip := probe.get_node_or_null("GripPoint") as Marker2D
	var spr := probe.get_node_or_null("Sprite") as Sprite2D
	var out: Dictionary = {}
	if grip != null and spr != null and spr.texture != null:
		# 分量乘 scale 后整体按 Sprite.rotation 旋转；与 Transform2D.xform 同式。
		var mapped: Vector2 = (grip.position * spr.scale).rotated(spr.rotation)
		out = {
			"offset": -mapped,
			"grip_mapped": mapped,
			"grip": grip.position,       ## 原始握点（合批 quad 定位用）
			"sprite_scale": spr.scale,   ## 原始实例缩放（合批 quad 用）
			"texture": spr.texture,
			"texture_path": spr.texture.resource_path,
			"texture_size": spr.texture.get_size(),
			"sprite_transform": spr.transform,
		}
	probe.free()
	return out


## 把武器挂到指定手骨，保证视觉握点落在骨原点。
## node_name / z_index 沿用游戏内 WeaponMount 口径，审查台因此与游戏同链。
static func mount_to_bone(scene: PackedScene, bone: Node2D,
		node_name: String = "Weapon") -> Node2D:
	if bone == null:
		return null
	var spec := visual_spec(scene)
	if spec.is_empty():
		return null
	var instance: Node2D = scene.instantiate() as Node2D
	instance.position = spec["offset"]
	instance.name = node_name
	bone.add_child(instance)
	instance.z_index = WEAPON_Z_INDEX
	instance.z_as_relative = true
	return instance


## 兼容旧 rig API：按骨 id 挂到主手/副手。
static func attach(scene: PackedScene, bone_id: int, bones: Dictionary) -> Node2D:
	if bone_id == Skeleton.WEAPON_ATTACH_R and scene == null:
		if ResourceLoader.exists(DEFAULT_WEAPON_PATH):
			scene = load(DEFAULT_WEAPON_PATH)
	if scene == null:
		return null
	var hand := bones.get(bone_id, null) as Node2D
	if hand == null:
		return null
	var slot_name := "weapon_r" if bone_id == Skeleton.WEAPON_ATTACH_R else "weapon_l"
	return mount_to_bone(scene, hand, slot_name)


static func detach(weapon: Node2D) -> void:
	if is_instance_valid(weapon):
		weapon.queue_free()
