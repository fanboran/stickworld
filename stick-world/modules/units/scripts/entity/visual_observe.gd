extends RefCounted
## visual_observe.gd —— VisualController 的「billboard 镜像观测口」子域（性能批拆出：
## 行数棘轮 + 职责内聚：无 rig 链的镜像消费者全部经此出口取状态）。
##
## 是什么：HD-2D billboard 图上 rig==null，动画完成信号/受击播报/站姿/瞄准这些
## 「经 rig 生效」的语义全部断链——本域按帧把它们的可观测快照递给镜像层
##（hd2d_map_base 同步链 / char_rig_3d 宿主）。
##
## 性能约定（勿回退）：三个出口都返回**内部复用容器**（字典/整型缓存）——
## 逐帧每实体调用一次，原实现每次新建 5 键字典 + 逐帧查兵种档案是同步链的
## 主要分配源。调用方只能立即读，禁持有引用跨帧比较。
##
## 生命周期：VisualController 持有一份（RefCounted 随 controller 释放）；`c` 为
## controller 回引（弱类型，读其镜像状态字段）。
## 显式 preload（module 内惯例：headless 下 class_name 全局注册不可靠）
const Anims := preload("res://modules/stick_rig/api.gd").ANIMS_SCRIPT
const ScriptBehaviorProfiles := preload("res://modules/units/scripts/ai/behavior_profiles.gd")

## 镜像状态快照（复用字典）
var _state := {
	"anim": "", "seq": 0, "speed": 1.0, "swap": "", "aim_pitch": 0.0,
}
## 盾姿态快照（按 (举盾, 持瞄, 武器) 组合缓存——三态翻转才重算）
var _stance := {"walk": "", "idle": ""}
var _stance_key := -1
## 武器类型短缓存（换装经 invalidate() 立即失效；60 拍兜底重验节点）
var _wt := -1
var _wt_recheck := 0


## 动画镜像状态：anim=当前应显示动画（单次变体优先）、seq=事件序号（同名重播识别）、
## speed=循环速率、swap=变体资源名、aim_pitch=拉弓俯仰（rig 域弧度，负=仰头）
func mirror_state(c) -> Dictionary:
	var e = c._entity
	var anim: String = e._current_anim if e != null else ""
	var swap := ""
	if not c._mirror_override.is_empty():
		anim = c._mirror_override
		swap = c._mirror_swap
	_state["anim"] = anim
	_state["seq"] = c._mirror_seq
	_state["speed"] = c._anim_speed_cached
	_state["swap"] = swap
	_state["aim_pitch"] = e.get_aim_pitch() \
			if e != null and e.has_method("get_aim_pitch") else 0.0
	return _state


## 盾姿态（walk/idle 变体名）：举盾 = 兵种档案 block_*，持瞄 = 拉满保持变体
func stance(c) -> Dictionary:
	var wt: int = weapon_type(c)
	var key: int = (1 if c._blocking else 0) | (2 if c._bow_aim_active else 0) | (wt << 2)
	if key == _stance_key:
		return _stance
	_stance_key = key
	if c._blocking:
		var prof: Dictionary = ScriptBehaviorProfiles.get_profile(wt)
		_stance["walk"] = str(prof.get("block_walk_anim", ""))
		_stance["idle"] = str(prof.get("block_idle_anim", ""))
	elif c._bow_aim_active:
		_stance["walk"] = Anims.walk_hold_for_weapon(wt)
		_stance["idle"] = ""
	else:
		_stance["walk"] = ""
		_stance["idle"] = ""
	return _stance


## 出生武器类型（缓存；换装经 invalidate 立即失效，60 拍兜底重验）
func weapon_type(c) -> int:
	_wt_recheck += 1
	if _wt >= 0 and _wt_recheck < 60:
		return _wt
	_wt_recheck = 0
	var wm: Node = c._entity.get_node_or_null("WeaponMount") if c._entity != null else null
	_wt = int(wm.weapon_type) if wm != null and "weapon_type" in wm else 0
	return _wt


## 换装/换盾：武器类型与盾姿态缓存立即失效（WeaponMount → 实体 refresh_stance）
func invalidate() -> void:
	_wt = -1
	_stance_key = -1
