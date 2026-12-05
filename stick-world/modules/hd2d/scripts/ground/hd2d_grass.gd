extends RefCounted
## hd2d_grass.gd —— HD-2D 草地域组件（hd2d_world 职责拆分）。
##
## 职责：草地地面——地皮铺设与材质。城市场景（城外 + 墙内后田）铺花海草甸大图
## （MEADOW_TEX，自带宏观色团，直接铺）；战场/资源图铺秋草皮（运行时合成翻转变体
## 宏图 + 粗糙度）。材质世界锚定三平面 UV，跨面无缝续接。几何归本组件、
## 相机取景与地面分带常量归门面。
##
## 野外秋草皮治"平铺重复"的三层（创始人 2026-11-25：草地主要是重复频率高——运行时
## 程序化生成材质、粗糙度贴图接上；城市草甸的大图自带这三层）：
##   1. 底图用高清源 src/grass_alb.png（512；游戏档 128 仅兜底）——草叶与小花笔触保真；
##   2. 运行时拼「翻转变体宏图」：同一张底图按随机镜像 + 旋转 90° 拼成 4×4 大图，
##      强制相邻格朝向不同——花簇这类识别性纹样不再落在规则点阵上，平铺周期 ×4。
##      镜像/旋转不破坏无缝性（四边周期匹配在任一朝向下仍成立），也不改色——
##      逐格调亮度会在格边露出接缝，大尺度明暗另走第 3 层；
##   3. 粗糙度贴图由宏图亮度运行时派生（亮处略光滑），并叠一层大周期明暗
##      （脏旧遮罩）给整片草地起伏——周期与宏图周期互质，两级不相干。

var w: Node3D = null   # 门面回引（_ready 注入；禁循环 preload 故不标门面类型）

## 草皮平铺周期（格/张底图）：高清底图一张铺 8 格——草叶/小花笔触尺度与认可口径
## 一致（旧 128 档同周期）
const TILE := 8.0
## 宏图拼格数（每边）：平铺周期 ×4
const MACRO_CELLS := 4
## 宏图整张的世界周期（格）= 底图周期 × 拼格数——UV 缩放按整张宏图算，不是按单张底图
const PERIOD := TILE * MACRO_CELLS
## 野外草皮的宏图周期（格）：野外镜头更远、草花要能读出来，单图铺 16 格而不是 8
const WILD_PERIOD := 64.0
## 翻转变体种数：4 个 90° 旋转 × 是否镜像
const ORIENTATIONS := 8
## 拼图随机种子（固定：宏图逐次启动同构，截图可比对）
const QUILT_SEED := 20261125
## 粗糙度派生图边长（px）：宏图缩到此边长取亮度
const ROUGH_SIZE := 256
## 粗糙度映射 r = (亮度 − 0.5) × 对比 + 0.5 + 基准；高清底图亮度均值 0.44、σ 0.085
## → r 均值 ≈ 0.93、σ ≈ 0.04（亮处略光滑，幅度压在"隐约起绒"档）
const ROUGH_CONTRAST := 0.5
const ROUGH_BRIGHT := 0.459
## 城外/后田草甸（仅城市场景）：64 格周期的大图自带宏观色团与草丛笔触
## （tools/dev/outdoor_ground_paint.py paint_meadow，落盘时已预转线性编码），直接铺、不拼
## 翻转变体宏图、不叠脏旧层。城墙内外的后田/城外是同一张草，不出现两套草色；
## 城外远景的草坡边层（hd2d_wild_backdrop.OUTSIDE_SPECS）也读这张图，地面接进远景
## 不出色阶。战场/资源图维持野外秋草皮 + 脏旧层（与野外花坡 matte 同一套口径）
const MEADOW_TEX := "res://modules/hd2d/assets/tex/proto_hd2d/wild/meadow_alb.png"
const MEADOW_TILE := 64.0
## 草地大尺度明暗周期（格）：远大于宏图周期（32 格）——读作地势起伏而非又一层平铺
const WEAR_TILE := 96.0
## 明暗层色（暗绿：草地阴影带绿意，纯黑会发灰发脏）
const WEAR_COLOR := Color(0.13, 0.19, 0.10)

## 草皮材质（本世界内合成一次，各草面共用——同一材质才保证跨面连续）
var _mat: StandardMaterial3D = null


## 铺草（门面建地时调一次）：
##   battlefield = 全幅单面（z 0~近端 210，铺到缩放下限档的屏底之外）；
##   否则 = 街景：全幅草底层（远端 far_z → 道路带近端 BAND_ROAD.y，y=0）+ 墙外
##   远景草带两条（墙线 wx 以外至 far_x，z far_z → 路肩前缘，台面标高 far_y）。
## 城内段由石板台面/远景石板带压在草底层之上，本组件不铺。
func build(battlefield: bool, far_z: float, far_x: float, far_y: float,
		wx: float, field_z: float = 0.0) -> void:
	# 草皮统一用野外秋草（T8 认可档）：城内草底被石板/路面压住不可见，城外的
	# 墙外草带与城外大地就是这张图——不再出现"城内绿草、城外亮绿"两套色。
	var tex_name := "grass_wild_alb_128.png"
	var tint: Color = Color(1.0, 0.96, 0.88)
	# 近端一律铺到 210 格：城市场景的镜头在低缩放档会看到 z≈46 以外，
	# 旧口径只铺到路带近端会在屏底露一条"地面断口"黑带。
	var near_z := 210.0
	_add_plane(tex_name, 0.0, 600.0, far_z, near_z, 0.0, tint)
	if battlefield:
		_add_wear(600.0, far_z, near_z)
		return
	# 墙内后田：后巷（field_z）之后到墙脚（far_z）是草甸，抬到台面标高——
	# 与 bg3 楼根后的石板同一水平面续接，墙脚与楼群之间露出成片空地
	if field_z > far_z:
		_add_plane(tex_name, 0.0, wx * 2.0, far_z, field_z, far_y + 0.012, tint)
	var strip_w: float = far_x - wx
	_add_plane(tex_name, (wx + far_x) * 0.5, strip_w, far_z, w.BAND_SIDEWALK.x, far_y, tint)
	_add_plane(tex_name, -(wx + far_x) * 0.5, strip_w, far_z, w.BAND_SIDEWALK.x, far_y, tint)


## 草皮材质公开口（兜底大地皮等门面直建的面复用——同材质才跨面连续）
func material() -> StandardMaterial3D:
	if _mat == null:
		_mat = _build_material()
	return _mat


func _add_plane(tex_name: String, cx: float, width: float, z0: float, z1: float,
		y: float, tint: Color) -> void:
	# 小地图地表账本与面几何走地面域同一出口；材质换成草皮合成材质
	w.ground._add_ground_plane_at(tex_name, cx, width, z0, z1, y, TILE, tint, material())


## 草皮材质：宏图反照率 + 派生粗糙度；世界锚定三平面（UV1/UV2 同参——粗糙度采样
## 用哪套 UV 都与反照率同一网格）
func _build_material() -> StandardMaterial3D:
	var gm := StandardMaterial3D.new()
	var meadow: Texture2D = load(MEADOW_TEX) if not w.battlefield else null
	if meadow != null:
		gm.albedo_texture = meadow
		gm.roughness = 1.0
		gm.metallic_specular = 0.0
		gm.uv1_scale = Vector3.ONE / MEADOW_TILE
		gm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		gm.uv1_triplanar = true
		gm.uv1_world_triplanar = true
		return gm
	# 战场 / 草甸缺图时退回旧草皮：拼翻转变体宏图
	var period: float = WILD_PERIOD if w.battlefield else PERIOD
	# 野外秋草与战场/城外同一张源图（城内草底不可见；口径见 build 注释）
	var base: Texture2D = load(
			"res://modules/hd2d/assets/tex/proto_hd2d/wild/grass_wild_alb.png")
	if base == null:
		base = w._tex_abs_soft(w._temp + w.GROUND_DIR + "src/grass_alb.png")
	if base == null:
		base = w._tex_abs(w._temp + w.GROUND_DIR + "grass_alb_128.png")
	var macro: Image = _quilt(base)
	# 诊断口（STICK_HD2D_GRASS_DUMP=<绝对路径.png>）：把运行时合成的宏图落盘肉眼核对
	var dump: String = OS.get_environment("STICK_HD2D_GRASS_DUMP")
	if macro != null and not dump.is_empty():
		macro.save_png(dump)
	if macro != null:
		# 粗糙度取无 mip 的原始像素派生；宏图最后再生成 mip 链
		var rgh := _roughness(macro.duplicate())
		macro.generate_mipmaps()
		var alb := ImageTexture.create_from_image(macro)
		gm.albedo_texture = alb
		if rgh != null:
			gm.roughness_texture = rgh
			gm.roughness = 1.0
			gm.uv2_triplanar = true
			gm.uv2_world_triplanar = true
			gm.uv2_scale = Vector3.ONE / period
	elif base != null:
		gm.albedo_texture = base
	if gm.roughness_texture == null:
		gm.roughness = 0.95
	gm.albedo_color = Color.WHITE
	gm.uv1_triplanar = true
	gm.uv1_world_triplanar = true
	gm.uv1_scale = Vector3.ONE / period
	gm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return gm


## 翻转变体宏图：底图 → MACRO_CELLS² 张拼图（无 mip；mip 由调用方在派生粗糙度后
## 生成）。相邻格朝向必不同（左邻/上邻排除），排除后无解的死循环用「顺推到下一个
## 可用朝向」兜底。底图缺失返回 null。
func _quilt(base: Texture2D) -> Image:
	if base == null:
		return null
	var src: Image = base.get_image()
	if src == null:
		return null
	if src.is_compressed():
		src.decompress()
	# 导入档开了 mipmap 时 get_data() 会带上 mip 链；下面按单层尺寸
	# create_from_data 只认 base level，不先清掉会拼出黑图（野外草皮实测）。
	if src.has_mipmaps():
		src.clear_mipmaps()
	var tw: int = src.get_width()
	var th: int = src.get_height()
	var out := Image.create(tw * MACRO_CELLS, th * MACRO_CELLS, false, src.get_format())
	var rng := RandomNumberGenerator.new()
	rng.seed = QUILT_SEED
	var prev_row: Array = []
	for cy in MACRO_CELLS:
		var left := -1
		var row: Array = []
		for cx in MACRO_CELLS:
			var top: int = int(prev_row[cx]) if not prev_row.is_empty() else -1
			var o: int = rng.randi_range(0, ORIENTATIONS - 1)
			while o == left or o == top:
				o = (o + 1) % ORIENTATIONS
			var cell := Image.create_from_data(tw, th, false, src.get_format(), src.get_data())
			for r in o % 4:
				cell.rotate_90(CLOCKWISE)
			if o >= 4:
				cell.flip_y()
			out.blit_rect(cell, Rect2i(0, 0, tw, th), Vector2i(cx * tw, cy * th))
			row.append(o)
			left = o
		prev_row = row
	return out


## 粗糙度派生图：宏图（无 mip 原图）缩到 ROUGH_SIZE 取亮度 → 明暗映射到 0.9 上下的
## 粗糙度带。入参图像由调用方交出所有权（本函数就地改写）
func _roughness(img: Image) -> ImageTexture:
	img.resize(ROUGH_SIZE, ROUGH_SIZE, Image.INTERPOLATE_BILINEAR)
	img.convert(Image.FORMAT_L8)
	img.adjust_bcs(ROUGH_BRIGHT, ROUGH_CONTRAST, 1.0)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## 草地大尺度明暗：脏旧遮罩拉到 WEAR_TILE 周期、暗绿低强度压在草面上
## （遮罩缺图则整层不建，草地维持原样）。y = 草面上方的防共面偏移
func _add_wear(width: float, z0: float, z1: float) -> void:
	var mask: Texture2D = w._tex_abs_soft(w._temp + w.GROUND_DIR + "wear_mask.png")
	var depth: float = z1 - z0
	if mask == null or depth <= 0.0:
		return
	var pm := PlaneMesh.new()
	pm.size = Vector2(width, depth)
	var mi := MeshInstance3D.new()
	mi.mesh = pm
	mi.position = Vector3(0.0, 0.001, (z0 + z1) * 0.5)
	var gm := StandardMaterial3D.new()
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.albedo_color = WEAR_COLOR
	gm.albedo_texture = mask
	gm.uv1_triplanar = true
	gm.uv1_world_triplanar = true
	gm.uv1_scale = Vector3.ONE / WEAR_TILE
	gm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mi.material_override = gm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.name = "MeadowWear"
	w._ground_root.add_child(mi)
