extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：HD-2D 卡库目录分流（组合卡住 `composed/`）
##
## 随包镜像里组合卡（卡名含 `_c_`）只住 `proto25d/composed/`，功能卡只住 `proto25d/cards/`；
## 烘焙工作区不分流（`temp/proto25d/cards/` 混放全量）。本套件钉住三件事：
##   ① 卡名 → 镜像子目录的分流（`Hd2dAPI.card_rel_dir`）——判据是卡名含 `_c_`，
##      混材段（`stone-wood`）与自带下划线的配方名（`town_hall`）都不许误判；
##   ② 贴图 / 元数据两候选（工作区绝对路径 + 镜像 res://）的先后随 `STICK_BAKE_PREVIEW` 反转，
##      `meta_json_paths` 与 `asset_paths(rel, rel)` 同源；
##   ③ 清单读两份合并（功能卡清单 + 组合卡清单，卡名去重先到先留）——子模块没检出时
##      组合卡清单缺失只出功能卡、不报错，也不许冒出一张肉眼可见的空楼。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const Hd2dAPI := preload("res://modules/hd2d/api.gd")
@warning_ignore("shadowed_global_identifier")
const CityGen := preload("res://modules/world/scripts/map/city_gen.gd")

## 组合卡名（`shell_<材质段>_c_<配方>_v<变体>_w<格>_<开口>`）与功能卡名各一
const CARD_COMPOSED := "shell_thatch_c_cottage_v5_w18_door_win"
const CARD_FUNC := "house_w8"
## 随包组合卡清单（子模块在盘才有；没检出子模块时该目录是空的）
const MIRROR_COMPOSED_JSON := "res://modules/hd2d/assets/tex/proto25d/composed/cards.json"

var _runner: TestRunner


func _ready() -> void:
	# 本套件自测检索序开关：先清外部环境，免得外部 STICK_BAKE_PREVIEW 污染清单断言
	OS.unset_environment(Hd2dAPI.BAKE_PREVIEW_ENV)
	_runner = TestRunner.new()
	_runner.add_test("分流: 组合卡进 composed/、功能卡进 cards/", _test_card_rel_dir)
	_runner.add_test("检索: 两候选的先后随预览开关反转", _test_asset_paths_order)
	_runner.add_test("清单: 合并且去重；未检出子模块时不含 _c_ 卡", _test_load_card_meta)
	_runner.add_test("清单: 卡宽表走同一合并清单", _test_card_widths)
	_runner.add_test("贴图: 组合卡的镜像候选在 composed/ 下", _test_composed_mirror_tex)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


# ─────────────────────────────── ① 卡名 → 镜像子目录 ────────────────────────────────

func _test_card_rel_dir() -> void:
	_runner.assert_equal(Hd2dAPI.card_rel_dir(CARD_COMPOSED), "proto25d/composed/", "组合卡镜像目录")
	_runner.assert_equal(Hd2dAPI.card_rel_dir(CARD_FUNC), "proto25d/cards/", "功能卡镜像目录")
	# 判据是「含 _c_」：混材段的连字符、配方名自带的下划线都不该干扰
	_runner.assert_equal(Hd2dAPI.card_rel_dir("shell_stone-wood_c_house_v6_w21_door_win"),
			"proto25d/composed/", "混材段组合卡")
	_runner.assert_equal(Hd2dAPI.card_rel_dir("shell_stone_c_town_hall_v0_w88_door_win"),
			"proto25d/composed/", "配方名自带下划线的组合卡")
	_runner.assert_equal(Hd2dAPI.card_rel_dir("cottage_w6"), "proto25d/cards/", "旧功能卡")


# ─────────────────────────────── ② 两候选与检索序 ────────────────────────────────

func _test_asset_paths_order() -> void:
	var default_paths := Hd2dAPI.asset_paths("proto25d/cards/house_w8.png",
			"proto25d/cards/house_w8.png")
	_runner.assert_equal(default_paths.size(), 2, "每路两个候选")
	_runner.assert_equal(default_paths[0], "res://modules/hd2d/assets/tex/proto25d/cards/house_w8.png",
			"默认镜像优先")
	var root := ProjectSettings.globalize_path("res://")
	_runner.assert_equal(default_paths[1], root.path_join("temp/proto25d/cards/house_w8.png"),
			"次选烘焙工作区（拼在 res://temp/ 下）")
	OS.set_environment(Hd2dAPI.BAKE_PREVIEW_ENV, "1")
	var preview_paths := Hd2dAPI.asset_paths("proto25d/cards/house_w8.png",
			"proto25d/cards/house_w8.png")
	OS.unset_environment(Hd2dAPI.BAKE_PREVIEW_ENV)
	_runner.assert_equal(preview_paths[0], default_paths[1], "预览模式：工作区优先")
	_runner.assert_equal(preview_paths[1], default_paths[0], "预览模式：镜像次选")
	# meta_json_paths 行为不变 = asset_paths(rel, rel)
	_runner.assert_equal(Hd2dAPI.meta_json_paths("proto25d/cards.json"),
			Hd2dAPI.asset_paths("proto25d/cards.json", "proto25d/cards.json"),
			"meta_json_paths 两候选与 asset_paths 同源")


# ─────────────────────────────── ③ 清单合并 ────────────────────────────────

func _test_load_card_meta() -> void:
	var meta := Hd2dAPI.load_card_meta()
	var by_card: Dictionary = {}
	for c: Variant in meta:
		if c is Dictionary:
			by_card[str(c.get("card", ""))] = true
	_runner.assert_true(by_card.has(CARD_FUNC), "合并清单含功能卡 %s" % CARD_FUNC)
	_runner.assert_equal(meta.size(), by_card.size(), "合并后卡名唯一（去重先到先留）")
	if FileAccess.file_exists(MIRROR_COMPOSED_JSON):
		_runner.assert_true(by_card.has(CARD_COMPOSED), "子模块在盘 → 合并清单含组合卡")
	else:
		var leaked: Array = []
		for k: String in by_card:
			if "_c_" in k:
				leaked.append(k)
		_runner.assert_true(leaked.is_empty(),
				"未检出子模块 → 不含任何 _c_ 卡（漏：%s）" % str(leaked))


func _test_card_widths() -> void:
	var widths := CityGen.card_widths()
	_runner.assert_true(widths.has(CARD_FUNC), "卡宽表含功能卡 %s" % CARD_FUNC)
	_runner.assert_true(float(widths.get(CARD_FUNC, 0.0)) > 0.0, "功能卡宽为正")
	if FileAccess.file_exists(MIRROR_COMPOSED_JSON):
		_runner.assert_true(widths.has(CARD_COMPOSED), "卡宽表含组合卡")
		# 宽表口径 = units[0]/32（画面宽含出檐，不等于 cells）
		var units_w := 0.0
		for c: Variant in Hd2dAPI.load_card_meta():
			if c is Dictionary and str(c.get("card", "")) == CARD_COMPOSED:
				units_w = float(c["units"][0])
		_runner.assert_approx(float(widths.get(CARD_COMPOSED, 0.0)), units_w / 32.0, 0.001,
				"组合卡宽 = units[0]/32")
	else:
		var leaked: Array = []
		for k: String in widths:
			if "_c_" in k:
				leaked.append(k)
		_runner.assert_true(leaked.is_empty(),
				"未检出子模块 → 卡宽表不含 _c_ 卡（漏：%s）" % str(leaked))


## 组合卡贴图的镜像候选必须落在 composed/（贴图检索靠它把卡名分流到对的目录）
func _test_composed_mirror_tex() -> void:
	var paths := Hd2dAPI.asset_paths("proto25d/cards/" + CARD_COMPOSED + ".png",
			Hd2dAPI.card_rel_dir(CARD_COMPOSED) + CARD_COMPOSED + ".png")
	var mirror := ""
	for p: String in paths:
		if p.begins_with("res://"):
			mirror = p
	_runner.assert_true(mirror.begins_with("res://modules/hd2d/assets/tex/proto25d/composed/"),
			"组合卡镜像贴图候选在 composed/（实测 %s）" % mirror)
	var fpaths := Hd2dAPI.asset_paths("proto25d/cards/house_w8.png", "proto25d/cards/house_w8.png")
	_runner.assert_true("res://modules/hd2d/assets/tex/proto25d/cards/house_w8.png" in fpaths,
			"功能卡镜像贴图候选仍在 cards/")
