extends Node
## 单元测试：角色渲染路径边界 + 描边宽度发布。
##
## 覆盖两类历史复发点：
##   1) HD-2D 装配不得修改进程级 STICK_BATCH_RIG，也不得再建隐藏 2D rig/画布；
##   2) 描边宽度换算仍走 StickOutlineProfile 单一口径，程序化桶即时发布当前缩放对应值。

signal test_done(code: int)

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const Outline: GDScript = preload("res://modules/stick_rig/api.gd").OUTLINE_PROFILE_SCRIPT
const ProcBuckets := preload("res://modules/hd2d/scripts/char_stage/proc_stick_buckets.gd")
const ProcHost := preload("res://modules/hd2d/scripts/char_stage/proc_stick_host.gd")
const RigAPI := preload("res://modules/stick_rig/api.gd")
const WeaponHelper: GDScript = RigAPI.WEAPON_SCRIPT

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("描边: 档边界抖动被滞回吸收", _test_eff_hysteresis)
	_runner.add_test("描边: 缩放换档由程序化桶统一发布", _test_bucket_eff_owner)
	_runner.add_test("渲染: HD-2D 不污染全局批渲染开关且无隐藏 rig", _test_no_global_env_mutation, true)
	_runner.add_test("武器: 全部组件握点落在手骨原点", _test_weapon_grip)
	await _runner.run_async()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _test_eff_hysteresis() -> void:
	var initial: float = float(Outline.quantize_eff(
			Outline.hd2d_rig_width(0.75), -1.0))
	_runner.assert_true(is_equal_approx(initial, 3.5), "默认观察档应落在 3.5 rig px")
	_runner.assert_true(is_equal_approx(
			Outline.quantize_eff(3.26, initial), initial), "边界上方抖动不换档")
	_runner.assert_true(is_equal_approx(
			Outline.quantize_eff(3.24, initial), initial), "边界下方抖动不换档")
	var next: float = float(Outline.quantize_eff(3.0, initial))
	_runner.assert_true(next < initial, "真正跨过滞回带后应换到更细档")


func _test_bucket_eff_owner() -> void:
	var b := _runner.track_node(ProcBuckets.new()) as Node
	add_child(b)
	var q0: float = float(b.get("outline_eff"))
	_runner.assert_true(is_equal_approx(q0, float(Outline.quantize_eff(
			Outline.hd2d_rig_width(0.75), -1.0))), "初值走 StickOutlineProfile 口径")
	# 解析 SDF 无需重烘：桶直接发布当前缩放对应世界宽（下限 2.2 rig px）
	b.call("update_outline_eff", 1.0)
	var raw_one: float = maxf(float(Outline.hd2d_rig_width(1.0)), 2.2)
	_runner.assert_true(is_equal_approx(float(b.get("outline_eff")), raw_one),
			"update_outline_eff 应即时发布 zoom=1 对应宽度")
	b.call("update_outline_eff", 8.0)
	_runner.assert_true(is_equal_approx(float(b.get("outline_eff")), 2.2),
			"特写放大时描边宽钳在 2.2 rig px 下限")
	b.call("update_outline_eff", 0.5)
	_runner.assert_true(float(b.get("outline_eff")) > raw_one,
			"拉远缩小时描边宽随屏宽下限增粗")
	var bs: float = float(b.get("bar_scale"))
	_runner.assert_true(bs >= 0.42 and bs <= 0.72, "血条显示缩放钳在 [0.42, 0.72]")


func _test_weapon_grip() -> void:
	var skeleton := _runner.track_node(Skeleton2D.new()) as Skeleton2D
	var built: Dictionary = RigAPI.SKELETON_SCRIPT.build_from_scratch(
			skeleton, 1.0, {}, false)
	var bone: Node2D = (built["bones"] as Dictionary).get(
			RigAPI.SKELETON_SCRIPT.WEAPON_ATTACH_R, null) as Node2D
	_runner.assert_not_null(bone, "应有主手骨")
	if bone == null:
		return
	var paths: Array = RigAPI.WEAPON_SCENE_PATHS.values()
	paths.append(RigAPI.WEAPON_SHIELD_PATH)
	for path in paths:
		var scene: PackedScene = load(path) as PackedScene
		var spec: Dictionary = WeaponHelper.visual_spec(scene)
		_runner.assert_true(not spec.is_empty(), "视觉规格应可解析: " + str(path))
		if spec.is_empty():
			continue
		var instance: Node2D = WeaponHelper.mount_to_bone(scene, bone, "Weapon")
		var grip := instance.get_node_or_null("GripPoint") as Marker2D
		var sprite := instance.get_node_or_null("Sprite") as Sprite2D
		if grip != null and sprite != null:
			var mapped: Vector2 = (grip.position * sprite.scale).rotated(sprite.rotation)
			_runner.assert_true((instance.position + mapped).length() < 0.001,
					"握点应落在手骨原点: " + str(path))
		instance.free()
	_runner.assert_true(true, "全武器组件规格检查完成")


func _test_no_global_env_mutation() -> void:
	var before := OS.get_environment("STICK_BATCH_RIG")
	var world := _runner.track_node(Node3D.new()) as Node3D
	var buckets := _runner.track_node(ProcBuckets.new()) as Node
	var host := _runner.track_node(ProcHost.new()) as Node3D
	add_child(world)
	add_child(buckets)
	add_child(host)
	host.call("build", world, buckets, "idle", 26.0)
	await get_tree().process_frame
	await get_tree().process_frame
	_runner.assert_equal(OS.get_environment("STICK_BATCH_RIG"), before,
			"HD-2D 装配前后全局环境变量必须一致")
	_runner.assert_true(host.get("_pose") != null, "程序化宿主应持有姿态引擎")
	_runner.assert_true(host.get("_buckets") == buckets, "程序化宿主应绑定全局桶")
	_runner.assert_null(host.get("_rig"), "程序化宿主不应建隐藏 2D rig")
	var canvas_layers := 0
	for c in host.get_children():
		if c is CanvasLayer:
			canvas_layers += 1
	_runner.assert_equal(canvas_layers, 0, "程序化宿主不应建隐藏画布")
