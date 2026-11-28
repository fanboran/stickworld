extends Node
## city_live_shot.gd —— 玩家主街随建成生长的验收出图工装（tests/dev，城市建筑视觉 C5）。
##
## 职责：按与主街宿主同一条生成链（CityGen.generate_from_city：街心＝行政厅、两翼＝经济
## 清单、每栋真实建筑都上街）现场生成 plan，注入独立 hd2d_world；三档清单逐档 relayout
## ——开局 2 栋 / +3 栋 / +8 栋——每档沿前排建成跨度取 1~3 个机位各截一张 1920×1080
## （进图默认倍率 zoom=1，视宽 80 格）：楼挨着街心往外长、已有楼没挪位、重建后街上没有
## 残留的重复节点，全部落图可判读。
##
## 带窗出图（一律经仓库根的 shot.sh，起在不可见桌面上；分辨率由它统一设）::
##   bash tools/dev/shot.sh res://tests/dev/city_live_shot.tscn --timeout 900 -- --out=<绝对目录>
## 拼对照图（每档的机位按文件名顺序排开）::
##   python tools/dev/contact_sheet.py <绝对目录> <绝对目录>/sheet.png --cols 3 --thumb 640 \
##     --pattern "live_*.png" --title "C5 玩家主街读经济清单"
## 无窗自检（不出图，只跑数值断言，退出码 0/1）::
##   godot --headless --path stick-world res://tests/dev/city_live_shot.tscn -- --check
##
## 两种模式都跑同一套自检：各档前排栋数、已有楼不挪位、前排卡都已烘、3D 前排与 plan 同数；
## 无窗模式另核对「逐档重建出来的场景树 = 全新世界直接吃该档 plan」（逐节点比对）。
## 自检不过退出码 1。
##
## 机位沿街取、每个看进图默认倍率下的一个视宽，长街用多机位拼；拉远不改变景深——远焦起点钉在
## 天际线世界线上（任意倍率下临街一排锐利，数值见 tests/dev/hd2d_dof_probe.tscn）。
## 出图可复现：冻结两处随真实时间走的画面因素（胶片颗粒种子、云牌漂移），`--freeze=0` 关——
## 跨进程逐像素对照（改前 / 改后）靠它。
##
## 清单是按经济口径手写的（条目 {type, instance_id, storeys}，下标 0 离街心最近；行政厅
## 单列）——出图只验街景与重建，不驱动经济推进；端到端（排壳→完工→主街重建）见
## tests/integration/test_city_live.tscn。
## 依赖：烘卡元数据走 Hd2dAPI 检索链（temp 优先 → modules 随包镜像），无 Blender 也能出图。

const CityGen := preload("res://modules/world/scripts/map/city_gen.gd")
const HD2D_WORLD := preload("res://modules/hd2d/api.gd").WORLD_SCENE

## 单张视宽（格）＝ 1080·16:9 / 24 / zoom：1920×1080 下 zoom=1.0 可见 80 格
const VIEW_CELLS_AT_ZOOM1 := 80.0
const SHOT_PX := Vector2i(1920, 1080)   # 验收图分辨率（shot.sh 默认同值；本工装再钉一次内容区）
const SETTLE_BUILD := 1.2     # 世界建成后的首帧稳定等待
const SETTLE_CAM := 0.4       # 每次重建 / 横移后的稳定等待
const CAM_EDGE_CELLS := 8.0   # 机位两端各留的余量（格）：最外一楼不贴画幅边

var _out_dir := ""
var _check_only := false      # --check：无窗自检（不出图）
var _zoom := 1.0              # --zoom=N：机位倍率（同 city_tier_shots；默认进图档）
var _seed := 0                # --seed=N：换 plan 种子（0 = 与主街宿主同种子）
var _freeze := true           # --freeze=0：不冻结颗粒种子与云牌漂移（见 _freeze_time_noise）
var _fails: Array = []        # 自检失败项
var _next_id := 2             # 座号游标（b001 厅 / b002 开局仓库已占）

## 三档清单（逐档在前一档基础上追加，模拟「建成一栋街上多一栋」）；front = 该档前排应有栋数
var _stages: Array = [
	{"name": "a_open_2", "add_left": [], "add_right": [], "front": 2},
	{"name": "b_plus_3", "add_left": ["house", "sawmill"], "add_right": ["house"], "front": 5},
	{"name": "c_plus_8", "add_left": ["lumber_camp", "barracks", "house", "charcoal_kiln"],
		"add_right": ["smithy", "house", "woodshop", "smelter"], "front": 13},
]


func _ready() -> void:
	var headless := DisplayServer.get_name() == "headless"
	_parse_args()
	if _out_dir.is_empty():
		_out_dir = ProjectSettings.globalize_path("res://").path_join("../temp/shots_c5")
	_out_dir = _out_dir.replace("\\", "/")
	if not headless:
		DirAccess.make_dir_recursive_absolute(_out_dir)
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		await _ensure_window_px(SHOT_PX)
	var hall := {"type": "town_hall", "instance_id": "b001", "storeys": 1}
	# 开局：行政厅 + 一座仓库（经济预置就这两栋；仓库随机落左/右翼，这里钉在右翼）
	var left: Array = []
	var right: Array = [{"type": "warehouse", "instance_id": "b002", "storeys": 1}]
	var prop_set: Dictionary = CityGen.prop_names()
	var widths: Dictionary = CityGen.card_widths()
	var seed_v: int = _seed if _seed != 0 else hash("city:hd2d_street")
	var w: Node3D = null
	var prev: Dictionary = {}   # 上一档各栋（instance_id → [卡, x]），核对已有楼没挪位
	var shots: Array = []
	var t0 := Time.get_ticks_msec()
	for stage: Dictionary in _stages:
		for t: String in stage["add_left"]:
			left.append(_entry(t))
		for t: String in stage["add_right"]:
			right.append(_entry(t))
		var plan: Dictionary = CityGen.generate_from_city(left, right, seed_v, prop_set, hall, "townlet")
		if w == null:
			w = HD2D_WORLD.instantiate()
			w.set("layout_data", plan)
			add_child(w)
			if _freeze:
				_freeze_time_noise(w)   # 入树即冻：云牌第一帧就按 delta 漂
			await _settle(SETTLE_BUILD)
			if _freeze:
				_freeze_time_noise(w)   # 屏幕后处理层此刻才齐；幂等
		else:
			w.relayout(plan)
			await _settle(SETTLE_CAM)
		var now: Dictionary = _front_of(plan)
		var moved: Array = []
		for iid: String in prev:
			if now.get(iid, []) != prev[iid]:
				moved.append(iid)
		# 自检：栋数 / 不挪位 / 卡已烘 / 3D 前排与 plan 同数
		_expect(now.size() == int(stage["front"]), "%s 前排 %d 栋（应 %d）" % [stage["name"],
			now.size(), int(stage["front"])])
		_expect(moved.is_empty(), "%s 已有楼挪位 %d 栋（应 0）" % [stage["name"], moved.size()])
		for iid: String in moved:
			print("[city_live]   !! 挪位 %s %s -> %s" % [iid, str(prev[iid]), str(now.get(iid))])
		for iid: String in now:
			_expect(widths.has(str(now[iid][0])), "%s 前排卡已烘（%s）" % [stage["name"], str(now[iid][0])])
		var front_n: int = (w.get("_front_occ") as Array).size()
		_expect(front_n == now.size(), "%s 3D 前排 %d = plan 前排 %d" % [stage["name"], front_n, now.size()])
		if _check_only:
			_check_same_as_fresh(w, plan, str(stage["name"]))
		var cams: Array = _cam_xs(plan)
		if not headless:
			w.set_cam_zoom(_zoom)
			for i in cams.size():
				w.set_cam_x(float(cams[i]))
				await _settle(SETTLE_CAM)
				var shot_name := "live_%s_cam%d" % [stage["name"], i]
				await _shot(shot_name, _out_dir)
				shots.append(shot_name)
		print("[city_live] %s 前排=%d 街宽=%d格 机位=%s 缩放=%.2f 节点=%d 挪位=%d" % [stage["name"],
			now.size(), int(plan["width_cells"]), str(cams), _zoom, _node_count(w), moved.size()])
		prev = now
	if w != null:
		remove_child(w)
		w.free()
	for s: String in shots:
		_expect(FileAccess.file_exists(_out_dir.path_join(s + ".png")), "已落图 %s.png" % s)
	print("[city_live] 完成 %d 张，用时 %.1fs -> %s" % [shots.size(),
		float(Time.get_ticks_msec() - t0) / 1000.0, _out_dir])
	for f: String in _fails:
		print("[city_live] [FAIL] ", f)
	print("[city_live] 自检: %s" % ("通过" if _fails.is_empty() else "%d 项不过" % _fails.size()))
	get_tree().quit(0 if _fails.is_empty() else 1)


func _parse_args() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out_dir = a.get_slice("=", 1)
		elif a == "--check":
			_check_only = true
		elif a.begins_with("--seed="):
			_seed = int(a.get_slice("=", 1))
		elif a.begins_with("--zoom="):
			_zoom = float(a.get_slice("=", 1))
		elif a.begins_with("--freeze="):
			_freeze = a.get_slice("=", 1) != "0"


## 冻结两处随真实时间走的画面因素，出图跨进程可复现（逐像素对照的前提）：屏幕后处理的
## 胶片颗粒种子（environment 的 post_process_layer 逐帧按累计时间换种子）与云牌风驱漂移
## （hd2d_clouds 逐帧按 delta 推）。不冻结时同一份代码前后两次出图逐像素就对不上。
## 幂等：世界入树后立即调（冻云）、稳定等待后再调（冻结种子时后处理层已建好）。
func _freeze_time_noise(w: Node3D) -> void:
	var layer: Node = get_tree().get_first_node_in_group("post_process_layer")
	if layer != null:
		layer.set_process(false)
		layer._mat.set_shader_parameter("time_seed", 0.0)
	if w._cloud_root != null:
		w._cloud_root.set_process(false)


func _expect(ok: bool, what: String) -> void:
	if not ok:
		_fails.append(what)
		push_error("[city_live] 自检不过: " + what)


## 新条目：座号全局递增（同经济侧 b%03d 口径；座号是选卡种子，全街唯一）
func _entry(type: String) -> Dictionary:
	_next_id += 1
	return {"type": type, "instance_id": "b%03d" % _next_id, "storeys": 1}


## plan 前排：instance_id → [卡, x]
func _front_of(plan: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for b: Variant in plan["buildings"]:
		if int(b.get("row", 0)) == 0:
			out[str(b.get("instance_id", ""))] = [str(b["card"]), float(b["x"])]
	return out


## 机位（格）：沿前排建成跨度等分取 1~3 个——跨度装得进一个视宽就只取街心，否则按
## 「每 72 格一个」加机位，两端各收半视宽减余量防最外一楼贴边
func _cam_xs(plan: Dictionary) -> Array:
	var lo := INF
	var hi := -INF
	for b: Variant in plan["buildings"]:
		if int(b.get("row", 0)) == 0:
			lo = minf(lo, float(b["x"]) - float(b["cells"]) * 0.5)
			hi = maxf(hi, float(b["x"]) + float(b["cells"]) * 0.5)
	var span: float = hi - lo
	var half: float = VIEW_CELLS_AT_ZOOM1 / _zoom * 0.5 - CAM_EDGE_CELLS
	var n: int = clampi(ceili(span / (half * 2.0)), 1, 3)
	var out: Array = []
	if n == 1 or span <= half * 2.0:
		out.append(0.0 if n == 1 else (lo + hi) * 0.5)
		return out
	for i in n:
		out.append(lerpf(lo + half, hi - half, float(i) / float(n - 1)))
	return out


func _node_count(n: Node) -> int:
	var c := 1
	for ch: Node in n.get_children():
		c += _node_count(ch)
	return c


## 对照世界建的时候把重建世界摘出树：屏幕后处理层按组取首个（同树里已有就不再自建，
## 见 hd2d_sky_celestial._publish_sun_uv），两个世界同树会让对照少两个节点——那是独立渲染
## 多世界才有的既有行为，与重建无关
func _check_same_as_fresh(rebuilt: Node, plan: Dictionary, tag: String) -> void:
	var a: Array = []
	_shapes(rebuilt, "", a)
	remove_child(rebuilt)
	var fresh: Node3D = HD2D_WORLD.instantiate()
	fresh.set("layout_data", plan)
	add_child(fresh)
	var b: Array = []
	_shapes(fresh, "", b)
	fresh.free()
	add_child(rebuilt)
	_expect(a == b, "%s 重建后的场景树 = 全新世界（%d vs %d 节点）" % [tag, a.size(), b.size()])


## 逐档重建后的世界应与全新世界吃同一 plan 一模一样（逐节点：谁挂在谁下面、是什么）；
## 类名路径清单里自动名（@Node3D@12）归一成类名——两个世界实例的自动名各带各的 instance_id
func _shapes(n: Node, base: String, out: Array) -> void:
	for ch: Node in n.get_children():
		var nm := str(ch.name)
		if nm.begins_with("@"):
			nm = ch.get_class()
		var p := "%s/%s:%s" % [base, nm, ch.get_class()]
		out.append(p)
		_shapes(ch, p, out)
	out.sort()


func _settle(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func _shot(shot_name: String, out_dir: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var err := img.save_png(out_dir.path_join(shot_name + ".png"))
	if err != OK:
		_fails.append("截图失败 %s (err=%d)" % [shot_name, err])
		push_error("[city_live] 截图失败 %s (err=%d)" % [shot_name, err])


## 把窗口内容区钉到目标像素（验收图须精确 1920×1080）：先按目标设窗，再按
## 实测视口与窗口尺寸差（标题栏等装饰）补差重设，两帧落地
func _ensure_window_px(target: Vector2i) -> void:
	DisplayServer.window_set_size(target)
	await _settle(0.2)
	var vp := get_viewport().get_visible_rect().size
	var decor := Vector2i(DisplayServer.window_get_size()) - Vector2i(vp)
	if decor != Vector2i.ZERO:
		DisplayServer.window_set_size(target + decor)
		await _settle(0.2)
