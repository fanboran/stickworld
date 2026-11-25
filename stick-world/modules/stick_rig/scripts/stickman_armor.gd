extends RefCounted
## stickman_armor.gd —— 火柴人装备皮肤（护甲/头盔分档外观，纯程序化几何）。
##
## 是什么：把"装备态"映射成火柴人可见外观的一组附加矢量部件——布/皮/锁子三档
## 材质、由小到大的覆盖（头带→皮帽→全盔；布衣→胸甲+肩甲+护胫；锁子全套）。
## 装备来源不在此层：数据侧只吃一个 spec 字典（head/chest/legs 档位），由 units
## 读 items 域的 ItemDef.stats["armor_tier"] 生成（ItemsAPI.armor_visual_tier），
## 本类不反向依赖 items（L1 视觉基建只认数值）。
##
## spec 契约（全部缺省键安全回退 = 无护甲）：
##   {"head": 0..3, "chest": 0..3, "legs": 0..3, "shield": 0..3, "weapon": 0..3}
##   0 = 无 / 1 布 / 2 皮 / 3 锁子。shield/weapon 留在 spec 里供后续材质染色
##   消费者读取，本类目前只画头/胸/腿三槽。
##
## 为什么是"全量部件常驻 + 按档显隐"而不是按档建几何：
##   HD-2D 关节烘焙链（char_rig_3d → char_joint_atlas）的图集规格是**全场景共享**
##   的指纹——按单位档位增删部件会让图集在"布甲兵/锁甲兵"之间反复重烘并互相
##   缺格位。故每个 rig 恒建全量部件（几何尺寸恒定），档位只改**显示/缩放/颜色**；
##   char_rig_3d 的图集规格总是申报全量（atlas_specs），可见部件才写行。
##
## 渲染路径（两条都要接，语义一致）：
##   1. 2D 画布矢量路径：本类建真实 Node2D 容器（sprite_armor_* + stroke/fill 两层），
##      隐藏 = visible=false；填充层 z=0 与身体同层，靠树序压在同骨部件之上
##      （骨骼容器已由 reorder_limbs_before_bones 提前到骨 children 之前）。
##   2. 2D 批渲染 / HD-2D 关节烘焙：各自扫描 rig 树里的 sprite_* 可见容器，
##      把 fill 几何折成 quad/图集格位——本类只负责节点状态，不碰这两条链。
##
## 描标：护甲填充色经实例色相乘，尸体淡出/夜色 tint 自动跟随；描边沿用全局
## 白色剪影口径（描边层 z=-1，只在整体剪影外轮廓露出）。

## 部件容器名前缀（两条扫描链据此识别护甲件，也是"是否护甲"的唯一判据）
const PREFIX := "sprite_armor_"

## 设计描边单侧宽（与 Skeleton.OUTLINE_WIDTH 同值；矢量路径缩放补偿另行更新）
const OUTLINE_WIDTH := 2.0
## 填充层 z（身体填充同层，树序决定覆盖；描边层压底）
const FILL_Z := 0
const STROKE_Z := -1

## 材质调色板（sRGB）：base=主体 / accent=带扣暗部 / hi=受光面。
## 档位 1 布（亚麻暖灰）、2 皮（深褐）、3 锁子（冷钢蓝灰）——三档色相/明度都拉开，
## 远景也能读出"穿了什么材质"。
const PALETTE := {
	1: {"base": Color(0.560, 0.490, 0.360), "accent": Color(0.430, 0.360, 0.250),
		"hi": Color(0.650, 0.580, 0.440)},
	2: {"base": Color(0.355, 0.228, 0.128), "accent": Color(0.240, 0.145, 0.078),
		"hi": Color(0.460, 0.310, 0.185)},
	3: {"base": Color(0.520, 0.560, 0.620), "accent": Color(0.365, 0.405, 0.470),
		"hi": Color(0.660, 0.700, 0.760)},
}

## 部件表：几何（恒定）+ 骨骼挂点 + 出场档位。
##   shape: "line" = 圆头胶囊（len 沿容器 x，w 为宽 / "circle" = 40 边圆 r）
##   pos/rot: 骨骼局部（rest 下与 rig 空间同向；Bone2D 动画旋转整件跟随）
##   tiers:  出场档位集合；scales: 档位→缩放（缺省 1.0，缩放沿容器原点）
##   tone:   base/accent/hi 取色；slot: 读 spec 哪个槽的档位
const PARTS := [
	# ── 头：布头带 → 皮帽 → 全盔（顶/颊/鼻梁/盔脊）──
	{"name": "sprite_armor_band_head", "bone": "head", "shape": "line",
		"len": 50.0, "w": 8.0, "pos": Vector2(0, -19), "rot": 0.0,
		"slot": "head", "tiers": [1], "scales": {}, "tone": "accent"},
	{"name": "sprite_armor_cap_head", "bone": "head", "shape": "line",
		"len": 44.0, "w": 19.0, "pos": Vector2(0, -33), "rot": 0.0,
		"slot": "head", "tiers": [2], "scales": {2: 0.95}, "tone": "base"},
	{"name": "sprite_armor_hood", "bone": "head", "shape": "circle",
		"r": 28.0, "pos": Vector2(0, -23), "rot": 0.0,
		"slot": "head", "tiers": [3], "scales": {}, "tone": "accent", "behind": true},
	{"name": "sprite_armor_helm_top", "bone": "head", "shape": "line",
		"len": 40.0, "w": 18.0, "pos": Vector2(0, -36), "rot": 0.0,
		"slot": "head", "tiers": [3], "scales": {}, "tone": "base"},
	{"name": "sprite_armor_helm_cheek_l", "bone": "head", "shape": "line",
		"len": 13.0, "w": 7.0, "pos": Vector2(-17, -16), "rot": 1.5707963,
		"slot": "head", "tiers": [3], "scales": {}, "tone": "accent"},
	{"name": "sprite_armor_helm_cheek_r", "bone": "head", "shape": "line",
		"len": 13.0, "w": 7.0, "pos": Vector2(17, -16), "rot": 1.5707963,
		"slot": "head", "tiers": [3], "scales": {}, "tone": "accent"},
	{"name": "sprite_armor_helm_nasal", "bone": "head", "shape": "line",
		"len": 13.0, "w": 4.0, "pos": Vector2(0, -14), "rot": 1.5707963,
		"slot": "head", "tiers": [3], "scales": {}, "tone": "hi"},
	{"name": "sprite_armor_helm_crest", "bone": "head", "shape": "line",
		"len": 24.0, "w": 4.0, "pos": Vector2(0, -30), "rot": 0.0,
		"slot": "head", "tiers": [3], "scales": {}, "tone": "hi"},
	# ── 躯干：布衣 → 胸甲 + 肩甲 + 护腕（挂 upper_torso，随脊柱弯折）──
	{"name": "sprite_armor_vest", "bone": "upper_torso", "shape": "line",
		"len": 38.0, "w": 25.0, "pos": Vector2(3, 16), "rot": 1.5707963,
		"slot": "chest", "tiers": [1], "scales": {}, "tone": "base"},
	{"name": "sprite_armor_chest_plate", "bone": "upper_torso", "shape": "line",
		"len": 42.0, "w": 27.0, "pos": Vector2(3, 16), "rot": 1.5707963,
		"slot": "chest", "tiers": [2, 3], "scales": {2: 0.90}, "tone": "base"},
	{"name": "sprite_armor_chest_hi", "bone": "upper_torso", "shape": "line",
		"len": 26.0, "w": 7.0, "pos": Vector2(8, 16), "rot": 1.5707963,
		"slot": "chest", "tiers": [3], "scales": {}, "tone": "hi"},
	{"name": "sprite_armor_pauldron", "bone": "upper_torso", "shape": "circle",
		"r": 9.0, "pos": Vector2(12, -2), "rot": 0.0,
		"slot": "chest", "tiers": [2, 3], "scales": {2: 0.72}, "tone": "accent"},
	{"name": "sprite_armor_bracer_l", "bone": "forearm_outer", "shape": "line",
		"len": 11.0, "w": 6.0, "pos": Vector2(0, 10), "rot": 1.5707963,
		"slot": "chest", "tiers": [2, 3], "scales": {2: 0.72}, "tone": "accent"},
	{"name": "sprite_armor_bracer_r", "bone": "forearm_inner", "shape": "line",
		"len": 11.0, "w": 6.0, "pos": Vector2(0, 10), "rot": 1.5707963,
		"slot": "chest", "tiers": [2, 3], "scales": {2: 0.72}, "tone": "accent"},
	# ── 腰腿：腰带恒有 → 皮裙 → 锁子裙甲/侧摆；布/皮/锁子护胫 ──
	{"name": "sprite_armor_belt", "bone": "spine_root", "shape": "line",
		"len": 30.0, "w": 8.0, "pos": Vector2(3, 4), "rot": 0.0,
		"slot": "legs", "tiers": [1, 2, 3], "scales": {}, "tone": "accent"},
	{"name": "sprite_armor_skirt", "bone": "spine_root", "shape": "line",
		"len": 32.0, "w": 9.0, "pos": Vector2(3, 12), "rot": 0.0,
		"slot": "legs", "tiers": [2, 3], "scales": {2: 0.84}, "tone": "base"},
	{"name": "sprite_armor_tasset_l", "bone": "spine_root", "shape": "line",
		"len": 14.0, "w": 7.0, "pos": Vector2(-10, 20), "rot": 1.5707963,
		"slot": "legs", "tiers": [3], "scales": {}, "tone": "accent"},
	{"name": "sprite_armor_tasset_r", "bone": "spine_root", "shape": "line",
		"len": 14.0, "w": 7.0, "pos": Vector2(16, 20), "rot": 1.5707963,
		"slot": "legs", "tiers": [3], "scales": {}, "tone": "accent"},
	{"name": "sprite_armor_wrap_o", "bone": "shin_outer", "shape": "line",
		"len": 15.0, "w": 5.0, "pos": Vector2(0, 44), "rot": 0.0,
		"slot": "legs", "tiers": [1], "scales": {}, "tone": "accent"},
	{"name": "sprite_armor_wrap_i", "bone": "shin_inner", "shape": "line",
		"len": 15.0, "w": 5.0, "pos": Vector2(0, 44), "rot": 0.0,
		"slot": "legs", "tiers": [1], "scales": {}, "tone": "accent"},
	{"name": "sprite_armor_greave_o", "bone": "shin_outer", "shape": "line",
		"len": 36.0, "w": 10.0, "pos": Vector2(0, 34), "rot": 1.5707963,
		"slot": "legs", "tiers": [2, 3], "scales": {2: 0.82}, "tone": "base"},
	{"name": "sprite_armor_greave_i", "bone": "shin_inner", "shape": "line",
		"len": 36.0, "w": 10.0, "pos": Vector2(0, 34), "rot": 1.5707963,
		"slot": "legs", "tiers": [2, 3], "scales": {2: 0.82}, "tone": "base"},
	{"name": "sprite_armor_knee_o", "bone": "shin_outer", "shape": "circle",
		"r": 6.0, "pos": Vector2(0, 3), "rot": 0.0,
		"slot": "legs", "tiers": [2, 3], "scales": {2: 0.78}, "tone": "hi"},
	{"name": "sprite_armor_knee_i", "bone": "shin_inner", "shape": "circle",
		"r": 6.0, "pos": Vector2(0, 3), "rot": 0.0,
		"slot": "legs", "tiers": [2, 3], "scales": {2: 0.78}, "tone": "hi"},
]

## 骨骼名 → SKELETON_DATA id（本表只挂这些骨；未知骨安全跳过）
const BONE_IDS := {
	"head": 10, "upper_torso": 7, "spine_root": 21,
	"shin_outer": 3, "shin_inner": 11,
	"forearm_outer": 1, "forearm_inner": 14,
}


## 全量护甲部件建到骨架上（rig 初始化时调一次，与身体部件同批）。
## 返回 {部件名: {cont, fill, stroke, base_w/base_r}}；隐藏态起步（无护甲）。
static func build(skeleton: Node, bones: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for desc: Dictionary in PARTS:
		var bid: int = int(BONE_IDS.get(str(desc["bone"]), -1))
		var bone: Node2D = bones.get(bid, null)
		if bone == null:
			continue
		var name: String = str(desc["name"])
		var cont := Node2D.new()
		cont.name = name
		cont.position = desc["pos"]
		cont.rotation = float(desc.get("rot", 0.0))
		cont.visible = false   # 无护甲起步；apply() 按档点亮
		cont.set_meta("armor_part", true)
		bone.add_child(cont)
		var rec: Dictionary = {"cont": cont, "desc": desc}
		# behind 件（头盔壳）：垫在身体填充之下——画布 z=-1（身体填充 z=0 盖中心），
		# 只露头圆外的一圈壳；批渲染/HD-2D 由扫描/收集序把它排到身体之前。
		var behind: bool = bool(desc.get("behind", false))
		if behind:
			cont.set_meta("armor_behind", true)
		var fill_z: int = -1 if behind else FILL_Z
		var stroke_z: int = -2 if behind else STROKE_Z
		if str(desc["shape"]) == "circle":
			var r: float = float(desc["r"])
			var fill := _make_circle("fill", r, Color.WHITE)
			fill.z_index = fill_z
			var stroke := _make_circle("stroke", r + OUTLINE_WIDTH, Color.WHITE)
			stroke.z_index = stroke_z
			cont.add_child(stroke)
			cont.add_child(fill)
			rec["fill"] = fill
			rec["stroke"] = stroke
			rec["base_r"] = r
		else:
			var length: float = float(desc["len"])
			var w: float = float(desc["w"])
			var pts := PackedVector2Array([Vector2(-length / 2.0, 0), Vector2(length / 2.0, 0)])
			var fill_l := _make_line("fill", pts, w, Color.WHITE)
			fill_l.z_index = fill_z
			var stroke_l := _make_line("stroke", pts, w + OUTLINE_WIDTH * 2.0, Color.WHITE)
			stroke_l.z_index = stroke_z
			cont.add_child(stroke_l)
			cont.add_child(fill_l)
			rec["fill"] = fill_l
			rec["stroke"] = stroke_l
			rec["base_w"] = w
		out[name] = rec
	return out


## 按 spec 应用外观（幂等）：显隐、缩放、填充色。返回是否有部件状态变化。
static func apply(parts: Dictionary, spec: Dictionary) -> bool:
	var changed := false
	for name: String in parts:
		var rec: Dictionary = parts[name]
		var desc: Dictionary = rec["desc"]
		var cont: Node2D = rec["cont"]
		var slot: String = str(desc["slot"])
		var tier: int = clampi(int(spec.get(slot, 0)), 0, 3)
		var shown: bool = (desc["tiers"] as Array).has(tier)
		if not shown:
			if cont.visible:
				cont.visible = false
				changed = true
			continue
		var s: float = float((desc.get("scales", {}) as Dictionary).get(tier, 1.0))
		var xf := Transform2D(float(desc.get("rot", 0.0)), desc["pos"] as Vector2)
		xf = xf.scaled(Vector2(s, s))
		if cont.transform != xf:
			cont.transform = xf
			changed = true
		if not cont.visible:
			cont.visible = true
			changed = true
		var col: Color = _tone_color(tier, str(desc.get("tone", "base")))
		var fill: Node = rec["fill"]
		if fill is Line2D and (fill as Line2D).default_color != col:
			(fill as Line2D).default_color = col
			changed = true
		elif fill is Polygon2D and (fill as Polygon2D).color != col:
			(fill as Polygon2D).color = col
			changed = true
	return changed


## 描边宽缩放补偿（矢量路径；批渲染/HD-2D 各有自己的描边链，不调本函数）
static func apply_outline_zoom(parts: Dictionary, eff: float) -> void:
	for name: String in parts:
		var rec: Dictionary = parts[name]
		var fill: Node = rec["fill"]
		var stroke: Node = rec["stroke"]
		if fill is Line2D and stroke is Line2D:
			(stroke as Line2D).width = (fill as Line2D).width + eff * 2.0
		elif fill is Polygon2D and stroke is Polygon2D:
			_set_circle_radius(stroke as Polygon2D, float(rec["base_r"]) + eff)


## 图集规格（char_rig_3d 申报给 char_joint_atlas）：全量部件，与可见/档位无关。
## 结构同 char_joint_atlas.ensure 契约（name/circle + length,w_fill / r_fill）。
static func atlas_specs() -> Array:
	var out: Array = []
	for desc: Dictionary in PARTS:
		if str(desc["shape"]) == "circle":
			out.append({"name": str(desc["name"]), "circle": true, "r_fill": float(desc["r"])})
		else:
			out.append({"name": str(desc["name"]), "circle": false,
					"length": float(desc["len"]), "w_fill": float(desc["w"])})
	return out


## 空 spec（无护甲）
static func empty_spec() -> Dictionary:
	return {"head": 0, "chest": 0, "legs": 0}


## spec 三槽档位是否全无（快速判空）
static func is_empty(spec: Dictionary) -> bool:
	return int(spec.get("head", 0)) <= 0 and int(spec.get("chest", 0)) <= 0 \
			and int(spec.get("legs", 0)) <= 0


static func _tone_color(tier: int, tone: String) -> Color:
	var pal: Dictionary = PALETTE.get(tier, PALETTE[1])
	return pal.get(tone, pal["base"])


static func _make_line(lname: String, pts: PackedVector2Array, width: float,
		color: Color) -> Line2D:
	var l := Line2D.new()
	l.name = lname
	l.points = pts
	l.width = width
	l.default_color = color
	l.begin_cap_mode = Line2D.LINE_CAP_ROUND
	l.end_cap_mode = Line2D.LINE_CAP_ROUND
	return l


static func _make_circle(cname: String, radius: float, color: Color) -> Polygon2D:
	var p := Polygon2D.new()
	p.name = cname
	p.color = color
	var pts := PackedVector2Array()
	for i in range(40):
		var a := TAU * float(i) / 40.0
		pts.append(Vector2(cos(a), sin(a)) * radius)
	p.polygon = pts
	return p


static func _set_circle_radius(p: Polygon2D, radius: float) -> void:
	var pts := PackedVector2Array()
	for i in range(40):
		var a := TAU * float(i) / 40.0
		pts.append(Vector2(cos(a), sin(a)) * radius)
	p.polygon = pts

## 肢体容器提前到各骨 children 之前（矢量路径的护甲覆盖序）。
## 肢体容器是建完骨骼后追加的（树序在子骨子树之后），护甲部件又追加在最后；
## 不重排时"腿甲挂在 shin 骨上"会被更晚绘制的 shin 肢体填充盖掉。把所有
## sprite_* 容器压到所属骨的最前，身体肢体先画、护甲后画（武器 z=7 仍压顶），
## 与批渲染/HD-2D「身体行先、护甲行后」同一覆盖语义。只动树序，不动变换。
static func reorder_limbs_before_bones(skeleton: Skeleton2D) -> void:
	var bones: Array = []
	_collect_bones(skeleton, bones)
	for b in bones:
		var bone := b as Bone2D
		var idx := 0
		for child in bone.get_children():
			if child is Node2D and String(child.name).begins_with("sprite_"):
				bone.move_child(child, idx)
				idx += 1


static func _collect_bones(node: Node, out: Array) -> void:
	for child in node.get_children():
		if child is Bone2D:
			out.append(child)
			_collect_bones(child, out)
