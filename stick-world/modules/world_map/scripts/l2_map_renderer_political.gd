extends RefCounted
## L2MapRenderer 政治层子域（全 static；第一参传宿主 h = L2MapRenderer，经宿主回引读写其
## _political_* 状态——map_renderer_layers.gd 同款先例；不写 class_name 防全局类循环引用）。
##
## 政治层跟着包走：换地区先撤旧层再按新地区建（teardown → ensure）。两条路线——矢量 fill
## （边界超分 S3 主路线：共享弧拓扑 earcut 三角网，顶点色直烘 PoliticalLut 最终 RGB，画进
## 宿主 _draw 的 draw_mesh，先画=垫底）优先；包里没有矢量 mesh（数据缺失 / 低端机）时回退
## mask 查表着色层（Sprite2D 子节点）。状态字段留在宿主（底图结局回调 map_style_base、
## 测试与探针都按宿主字段名读写）；界线缓存 _build_political_borders 也在宿主。本文件只管
## 建层 / 撤层 / LUT 订阅 / 重烘。


## 建层（幂等）：两条路线任一在位即早退。LUT 全游戏共享一份（PoliticalLut.shared_from_states
## 首调构建）——改 LUT 即 L2/L3/图例全换色；states 为空（数据缺失）不建层。
## ⚠️ fill 不用子节点（MeshInstance2D z=-1/show_behind_parent 在真实场景树实测均不渲染——
## canvas 排序怪癖）；draw_mesh 走宿主 _draw 管线，先画即垫底
static func ensure(h) -> void:
	if not h._political_fill_meshes.is_empty() or h._political_layer != null or h._data == null:
		return
	var lut := PoliticalLut.shared_from_states(h._data.states)
	if lut == null:
		return
	var parts := build_fill_parts(h, lut)
	if not parts.is_empty():
		h._political_fill_meshes = parts
		bind_lut(h, lut)
		h.queue_redraw()
		return
	# mask 回退路线（S3 前的主路线，数据兼容保留）
	if h._data.political_id_texture == null:
		return
	var mat := ShaderMaterial.new()
	mat.shader = PoliticalLut.COLORIZE_SHADER
	mat.set_shader_parameter("id_mask", h._data.political_id_texture)
	mat.set_shader_parameter("lut", lut.texture)
	var layer := Sprite2D.new()
	layer.texture = h._data.political_id_texture
	layer.centered = false
	layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	layer.material = mat
	# z=-1（相对）：垫在宿主 _draw 的界线/河流/hover 之下
	layer.z_index = -1
	layer.visible = h._political_on()
	h.add_child(layer)
	h._political_layer = layer


## 撤掉当前地区的政治层（宿主 set_data 换地区时先调）：矢量 fill 清空；mask 回退层先藏再
## queue_free 并置空（queue_free 要等帧末，不先藏的话旧地区的层会多画一帧）
static func teardown(h) -> void:
	h._political_fill_meshes = []
	if h._political_layer != null:
		if is_instance_valid(h._political_layer):
			h._political_layer.visible = false
			h._political_layer.queue_free()
		h._political_layer = null


## LUT 颜色变化信号的订阅（恰好一条）：同一个 LUT 不重复接；换了 LUT 对象先把旧的断开
## （不断开的话旧 LUT 改色会对着宿主重烘一套已经不用的网格）。信号落点是宿主的
## _on_lut_color_changed（连接须挂在对象方法上）
static func bind_lut(h, lut: PoliticalLut) -> void:
	if h._political_lut == lut:
		return
	if h._political_lut != null and h._political_lut.state_color_changed.is_connected(h._on_lut_color_changed):
		h._political_lut.state_color_changed.disconnect(h._on_lut_color_changed)
	h._political_lut = lut
	if not lut.state_color_changed.is_connected(h._on_lut_color_changed):
		lut.state_color_changed.connect(h._on_lut_color_changed)


## 矢量 fill 三角网 → ArrayMesh 分块列表（MapMeshBuilder：运行时零几何计算，三角剖分已在
## 生成端完成；分块规避 canvas 65535 顶点限制）。包里无矢量 mesh / 数据不全返回空 = mask 回退。
## 先裁到本地区 context 窗口：生成端的 fill 覆盖到窗口外的邻省陆地，直画会伸出窗口右缘 /
## 下缘压在窗口外的空白上（窗口矩形 = 渲染坐标 [0, context_size]，与底面层同源）。
static func build_fill_parts(h, lut: PoliticalLut) -> Array:
	var pm: Dictionary = h._data.political_mesh
	var verts: PackedVector2Array = pm.get("verts", PackedVector2Array())
	var codes: PackedInt32Array = pm.get("code", PackedInt32Array())
	var idx: PackedInt32Array = pm.get("idx", PackedInt32Array())
	if verts.is_empty() or idx.is_empty() or codes.size() < verts.size():
		return []
	var clipped: Dictionary = MapMeshBuilder.clip_triangles_to_rect(verts, codes, idx,
			Rect2(Vector2.ZERO, h._context_size))
	return MapMeshBuilder.build_political_fill_parts(clipped["verts"], clipped["codes"],
			clipped["idx"], lut, MapMeshBuilder.active_see_through_codes())


## LUT 改色（PoliticalLut.set_state_color）→ 重烘 fill 顶点色（调试低频操作）
static func rebake(h) -> void:
	if h._political_fill_meshes.is_empty() or h._data == null:
		return
	var lut := PoliticalLut.shared_from_states(h._data.states)
	if lut == null:
		return
	# 重烘按块就地替换列表元素：取出来改完再挂回去，不依赖成员数组的引用语义
	var parts: Array = h._political_fill_meshes
	MapMeshBuilder.rebake_colors(parts, lut, MapMeshBuilder.active_see_through_codes())
	h._political_fill_meshes = parts
	h.queue_redraw()
