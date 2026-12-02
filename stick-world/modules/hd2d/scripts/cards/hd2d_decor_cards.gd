extends RefCounted
## hd2d_decor_cards.gd —— 纯视觉装饰卡子域（hd2d_cards 子域助手）。
##
## 用途：路缘草缝/碎石、野外多层背景（树线/远林）、近景草簇等"只负责画面"的
## 自然物卡——无碰撞、无接地影、不登记内景/占地。材质走卡着色器（日/夜/glow 三通道），
## 背景层另按 Stage 契约做材质空气透视。
##
## 约定：w = 宿主门面（hd2d_world）回引（hd2d_cards 转发时注入）；卡挂调用方给的
## 层根/卡根，材质登记进 w.cards._card_mats（近景）或 _bg_card_mats（背景）。

const Hd2dStageModel := preload("res://modules/hd2d/scripts/depth/hd2d_stage_model.gd")
const Hd2dAtmosphere := preload("res://modules/hd2d/scripts/depth/hd2d_atmosphere.gd")

var w: Node3D = null

## 纯视觉装饰卡（自然物库；无碰撞、无接地影、不登记内景）。
## 用途：路缘草缝/碎石、野外多层背景（树线/远林）与近景草簇——这些卡只负责
## 画面，不参与 _prop_solids / 占地，也不是"摆出来的资源"。
##   stage 空 = 近景装饰（_card_mats，零空气透视，按前排卡吃昼夜档）
##   stage 非空 = 背景层（_bg_card_mats，按 Stage 的 atmos_mix 做材质空气透视，
##                 夜色窗光按后景倍率；所以远景树不会变成黑块，也不会跟前排抢亮）
## parent 非空时挂到调用方的层根（视差层），默认挂卡根。
## 返回卡节点；自然物元数据/贴图缺失返回 null（不崩、不占位）。
func spawn_decor_card(card: String, x: float, z: float, ground: float = 0.0,
		scale: float = 1.0, stage: String = "", parent: Node3D = null) -> MeshInstance3D:
	var meta: Dictionary = w._nature.get(card, {})
	if meta.is_empty():
		push_warning("[hd2d] 无此自然物装饰卡: " + card)
		return null
	var units: Array = meta["units"]
	var q := QuadMesh.new()
	q.size = Vector2(float(units[0]) * w.S, float(units[1]) * w.S)
	var mi := MeshInstance3D.new()
	mi.mesh = q
	var t: float = deg_to_rad(w.TILT_DEG)
	var half: float = float(units[1]) * w.S * 0.5
	# 卡底留白随缩放一起下沉（与道具/自然物卡同公式，保持"卡底贴地"）
	var pad: float = w.cards._card_bottom_pad(card, w._nature, w.NATURE_DIR) * scale
	mi.position = Vector3(x, ground + cos(t) * half * scale - pad,
			z - sin(t) * half * scale)
	mi.basis = w.cards._cam_basis().scaled(Vector3.ONE * scale)
	var m := _decor_material(card, meta, stage)
	if m == null:
		return null
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.name = "Decor_" + card
	(parent if parent != null else w._card_root).add_child(mi)
	return mi


## 装饰卡材质：自然物三通道贴图（日/夜/glow）+ 卡着色器；stage 决定空气透视
## 强度与昼夜账本归属。窗掩码绑黑图——自然物没有窗，避免未绑定采样器行为差异。
func _decor_material(card: String, meta: Dictionary, stage: String) -> ShaderMaterial:
	var base: String = w._temp + w.NATURE_DIR
	var alb: Texture2D = w._tex_abs_soft(base + card + ".png")
	if alb == null:
		push_warning("[hd2d] 装饰卡贴图缺失（跳过）: " + card)
		return null
	var ngt: Texture2D = w._tex_abs_soft(base + card + "_night.png")
	if ngt == null:
		ngt = alb
	var m := ShaderMaterial.new()
	m.shader = w.CARD_SHADER
	m.set_shader_parameter("albedo_tex", alb)
	m.set_shader_parameter("albedo_night_tex", ngt)
	m.set_shader_parameter("glow_tex", w._tex_abs_soft(base + card + "_glow.png"))
	m.set_shader_parameter("window_mask", w._black_mask())
	m.set_shader_parameter("window_lit", 0.0)
	m.set_shader_parameter("window_reveal", 0.0)
	var px: Array = meta.get("px", [128, 128])
	m.set_shader_parameter("tex_px", Vector2(float(px[0]), float(px[1])))
	m.set_shader_parameter("relief", 4.0)
	m.set_shader_parameter("alpha_cut", 0.38)
	m.set_shader_parameter("glow_energy", 0.0)
	m.set_shader_parameter("rough", 1.0)
	m.set_shader_parameter("base_cut", 0.0)
	if stage.is_empty():
		m.set_shader_parameter("tint", Color(1, 1, 1))
		w.cards._card_mats.append(m)
		return m
	# 背景层：tint 取该 Stage 的距离染色；空气透视强度取 Stage 契约
	var li: int = clampi(Hd2dStageModel.DEPTH_ORDER.find(stage) - 4, 0,
			Hd2dAtmosphere.BG_TINTS.size() - 1)
	m.set_shader_parameter("tint", Hd2dAtmosphere.BG_TINTS[li])
	m.set_shader_parameter("atmos_mix", Hd2dStageModel.atmos_mix(stage))
	# 降饱和/压对比随深度档略增：远景剪影靠"去彩 + 抬暗部"融进天
	m.set_shader_parameter("atmos_desat", 0.10 + 0.10 * float(li))
	m.set_shader_parameter("atmos_contrast", 0.08 + 0.08 * float(li))
	m.set_meta("decor_stage", stage)
	w.cards._bg_card_mats.append(m)
	return m
