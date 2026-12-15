extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：武器外观契约（五类新武器 AXE/HAMMER/HALBERD/CROSSBOW/SLING 的专属
## 组件场景与弹体外观）。
##
## 覆盖：
## ① 武器类型 7~11 各指向互不相同的组件场景，且都不与 0~6 的既有武器共用场景
##    （防退回占位复用：斧/锤→镐、戟→矛、弩/投石索→弓）；
## ② 每个组件场景实例化后有带贴图的 `Sprite` 与 `GripPoint`——这两个节点名是
##    HD-2D 程序化路径（proc_stick_extras.gd::_load_weapon_spec）与 2D 骨架路径
##    （weapon_equip.gd::_mount_one）共同的硬契约，改名两路都读不到；
## ③ 五张新贴图两两不同、且不与既有武器贴图重名；尺寸落在各自占位的量级里
##    （长柄约 300~380 高、短柄约 180~200 高；原尺寸剪影可读优先）；
## ④ 弹体外观按武器身份（弩=短矢 / 投石索=石弹 / 其余=箭），箭矢场景不拆。
##
## 贴图由 tools/dev/weapon_sprites.py 用代码绘制（禁 AI 生图），本套件锁的是
## 「五类武器不再共用占位场景 / 弹体不再一律是箭」这条行为契约。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
## 武器类型/场景路径真相源（跨模块契约经 api.gd，不直连内部文件）
const RigApi := preload("res://modules/stick_rig/api.gd")
## 弹体脚本（弹体外观种类与三张贴图的真相源）
const ScriptArrowProjectile := preload("res://modules/units/scripts/weapons/arrow_projectile.gd")
## 箭矢场景（三套弹体外观共用的场景）
const ARROW_SCENE: PackedScene = preload("res://modules/units/scenes/components/arrow.tscn")

## 新武器类型（枚举序 7~11；NONE=6 是段间空位）
const NEW_WEAPONS: Array[int] = [7, 8, 9, 10, 11]
## 既有武器类型（0~5；MERIC=5 也走组件场景）
const OLD_WEAPONS: Array[int] = [0, 1, 2, 3, 4, 5]
## 新贴图的尺寸量级（宽下限、宽上限、高下限、高上限；各自占位的量级）
const SIZE_BANDS: Dictionary = {
	7: [90, 130, 180, 200],      # 斧：照镐 113x190
	8: [90, 130, 180, 200],      # 锤：照镐 113x190
	9: [30, 60, 360, 400],       # 戟：照矛 19x380（杆更粗、带侧刃，故比矛宽）
	10: [80, 130, 180, 220],     # 弩：照弓 33x180（横弓臂比细弧宽）
	11: [45, 70, 180, 200],      # 投石索：照弓 180 高（短杆 + 皮兜）
}

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("武器外观: 7~11 各指向专属场景且不复用 0~6", _test_paths_distinct)
	_runner.add_test("武器外观: 组件场景有带贴图的 Sprite 与 GripPoint", _test_scene_contract)
	_runner.add_test("武器外观: 五张贴图两两不同且尺寸在占位量级", _test_textures_distinct)
	_runner.add_test("武器外观: 弹体按武器身份换贴图", _test_projectile_visual)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


## ① 7~11 的路径互不相同、可加载，且都不等于 0~6 的任何一个（占位复用即红）。
func _test_paths_distinct() -> void:
	var new_paths: Dictionary = {}
	for wt in NEW_WEAPONS:
		var path := str(RigApi.WEAPON_SCENE_PATHS.get(wt, ""))
		_runner.assert_false(path.is_empty(), "武器 %d 应有组件场景路径" % wt)
		if path.is_empty():
			continue
		_runner.assert_false(new_paths.values().has(path),
				"武器 %d 的场景 %s 与其他新武器重复" % [wt, path])
		new_paths[wt] = path
		_runner.assert_not_null(load(path) as PackedScene, "武器 %d 的场景应可加载：%s" % [wt, path])
	for wt in NEW_WEAPONS:
		var path := str(RigApi.WEAPON_SCENE_PATHS.get(wt, ""))
		for old_wt in OLD_WEAPONS:
			var old_path := str(RigApi.WEAPON_SCENE_PATHS.get(old_wt, ""))
			_runner.assert_false(path == old_path,
					"武器 %d 仍在复用武器 %d 的占位场景 %s" % [wt, old_wt, path])


## ② 两条渲染路径按名读 Sprite / GripPoint：每个组件都必须有，且 Sprite 带贴图、
## 有非零旋转/缩放（挂载补偿要用）。
func _test_scene_contract() -> void:
	for wt in OLD_WEAPONS + NEW_WEAPONS:
		var path := str(RigApi.WEAPON_SCENE_PATHS.get(wt, ""))
		var scene: PackedScene = load(path) as PackedScene
		_runner.assert_not_null(scene, "武器 %d 的场景缺失：%s" % [wt, path])
		if scene == null:
			continue
		var inst: Node2D = scene.instantiate() as Node2D
		_runner.assert_not_null(inst, "武器 %d 的场景实例化失败：%s" % [wt, path])
		if inst == null:
			continue
		var spr := inst.get_node_or_null("Sprite") as Sprite2D
		var grip := inst.get_node_or_null("GripPoint") as Marker2D
		_runner.assert_not_null(spr, "武器 %d 的组件缺 Sprite 节点" % wt)
		_runner.assert_not_null(grip, "武器 %d 的组件缺 GripPoint 节点" % wt)
		if spr != null:
			_runner.assert_not_null(spr.texture, "武器 %d 的 Sprite 没挂贴图" % wt)
			if spr.texture != null:
				var tsz: Vector2 = spr.texture.get_size()
				_runner.assert_true(tsz.x > 0.0 and tsz.y > 0.0,
						"武器 %d 的贴图尺寸异常：%s" % [wt, str(tsz)])
			_runner.assert_true(spr.scale.x > 0.0 and spr.scale.y > 0.0,
					"武器 %d 的 Sprite 缩放应为正" % wt)
		inst.free()


## ③ 五张贴图两两不同、均不与 0~6 的既有贴图重名（贴图资源路径唯一），
## 尺寸落在各自占位的量级（原尺寸剪影可读优先）。
func _test_textures_distinct() -> void:
	var tex_paths: Dictionary = {}
	for wt in OLD_WEAPONS + NEW_WEAPONS:
		var path := str(RigApi.WEAPON_SCENE_PATHS.get(wt, ""))
		var tex_path := _texture_path(path)
		_runner.assert_false(tex_path.is_empty(), "武器 %d 的组件读不到贴图路径" % wt)
		if tex_path.is_empty():
			continue
		_runner.assert_false(tex_paths.values().has(tex_path),
				"武器 %d 的贴图 %s 与其他武器重名" % [wt, tex_path])
		tex_paths[wt] = tex_path
	for wt in NEW_WEAPONS:
		var tex_path := str(tex_paths.get(wt, ""))
		if tex_path.is_empty():
			continue
		var tex: Texture2D = load(tex_path) as Texture2D
		_runner.assert_not_null(tex, "武器 %d 的贴图应可加载：%s" % [wt, tex_path])
		if tex == null:
			continue
		var band: Array = SIZE_BANDS.get(wt, [0, 4096, 0, 4096])
		var tsz: Vector2 = tex.get_size()
		_runner.assert_true(int(tsz.x) >= int(band[0]) and int(tsz.x) <= int(band[1]),
				"武器 %d 贴图宽 %d 不在占位量级 %d~%d" % [wt, int(tsz.x), band[0], band[1]])
		_runner.assert_true(int(tsz.y) >= int(band[2]) and int(tsz.y) <= int(band[3]),
				"武器 %d 贴图高 %d 不在占位量级 %d~%d" % [wt, int(tsz.y), band[2], band[3]])


## ④ 弹体外观：弩=短矢、投石索=石弹、其余=箭；三张贴图互不相同；
## 箭矢场景换贴图后 Sprite 的贴图与缩放同步换（场景不拆）。
func _test_projectile_visual() -> void:
	var S := ScriptArrowProjectile
	_runner.assert_equal(S.visual_kind_for_weapon(RigApi.WeaponType.BOW), S.VISUAL_ARROW,
			"弓 = 箭")
	_runner.assert_equal(S.visual_kind_for_weapon(RigApi.WeaponType.CROSSBOW), S.VISUAL_BOLT,
			"弩 = 短矢")
	_runner.assert_equal(S.visual_kind_for_weapon(RigApi.WeaponType.SLING), S.VISUAL_STONE,
			"投石索 = 石弹")
	_runner.assert_equal(S.visual_kind_for_weapon(RigApi.WeaponType.SWORD), S.VISUAL_ARROW,
			"非弹道武器回落箭")
	var paths: Array[String] = [
		S.TEX_ARROW.resource_path, S.TEX_BOLT.resource_path, S.TEX_STONE.resource_path]
	for i in paths.size():
		_runner.assert_false(paths[i].is_empty(), "弹体贴图 %d 应有资源路径" % i)
	for i in paths.size():
		for j in range(i + 1, paths.size()):
			_runner.assert_false(paths[i] == paths[j],
					"弹体贴图重名：%s" % paths[i])
	var arrow: Node2D = ARROW_SCENE.instantiate() as Node2D
	var spr := arrow.get_node_or_null("Sprite") as Sprite2D if arrow != null else null
	_runner.assert_not_null(spr, "箭矢场景应有 Sprite")
	if spr != null:
		arrow.call("set_projectile_kind", S.VISUAL_STONE)
		_runner.assert_equal(spr.texture, S.TEX_STONE, "石弹外观应换石弹贴图")
		_runner.assert_approx(spr.scale.x, 0.55, 0.001, "石弹缩放")
		arrow.call("set_projectile_kind", S.VISUAL_BOLT)
		_runner.assert_equal(spr.texture, S.TEX_BOLT, "弩矢外观应换短矢贴图")
		_runner.assert_approx(spr.scale.x, 0.30, 0.001, "短矢缩放")
		arrow.call("set_projectile_kind", S.VISUAL_ARROW)
		_runner.assert_equal(spr.texture, S.TEX_ARROW, "箭外观应回到箭贴图")
		_runner.assert_approx(spr.scale.x, 0.26, 0.001, "箭缩放沿用场景值")
	if arrow != null:
		arrow.free()


## 组件场景的贴图资源路径（实例化读 Sprite.texture；读不到返回空串）。
func _texture_path(scene_path: String) -> String:
	var scene: PackedScene = load(scene_path) as PackedScene
	if scene == null:
		return ""
	var inst: Node2D = scene.instantiate() as Node2D
	if inst == null:
		return ""
	var spr := inst.get_node_or_null("Sprite") as Sprite2D
	var out := ""
	if spr != null and spr.texture != null:
		out = spr.texture.resource_path
	inst.free()
	return out
