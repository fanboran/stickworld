extends Node
## card_import_probe.gd —— 卡片导入压缩选型的量测 + 出图探针（tests/dev，PB-10a）。
##
## 职责：把 `--cards=` 目录下的一组卡（albedo / `_glow` / `_night` 三通道）按**生产装配**
## 摆上一条真实街（整座 `hd2d_world`：地面/光照/后处理/景深/相机全走生产场景），逐卡在
## `--zoom=` 各截一张 1920×1080；同时报三类数字：
##   ① 12 张导入产物的磁盘大小（读各自 `.import` 的 dest_files，直接量 `.ctex`）；
##   ② 加载前后 `RENDERING_INFO_TEXTURE_MEM_USED` 差值（＝这 12 张真实占的纹理显存）；
##   ③ 每张真加载到的贴图格式 / 尺寸 / mip 层数——显存口径的直接证据（格式决定 B/px）。
##
## 为什么自己注入贴图：生产卡贴图解析口（`hd2d_world._tex_abs`）对**只在烘焙工作区**的卡
## 走 `Hd2dAPI.tex_from_file`（`Image.load` + `ImageTexture`），把导入参数整个跳过；导出包里
## 走 `res://modules/hd2d/assets/tex/` 的导入产物才是吃 `.import` 的那条路。本探针量的是
## **导入环节**，所以贴图一律 `load()` 样图目录下的导入产物，再把三条工作区路径预先填进
## 门面的 `_tex_cache`——之后落卡仍由生产的 `_spawn_card` / `_spawn_building_shadow` 完成
## （quad 尺寸、卡底贴地、接地影、卡材质、昼夜参数全同生产）。
##
## 卡元数据取自 `--json=`（cards.json 的子集）；卡底贴地的 base_cut 由探针从**样图源 PNG**
## 现扫（生产那份检索 `proto25d/cards/`，样图不在那儿；用源图扫描保证四组导入参数下卡的
## 落位/裁切一致，跨组逐像素可比）。
##
## 出数字（无窗；headless 是 dummy 渲染器，纹理显存多半报 0，此时以带窗那轮为准）::
##   godot --headless --path stick-world res://tests/dev/card_import_probe.tscn \
##     -- --cards=res://temp/pb10a/cards --json=res://temp/pb10a/cards.json --check
## 出图（不可见桌面；每卡每倍率一张 + 一张全街全景）::
##   bash tools/dev/shot.sh res://tests/dev/card_import_probe.tscn -- \
##     --cards=res://temp/pb10a/cards --json=res://temp/pb10a/cards.json \
##     --out=<绝对目录> --tag=A
##
## 参数：`--cards=` 样图目录（res:// 或绝对路径；必须在 res:// 内才会被导入）、
## `--json=` 卡元数据、`--out=` 出图目录（不给 = 不出图）、`--tag=` 文件名前缀（参数组名）、
## `--zoom=1,2` 逐卡倍率、`--lineup=0.5` 全街全景倍率（0 = 不出）、`--check` 数值自检退出码。
##
## 自检（`--check`，不过退出码 1）：12 张贴图都能从导入产物加载、尺寸与元数据 px 一致、
## ctex 齐全、每组内三通道格式一致、纹理显存差值 > 0（headless 报 0 时该项跳过不判）。

const HD2D_WORLD := preload("res://modules/hd2d/api.gd").WORLD_SCENE

const DEFAULT_CARDS_DIR := "res://temp/pb10a/cards"
const DEFAULT_JSON := "res://temp/pb10a/cards.json"
const CHANNELS: Array[String] = ["", "_glow", "_night"]
const CHANNEL_NAMES: Array[String] = ["albedo", "glow", "night"]
const CARD_Z := 0.6            # 前排台面站位（生产前排默认 z，见 hd2d_front_row）
const GAP_CELLS := 1.0         # 相邻样卡间距（格）
const SETTLE_BUILD := 1.2
const SETTLE_CAM := 0.4
const SHOT_PX := Vector2i(1920, 1080)

var _cards_dir := DEFAULT_CARDS_DIR
var _json_path := DEFAULT_JSON
var _out_dir := ""
var _tag := ""
var _zooms: Array[float] = [1.0, 2.0]
var _lineup_zoom := 0.5
var _check := false
var _only := ""               # --only=<子串,…>：只跑这几张卡（单卡量测用；空 = 全部）

var _fails: Array = []
var _w: Node3D = null
var _meta: Array = []          # cards.json 条目（按画面宽升序）
var _tex: Dictionary = {}      # 卡名 -> [albedo, glow, night]（导入产物）
var _xs: Dictionary = {}       # 卡名 -> 卡中心 x（格）
var _shot_paths: Array = []


func _ready() -> void:
	var headless := DisplayServer.get_name() == "headless"
	_parse_args()
	if not headless:
		if not _out_dir.is_empty():
			DirAccess.make_dir_recursive_absolute(_out_dir)
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		await _ensure_window_px(SHOT_PX)
	_meta = _read_meta()
	if _meta.is_empty():
		_fail("没有读到卡元数据：%s" % _json_path)
		_finish(headless)
		return
	_report_ctex()
	_w = _build_world()
	await _settle(SETTLE_BUILD)
	_freeze_time_noise()
	# 显存基线：世界自己的贴图全部就位之后
	var mem_before := _tex_mem()
	await _load_textures()
	await get_tree().process_frame
	await get_tree().process_frame
	var mem_after := _tex_mem()
	# 漂移探针：加载后多等两帧再读一次——差值里混进来的非卡贴图分配会体现为 drift
	await get_tree().process_frame
	await get_tree().process_frame
	var mem_later := _tex_mem()
	_report_textures(mem_before, mem_after, mem_later)
	_inject()
	_place_cards()
	await _settle(SETTLE_CAM)
	if not headless and not _out_dir.is_empty():
		await _shoot()
	_finish(headless)


## 空楼布局的一条街：地面/街宽/天幕/光照/后处理全走生产，楼卡由本探针另行落（4 张样卡）。
## width_cells 取足够宽，让 4 张样卡（合计约 150 格）全在街内、地面铺满。
func _build_world() -> Node3D:
	var w: Node3D = HD2D_WORLD.instantiate()
	w.set("layout_data", {"width_cells": 200.0, "buildings": []})
	add_child(w)
	return w


func _load_textures() -> void:
	var prev := _tex_mem()
	print("[cardprobe] group=%s  逐卡加载增量（诊断用：差值里混入非卡贴图分配时这里会露）" % _tag)
	for m: Dictionary in _meta:
		var card := str(m["card"])
		var arr: Array = []
		for i in CHANNELS.size():
			var res := _res_dir().path_join(card + CHANNELS[i] + ".png")
			var t: Texture2D = null
			if ResourceLoader.exists(res):
				t = load(res) as Texture2D
			_expect(t != null, "%s %s 贴图能从导入产物加载（%s）" % [card, CHANNEL_NAMES[i], res])
			if t != null:
				# 尺寸判据：元数据 px；导入设了 process/size_limit 时按「长边不超过上限」等比缩
				var px_a: Array = m["px"]
				var ew := int(px_a[0])
				var eh := int(px_a[1])
				var lim := _size_limit()
				if lim > 0 and maxi(ew, eh) > lim:
					var k := float(lim) / float(maxi(ew, eh))
					ew = maxi(1, roundi(float(ew) * k))
					eh = maxi(1, roundi(float(eh) * k))
				_expect(absi(t.get_width() - ew) <= 1 and absi(t.get_height() - eh) <= 1,
						"%s %s 尺寸 %dx%d = 期望 %dx%d（元数据 px %s，size_limit=%d）" % [
						card, CHANNEL_NAMES[i], t.get_width(), t.get_height(), ew, eh,
						str(px_a), lim])
			arr.append(t)
		_tex[card] = arr
		await get_tree().process_frame
		await get_tree().process_frame
		var now := _tex_mem()
		print("[cardprobe] LOAD %-52s dVRAM=%8.3f MB" % [card, (now - prev) / 1e6])
		prev = now


## 把样卡条目与导入贴图注入生产装配链：
##   · w._cards[卡]  = cards.json 条目（_spawn_card / _cw / 接地影都查这本）；
##   · w._tex_cache[三条工作区路径] = 导入产物（否则 _tex_abs 会退回直读 PNG、绕过导入）；
##   · w.cards._card_pad_cache[卡] = 源图扫描出来的 base_cut（样图不在生产卡目录，检索链找不到图）。
func _inject() -> void:
	for m: Dictionary in _meta:
		var card := str(m["card"])
		_w._cards[card] = m
		var base: String = _w._temp + _w.CARD_DIR + card
		var arr: Array = _tex[card]
		for i in CHANNELS.size():
			if arr[i] != null:
				_w._tex_cache[base + CHANNELS[i] + ".png"] = arr[i]
		_w.cards._card_pad_cache[card] = _base_cut(_res_dir().path_join(card + ".png"))


## 一排样卡：按画面宽升序从左到右铺在台面上（z=CARD_Z，地面标高 = 台面 PLAT_H）
func _place_cards() -> void:
	var total := GAP_CELLS * float(_meta.size() - 1)
	for m: Dictionary in _meta:
		total += float(m["units"][0]) * _w.S
	var cx := -total * 0.5
	for m: Dictionary in _meta:
		var card := str(m["card"])
		var cw: float = float(m["units"][0]) * _w.S
		var x: float = cx + cw * 0.5
		_xs[card] = x
		var mi: MeshInstance3D = _w.cards._spawn_card(card, x, CARD_Z, false, _w.PLAT_H)
		_expect(mi != null, "落卡 %s" % card)
		if mi != null:
			_w.cards._spawn_building_shadow(card, x, mi)
		cx += cw + GAP_CELLS


func _shoot() -> void:
	print("[cardprobe] 出图：%s（tag=%s）" % [_out_dir, _tag])
	for z: float in _zooms:
		_w.set_cam_zoom(z)
		for m: Dictionary in _meta:
			var card := str(m["card"])
			_w.set_cam_x(float(_xs[card]))
			await _settle(SETTLE_CAM)
			await _shot("%s_%s_z%s" % [_tag, card, _zoom_tag(z)])
	if _lineup_zoom > 0.0:
		_w.set_cam_zoom(_lineup_zoom)
		_w.set_cam_x(0.0)
		await _settle(SETTLE_CAM)
		await _shot("%s_lineup_z%s" % [_tag, _zoom_tag(_lineup_zoom)])
	for p: String in _shot_paths:
		print("[cardprobe] SHOT ", p)


# ────────────────────────────── 量测 ──────────────────────────────

## 12 张导入产物的磁盘大小：读各自 .import 的 dest_files（ctex 的哈希名只有它知道；
## 显存压缩那几档是分平台多份——`path.s3tc` 之类——全算进包体）
func _report_ctex() -> void:
	var total := 0
	print("[cardprobe] group=%s  ctex 磁盘产物" % _tag)
	for m: Dictionary in _meta:
		var card := str(m["card"])
		for i in CHANNELS.size():
			var res := _res_dir().path_join(card + CHANNELS[i] + ".png")
			var paths := _ctex_paths(res)
			var sz := 0
			if paths.is_empty():
				_fail("ctex 缺失（未导入？）: %s" % res)
			for ctex: String in paths:
				var fa := FileAccess.open(ctex, FileAccess.READ)
				sz += fa.get_length() if fa != null else 0
			total += sz
			print("[cardprobe] CTEX %-52s %-6s %8.3f MB (%d 份)" % [card, CHANNEL_NAMES[i],
				sz / 1e6, paths.size()])
	print("[cardprobe] CTEX_TOTAL %.3f MB" % (total / 1e6))


## 逐张报真加载到的格式/尺寸/mip，并按格式算理论字节；末尾报显存差值
func _report_textures(mem_before: int, mem_after: int, mem_later: int) -> void:
	var expect := 0
	var expect_known := true
	var mip_on := _mip_enabled()
	print("[cardprobe] group=%s  贴图实况（格式决定显存口径）" % _tag)
	for m: Dictionary in _meta:
		var card := str(m["card"])
		var arr: Array = _tex[card]
		var fmts: Array = []
		for i in CHANNELS.size():
			var t: Texture2D = arr[i]
			if t == null:
				continue
			fmts.append(t.get_format())
			var b := _tex_bytes(t.get_width(), t.get_height(), t.get_format(),
					_full_levels(t.get_width(), t.get_height()) if mip_on else 1)
			if b < 0:
				expect_known = false
			else:
				expect += b
			print("[cardprobe] TEX  %-52s %-6s %5dx%-5d fmt=%-12s mipmap=%s ~%7.3f MB" % [
				card, CHANNEL_NAMES[i], t.get_width(), t.get_height(),
				_fmt_name(t.get_format()), "on" if mip_on else "off", maxf(b, 0) / 1e6])
		var uniq := {}
		for f: int in fmts:
			uniq[f] = true
		_expect(uniq.size() <= 1, "%s 三通道格式一致（实得 %s）" % [card, str(fmts)])
	var delta := mem_after - mem_before
	var drift := mem_later - mem_after
	print("[cardprobe] VRAM before=%.3f MB after=%.3f MB delta=%.3f MB drift=%.3f MB | 按格式理论=%.3f MB (%s)" % [
		mem_before / 1e6, mem_after / 1e6, delta / 1e6, drift / 1e6, expect / 1e6,
		"已算" if expect_known else "含未知格式"])
	if delta > 0:
		# 容差带 [0.9, 1.5]：无损档实测 ≈ 块数学（+2%），显存压缩档实测高 15~20%
		# （RD 逐纹理分配的块对齐/填充，drift 恒 0，属引擎计数口径而非卡贴图本身）
		_expect(delta >= expect * 0.9 and delta <= expect * 1.5,
				"显存差值在格式理论值 ±50%% 带内（实得 %.2f MB，理论 %.2f MB）" % [delta / 1e6, expect / 1e6])
	else:
		print("[cardprobe] （纹理显存差值读不到——headless dummy 渲染器；以带窗那轮 shot.sh 为准）")


## 导入参数里的进程尺寸上限（process/size_limit；0 = 不缩）
func _size_limit() -> int:
	var fa := FileAccess.open(ProjectSettings.globalize_path(
			_res_dir().path_join(str(_meta[0]["card"]) + ".png.import")), FileAccess.READ)
	if fa == null:
		return 0
	var text := fa.get_as_text()
	fa.close()
	for ln: String in text.split("
"):
		if ln.begins_with("process/size_limit="):
			return int(ln.get_slice("=", 1))
	return 0


## 导入参数里的 mipmap 开关（CompressedTexture2D.get_mipmap_count 在 VRAM 压缩档恒报 0，
## 不能拿来判 mip；直接读页面自带的 .import）
func _mip_enabled() -> bool:
	var fa := FileAccess.open(ProjectSettings.globalize_path(
			_res_dir().path_join(str(_meta[0]["card"]) + ".png.import")), FileAccess.READ)
	if fa == null:
		return false
	var text := fa.get_as_text()
	fa.close()
	return text.contains("mipmaps/generate=true")


## 完整 mip 链层数（逐层折半到 1×1）
static func _full_levels(w: int, h: int) -> int:
	var levels := 1
	while w > 1 or h > 1:
		w = maxi(w >> 1, 1)
		h = maxi(h >> 1, 1)
		levels += 1
	return levels


func _tex_mem() -> int:
	return int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED))


## 一张导入贴图占的纹理显存（含 mip 链）。未知格式返回 -1。
## 块压缩按 4×4 块对齐到 4 的倍数（块格式的尺寸约束），mip 逐层向下折半。
func _tex_bytes(w: int, h: int, fmt: int, levels: int) -> int:
	var block := 1
	var bpp := 4.0
	if fmt == Image.FORMAT_RGBA8:
		block = 1
		bpp = 4.0
	elif fmt == Image.FORMAT_DXT1 or fmt == Image.FORMAT_ETC2_RGB8 \
			or fmt == Image.FORMAT_BPTC_RGBFU:
		block = 4
		bpp = 0.5
	elif fmt == Image.FORMAT_DXT5 or fmt == Image.FORMAT_DXT3 \
			or fmt == Image.FORMAT_BPTC_RGBA or fmt == Image.FORMAT_ETC2_RGBA8 \
			or fmt == Image.FORMAT_DXT5_RA_AS_RG:
		block = 4
		bpp = 1.0
	else:
		return -1
	var total := 0.0
	for i in levels:
		var lw := maxi(w >> i, 1)
		var lh := maxi(h >> i, 1)
		var pw := int(ceil(float(lw) / float(block))) * block
		var ph := int(ceil(float(lh) / float(block))) * block
		total += float(pw * ph) * bpp
	return int(total)


static func _fmt_name(fmt: int) -> String:
	match fmt:
		Image.FORMAT_RGBA8: return "RGBA8"
		Image.FORMAT_DXT1: return "DXT1"
		Image.FORMAT_DXT3: return "DXT3"
		Image.FORMAT_DXT5: return "DXT5"
		Image.FORMAT_BPTC_RGBA: return "BPTC"
		Image.FORMAT_BPTC_RGBFU: return "BPTC_FU"
		Image.FORMAT_ETC2_RGBA8: return "ETC2_RGBA"
		Image.FORMAT_ETC2_RGB8: return "ETC2_RGB"
		Image.FORMAT_DXT5_RA_AS_RG: return "DXT5_RA_RG"
		_: return "fmt%d" % fmt


## .import 的 dest_files（ctex 落点；显存压缩按平台可能多份）→ 绝对路径；读不到返回空数组
func _ctex_paths(res_png: String) -> PackedStringArray:
	var out := PackedStringArray()
	var fa := FileAccess.open(ProjectSettings.globalize_path(res_png + ".import"), FileAccess.READ)
	if fa == null:
		return out
	var lines := fa.get_as_text().split("\n")
	fa.close()
	for ln: String in lines:
		var line := ln.strip_edges()
		if not line.begins_with("dest_files="):
			continue
		for q: String in line.split("\""):
			if q.begins_with("res://") and q.ends_with(".ctex"):
				out.append(ProjectSettings.globalize_path(q))
	return out


# ────────────────────────────── 元数据 / 落位 ──────────────────────────────

func _read_meta() -> Array:
	var arr: Variant = JSON.parse_string(_read_text(_json_path))
	if not arr is Array:
		_fail("cards.json 解析失败: %s" % _json_path)
		return []
	var out: Array = []
	for c: Variant in arr:
		if _only.is_empty():
			out.append(c)
		else:
			for pat: String in _only.split(","):
				if str(c["card"]).contains(pat.strip_edges()):
					out.append(c)
					break
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["units"][0]) < float(b["units"][0]))
	return out


## 卡底透明留白占比：同生产 `hd2d_cards._card_base_cut` 的 alpha 自底向上扫描
## （阈值 16、上限 0.3），源图直接读——四组导入参数下卡位/裁切因此完全一致
func _base_cut(res_png: String) -> float:
	var img := Image.new()
	if img.load(ProjectSettings.globalize_path(res_png)) != OK:
		return 0.0
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	var h := img.get_height()
	var data := img.get_data()
	var row_bytes := img.get_width() * 4
	var y := h - 1
	while y >= 0:
		var row0 := y * row_bytes
		var hit := false
		for i in range(3, row_bytes, 4):
			if data[row0 + i] > 16:
				hit = true
				break
		if hit:
			break
		y -= 1
	return clampf(float(h - 1 - y) / float(h), 0.0, 0.3)


# ────────────────────────────── 杂项 ──────────────────────────────

func _parse_args() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--cards="):
			_cards_dir = a.get_slice("=", 1)
		elif a.begins_with("--json="):
			_json_path = a.get_slice("=", 1)
		elif a.begins_with("--out="):
			_out_dir = a.get_slice("=", 1).replace("\\", "/")
		elif a.begins_with("--tag="):
			_tag = a.get_slice("=", 1)
		elif a.begins_with("--zoom="):
			_zooms = []
			for z: String in a.get_slice("=", 1).split(","):
				_zooms.append(float(z))
		elif a.begins_with("--lineup="):
			_lineup_zoom = float(a.get_slice("=", 1))
		elif a.begins_with("--only="):
			_only = a.get_slice("=", 1)
		elif a == "--check":
			_check = true
	if _tag.is_empty():
		_tag = "group"


## res:// 目录（--cards 允许给绝对路径；只有 res:// 内的文件才会被 Godot 导入）
func _res_dir() -> String:
	if _cards_dir.begins_with("res://"):
		return _cards_dir
	var root := ProjectSettings.globalize_path("res://").replace("\\", "/")
	var p := _cards_dir.replace("\\", "/")
	if p.begins_with(root):
		return "res://" + p.substr(root.length())
	_fail("--cards 不在 res:// 内，Godot 不会导入它：%s" % _cards_dir)
	return _cards_dir


## 冻结两处随真实时间走的画面因素（胶片颗粒种子、云牌漂移）——跨组逐像素对照的前提
func _freeze_time_noise() -> void:
	var layer: Node = get_tree().get_first_node_in_group("post_process_layer")
	if layer != null:
		layer.set_process(false)
		layer._mat.set_shader_parameter("time_seed", 0.0)
	if _w._cloud_root != null:
		_w._cloud_root.set_process(false)


func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := _out_dir.path_join(shot_name + ".png")
	if img.save_png(path) != OK:
		_fail("截图失败 %s" % path)
	else:
		_shot_paths.append(path)


static func _zoom_tag(z: float) -> String:
	return str(int(z)) if is_equal_approx(z, floor(z)) else ("%.2f" % z).trim_suffix("0")


## 把窗口内容区钉到目标像素（验收图须精确 1920×1080）：先按目标设窗，再按实测视口与
## 窗口尺寸差（标题栏等装饰）补差重设，两帧落地（同 city_live_shot 的做法）
func _ensure_window_px(target: Vector2i) -> void:
	DisplayServer.window_set_size(target)
	await _settle(0.2)
	var vp := get_viewport().get_visible_rect().size
	var decor := Vector2i(DisplayServer.window_get_size()) - Vector2i(vp)
	if decor != Vector2i.ZERO:
		DisplayServer.window_set_size(target + decor)
		await _settle(0.2)


func _finish(headless: bool) -> void:
	if _check:
		for f: String in _fails:
			print("[cardprobe] [FAIL] ", f)
		print("[cardprobe] 自检: %s" % ("通过" if _fails.is_empty() else "%d 项不过" % _fails.size()))
	else:
		if not _fails.is_empty():
			for f: String in _fails:
				print("[cardprobe] [WARN] ", f)
		print("[cardprobe] 完成（未开 --check，%d 项待确认）" % _fails.size())
	if _w != null:
		remove_child(_w)
		_w.free()
		_w = null
	get_tree().quit(1 if (_check and not _fails.is_empty()) else 0)


func _expect(ok: bool, what: String) -> void:
	if not ok:
		_fail(what)


func _fail(what: String) -> void:
	_fails.append(what)
	push_error("[cardprobe] 不过: " + what)


func _settle(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func _read_text(p: String) -> String:
	var fa := FileAccess.open(p, FileAccess.READ)
	return "" if fa == null else fa.get_as_text()
