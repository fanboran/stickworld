extends RefCounted
## stickman_batch_armor.gd —— 批渲染部件桶发射子域（StickmanBatchRig 助手）。
##
## 职责：把 rig 树上可见的 `sprite_armor_*` 容器拆成 4 桶实例表项，追加到宿主
## 的 _bidx/_xform/_color 表。护甲几何不在 SKELETON_DATA 里（stickman_armor
## 运行时建节点），批渲染只能扫描；身体件仍按参数表烘（批路径 rig 不建肢体节点）。
##
## 覆盖序由宿主控制：behind 件（披风/背包/箭袋）在身体之前扫、前层件在身体之后扫——
## 填充桶实例序即绘制序。隐藏/零缩放件跳过（无护甲单位零成本）。
##
## 尺寸语义与 stickman_batch_rig._emit_limb 同口径：矩形=胶囊中段、圆头=两端
## 圆实例（scale=半径）；stroke 线宽 +2×ow / 半径 +ow。

const Skel := preload("res://modules/stick_rig/scripts/stickman_skeleton.gd")

## 递归扫描 Bone2D 子树（bone_idx 用于把容器挂到所属骨先序下标）。
static func scan(rig: Node, bone_idx: Dictionary, behind_pass: bool, ow: float,
		stroke_color: Color, bidx: Array, xform: Array, color: Array) -> void:
	_scan(rig, -1, bone_idx, behind_pass, ow, stroke_color, bidx, xform, color)


static func _scan(node: Node, bone_pre_idx: int, bone_idx: Dictionary,
		behind_pass: bool, ow: float, stroke_color: Color,
		bidx: Array, xform: Array, color: Array) -> void:
	for child in node.get_children():
		if child is Bone2D:
			_scan(child, int(bone_idx.get(child, 0)), bone_idx, behind_pass, ow,
					stroke_color, bidx, xform, color)
		elif child is Node2D and String(child.name).begins_with("sprite_armor_"):
			if child.has_meta("armor_behind") != behind_pass:
				continue
			var ci := child as CanvasItem
			if ci != null and not ci.visible:
				continue
			var c2 := child as Node2D
			if absf(c2.scale.x) < 0.001 or absf(c2.scale.y) < 0.001:
				continue
			_emit_sprite(c2, bone_pre_idx, ow, stroke_color, bidx, xform, color)


## 单护甲容器拆 4 桶：line = 中段矩形 + 两端圆头；circle = 单圆。
static func _emit_sprite(cont: Node2D, bone_pre_idx: int, ow: float,
		stroke_color: Color, bidx: Array, xform: Array, color: Array) -> void:
	var fill_n: Node = cont.get_node_or_null("fill")
	var base := cont.transform
	if fill_n is Line2D:
		var fl := fill_n as Line2D
		var pts := fl.points
		if pts.size() < 2:
			return
		var length := absf(pts[pts.size() - 1].x - pts[0].x)
		if length < 0.001:
			return
		var w: float = fl.width
		var half := length / 2.0
		var sw := w + ow * 2.0
		_push(0, bone_pre_idx, base * _scale2(length, sw), stroke_color, bidx, xform, color)
		_push(1, bone_pre_idx, base * _shift_scale(Vector2(-half, 0.0), sw / 2.0, sw / 2.0),
				stroke_color, bidx, xform, color)
		_push(1, bone_pre_idx, base * _shift_scale(Vector2(half, 0.0), sw / 2.0, sw / 2.0),
				stroke_color, bidx, xform, color)
		_push(2, bone_pre_idx, base * _scale2(length, w), fl.default_color, bidx, xform, color)
		_push(3, bone_pre_idx, base * _shift_scale(Vector2(-half, 0.0), w / 2.0, w / 2.0),
				fl.default_color, bidx, xform, color)
		_push(3, bone_pre_idx, base * _shift_scale(Vector2(half, 0.0), w / 2.0, w / 2.0),
				fl.default_color, bidx, xform, color)
	elif fill_n is Polygon2D:
		var fp := fill_n as Polygon2D
		var pts_p := fp.polygon
		if pts_p.is_empty():
			return
		var r: float = pts_p[0].length()
		if r < 0.001:
			return
		_push(1, bone_pre_idx, base * _scale2(r + ow, r + ow), stroke_color, bidx, xform, color)
		_push(3, bone_pre_idx, base * _scale2(r, r), fp.color, bidx, xform, color)


static func _push(bucket: int, bone_pre_idx: int, xf: Transform2D, col: Color,
		bidx: Array, xform: Array, color: Array) -> void:
	bidx[bucket].append(bone_pre_idx)
	xform[bucket].append(xf)
	color[bucket].append(col)


static func _scale2(sx: float, sy: float) -> Transform2D:
	return Transform2D(Vector2(sx, 0.0), Vector2(0.0, sy), Vector2.ZERO)


static func _shift_scale(off: Vector2, sx: float, sy: float) -> Transform2D:
	return Transform2D(0.0, off) * _scale2(sx, sy)

## 换装后重建宿主实例表与 4 桶 MMI（护甲可见件增减；换装低频，代价可忽略）
static func rebuild_for_skin(host) -> void:
	host._discard()
	host._rebuild_instance_data()
	if host._create_mmis():
		host._write_transforms()
		host._dirty = true

## 骨骼树先序索引（父必先于子）：供宿主在身体 emit 前把容器挂到骨下标。
static func index_bones(rig: Node, bones_pre: Array, bone_idx: Dictionary) -> PackedInt32Array:
	var parents := PackedInt32Array()
	_index_rec(rig, -1, bones_pre, bone_idx, parents)
	return parents


static func _index_rec(node: Node, parent_idx: int, bones_pre: Array,
		bone_idx: Dictionary, parents: PackedInt32Array) -> void:
	for child in node.get_children():
		if child is Bone2D:
			var idx := bones_pre.size()
			bones_pre.append(child)
			parents.append(parent_idx)
			bone_idx[child] = idx
			_index_rec(child, idx, bones_pre, bone_idx, parents)

## 身体件参数表 → 4 桶（中段矩形 + 两端圆头；CIRCLE 型单圆）——原 batch rig
## _emit_limb 整体迁入。几何语义：fill 宽 = thickness×scale；stroke 线宽 +2×ow；
## 圆实例 scale 取半径（头 r = max(length, w×2)/2）。
static func emit_limb(data: Dictionary, bone_pre_idx: int, thickness_scale: float,
		colors: Dictionary, ow: float, bidx: Array, xform: Array, color: Array) -> void:
	var node_type: int = int(data.get("type", -1))
	var length := float(data.get("length", 1))
	var w := maxf(float(data.get("thickness", 0)) * thickness_scale, 1.0)
	var fill_color: Color = Skel._color_for_type(node_type, colors)
	var stroke_color: Color = colors.get("outline", Skel.DEFAULT_OUTLINE)
	if node_type == Skel.TYPE_CIRCLE:
		var r := maxf(length, w * 2.0) / 2.0
		@warning_ignore("confusable_local_declaration")
		var base := Transform2D(0.0, Vector2(0.0, -Skel.HEAD_ORBIT))
		_push(1, bone_pre_idx, base * _scale2(r + ow, r + ow), stroke_color, bidx, xform, color)
		_push(3, bone_pre_idx, base * _scale2(r, r), fill_color, bidx, xform, color)
		return
	var dir := Vector2(data["x"], data["y"])
	var base_l := Transform2D(dir.angle(), dir / 2.0)
	var half := length / 2.0
	var sw := w + ow * 2.0
	_push(0, bone_pre_idx, base_l * _scale2(length, sw), stroke_color, bidx, xform, color)
	_push(1, bone_pre_idx, base_l * _shift_scale(Vector2(-half, 0.0), sw / 2.0, sw / 2.0),
			stroke_color, bidx, xform, color)
	_push(1, bone_pre_idx, base_l * _shift_scale(Vector2(half, 0.0), sw / 2.0, sw / 2.0),
			stroke_color, bidx, xform, color)
	_push(2, bone_pre_idx, base_l * _scale2(length, w), fill_color, bidx, xform, color)
	_push(3, bone_pre_idx, base_l * _shift_scale(Vector2(-half, 0.0), w / 2.0, w / 2.0),
			fill_color, bidx, xform, color)
	_push(3, bone_pre_idx, base_l * _shift_scale(Vector2(half, 0.0), w / 2.0, w / 2.0),
			fill_color, bidx, xform, color)
