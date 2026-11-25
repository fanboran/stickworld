extends Node
## city_tier_shots.gd —— 八档城市布局 × 多 seed 批量验收出图工装（tests/dev）。
##
## 职责：逐档逐 seed 用 CityGen 现场生成 plan（与游戏内宿主 Hd2dStreetMap 同一
## 生成链：CityGen.generate(tier, hash, prop_names)），注入独立 hd2d_world 摆街，
## 沿街多机位截 1920×1080 验收图——八档布局差异/前排门面与后排天际线层次/
## 城门与台面衔接/空段死区/浮空穿模，全部落图可判读。
##
## 固定跑法（产物 = <out>/<tier>_s<seed>_x<机位>.png）::
##   godot --path stick-world res://tests/dev/city_tier_shots.tscn -- \
##     --out="F:/.../temp/city8tier" [--tiers=all|hamlet,town] \
##     [--seeds=11,22,33] [--cams=3] [--zoom=1.0]
##
## 聚焦某张卡（新装配器/立面变体卡入库后的游戏内特写；产物名带卡名）::
##   ... --focus=shop_books_w8 --tiers=town,burgh,city --cams=2
##
## 依赖：烘卡元数据走 Hd2dAPI 检索链（temp 优先 → modules 随包镜像），无
## Blender 工作区也能出图；3D 世界与卡资产在 modules/hd2d/assets/tex/。

@warning_ignore("shadowed_global_identifier")
const CityGen := preload("res://modules/world/scripts/map/city_gen.gd")
const SeqPlan := preload("res://modules/world/scripts/map/city_gen_seq.gd")
const HD2D_WORLD := preload("res://modules/hd2d/api.gd").WORLD_SCENE

## 街景机位视宽（格）：zoom 1.0 下 1920×1080 视宽 = 1080·16:9/(24·1.0) ≈ 80 格
const VIEW_HALF_CELLS := 40.0
const SETTLE_BUILD := 1.2     # 世界建成后的首帧稳定等待
const SETTLE_CAM := 0.3       # 每次横移后的稳定等待

var _out_dir := ""
var _tiers: Array = []
var _seeds: Array = []
var _cams := 3
var _zoom := 1.0
## 聚焦卡名（--focus=<卡名>）：设了就不沿街等分取机位，改为逐个对准前排里该卡的
## 建筑——新卡入库后的游戏内特写入口（每配置最多 _cams 张）
var _focus := ""


func _ready() -> void:
	_parse_args()
	if _out_dir.is_empty():
		# 默认落仓库根 temp/（gitignored；验收交付时另行归档）
		_out_dir = ProjectSettings.globalize_path("res://").path_join("../temp/city8tier")
	_out_dir = _out_dir.replace("\\", "/")
	DirAccess.make_dir_recursive_absolute(_out_dir)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	if _tiers.is_empty():
		_tiers = SeqPlan.TIERS.keys()   # 八档链全集
	if _seeds.is_empty():
		_seeds = [11, 22, 33]
	get_viewport().size = Vector2i(1920, 1080)
	await _ensure_window_px(Vector2i(1920, 1080))
	var prop_set: Dictionary = CityGen.prop_names()
	var t0 := Time.get_ticks_usec()
	var n_shots := 0
	for tier: String in _tiers:
		for seed_v: int in _seeds:
			n_shots += await _shoot_config(tier, seed_v, prop_set)
	print("[city8] 完成 %d 张 / %d 配置，用时 %.1fs -> %s" % [
		n_shots, _tiers.size() * _seeds.size(),
		float(Time.get_ticks_usec() - t0) / 1000000.0, _out_dir])
	get_tree().quit(0)


func _parse_args() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out_dir = a.get_slice("=", 1)
		elif a.begins_with("--tiers="):
			var v: String = a.get_slice("=", 1)
			_tiers = SeqPlan.TIERS.keys() if v == "all" else v.split(",")
		elif a.begins_with("--seeds="):
			for s: String in a.get_slice("=", 1).split(","):
				_seeds.append(int(s))
		elif a.begins_with("--cams="):
			_cams = int(a.get_slice("=", 1))
		elif a.begins_with("--zoom="):
			_zoom = float(a.get_slice("=", 1))
		elif a.begins_with("--focus="):
			_focus = a.get_slice("=", 1)


## 单配置出图：生成 plan → 独立世界摆街 → 沿街机位截图 → 释放。
## 返回本配置出图张数。
func _shoot_config(tier: String, seed_v: int, prop_set: Dictionary) -> int:
	# 与游戏宿主同一生成链（Hd2dStreetMap._apply_hd_layout 同款调用式）
	var plan: Dictionary = CityGen.generate(tier, seed_v, prop_set)
	var front := 0
	var bg := 0
	for b: Variant in plan["buildings"]:
		if int(b["row"]) == 0:
			front += 1
		else:
			bg += 1
	print("[city8] %s seed=%d 街宽=%d格 前排=%d 后排=%d 街具=%d" % [
		tier, seed_v, int(plan["width_cells"]), front, bg, (plan["props"] as Array).size()])
	var w: Node3D = HD2D_WORLD.instantiate()
	w.set("layout_data", plan)
	add_child(w)
	await _settle(SETTLE_BUILD)
	w.set_cam_zoom(_zoom)
	if not _focus.is_empty():
		# 聚焦模式：机位逐个对准前排里的目标卡（产物 = <tier>_s<seed>_<卡名>_x<格>.png）
		var xs: Array = []
		for b: Variant in plan["buildings"]:
			if int(b["row"]) == 0 and str(b["card"]) == _focus:
				xs.append(float(b["x"]))
		if xs.is_empty():
			print("[city8] %s seed=%d 前排无 %s，跳过" % [tier, seed_v, _focus])
			remove_child(w)
			w.free()
			return 0
		var nf := 0
		for i in mini(_cams, xs.size()):
			w.set_cam_x(xs[i])
			await _settle(SETTLE_CAM)
			await _shot("%s_s%d_%s_x%d" % [tier, seed_v, _focus, int(round(xs[i]))], _out_dir)
			nf += 1
		remove_child(w)
		w.free()
		return nf
	# 机位：沿前排跨度等分取 _cams 个（视角半宽 40 格，两端各收半个视宽防出界）
	var half: float = float(plan["width_cells"]) * 0.5
	var lo: float = -half + VIEW_HALF_CELLS * 0.5
	var hi: float = half - VIEW_HALF_CELLS * 0.5
	var n := 0
	var seen: Dictionary = {}
	for i: int in maxi(_cams, 1):
		var t: float = float(i) / float(maxi(_cams - 1, 1))
		var cx: float = lerpf(lo, hi, t)
		var key := int(round(cx * 2.0))
		if seen.has(key):
			continue   # 窄街机位重合去重（同一帧不重复出）
		seen[key] = true
		w.set_cam_x(cx)
		await _settle(SETTLE_CAM)
		await _shot("%s_s%d_x%d" % [tier, seed_v, key], _out_dir)
		n += 1
	remove_child(w)
	w.free()
	return n


func _settle(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func _shot(shot_name: String, out_dir: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var p: String = out_dir.path_join(shot_name + ".png")
	var err := img.save_png(p)
	if err != OK:
		push_error("[city8] 截图失败 %s (err=%d)" % [p, err])


## 把窗口内容区钉到目标像素（验收图须精确 1920×1080）：先按目标设窗，再按
## 实测视口与窗口尺寸差（标题栏等装饰）补差重设，两帧落地。
func _ensure_window_px(target: Vector2i) -> void:
	DisplayServer.window_set_size(target)
	await _settle(0.2)
	var vp := get_viewport().get_visible_rect().size
	var decor := Vector2i(DisplayServer.window_get_size()) - Vector2i(vp)
	if decor != Vector2i.ZERO:
		DisplayServer.window_set_size(target + decor)
		await _settle(0.2)
