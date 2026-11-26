class_name EquipPortrait
extends Node2D
## 立绘宿主（背包·角色屏左栏）：把游戏内同一副火柴人骨架（stick_rig 场景）钉成
## 一张完整的正面站姿立绘。落点与缩放声明在 inventory_screen.tscn 的本节点上，九个
## 装备格按这副骨架摆好后的部位高度贴身落位。
##
## 姿势 = 正面站姿定格，不播动画：游戏内骨架是侧视骨架（rest 是迈步姿势，骨架场景
## 自带的待机动画抬臂举盾），立绘把脊柱立直、四肢对称垂下，摆成一张正面像——
## 躯干两列装备格才好「贴着部位」左右排开。手持的武器与盾不挂到立绘上（盾面直径
## 约 128 骨架像素，比躯干宽四倍，会盖住整段躯干），由贴着手的「主手 / 副手」格显示；
## 身上的护甲外观照常（apply_equip_skin，穿什么长什么样，与战场上同一份皮肤 spec）。
## 批渲染骨架把描边桶画在 z=-1，在 UI 画布里会被 z=0 的面板底压住（世界场景的
## 背景层是负 z，所以那里看得见）——骨架整体抬一档 z：描边与面板同层、按树序画在
## 面板之后，填充层在上。本节点只读 PlayerInventory（宿主在装备信号后调 refresh）。

## 立绘骨架相对本节点的画布 z（理由见类头）
const RIG_Z: int = 1
## 正面站姿的四肢张角（自竖直方向向外，弧度）：腿略分开站得稳，臂自然垂在身侧
const FRONT_LEG_SPLAY: float = 0.12
const FRONT_ARM_SPLAY: float = 0.17

var _rig: Node2D = null


func _ready() -> void:
	var scene: PackedScene = load(StickRigAPI.RIG_SCENE_PATH)
	if scene == null:
		return
	var root: Node2D = scene.instantiate()
	# 场景根挂的是演示控制器（WASD / 按键切动画），立绘只要骨架本身
	root.set_script(null)
	root.name = "Rig"
	root.z_index = RIG_Z
	add_child(root)
	_rig = root.get_node_or_null("OutlineGroup/StickmanRig") as Node2D
	if has_rig():
		_pose_front()


## 骨架就绪（工装 / 测试判定用）
func has_rig() -> bool:
	return _rig != null and is_instance_valid(_rig)


## 开关：背包屏关着时停掉骨架的逐帧处理（一张定格立绘没必要空转）
func set_active(on: bool) -> void:
	if has_rig():
		_rig.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED


## 把背包里的装备穿到立绘上
func refresh(inv: PlayerInventory) -> void:
	if has_rig() and inv != null:
		_rig.apply_equip_skin(inv.equip_visual())


## 停掉动画树与程序化叠加层，骨骼先回到 rest，再摆成正面站姿定格。
## IK 栈直接停用——stick_rig 靠关骨架内部处理让栈不跑（栈本身 enabled），而骨架场景
## 一变成可见（开屏、被上层模态盖住再揭开）引擎会把内部处理重新打开，栈就把四肢拽向
## IK 目标。立绘不需要 IK，从栈上断根。
func _pose_front() -> void:
	_rig.set_anim_update_hz(0.0, false)
	var stack: SkeletonModificationStack2D = _rig.get_modification_stack()
	if stack != null:
		stack.enabled = false
	for id in _rig.get_bone_ids():
		var bone: Bone2D = _rig.get_bone_by_id(id)
		bone.transform = bone.rest
	var by_name: Dictionary = {}
	for id in _rig.get_bone_ids():
		var bone: Bone2D = _rig.get_bone_by_id(id)
		by_name[bone.name] = bone
	# 躯干立直：脊柱各节竖直向上（rest 里上身前倾，正面像上要立起来）
	for pair: Array in [["hip", "lower_torso"], ["lower_torso", "chest_mid"],
			["chest_mid", "upper_torso"], ["upper_torso", "neck"]]:
		_aim(by_name[pair[0]] as Bone2D, by_name[pair[1]] as Bone2D, -PI / 2.0)
	# 四肢对称：外侧一列（前手前脚）偏向身前，内侧一列偏向身后
	var chains: Array = [
		["thigh_outer", "shin_outer", "foot_outer", "toe_outer", FRONT_LEG_SPLAY],
		["thigh_inner", "shin_inner", "foot_inner", "toe_inner", -FRONT_LEG_SPLAY],
		["upper_arm_outer", "forearm_outer", "hand_outer", FRONT_ARM_SPLAY],
		["upper_arm_inner", "forearm_inner", "hand_inner", -FRONT_ARM_SPLAY],
	]
	for chain: Array in chains:
		var bones: Array = []
		for bone_name in chain.slice(0, chain.size() - 1):
			bones.append(by_name[bone_name])
		var splay: float = chain[chain.size() - 1]
		var is_leg: bool = String((bones[0] as Node).name).begins_with("thigh")
		for i in bones.size() - 1:
			var target: float = PI / 2.0 - splay
			if is_leg and i >= 2:
				# 脚尖朝外：前脚指向前方、后脚指向身后，正面像上两脚成小八字
				target = 0.0 if splay > 0.0 else PI
			_aim(bones[i] as Node2D, bones[i + 1] as Node2D, target)
	_rig.notify_pose_dirty()


## 把一根骨头转到「它 → 下一节」这条线指向全局角 target（弧度；y 向下，PI/2 = 竖直向下）。
## 这副骨架的 rest 里子骨相对父骨是斜着偏的，只改骨头自身的转角对不上，得按这条线的
## 方向去转。父骨先转、子骨后转（转父骨会带着整条链走）。
func _aim(bone: Node2D, child: Node2D, target: float) -> void:
	var d: Vector2 = child.global_position - bone.global_position
	if d.length() < 0.001:
		return
	bone.global_rotation += wrapf(target - d.angle(), -PI, PI)
