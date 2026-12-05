extends RefCounted
## hd2d_ground.gd —— HD-2D 地面域组件（hd2d_world 职责拆分）。
##
## 职责：一切贴地几何与地面语义——分带地皮铺设（世界锚定三平面 UV 单一出口
## _add_ground_plane_at）、台面前缘镶边（_add_platform/_kerb_run 倒角长条石，
## 门口路缘开口处断开换落坡石 _kerb_ramp）、门前短径、台面/台后地面抬升语义
## （get_ground_lift_world/px，角色与 2D 画布共用的同一口径）、小地图地表色账本
## （_ground_strips，按铺设顺序记账）。
## 地面分段铺什么铺哪（建世界 / 运行期重建的地面编排段）归布局场景域
## （placer/hd2d_layout_scene.gd）；单块地皮的材质与 UV 归本组件。
##
## 约定：w = 宿主门面（hd2d_world）回引，_ready 时注入；组件间经 w 互访成员属
## 模块内部自由域，模块对外契约仍只有 modules/hd2d/api.gd 的 duck 面。

var w: Node3D = null   # 门面回引（_ready 注入；禁循环 preload 故不标门面类型）

## 倒角长条石截面顶缘削角（格）：棱线吃光用
const KERB_CHAMFER := 0.08
## 路缘踏面过渡带（格）：石坎顶面不是数学阶跃。角色一只脚掌约 0.3 格宽，
## 跨缘时脚底标高在这段内平滑抬升，避免 z<front 一瞬间整个人跳 PLAT_H。
const KERB_BLEND := 0.34

const Hd2dGroundDressing := preload("res://modules/hd2d/scripts/ground/hd2d_ground_dressing.gd")

## 地面条带账本（小地图地表色数据源）：_add_ground_plane_at 每次铺地追加
## [cx 格, width 格, 纹理名, 染色]。按铺设顺序记录 = 叠色顺序（后铺者压前），
## 小地图照原顺序重放即得"主街石板、城外草地"的实际地表分布。
var _ground_strips: Array = []


## 地面采样（角色 / 2D 画布 / 程序化姿态求值器共用的唯一口径）。
##
## 旧实现是 `z < front ? PLAT_H : 0` 的阶跃：角色跨路缘的那一帧整个人瞬移
## 0.65 格（≈17px），既穿石坎又会造成可见跳变。现在在路缘前后 KERB_BLEND
## 内用 smoothstep 连续抬升，并给出踏面法线供脚掌贴平。
##
## 返回 {height: float(格), normal: Vector2, kerb: bool, t: float}；
## 2D 约定 y 向下，水平地面法线 = (0,-1)。
func get_ground_sample(x: float, z: float) -> Dictionary:
	var flat := {"height": 0.0, "normal": Vector2(0.0, -1.0), "kerb": false, "t": 0.0}
	if w == null or w.battlefield or w.resource_field:
		return flat
	var front: float = w.BAND_SIDEWALK.y
	if absf(x) > w._wall_x():
		return flat
	var t := clampf((front + KERB_BLEND * 0.5 - z) / KERB_BLEND, 0.0, 1.0)
	var eased := t * t * (3.0 - 2.0 * t)
	var slope := 0.0
	if t > 0.0 and t < 1.0:
		slope = w.PLAT_H * 6.0 * t * (1.0 - t) / KERB_BLEND
	var n := Vector2(-slope, -1.0).normalized() if slope > 0.0 else Vector2(0.0, -1.0)
	return {
		"height": w.PLAT_H * eased,
		"normal": n,
		"kerb": t > 0.0 and t < 1.0,
		"t": t,
	}


## 地面世界抬升（格）：台面/台后城内地面比街面高 PLAT_H。保留旧签名，
## 实现改为消费 get_ground_sample，避免两处口径再次分叉。
func get_ground_lift_world(x: float, z: float) -> float:
	return float(get_ground_sample(x, z)["height"])


## 2D 画布域抬升（px，zoom=1 基准）：世界抬升 × 24 × cosθ——与角色 billboard
## 脚底抬升同源同值，宿主 remap_fx_pos 消费，青箱/FX/黄线随之贴到抬升后的地面
func get_ground_lift_px(x_px: float, y_px: float) -> float:
	var z: float = Hd2dPlacement.ground_z(y_px)
	return get_ground_lift_world(x_px / 24.0, z) * 24.0 * cos(deg_to_rad(w.TILT_DEG))


## 铺地皮面（世界锚定三平面 UV）。tex_name = 游戏档贴图名（ground_tiles/ 下）；
## mat 非空 = 调用方自带材质（如草皮合成材质），跳过本函数的材质装配。
func _add_ground_plane_at(tex_name: String, cx: float, width: float,
		z0: float, z1: float, y: float, tile: float, tint: Color,
		mat: Material = null) -> void:
	var depth := z1 - z0
	if depth <= 0.0:
		return
	var pm := PlaneMesh.new()
	pm.size = Vector2(width, depth)
	var mi := MeshInstance3D.new()
	mi.mesh = pm
	mi.position = Vector3(cx, y, (z0 + z1) * 0.5)
	# 地皮只受影不投影：台面/路面是水平大面，默认投影会把自身下方路面压出
	# 一条沿台沿的硬黑带（创始人 2026-12-02「地板转折生硬」的根因之一）。
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if mat == null:
		mi.material_override = _plane_material(tex_name, tile, tint)
	else:
		mi.material_override = mat
	mi.name = "Seg_" + tex_name.get_basename()
	w._ground_root.add_child(mi)
	# 小地图地表账本（格口径；消费见门面 get_minimap_layout）
	_ground_strips.append([cx, width, tex_name, tint])
	w._minimap_layout_cache = {}


## 地面条带账本登记（不铺面）：给不规则轮廓的地皮（如野外土路多边形）补一条
## 地表色记录，小地图仍能画出这块地表。width 取近似横向跨度。
func note_strip(tex_name: String, cx: float, width: float, tint: Color) -> void:
	_ground_strips.append([cx, width, tex_name, tint])
	w._minimap_layout_cache = {}


## 地皮材质（世界锚定三平面 UV）：优先高清 albedo（src/<键>_alb.png = 512），否则
## 退回游戏档贴图；法线只认高清变体（src/<键>_nrm.png / _nrm_512.png）——游戏档
## 128 法线在俯角掠射下会被 mip 糊成噪斑。
## 所有地皮采样同一张全球网格（创始人 2026-09-15：前后景地面必须连续对齐）——
## 同材质跨带无缝续接、缩放全局一致；贴图每 tile 格重复一次，各带 tile 常量即
## 该材质的表观纹样大小
func _plane_material(tex_name: String, tile: float, tint: Color) -> StandardMaterial3D:
	var gm := StandardMaterial3D.new()
	var base := tex_name.get_basename().replace("_128", "")   # 高清图不带 _128 后缀
	var t: Texture2D = w._tex_abs_soft(w._temp + w.GROUND_DIR + "src/" + base + "_alb.png")
	if t == null:
		t = w._tex_abs(w._temp + w.GROUND_DIR + tex_name)
	if t != null:
		gm.albedo_texture = t
	var nt: Texture2D = w._tex_abs_soft(w._temp + w.GROUND_DIR + "src/" + base + "_nrm.png")
	if nt == null:
		nt = w._tex_abs_soft(w._temp + w.GROUND_DIR + "src/" + base + "_nrm_512.png")
	if nt != null:
		gm.normal_enabled = true
		gm.normal_texture = nt
		gm.normal_scale = 1.0
	gm.albedo_color = tint
	gm.roughness = 0.95
	gm.uv1_triplanar = true
	gm.uv1_world_triplanar = true
	gm.uv1_scale = Vector3.ONE / tile
	gm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return gm


## 街面脏旧遮罩的世界锚定平铺周期（格）：遮罩名义 8 格一张，拉大到 16 格——
## 脏旧斑的尺度须明显大于石板/卵石贴图的纹样（5~10 格），才读作"大片地面有明暗"
const WEAR_TILE := 16.0


## 街面脏旧叠加层（单材质质感层次）：在城内石板地面（台面 + 背景地面带）与石板
## 路面上各盖一层不受光的黑色 alpha 混合面，alpha = 管线导出的脏旧遮罩
## （ground_tiles/wear_mask.png，与斑驳乘图同源；生成见 ground_tiles.export_wear_mask）。
##
## 地面仍是"城内一个材质"——本层只做**同一材质内**的大尺度明暗与脏旧变化，打断
## 小贴图周期平铺的均匀感，不引入第二种铺装材质。遮罩各向同性、无方向性，不会叠
## 出横贯的条带（条带图暗带每 tile 复现的教训见门面地面段的注）。走世界锚定三平面
## UV，两块面共用同一张全球网格、跨带连续；小地图地表账不记这一层（地表材质归属
## 不变）。遮罩缺失（未入库）则整层不建，地面维持原样。
func _add_street_wear(width: float, far_z: float, plat_y: float) -> void:
	var mask: Texture2D = w._tex_abs_soft(w._temp + w.GROUND_DIR + "wear_mask.png")
	if mask == null:
		return
	_wear_plane(mask, width, far_z, w.BAND_SIDEWALK.y, plat_y + 0.006)
	_wear_plane(mask, width, w.BAND_ROAD.x, w.BAND_ROAD.y, 0.026)


func _wear_plane(mask: Texture2D, width: float, z0: float, z1: float, y: float) -> void:
	var depth := z1 - z0
	if depth <= 0.0:
		return
	var pm := PlaneMesh.new()
	pm.size = Vector2(width, depth)
	var mi := MeshInstance3D.new()
	mi.mesh = pm
	mi.position = Vector3(0.0, y, (z0 + z1) * 0.5)
	var gm := StandardMaterial3D.new()
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.albedo_color = Color(0.0, 0.0, 0.0, 1.0)
	gm.albedo_texture = mask
	gm.uv1_triplanar = true
	gm.uv1_world_triplanar = true
	gm.uv1_scale = Vector3.ONE / WEAR_TILE
	gm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mi.material_override = gm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.name = "StreetWear"
	w._ground_root.add_child(mi)


## 门前径（创始人 2026-09-14：宏伟建筑门前有特别短的小路接进街道）。
## dc_door_path decal 贴图尚未烘，先用低对比夯土贴条代替（楼脚 → 台肩 → 路面两段）。
## width = 路宽（格，地块 curb_w 或门脸默认 1.6）；road_to = 路面段外端 z；
## front_z = 楼脚基线 z——台面段从楼脚起始（退线深的楼不悬在台面半途）。
## 门口路缘开口的浅支路（最浅 0.3 米级）与完整门前径共用本函数。
func _add_door_path(x: float, width: float = 1.6, road_to: float = 3.4,
		front_z: float = 1.0) -> void:
	# 两段：台面段（楼脚→台肩）+ 路面段（台肩→街面），在路肩石处断开避免穿插。
	# 台面段 y 比接地影（PLAT_H+0.012）高一丝，避免共面 z-fighting。
	var segs := [
		{"z0": front_z + 0.12, "z1": 1.94, "y": w.PLAT_H + 0.022},
		{"z0": 1.96, "z1": road_to, "y": 0.03},
	]
	for s in segs:
		var seg_depth: float = float(s["z1"]) - float(s["z0"])
		if seg_depth <= 0.05:
			continue
		var pm := PlaneMesh.new()
		pm.size = Vector2(width, seg_depth)
		var mi := MeshInstance3D.new()
		mi.mesh = pm
		var gm := StandardMaterial3D.new()
		var t: Texture2D = w._tex_abs(w._temp + w.GROUND_DIR + "rammed_earth_128.png")
		if t != null:
			gm.albedo_texture = t
		gm.albedo_color = Color(0.88, 0.80, 0.66)
		gm.roughness = 0.95
		# 世界锚定 UV（同全球地面网格，夯土 tile=6）
		gm.uv1_triplanar = true
		gm.uv1_world_triplanar = true
		gm.uv1_scale = Vector3.ONE / 6.0
		gm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		mi.material_override = gm
		mi.position = Vector3(x, float(s["y"]), (float(s["z0"]) + float(s["z1"])) * 0.5)
		mi.name = "DoorPath"
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		w._ground_root.add_child(mi)


func _add_platform() -> void:
	# 台肩石坎镶边（台面本体已并入远景地皮同一块面——远景段 flagstone 从
	# 地平线直铺到台面外缘 z=1.95，见门面 _build_world；创始人 2026-09-17：
	# 后景地面与建筑段是一块，代码里同一段面）。此处只负责台面前缘镶边；
	# 门口路缘开口（地块参数 curb_cut）处石坎断开、换落坡石（_kerb_ramp）。
	var wx: float = w._wall_x()
	var cuts: Array = []
	for e_v: Variant in w._door_path_xs:
		if e_v is Dictionary and bool((e_v as Dictionary).get("curb", false)):
			var e: Dictionary = e_v
			cuts.append([float(e["x"]) - float(e["w"]) * 0.5,
					float(e["x"]) + float(e["w"]) * 0.5])
	_kerb_run(-wx, wx, "band_kerb_stone", cuts)
	for c: Array in cuts:
		_kerb_ramp((float(c[0]) + float(c[1])) * 0.5, float(c[1]) - float(c[0]))
	_dress().add_kerb_dressing(wx, cuts)


## 街沿接地收边（路缘草缝/碎石/接触影/湿痕）：实现归子域 hd2d_ground_dressing
func _dress() -> RefCounted:
	var d := Hd2dGroundDressing.new()
	d.w = w
	return d


## 街面湿痕/泥斑（布局场景域在脏旧层之后调；实现在子域）
func _add_damp_patches(wx: float) -> void:
	_dress().add_damp_patches(wx)


## 中心广场铺装（创始人：#2 唯一合法的大空隙）：连续楼排前方的大块铺装，从路肩
## 外缘铺到 plan.plaza.front_z——铺在路面带之上（y 比路面 / 脏旧层高、比门前径低，
## 不抬升行走面也不盖门前径），用干净方板 flagstone + 比街面更亮的 tint 读出
## 「这里是广场」；该段楼 setback 已加大（city_gen_plot / _apply_plots），广场在楼前
## 而不是楼间。
func _add_plaza(x0: float, x1: float, z_front: float) -> void:
	var width: float = x1 - x0
	var depth: float = z_front - w.BAND_SIDEWALK.y
	if width <= 0.1 or depth <= 0.1:
		return
	_add_ground_plane_at("flagstone_128.png", (x0 + x1) * 0.5, width,
		w.BAND_SIDEWALK.y, z_front, 0.028, 3.2, Color(1.10, 1.05, 0.96))


## 原天空贴图剪影板：复用 2D 游戏的 assets/sky/*（SkyDecor 同源），两张不透明
## 剪影 quad（billboard 相机基）立在末层背景之后、底衬远端之前——基线落在地面内，
## 不露"3D 天空直连地面"的缝，楼群缝隙里透出远山/树线。
func _add_sky_backdrop() -> void:
	pass   # 解包山脉/树线剪影板已删（创始人 2026-09-15：assets/sky 贴图是解包素材）——
	# 远景 = 天幕 quad + 底衬远端，背景两层楼群自行遮地平线


## 台肩镶边：沿 [x0,x1) 一排倒角截面长条石（高=深=台面高），逐块长度抖动。
## 无缝+倒角（创始人 2026-09-16）：块间齐缝拼排（留缝会露底）；UV 以世界 x 锚定
## 连续取样，跨块纹样不断开；截面顶面前后缘各削 KERB_CHAMFER 一刀，棱线吃光。
## cuts = 门口路缘开口的 [x0,x1] 列表：这些区间不铺石坎（由 _kerb_ramp 落坡）。
## UV 不能换世界三平面投射：kerb 贴图是条带图（下部石块带/上部夯土带），顶面走
## z 投射会在条带分界处 wrap 穿帮——前/背面 v=世界 y（正落石块带），顶/端面 v
## 走条带窗口（局部 z + 半深，恒在石块带内）。
func _kerb_run(x0: float, x1: float, tex_base: String, cuts: Array = []) -> void:
	var spans: Array = [[x0, x1]]
	for c: Array in cuts:
		var rest: Array = []
		for sp: Array in spans:
			if float(c[1]) <= float(sp[0]) or float(c[0]) >= float(sp[1]):
				rest.append(sp)
				continue
			if float(c[0]) > float(sp[0]):
				rest.append([sp[0], c[0]])
			if float(c[1]) < float(sp[1]):
				rest.append([c[1], sp[1]])
		spans = rest
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260917 + int(x0)
	var t: Texture2D = w._tex_abs_soft(w._temp + w.GROUND_DIR + "src/" + tex_base + "_alb.png")
	if t == null:
		t = w._tex_abs(w._temp + w.GROUND_DIR + tex_base + "_128.png")
	var nt: Texture2D = w._tex_abs_soft(w._temp + w.GROUND_DIR + "src/" + tex_base + "_nrm.png")
	# 整条 run 共享一份材质（UV 已进网格，不再逐块 uv1_scale）
	var gm := StandardMaterial3D.new()
	if t != null:
		gm.albedo_texture = t
	if nt != null:
		gm.normal_enabled = true
		gm.normal_texture = nt
		gm.normal_scale = 1.0
	# 正立面是竖直面：实时光照下与地面几乎垂直，低角度太阳照不到，会压成
	# 一条近黑的横带（创始人 2026-12-02「地板转折生硬」）。台沿石是小尺度
	# 收边件，改无光材质、按贴图原色呈现，只保留接触影层做接地。
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if tex_base != "band_kerb_stone":
		gm.albedo_color = Color(0.86, 0.80, 0.70)        # 土坎：偏夯土色
	else:
		# 石坎压暗一档：与亮石板台面拉开，路缘线才读得出来（不是一条白边）
		gm.albedo_color = Color(1.00, 0.99, 0.96)
	gm.roughness = 0.90
	for sp: Array in spans:
		var x := float(sp[0])
		while x < float(sp[1]) - 0.01:
			var bw: float = minf(rng.randf_range(1.7, 2.6), float(sp[1]) - x)
			var mi := MeshInstance3D.new()
			mi.mesh = _kerb_block_mesh(bw, x + bw * 0.5)
			# 顶面压低一丝（-0.01）避免与台面共面 z-fighting；沿台面前沿镶边
			mi.position = Vector3(x + bw * 0.5, w.PLAT_H * 0.5 - 0.01,
				w.BAND_SIDEWALK.y + w.PLAT_H * 0.35)
			mi.material_override = gm
			mi.name = "PlatRim"
			# 路缘石不投实时影：0.65 格高的石坎在低角度阳光下会在路面拉出一条
			# 硬黑横带（创始人 2026-12-02「地板转折生硬」）。接地感交给
			# KerbContact 贴地渐隐层。
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			w._ground_root.add_child(mi)
			x += bw


## 门口路缘开口的落坡石：比整条石坎矮一截、偏夯土色，铺在缺口里——门口一段不铺满
## 路肩，读作「下坡进院 / 车马道口」，配合门前的浅支路（_add_door_path）。
func _kerb_ramp(cx: float, width: float) -> void:
	if width <= 0.05:
		return
	var box := BoxMesh.new()
	box.size = Vector3(width, w.PLAT_H * 0.8, 1.15)
	var mi := MeshInstance3D.new()
	mi.mesh = box
	var gm := StandardMaterial3D.new()
	var t: Texture2D = w._tex_abs_soft(w._temp + w.GROUND_DIR + "src/band_kerb_stone_alb.png")
	if t == null:
		t = w._tex_abs_soft(w._temp + w.GROUND_DIR + "band_kerb_stone_128.png")
	if t != null:
		gm.albedo_texture = t
	gm.albedo_color = Color(0.86, 0.80, 0.68)
	gm.roughness = 0.92
	gm.uv1_triplanar = true
	gm.uv1_world_triplanar = true
	gm.uv1_scale = Vector3.ONE / 1.2
	mi.material_override = gm
	mi.position = Vector3(cx, w.PLAT_H * 0.4 - 0.01, w.BAND_SIDEWALK.y + 0.12)
	mi.name = "CurbRamp"
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	w._ground_root.add_child(mi)


## 倒角长条石网格：截面六边形（前/背/底全尺寸，顶面前后缘各削 KERB_CHAMFER），
## 沿局部 x ∈ [-bw/2, bw/2] 拉伸；cx_world=摆位中心世界 x（仅 UV 世界锚定用）。
## 绕序：正面=从外侧看逆时针，逐面用叉积核对过。
func _kerb_block_mesh(bw: float, cx_world: float) -> ArrayMesh:
	var ch: float = KERB_CHAMFER
	var hw: float = bw * 0.5
	var h: float = w.PLAT_H * 0.5
	var y0: float = -h
	var y1: float = h
	var z0: float = -h
	var z1: float = h
	var y_off: float = w.PLAT_H * 0.5 - 0.01   # 摆位 y（v 的世界常量项，与摆位式一致）
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var uvy := func(lx: float, ly: float) -> Vector2:
		return Vector2((cx_world + lx) / 1.2, maxf(0.0, (y_off + ly) / 1.2))
	var uvz := func(lx: float, lz: float) -> Vector2:
		return Vector2((cx_world + lx) / 1.2, (lz + h) / 1.2)
	var uvc := func(lz: float, ly: float) -> Vector2:
		return Vector2((lz + h) / 1.2, maxf(0.0, (y_off + ly) / 1.2))
	var quad := func(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3,
			ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2) -> void:
		for p: Array in [[a, ua], [b, ub], [c, uc], [a, ua], [c, uc], [d, ud]]:
			st.set_normal(n)
			st.set_uv(p[1])
			st.add_vertex(p[0])
	# 前/背面（v 随世界 y）→ 顶/底面（条带窗口）→ 前后倒角 → 两端六边形
	quad.call(Vector3(-hw, y0, z1), Vector3(hw, y0, z1), Vector3(hw, y1 - ch, z1),
		Vector3(-hw, y1 - ch, z1), Vector3(0, 0, 1),
		uvy.call(-hw, y0), uvy.call(hw, y0), uvy.call(hw, y1 - ch), uvy.call(-hw, y1 - ch))
	quad.call(Vector3(hw, y0, z0), Vector3(-hw, y0, z0), Vector3(-hw, y1 - ch, z0),
		Vector3(hw, y1 - ch, z0), Vector3(0, 0, -1),
		uvy.call(hw, y0), uvy.call(-hw, y0), uvy.call(-hw, y1 - ch), uvy.call(hw, y1 - ch))
	quad.call(Vector3(-hw, y1, z0 + ch), Vector3(-hw, y1, z1 - ch), Vector3(hw, y1, z1 - ch),
		Vector3(hw, y1, z0 + ch), Vector3(0, 1, 0),
		uvz.call(-hw, z0 + ch), uvz.call(-hw, z1 - ch), uvz.call(hw, z1 - ch), uvz.call(hw, z0 + ch))
	quad.call(Vector3(-hw, y0, z1), Vector3(-hw, y0, z0), Vector3(hw, y0, z0),
		Vector3(hw, y0, z1), Vector3(0, -1, 0),
		uvz.call(-hw, z1), uvz.call(-hw, z0), uvz.call(hw, z0), uvz.call(hw, z1))
	var nc := Vector3(0, 1, 1).normalized()
	quad.call(Vector3(-hw, y1 - ch, z1), Vector3(hw, y1 - ch, z1), Vector3(hw, y1, z1 - ch),
		Vector3(-hw, y1, z1 - ch), nc,
		uvy.call(-hw, y1 - ch), uvy.call(hw, y1 - ch), uvy.call(hw, y1), uvy.call(-hw, y1))
	var nb := Vector3(0, 1, -1).normalized()
	quad.call(Vector3(hw, y1 - ch, z0), Vector3(-hw, y1 - ch, z0), Vector3(-hw, y1, z0 + ch),
		Vector3(hw, y1, z0 + ch), nb,
		uvy.call(hw, y1 - ch), uvy.call(-hw, y1 - ch), uvy.call(-hw, y1), uvy.call(hw, y1))
	# 端面六边形（凸，两 quad 拼）：P0..P5 = 前下→前上斜→顶→背→背下斜→背下
	var hex := [Vector3(0, y0, z1), Vector3(0, y1 - ch, z1), Vector3(0, y1, z1 - ch),
		Vector3(0, y1, z0 + ch), Vector3(0, y1 - ch, z0), Vector3(0, y0, z0)]
	var pt := func(i: int, sx: float) -> Vector3: return hex[i] + Vector3(sx, 0, 0)
	quad.call(pt.call(0, hw), pt.call(5, hw), pt.call(4, hw), pt.call(3, hw), Vector3(1, 0, 0),
		uvc.call(hex[0].z, hex[0].y), uvc.call(hex[5].z, hex[5].y),
		uvc.call(hex[4].z, hex[4].y), uvc.call(hex[3].z, hex[3].y))
	quad.call(pt.call(3, hw), pt.call(2, hw), pt.call(1, hw), pt.call(0, hw), Vector3(1, 0, 0),
		uvc.call(hex[3].z, hex[3].y), uvc.call(hex[2].z, hex[2].y),
		uvc.call(hex[1].z, hex[1].y), uvc.call(hex[0].z, hex[0].y))
	quad.call(pt.call(0, -hw), pt.call(1, -hw), pt.call(2, -hw), pt.call(3, -hw), Vector3(-1, 0, 0),
		uvc.call(hex[0].z, hex[0].y), uvc.call(hex[1].z, hex[1].y),
		uvc.call(hex[2].z, hex[2].y), uvc.call(hex[3].z, hex[3].y))
	quad.call(pt.call(3, -hw), pt.call(4, -hw), pt.call(5, -hw), pt.call(0, -hw), Vector3(-1, 0, 0),
		uvc.call(hex[3].z, hex[3].y), uvc.call(hex[4].z, hex[4].y),
		uvc.call(hex[5].z, hex[5].y), uvc.call(hex[0].z, hex[0].y))
	st.generate_tangents()
	return st.commit()
