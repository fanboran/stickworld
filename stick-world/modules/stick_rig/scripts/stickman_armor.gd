extends RefCounted
## stickman_armor.gd —— 火柴人装备皮肤（9 槽 × 4 档外观，纯程序化几何）。
##
## 是什么：把"装备态"映射成火柴人可见外观的一组附加矢量部件。护甲分 布/皮/锁子/板
## 四档材质、由小到大的覆盖；槽位各管各的件（头/肩/胸/手/腿/脚/背），主手与
## 副手是贴图行（武器/盾场景），不归本类。装备来源不在此层：数据侧只吃一个
## spec 字典，由 units/inventory 读 items 域的 ItemDef.stats 生成
## （ItemsAPI.skin_spec），本类不反向依赖 items（L1 视觉基建只认数值）。
##
## spec 契约（全部缺键安全回退 = 无；归一化唯一入口 normalize_spec）：
##   <槽>            档位 0 无 / 1 布 / 2 皮 / 3 锁子 / 4 板
##                    槽 = head shoulder chest hands legs feet back（SLOTS）
##   <槽>_kind       形态变体 0 默认 / 1 备选（仅 KIND_SLOTS：
##                    头=头盔|兜帽 肩=护肩|披风 胸=胸甲|罩袍 背=背包|箭袋）
##   <槽>_qual       品质点缀 0 无 / 2 精良 / 3 上乘（此槽 hi 调的件向品质色靠拢）
##   shield / weapon 0..3（手持件材质档，留给贴图行消费者读取；本类不画）
##
## 为什么是"全量部件常驻 + 按档显隐"而不是按档建几何：
##   HD-2D 关节烘焙链（char_rig_3d → char_joint_atlas）的图集规格是**全场景共享**
##   的指纹——按单位档位增删部件会让图集在不同护甲的单位之间反复重烘并互相
##   缺格位。故每个 rig 恒建全量部件（几何尺寸恒定），档位只改**显示/缩放/颜色**；
##   图集规格恒申报全量（atlas_specs），可见部件才写行。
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
##
## 数据真相源（部件表/调色板/挂点/形态槽）在 stickman_armor_parts.gd，本文件
## 经同名常量转发（Armor.PARTS / Armor.PALETTE / Armor.BONE_IDS…）。

const Parts := preload("res://modules/stick_rig/scripts/stickman_armor_parts.gd")

## 部件容器名前缀（两条扫描链据此识别护甲件，也是"是否护甲"的唯一判据）
const PREFIX := "sprite_armor_"

## 设计描边单侧宽（与 Skeleton.OUTLINE_WIDTH 同值；矢量路径缩放补偿另行更新）
const OUTLINE_WIDTH := 2.0
## 填充层 z（身体填充同层，树序决定覆盖；描边层压底）
const FILL_Z := 0
const STROKE_Z := -1

# ── 数据转发（真相源 = stickman_armor_parts.gd）──
const PARTS := Parts.PARTS
const PALETTE := Parts.PALETTE
const QUALITY_ACCENT := Parts.QUALITY_ACCENT
const BONE_IDS := Parts.BONE_IDS
const TIER_MAX := Parts.TIER_MAX
const SLOTS := Parts.SLOTS
const KIND_SLOTS := Parts.KIND_SLOTS
## 品质点缀混合比（hi 调原色 → 品质色）
const QUALITY_TINT_BLEND := 0.7


# ─────────────────────────────── spec 归一化 ────────────────────────────────

## spec 归一化唯一入口（三处皮肤子域共用：rig / HD-2D 宿主 / 实体）：
## 补齐全部键并夹到合法域，保证"同一装备态 → 逐键相同的字典"——幂等比较
## （norm == 上次）才成立，每帧 feed 才是零成本。
static func normalize_spec(spec: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for slot: String in Parts.SLOTS:
		out[slot] = clampi(int(spec.get(slot, 0)), 0, TIER_MAX)
		out[slot + "_qual"] = clampi(int(spec.get(slot + "_qual", 0)), 0, 3)
	for slot: String in KIND_SLOTS:
		out[slot + "_kind"] = clampi(int(spec.get(slot + "_kind", 0)), 0, 1)
	out["shield"] = clampi(int(spec.get("shield", 0)), 0, 3)
	out["weapon"] = clampi(int(spec.get("weapon", 0)), 0, 3)
	return out


## 空 spec（无护甲，已归一化）
static func empty_spec() -> Dictionary:
	return normalize_spec({})


## 全部护甲槽是否为无（快速判空）
static func is_empty(spec: Dictionary) -> bool:
	for slot: String in Parts.SLOTS:
		if int(spec.get(slot, 0)) > 0:
			return false
	return true


# ─────────────────────────────── 建件 ────────────────────────────────

## 全量护甲部件建到骨架上（rig 初始化时调一次，与身体部件同批）。
## 返回 {部件名: {cont, fill, stroke, base_w/base_r, desc}}；隐藏态起步（无护甲）。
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
		# behind 件（披风/背包/箭袋）：垫在身体填充之下——画布 z=-1（身体填充 z=0
		# 盖中心），只露身体轮廓外的一段；批渲染/HD-2D 由扫描/收集序把它排到身体之前。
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


# ─────────────────────────────── 应用 ────────────────────────────────

## 按 spec 应用外观（幂等）：显隐、缩放、填充色。返回是否有部件状态变化。
## spec 可传未归一化的部分字典（缺键按无处理）。
static func apply(parts: Dictionary, spec: Dictionary) -> bool:
	var changed := false
	for name: String in parts:
		var rec: Dictionary = parts[name]
		var desc: Dictionary = rec["desc"]
		var cont: Node2D = rec["cont"]
		var slot: String = str(desc["slot"])
		var tier: int = clampi(int(spec.get(slot, 0)), 0, TIER_MAX)
		var kind: int = clampi(int(spec.get(slot + "_kind", 0)), 0, 1)
		var shown: bool = (desc["tiers"] as Array).has(tier) \
				and ((desc.get("kinds", [0]) as Array) as Array).has(kind)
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
		var col := part_color(desc, tier, clampi(int(spec.get(slot + "_qual", 0)), 0, 3))
		var fill: Node = rec["fill"]
		if fill is Line2D and (fill as Line2D).default_color != col:
			(fill as Line2D).default_color = col
			changed = true
		elif fill is Polygon2D and (fill as Polygon2D).color != col:
			(fill as Polygon2D).color = col
			changed = true
	return changed


## 部件填充色：档位调色板 × 取色调（tones 按档覆盖 tone）；hi 调件吃品质点缀
## （精良/上乘向品质色靠拢——穿在身上也读得出品质）。
static func part_color(desc: Dictionary, tier: int, qual: int) -> Color:
	var tone: String = str((desc.get("tones", {}) as Dictionary).get(tier, desc.get("tone", "base")))
	var col := _tone_color(tier, tone)
	if tone == "hi" and QUALITY_ACCENT.has(qual):
		col = col.lerp(QUALITY_ACCENT[qual], QUALITY_TINT_BLEND)
	return col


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


# ─────────────────────────────── 内部 ────────────────────────────────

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
	p.polygon = _circle_points(radius)
	return p


static func _set_circle_radius(p: Polygon2D, radius: float) -> void:
	p.polygon = _circle_points(radius)


## 40 边圆顶点（中心 Vector2.ZERO）
static func _circle_points(radius: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(40):
		var a := TAU * float(i) / 40.0
		pts.append(Vector2(cos(a), sin(a)) * radius)
	return pts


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
