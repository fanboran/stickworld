extends RefCounted
## hd2d_interiors.gd —— 内景域组件（hd2d_world 职责拆分）。
##
## 职责：把已烘内景接进 HD-2D 卡组合——前排建筑卡逐张登记（cards._spawn_card
## 前排出口回调）→ 建 `_back` 内景层 quad（常驻，深度遮挡）+ 卡的"前墙化开"
## 幽灵材质（card_fade.gdshader）→ 轻量 InteractionZone（Area2D，building_
## exterior 契约口径：mask=实体层，is_user_controlled 鸭子判定）驱动
## alpha 1.0→0.3 状态机（hd2d_interior_state）。分层契约：
## _back 在后（常驻、写深度、不写影）、卡=前墙层在前（实体态写深度，
## 进区换装零深度+30% 混合）；遮挡全交深度测试，火柴人/街具在前排 z 更近。
##
## 约定：w = 宿主门面（hd2d_world）回引，_ready 时注入；组件间经 w 互访成员属
## 模块内部自由域，模块对外契约只有 modules/hd2d/api.gd 的 duck 面
## （has_interior / interior_states 快照，见 api.gd）。

const Catalog := preload("res://modules/hd2d/scripts/interiors/hd2d_interior_catalog.gd")
const Layout := preload("res://modules/hd2d/scripts/interiors/hd2d_interior_layout.gd")
const InteriorState := preload("res://modules/hd2d/scripts/interiors/hd2d_interior_state.gd")
const FADE_SHADER := preload("res://modules/hd2d/shaders/card_fade.gdshader")

## 实体所在物理层（building_exterior.ENTITY_LAYER 同款：StickmanEntity body=2）
const ENTITY_LAYER := 2

## 幽灵材质要抄的卡材质参数名（card.gdshader ↔ card_fade.gdshader 同名子集）
const _COPY_PARAMS: Array[String] = [
	"albedo_tex", "albedo_night_tex", "glow_tex", "tex_px", "relief",
	"tint", "rough", "glow_energy", "night_mix", "night_comp", "base_cut",
]

var w: Node3D = null   # 门面回引（_ready 注入；禁循环 preload 故不标门面类型）

## 每张带内景的前排卡一条：card/def/x/z_off/ground/mi/mat_normal/mat_ghost/
## back_mi/state/applied(幽灵材质当前是否在装)/zone_count(区内受控实体数)
var _entries: Array[Dictionary] = []
## def → 内容 alpha bbox 缓存（同一 def 多卡共用）
var _bbox_cache: Dictionary = {}
## 内景 quad 根容器（懒建；小地图烘焙按容器整体排除需要时在此挂 BAKE 排除层）
var _root: Node3D = null
var _zones_root: Node2D = null
var _built := false


## 前排卡登记（cards._spawn_card 前排出口回调；资产缺失安全跳过）
func register_front_card(card: String, x: float, z_off: float, ground: float,
		mi: MeshInstance3D) -> void:
	if w == null or mi == null:
		return
	var meta: Dictionary = w._cards.get(card, {})
	var def := Catalog.def_of_card(card, meta)
	var rel := Catalog.back_path(def)
	if rel.is_empty():
		return
	var tex := _load_tex(rel)
	if tex == null:
		return
	var img := tex.get_image()
	if img == null:
		return
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	var bbox_v: Variant = _bbox_cache.get(def)
	if bbox_v == null:
		bbox_v = Layout.alpha_bbox(img)
		_bbox_cache[def] = bbox_v
	var bbox: Rect2i = bbox_v
	var card_cells := float(meta.get("cells", 0.0))
	if card_cells < 1.0:
		card_cells = 8.0
	var placed: Dictionary = Layout.place(Vector2i(tex.get_width(), tex.get_height()),
		bbox, card_cells, w.cards._card_visual_height(card), x, z_off, ground,
		w.TILT_DEG)
	if not bool(placed.get("ok", false)):
		return
	# —— _back 内景层：常驻可见、写深度（遮挡 bg 卡）、不写影（卡已投影）；
	# 材质走 card.gdshader（吃昼夜档驱动，夜档暖点经 EMISSION 亮起）
	var q := QuadMesh.new()
	q.size = placed["size"]
	var back_mi := MeshInstance3D.new()
	back_mi.mesh = q
	back_mi.position = placed["pos"]
	back_mi.basis = w.cards._cam_basis()
	back_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	back_mi.name = "IntBack_" + card
	var bm := ShaderMaterial.new()
	bm.shader = w.CARD_SHADER
	bm.set_shader_parameter("albedo_tex", tex)
	bm.set_shader_parameter("albedo_night_tex", tex)   # 无夜版内景，夜档安全退化
	bm.set_shader_parameter("glow_tex", tex)           # 烘焙暖点即 glow 源（夜档亮起）
	bm.set_shader_parameter("tex_px", Vector2(tex.get_width(), tex.get_height()))
	bm.set_shader_parameter("relief", 4.5)
	bm.set_shader_parameter("alpha_cut", 0.4)
	bm.set_shader_parameter("glow_energy", 0.0)
	bm.set_shader_parameter("tint", Color(1, 1, 1))
	bm.set_shader_parameter("base_cut", 0.0)           # 透明底由 alpha_cut 裁
	back_mi.material_override = bm
	_ensure_root().add_child(back_mi)
	w.cards._card_mats.append(bm)
	# —— 前墙幽灵材质：抄卡参数，换装制（域 tick 驱动 fade），常驻登记昼夜表
	var ghost := ShaderMaterial.new()
	ghost.shader = FADE_SHADER
	var normal := mi.material_override as ShaderMaterial
	for pn in _COPY_PARAMS:
		ghost.set_shader_parameter(pn, normal.get_shader_parameter(pn))
	ghost.set_shader_parameter("fade", 1.0)
	w.cards._card_mats.append(ghost)
	_entries.append({
		"card": card, "def": def, "x": x, "z_off": z_off, "ground": ground,
		"mi": mi, "mat_normal": normal, "mat_ghost": ghost, "back_mi": back_mi,
		"state": InteriorState.new(), "applied": false, "zone_count": 0,
	})


## 登记收口：建交互区（Area2D per 条目）；world._ready 建世界后调一次
func finish_build() -> void:
	if _built or w == null:
		return
	_built = true
	_zones_root = Node2D.new()
	_zones_root.name = "InteriorZones"
	w.add_child(_zones_root)
	for e in _entries:
		var r: Rect2 = Layout.zone_rect(float(e["x"]), float(e["z_off"]),
			float(w._cards.get(e["card"], {}).get("cells", 8.0)) * 0.5 + 0.5)
		var area := Area2D.new()
		area.name = "IntZone_" + str(e["card"])
		area.collision_layer = 0
		area.collision_mask = ENTITY_LAYER
		area.monitoring = true
		area.monitorable = false
		var cs := CollisionShape2D.new()
		var shape := RectangleShape2D.new()
		shape.size = r.size
		cs.shape = shape
		cs.position = r.position + r.size * 0.5
		cs.name = "ZoneShape"
		area.add_child(cs)
		area.body_entered.connect(_on_zone_body_entered.bind(e))
		area.body_exited.connect(_on_zone_body_exited.bind(e))
		_zones_root.add_child(area)
	if w._verbose() and not _entries.is_empty():
		print("[hd2d] 内景层 %d 张卡（defs=%d）交互区就绪" % [_entries.size(), _bbox_cache.size()])


## 逐帧推状态机（world._process 调）：换装在"幽灵该不该在装"翻转时发生，
## fade 每帧写——LEAVING 期间保持幽灵装直到 alpha 回 1.0（出区渐变不跳变）
func tick(delta: float) -> void:
	for e in _entries:
		var st: InteriorState = e["state"]
		st.advance(delta)
		var ghost_on: bool = st.inside() or st.alpha() < 0.999
		if ghost_on != bool(e["applied"]):
			e["applied"] = ghost_on
			var mi: MeshInstance3D = e["mi"]
			mi.material_override = e["mat_ghost"] if ghost_on else e["mat_normal"]
		if ghost_on:
			(e["mat_ghost"] as ShaderMaterial).set_shader_parameter("fade", st.alpha())


## 直驱某条目进出（dev 出图工装 / 后续玩家侧接线用；绕开 Area2D 计数）
func set_inside_index(i: int, on: bool) -> void:
	if i < 0 or i >= _entries.size():
		return
	var st: InteriorState = _entries[i]["state"]
	if on:
		st.enter()
	else:
		st.exit()


## 按世界 x（px）找覆盖该点的条目并直驱（工装按机位指定建筑用）
func set_inside_at(x_px: float, on: bool) -> void:
	for i in _entries.size():
		var e := _entries[i]
		var r := Layout.zone_rect(float(e["x"]), float(e["z_off"]),
			float(w._cards.get(e["card"], {}).get("cells", 8.0)) * 0.5 + 0.5)
		if x_px >= r.position.x and x_px <= r.end.x:
			set_inside_index(i, on)


## 对外查询：卡是否有可接内景（api.gd duck 面）
func has_interior_for_card(card: String) -> bool:
	var def := Catalog.def_of_card(card, w._cards.get(card, {}))
	return not Catalog.back_path(def).is_empty() and ResourceLoader.exists(Catalog.back_path(def))


## 对外查询：全部条目状态快照（api.gd duck 面；工装/调试消费）
func get_states() -> Array:
	var out: Array = []
	for e in _entries:
		out.append({
			"card": e["card"], "def": e["def"], "x_px": float(e["x"]) * 24.0,
			"inside": (e["state"] as InteriorState).inside(),
			"alpha": (e["state"] as InteriorState).alpha(),
		})
	return out


func entry_count() -> int:
	return _entries.size()


## 内景 quad 根容器（懒建，首个登记时入树）
func _ensure_root() -> Node3D:
	if _root == null:
		_root = Node3D.new()
		_root.name = "Interiors"
		w.add_child(_root)
	return _root


## 内景贴图：优先工程内导入副本（ResourceLoader，导出包可用），
## 缺失回退源 PNG 直读（Image.load，工作区直跑）
func _load_tex(res_path: String) -> Texture2D:
	if ResourceLoader.exists(res_path):
		var t := ResourceLoader.load(res_path)
		if t is Texture2D:
			return t
	if FileAccess.file_exists(res_path):
		var img := Image.new()
		if img.load(res_path) == OK:
			img.generate_mipmaps()
			return ImageTexture.create_from_image(img)
	return null


## 区内进：只认受控实体（玩家）——村民路过不化墙（is_user_controlled 鸭子判定，
## 不引 units 模块类型；ChunkTrigger/城门带同款口径）
func _on_zone_body_entered(body: Node2D, e: Dictionary) -> void:
	if not _is_player(body):
		return
	e["zone_count"] = int(e["zone_count"]) + 1
	(e["state"] as InteriorState).enter()
	_emit_interior_signal(true, e)


func _on_zone_body_exited(body: Node2D, e: Dictionary) -> void:
	if not _is_player(body):
		return
	e["zone_count"] = maxi(0, int(e["zone_count"]) - 1)
	if int(e["zone_count"]) == 0:
		(e["state"] as InteriorState).exit()
		_emit_interior_signal(false, e)


func _is_player(body: Node2D) -> bool:
	return body is CharacterBody2D and body.has_method("is_user_controlled") \
		and body.is_user_controlled()


## EventBus.interior_entered|exited 契约转发（HD-2D 无 Building 实体，以卡
## MeshInstance 的 instance_id 代位；autoload 缺席安全跳过——batch 单测环境）
func _emit_interior_signal(entered: bool, e: Dictionary) -> void:
	var eb := w.get_node_or_null("/root/EventBus")
	if eb == null or not eb.has_signal("interior_entered"):
		return
	var id: int = (e["mi"] as MeshInstance3D).get_instance_id()
	if entered:
		eb.interior_entered.emit(id)
	else:
		eb.interior_exited.emit(id)
