extends RefCounted
## hd2d_ground_dressing.gd —— 城市街沿"接地收边"子域（hd2d_ground 子域助手）。
##
## 职责：台肩镶边（路缘）的接地处理——路缘脚草缝/碎石/泥垢、门口路缘开口两端
## 的碎砖堆、路缘脚下接触阴影、街面局部湿痕。原则是"有沉积物与磨损，但不把
## 所有缝都糊死"：密度克制，只打断台面—路缘—路面那条硬直分界，留出街道呼吸感。
## 台面/石坎本体、地面分带与贴地几何仍在 hd2d_ground。
##
## 约定：w = 宿主门面（hd2d_world）回引；装饰卡走 w.cards.spawn_decor_card
## （无碰撞、不登记内景），贴花落 w._ground_root。

const KERB_CONTACT_SHADER := preload("res://modules/hd2d/shaders/kerb_contact.gdshader")

var w: Node3D = null

## 台肩镶边的"接地收边"：路缘不是一条干净的直线，而是沿脚有草缝/碎石/泥痕，
## 门口路缘开口两侧堆碎砖。只做近景装饰卡（无碰撞），密度克制——街道要留
## 呼吸感，不是把所有缝都糊死。
func add_kerb_dressing(wx: float, cuts: Array) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261202
	var cards: Array[String] = ["grass_clump", "rubble", "mushrooms", "bush"]
	var x: float = -wx + 2.0
	while x < wx - 2.0:
		var in_cut := false
		for c: Array in cuts:
			if x > float(c[0]) - 2.0 and x < float(c[1]) + 2.0:
				in_cut = true
				break
		if not in_cut:
			# 草缝/碎石骑在路缘外缘（路面一侧），一半压进路肩石
			var card: String = cards[rng.randi_range(0, cards.size() - 1)]
			var z: float = w.BAND_SIDEWALK.y + rng.randf_range(0.15, 1.5)
			var sc: float = rng.randf_range(0.45, 0.78)
			w.cards.spawn_decor_card(card, x, z, 0.0, sc, "")
		x += rng.randf_range(6.0, 13.0)
	# 门口路缘开口两端：碎砖/碎石堆（落坡石的边角料）
	for c: Array in cuts:
		for side: float in [-1.0, 1.0]:
			for k in 2:
				var card2: String = ["rubble", "rubble", "grass_clump"][rng.randi_range(0, 2)]
				var cx: float = (float(c[0]) if side < 0.0 else float(c[1])) \
						+ side * rng.randf_range(0.2, 1.4) + rng.randf_range(-0.4, 0.4)
				var cz: float = w.BAND_SIDEWALK.y + rng.randf_range(0.2, 1.2) + float(k) * 0.5
				w.cards.spawn_decor_card(card2, cx, cz, 0.0, rng.randf_range(0.5, 0.8), "")
	_add_kerb_gutter(wx, cuts, rng)
	_add_kerb_contact(wx)


## 路缘脚下接触阴影：贴地窄面，靠路缘最浓、向路面渐隐（世界 z AO），
## 给台面—路缘—路面的转折补一条"脚下有影"的过渡，而不是亮线直接切线。
func _add_kerb_contact(wx: float) -> void:
	var z0: float = w.BAND_SIDEWALK.y
	var z1: float = z0 + 1.6
	var pm := PlaneMesh.new()
	pm.size = Vector2(wx * 2.0, z1 - z0)
	var mi := MeshInstance3D.new()
	mi.mesh = pm
	mi.position = Vector3(0.0, 0.033, (z0 + z1) * 0.5)
	mi.rotation = Vector3(deg_to_rad(-90.0), 0, 0)
	var m := ShaderMaterial.new()
	m.shader = KERB_CONTACT_SHADER
	m.set_shader_parameter("z0", z0)
	m.set_shader_parameter("z1", z1)
	m.set_shader_parameter("contact_color", Color(0.02, 0.02, 0.03, 0.15))
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.name = "KerbContact"
	w._ground_root.add_child(mi)


## 路缘脚碎石/泥垢：断续小片（不是一条连续土带），沿路缘外缘随机分布，
## 让"台面—路缘—路面"的分界有沉积物与磨损，而不是刀切直线。
func _add_kerb_gutter(wx: float, cuts: Array, rng: RandomNumberGenerator) -> void:
	var tex: Texture2D = w._tex_abs_soft(w._temp + w.GROUND_DIR + "rammed_earth_128.png")
	if tex == null:
		return
	var x: float = -wx + 1.0
	while x < wx - 1.0:
		var in_cut := false
		for c: Array in cuts:
			if x > float(c[0]) - 1.5 and x < float(c[1]) + 1.5:
				in_cut = true
				break
		if not in_cut and rng.randf() < 0.72:
			var pw: float = rng.randf_range(1.2, 3.8)
			var pd: float = rng.randf_range(0.7, 1.6)
			var pz: float = w.BAND_SIDEWALK.y + rng.randf_range(0.05, 0.9)
			var pm := PlaneMesh.new()
			pm.size = Vector2(pw, pd)
			var mi := MeshInstance3D.new()
			mi.mesh = pm
			mi.position = Vector3(x + rng.randf_range(-0.5, 0.5), 0.026, pz)
			mi.rotation = Vector3(deg_to_rad(-90.0), rng.randf_range(-0.5, 0.5), 0.0)
			var gm := StandardMaterial3D.new()
			gm.albedo_texture = tex
			gm.albedo_color = Color(rng.randf_range(0.52, 0.68), rng.randf_range(0.48, 0.62),
					rng.randf_range(0.40, 0.52))
			gm.roughness = 0.98
			gm.uv1_triplanar = true
			gm.uv1_world_triplanar = true
			gm.uv1_scale = Vector3.ONE / rng.randf_range(3.5, 6.0)
			gm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			mi.material_override = gm
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.name = "KerbGrit"
			w._ground_root.add_child(mi)
		x += rng.randf_range(2.2, 5.0)


## 街面湿痕/泥斑（局部贴花，不是整条）：脏旧遮罩 + 冷调低 alpha，沿路缘外侧
## 随机分布——雨后积水/洗街水痕的读法；只作用于路面，不进地表账本。
func add_damp_patches(wx: float) -> void:
	var mask: Texture2D = w._tex_abs_soft(w._temp + w.GROUND_DIR + "wear_mask.png")
	if mask == null:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261203
	for i in 9:
		var px: float = rng.randf_range(-wx + 4.0, wx - 4.0)
		var pz: float = rng.randf_range(w.BAND_SIDEWALK.y + 1.0, w.BAND_SIDEWALK.y + 9.0)
		var pw: float = rng.randf_range(3.0, 7.5)
		var pd: float = rng.randf_range(0.9, 2.2)
		var pm := PlaneMesh.new()
		pm.size = Vector2(pw, pd)
		var mi := MeshInstance3D.new()
		mi.mesh = pm
		mi.position = Vector3(px, 0.031, pz)
		var gm := StandardMaterial3D.new()
		gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		gm.albedo_color = Color(0.18, 0.22, 0.30, 1.0)
		gm.albedo_texture = mask
		gm.uv1_triplanar = true
		gm.uv1_world_triplanar = true
		gm.uv1_scale = Vector3.ONE / rng.randf_range(7.0, 11.0)
		gm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		mi.material_override = gm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.name = "DampPatch"
		w._ground_root.add_child(mi)
