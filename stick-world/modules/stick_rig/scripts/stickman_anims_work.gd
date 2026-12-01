class_name StickmanAnimsWork
extends RefCounted
## 工作动作子域：常量、入库、状态节点与过渡。
## 动作 .tres 由 tools/animation/generate_work_actions.gd 生成；设施按语义
## 标签选择动作名，不为每个建筑手 K 动画。

const ANIM_DIR := "res://modules/stick_rig/animations/"
const ANIM_WORK_HAMMER := "work_hammer"
const ANIM_WORK_SHAKE := "work_shake"
const ANIM_WORK_STIR := "work_stir"
const WORK_ANIMS: Array[String] = [ANIM_WORK_HAMMER, ANIM_WORK_SHAKE, ANIM_WORK_STIR]


static func load_animations(library: AnimationLibrary) -> void:
	for name in WORK_ANIMS:
		var path := ANIM_DIR + name + ".tres"
		if ResourceLoader.exists(path):
			var anim := load(path) as Animation
			if anim != null:
				library.add_animation(name, anim)
				continue
		push_warning("StickmanAnims: 工作动作资源不存在 %s" % path)


static func register_states(sm: AnimationNodeStateMachine) -> void:
	for name in WORK_ANIMS:
		var node := AnimationNodeAnimation.new()
		node.animation = name
		sm.add_node(name, node)


static func install_transitions(sm: AnimationNodeStateMachine,
		idle: String, walk: String, run: String,
		dead: String, dead_headshot: String) -> void:
	for name in WORK_ANIMS:
		for base in [idle, walk, run]:
			sm.add_transition(base, name, _smt(0.08, false))
			sm.add_transition(name, base, _smt(0.08, false))
		sm.add_transition(name, dead, _smt(0.15, false))
		sm.add_transition(name, dead_headshot, _smt(0.15, false))


static func _smt(xfade: float, sync: bool = true) -> AnimationNodeStateMachineTransition:
	var t := AnimationNodeStateMachineTransition.new()
	t.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_ENABLED
	t.switch_mode = AnimationNodeStateMachineTransition.SWITCH_MODE_SYNC if sync \
			else AnimationNodeStateMachineTransition.SWITCH_MODE_IMMEDIATE
	t.reset = not sync
	t.xfade_time = xfade
	return t
