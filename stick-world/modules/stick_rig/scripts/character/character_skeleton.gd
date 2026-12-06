class_name CharacterSkeleton
extends RefCounted
## 角色运动学的骨架单一真相源：关节表、段长、rest 姿态与派生可达域。
##
## 三处消费同一份常量，不许另抄：
##   · 离线烘焙 tools/animation/bake_character_pose_table.gd（姿态表的 joints / ground_y）
##   · 运行时姿态求解 stick_rig/scripts/character/*（IK 段长、落足预测的腿长）
##   · 批渲染 modules/character（按关节索引连线）
##
## 旧 Skeleton2D 骨架（stickman_skeleton.SKELETON_DATA）只贡献段长：本表是
## 「躯干竖直、头在髋正上方」的规范化 rest，不继承旧 rest 的 x 偏移（那个偏移
## 会让角色像图标整体旋转约 16°）。两表段长是否一致由单测锁定。
##
## 局部系约定（姿态规范形）：原点 = 髋的站立 rest 位置，x = 面朝方向，y 向下，
## 平地在 y = STAND_HIP_HEIGHT。

## 关节顺序 = 姿态表通道顺序；渲染器按同一索引连线。
const JOINT_NAMES: Array[String] = [
	"hip", "spine_root", "lower_torso", "chest_mid", "upper_torso",
	"neck", "head",
	"upper_arm_outer", "forearm_outer", "hand_outer", "shield_hand",
	"upper_arm_inner", "forearm_inner", "hand_inner", "weapon_hand",
	"thigh_outer", "shin_outer", "foot_outer", "toe_outer",
	"thigh_inner", "shin_inner", "foot_inner", "toe_inner",
]
const JOINT_COUNT := 23
const CHANNELS := 46

const HIP := 0
const SPINE_ROOT := 1
const LOWER_TORSO := 2
const CHEST_MID := 3
const UPPER_TORSO := 4
const NECK := 5
const HEAD := 6
const UPPER_ARM_OUTER := 7
const FOREARM_OUTER := 8
const HAND_OUTER := 9
const SHIELD_HAND := 10
const UPPER_ARM_INNER := 11
const FOREARM_INNER := 12
const HAND_INNER := 13
const WEAPON_HAND := 14
const THIGH_OUTER := 15
const SHIN_OUTER := 16
const FOOT_OUTER := 17
const TOE_OUTER := 18
const THIGH_INNER := 19
const SHIN_INNER := 20
const FOOT_INNER := 21
const TOE_INNER := 22

## 段长（rig px）。腿 = 旧 SKELETON_DATA 骨 16→3 与 3→4 的长度，臂 = 18→1 与 1→2。
const THIGH_LEN := 66.0
const SHIN_LEN := 69.0
const FOOT_LEN := 11.0
const ARM_UPPER_LEN := 64.0
const ARM_LOWER_LEN := 49.0
const HEAD_RADIUS := 19.0
## 站立时髋离地的高度：比腿长略短，站立姿态自带一点屈膝。
const STAND_HIP_HEIGHT := 131.0
const LEG_REACH := THIGH_LEN + SHIN_LEN
const ARM_REACH := ARM_UPPER_LEN + ARM_LOWER_LEN

## 躯干各关节相对髋的 rest 偏移（竖直）：spine_root→lower_torso 30.9，
## →chest_mid 15.25，→upper_torso 15.25，→neck 29.2；head 骨在颈根下方 11.9，
## 头圆心再高出 HEAD_RADIUS（颈根公转，低头仰头可见）。
const TORSO_REST := {
	"spine_root": Vector2(0.0, 0.0),
	"lower_torso": Vector2(0.0, -30.9),
	"chest_mid": Vector2(0.0, -46.15),
	"upper_torso": Vector2(0.0, -61.4),
	"neck": Vector2(0.0, -90.6),
	"head": Vector2(0.0, -78.7),
}
## 肩 = 颈根（侧视里两肩重合，内外臂共用同一起点）。
const SHOULDER_OFFSET := Vector2(0.0, -90.6)
## 手的 rest 目标（相对髋）：肘微弯、手垂在体侧，持械手略靠前。
const HAND_REST_OUTER := Vector2(-10.0, 6.0)
const HAND_REST_INNER := Vector2(18.0, 4.0)
## 站立时两脚前后错开（相对髋，面朝系）：外脚在前。
const STANCE_OFFSET := 14.0

## 旧 rig 骨名 → [骨名, 新姿态父关节, 新姿态子关节, 旧子骨 id, 旧祖先骨名…]。
## 骨的世界角 = angle(子−父)；局部角 = 世界角 − angle(旧 SKELETON_DATA[子骨]
## 的偏移) − Σ祖先骨的局部角（Bone2D.rotation 相对父骨）。
## head 骨是圆：它不转自己的段，只保证头圆心竖直（见 CharacterPoseBuffer）。
const LEGACY_BONES: Array = [
	["thigh_outer", HIP, SHIN_OUTER, 3, []],
	["shin_outer", SHIN_OUTER, FOOT_OUTER, 4, ["thigh_outer"]],
	["foot_outer", FOOT_OUTER, TOE_OUTER, 5, ["thigh_outer", "shin_outer"]],
	["thigh_inner", HIP, SHIN_INNER, 11, []],
	["shin_inner", SHIN_INNER, FOOT_INNER, 12, ["thigh_inner"]],
	["foot_inner", FOOT_INNER, TOE_INNER, 13, ["thigh_inner", "shin_inner"]],
	["lower_torso", LOWER_TORSO, CHEST_MID, 22, []],
	["chest_mid", CHEST_MID, UPPER_TORSO, 7, ["lower_torso"]],
	["upper_torso", UPPER_TORSO, NECK, 9, ["lower_torso", "chest_mid"]],
	["neck", NECK, HEAD, 10, ["lower_torso", "chest_mid", "upper_torso"]],
	["upper_arm_outer", UPPER_ARM_OUTER, FOREARM_OUTER, 1,
			["lower_torso", "chest_mid", "upper_torso"]],
	["forearm_outer", FOREARM_OUTER, HAND_OUTER, 2,
			["lower_torso", "chest_mid", "upper_torso", "upper_arm_outer"]],
	["upper_arm_inner", UPPER_ARM_INNER, FOREARM_INNER, 14,
			["lower_torso", "chest_mid", "upper_torso"]],
	["forearm_inner", FOREARM_INNER, HAND_INNER, 15,
			["lower_torso", "chest_mid", "upper_torso", "upper_arm_inner"]],
]


static func index_of(joint_name: String) -> int:
	return JOINT_NAMES.find(joint_name)


## 髋离踝竖直距离为 dy 时，腿允许的最大水平偏移（可达域的水平半宽）。
static func horizontal_reach(dy: float) -> float:
	return sqrt(maxf(LEG_REACH * LEG_REACH - dy * dy, 0.0))


## 站立高度下不弯腿就能迈开的水平距离，超出即须降髋或抬腿换步。
static func stand_reach() -> float:
	return horizontal_reach(STAND_HIP_HEIGHT)
