extends Node
## 单元测试：角色渲染路径边界 + 描边宽度换档。
##
## 覆盖两类历史复发点：
##   1) HD-2D 装配不得修改进程级 STICK_BATCH_RIG，否则同进程 2D rig 的
##      渲染路径取决于创建顺序；
##   2) 档边界附近的相机浮点抖动不得让描边宽反复换档、触发图集重烘。

signal test_done(code: int)

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const Outline: GDScript = preload("res://modules/stick_rig/api.gd").OUTLINE_PROFILE_SCRIPT
const Buckets := preload("res://modules/hd2d/scripts/char_direct_buckets.gd")
const CharRig3D := preload("res://modules/hd2d/scripts/char_rig_3d.gd")
const RigAPI := preload("res://modules/stick_rig/api.gd")
const WeaponHelper: GDScript = RigAPI.WEAPON_SCRIPT

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("描边: 档边界抖动被滞回吸收", _test_eff_hysteresis)
	_runner.add_test("描边: 缩放换档由桶统一发布", _test_bucket_eff_owner)
	_runner.add_test("渲染: HD-2D 不污染全局批渲染开关", _test_no_global_env_mutation, true)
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
	var b := _runner.track_node(Buckets.new()) as Node
	add_child(b)
	var q0: float = float(b.get("outline_eff"))
	# 3.24/3.26 rig px 正好夹在 3.5→3.0 的档边界两侧；换算回 zoom 后连续喂入。
	for raw in [3.24, 3.26, 3.24, 3.26]:
		b.call("update_outline_eff", 1.0 / (Outline.RIG_SCREEN * float(raw)))
	_runner.assert_true(is_equal_approx(float(b.get("outline_eff")), q0),
			"档边界附近的 zoom 抖动不得改变发布值")
	b.call("update_outline_eff", 2.0)
	_runner.assert_true(float(b.get("outline_eff")) < q0,
			"显著放大后应换到更细档")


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
	var buckets := _runner.track_node(Node.new()) as Node
	var parent := _runner.track_node(Node2D.new()) as Node2D
	var host := _runner.track_node(CharRig3D.new()) as Node3D
	for n in [world, buckets, parent, host]:
		add_child(n)
	host.call("build", world, buckets, parent, "idle", 26.0)
	await get_tree().process_frame
	await get_tree().process_frame
	_runner.assert_equal(OS.get_environment("STICK_BATCH_RIG"), before,
			"HD-2D 装配前后全局环境变量必须一致")
	var rig := host.get("_rig") as Node
	_runner.assert_not_null(rig, "应当持有隐藏 rig")
	if rig != null:
		_runner.assert_true(bool(rig.get("force_vector_limbs")),
				"HD-2D 宿主应逐实例强制矢量肢体")
		_runner.assert_null(rig.get("_batch"), "强制矢量肢体时不应建批渲染层")
		_runner.assert_true((rig.get("_sprites") as Dictionary).size() > 0,
				"矢量部件节点应真实建成")
