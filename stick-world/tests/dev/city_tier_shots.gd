extends Node
## city_tier_shots.gd —— 八档城市布局 × 多 seed 批量验收出图工装（tests/dev）。
##
## 职责：逐档逐 seed 用 CityGen 现场生成 plan（与游戏内宿主 Hd2dStreetMap 同一
## 生成链：CityGen.generate(tier, hash, prop_names)），注入独立 hd2d_world 摆街，
## 沿街多机位截 1920×1080 验收图——档位布局差异/前排门面与后排天际线层次/
## 城门与台面衔接/空段死区/浮空穿模，全部落图可判读。
##
## 固定跑法（产物 = <out>/<tier>_s<seed>_x<机位>.png）::
##   godot --path stick-world res://tests/dev/city_tier_shots.tscn -- \
##     --out="F:/.../temp/city8tier" [--tiers=all|hamlet,town] \
##     [--seeds=11,22,33] [--cams=3] [--zoom=1.0]
##
## 合成需求量（验证「建筑数量决定街长」）：--demand=6,30 另出合成街，
## 需求取该档默认需求居中截取（不足则从头循环补），产物 = <out>/demand<N>_s<seed>_x<机位>.png。
## 同档缩放拉远（--zoom=0.5）可让「6 栋小村整条街进画、30 栋城市画幅装不下」一眼可比::
##   ... --demand=6,30 --demand-tiers=townlet,city --zoom=0.5 --camx=0
##
## 聚焦某张卡（新装配器/立面变体卡入库后的游戏内特写；产物名带卡名）::
##   ... --focus=shop_books_w8 --tiers=town,burgh,city --cams=2
##
## 游戏内真实街（档与种子取自 Hd2dStreetMap：村B = 壳场景默认 townlet，
## l1_settlement_* 查 SETTLEMENT_TIERS，种子 = hash("city:"+map_id)），与进图同源；
## 玩家主街在游戏里读聚落经济清单（真实街出图走 city_live_shot.tscn），这里的
## hd2d_street 出的是它的档位布局::
##   ... --maps=all --cams=3       （产物 = <map_id>_x<机位>.png）
##
## 固定机位（格）：不按街宽等分取机位，逐个对准给定 x——改前/改后同机位对照
## （街宽变了机位也不变）::
##   ... --maps=hd2d_street,l1_settlement_01 --camx=0,120
##
## 依赖：烘卡元数据走 Hd2dAPI 检索链（temp 优先 → modules 随包镜像），无
## Blender 工作区也能出图；3D 世界与卡资产在 modules/hd2d/assets/tex/。

@warning_ignore("shadowed_global_identifier")
const CityGen := preload("res://modules/world/scripts/map/city_gen.gd")
const SeqPlan := preload("res://modules/world/scripts/map/city_gen_seq.gd")
const HD2D_WORLD := preload("res://modules/hd2d/api.gd").WORLD_SCENE
const StreetMap := preload("res://modules/world/scripts/map/hd2d_street_map.gd")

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
## 游戏内真实街（--maps=<map_id,…>，all = 全部）：设了就不走 --tiers/--seeds
var _maps: Array = []
## 固定机位 x（格，--camx=0,120）：设了就不按街宽等分取机位
var _camx: Array = []
## 合成需求量（--demand=6,30）：按需求张数出的街，验证「建筑数量决定街长」
var _demand_counts: Array = []
## 合成需求的档（--demand-tiers=townlet,city，与 _demand_counts 逐位配对，缺省循环）
var _demand_tiers: Array = ["townlet", "city"]
## 只跑合成需求街（--tiers=none）：不按档位出常规图
var _skip_tiers := false


func _ready() -> void:
	_parse_args()
	if _out_dir.is_empty():
		# 默认落仓库根 temp/（gitignored；验收交付时另行归档）
		_out_dir = ProjectSettings.globalize_path("res://").path_join("../temp/city8tier")
	_out_dir = _out_dir.replace("\\", "/")
	DirAccess.make_dir_recursive_absolute(_out_dir)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	if _tiers.is_empty() and not _skip_tiers:
		_tiers = SeqPlan.TIERS.keys()   # 八档链全集
	if _seeds.is_empty():
		_seeds = [11, 22, 33]
	get_viewport().size = Vector2i(1920, 1080)
	await _ensure_window_px(Vector2i(1920, 1080))
	var prop_set: Dictionary = CityGen.prop_names()
	var t0 := Time.get_ticks_usec()
	var n_shots := 0
	var jobs: Array = []   # {tier, seed, stem}
	if _maps.is_empty():
		for tier: String in _tiers:
			for seed_v: int in _seeds:
				jobs.append({"tier": tier, "seed": seed_v, "stem": "%s_s%d" % [tier, seed_v]})
		# 合成需求街：每档取默认需求居中截取 / 循环补齐到指定张数
		for di in _demand_counts.size():
			var dt: String = str(_demand_tiers[di % _demand_tiers.size()])
			for seed_v: int in _seeds:
				jobs.append({"tier": dt, "seed": seed_v, "demand": int(_demand_counts[di]),
					"stem": "demand%d_s%d" % [int(_demand_counts[di]), seed_v]})
	else:
		for mid: String in _maps:
			var tier_m := "townlet"   # 壳场景默认值（主街/村B 同口径）
			if StreetMap.SETTLEMENT_TIERS.has(mid):
				tier_m = str(StreetMap.SETTLEMENT_TIERS[mid])
			jobs.append({"tier": tier_m, "seed": hash("city:" + mid), "stem": mid})
	for job: Dictionary in jobs:
		n_shots += await _shoot_config(str(job["tier"]), int(job["seed"]), prop_set,
				str(job["stem"]), int(job.get("demand", 0)))
	print("[city8] 完成 %d 张 / %d 配置，用时 %.1fs -> %s" % [
		n_shots, jobs.size(),
		float(Time.get_ticks_usec() - t0) / 1000000.0, _out_dir])
	get_tree().quit(0)


func _parse_args() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out_dir = a.get_slice("=", 1)
		elif a.begins_with("--tiers="):
			var v: String = a.get_slice("=", 1)
			if v == "none":
				_skip_tiers = true
				_tiers = []
			else:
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
		elif a.begins_with("--maps="):
			var mv: String = a.get_slice("=", 1)
			_maps = _ingame_map_ids() if mv == "all" else mv.split(",")
		elif a.begins_with("--camx="):
			for cx: String in a.get_slice("=", 1).split(","):
				_camx.append(float(cx))
		elif a.begins_with("--demand="):
			for n: String in a.get_slice("=", 1).split(","):
				_demand_counts.append(int(n))
		elif a.begins_with("--demand-tiers="):
			_demand_tiers = a.get_slice("=", 1).split(",")


## 游戏内全部街的 map_id（主街/村B + 八个 L1 聚落）
func _ingame_map_ids() -> Array:
	var ids: Array = []
	for mid: String in StreetMap.DIRECT_LAYOUT_MAP_IDS:
		ids.append(mid)
	for mid: String in StreetMap.SETTLEMENT_TIERS:
		ids.append(mid)
	return ids

## 单配置出图：生成 plan → 独立世界摆街 → 沿街机位截图 → 释放。
## stem = 产物名前缀（档_s种子 或 map_id）。demand > 0 = 合成需求街（取默认需求
## 居中截取 / 循环补齐到该张数，验证街长随建筑数走）。返回本配置出图张数。
func _shoot_config(tier: String, seed_v: int, prop_set: Dictionary, stem: String = "",
		demand: int = 0) -> int:
	if stem.is_empty():
		stem = "%s_s%d" % [tier, seed_v]
	# 与游戏宿主同一生成链（Hd2dStreetMap._apply_hd_layout 同款调用式）
	var req: Array = _synthetic_demand(tier, seed_v, demand) if demand > 0 else []
	var plan: Dictionary = CityGen.generate(tier, seed_v, prop_set, req)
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
			await _shot("%s_%s_x%d" % [stem, _focus, int(round(xs[i]))], _out_dir)
			nf += 1
		remove_child(w)
		w.free()
		return nf
	if not _camx.is_empty():
		# 固定机位：逐个对准给定 x（改前/改后同机位对照）
		for cx: float in _camx:
			w.set_cam_x(cx)
			await _settle(SETTLE_CAM)
			await _shot("%s_x%d" % [stem, int(round(cx))], _out_dir)
		remove_child(w)
		w.free()
		return _camx.size()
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
		await _shot("%s_x%d" % [stem, key], _out_dir)
		n += 1
	remove_child(w)
	w.free()
	return n


## 合成需求（--demand=N）：取该档默认需求（功能建筑，含行政厅 / 浮动地标）居中截取
## N 张；N 超过默认需求时从头循环补（不新增空档 / 道具占位）。只用于验收出图，
## 游戏内需求来自经济 / 人口清单。
func _synthetic_demand(tier: String, seed_v: int, n: int) -> Array:
	var base: Array = CityGen.demand_for_tier(tier, seed_v)
	var out: Array = []
	if base.is_empty():
		return out
	if n <= base.size():
		var start := (base.size() - n) / 2
		for i in n:
			out.append(str(base[start + i]))
		return out
	out = base.duplicate()
	var k := 0
	while out.size() < n:
		out.append(str(base[k % base.size()]))
		k += 1
	return out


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
