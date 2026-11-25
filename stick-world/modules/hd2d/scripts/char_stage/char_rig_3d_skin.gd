extends RefCounted
## char_rig_3d_skin.gd —— char_rig_3d 的装备皮肤子域（RefCounted，宿主回引 h）。
##
## 职责：spec 归一化与幂等落地、换装后重收集可见部件与槽位重领、
## 关节图集规格申报（规范序）。
##
## 为什么图集规格走规范序（身体件树序 + 护甲件部件表序，**与可见集无关**）：
## char_joint_atlas 每个 hd2d_world 一份、全场景共享指纹，规格序列变 = 指纹变 =
## 重烘。早先的申报序是「可见件在前、其余护甲追加在后」——可见集随换装变，
## 序号跟着变，于是**每次换装都重烘一次**（实测单次 124~166ms 主线程卡顿：
## 视口回读 + GDScript 逐像素白化 134 万像素）。图集本就恒含全量护甲格位
## （全量常驻口径），申报序没有任何理由依赖可见集——改为固定序后指纹只随
## 「格位集合」变（新增部件表条目、描边宽档切换），换装零重烘。
##
## 为什么图集恒含全量护甲格位：按单位档位增减部件会让图集在不同护甲的单位间
## 反复重烘并互相缺格位。可见件才写行（_collect_parts 过滤），隐藏件零行成本。
##
## 生命周期：宿主成员持有（RefCounted 随宿主释放），状态 `_spec` 随之。

const Armor := preload("res://modules/stick_rig/api.gd").ARMOR_SCRIPT

var _spec: Dictionary = {}


## 部件覆盖序（行写序即绘制序）：behind 护甲（披风/背包/盔壳等垫在身体下）→
## 身体 → 前层护甲。可见护甲件排到表尾恒压身体填充（与 2D 批渲染两遍扫描同语义）。
static func reorder_parts(parts: Array) -> Array:
	var behind: Array = []
	var body: Array = []
	var armor: Array = []
	for p in parts:
		if not String(p.cont.name).begins_with(Armor.PREFIX):
			body.append(p)
		elif p.cont.has_meta("armor_behind"):
			behind.append(p)
		else:
			armor.append(p)
	behind.append_array(body)
	behind.append_array(armor)
	return behind


## 描边格位键（填充格位键 + "#s"；refresh_statics 与本域规格申报共用）
static func stroke_key(name: String) -> String:
	return name + "#s"


## 应用 spec（每帧 feed 幂等）：同 spec 直返；变化时落隐藏 rig + 重收集。
func apply(h, spec: Dictionary) -> void:
	if h._pure_sim:
		return
	var norm := {
		"head": clampi(int(spec.get("head", 0)), 0, 3),
		"chest": clampi(int(spec.get("chest", 0)), 0, 3),
		"legs": clampi(int(spec.get("legs", 0)), 0, 3),
		"shield": clampi(int(spec.get("shield", 0)), 0, 3),
		"weapon": clampi(int(spec.get("weapon", 0)), 0, 3),
	}
	if norm == _spec:
		return
	_spec = norm
	if h._rig != null and h._rig.has_method("apply_equip_skin"):
		h._rig.apply_equip_skin(norm)
	recollect(h)


## 换装后重收集：可见护甲件增减 → 行段重新申报（还槽重领，写行强制全写）。
## 槽块按新部件数重新领（容量校验在 RowBucket.slot_block：部件数变多时旧块
## 装不下必须新拨，否则写入越界——单角色越过水位报错，多角色覆盖邻居行块）。
## 图集规格重报幂等：规格与可见集无关（build_specs），首烘后立即返回，零重烘。
func recollect(h) -> void:
	h._collect_parts()
	h._parts_statics_ver = -1
	h._body_cols_dirty = true
	if h._batch != null:
		h._batch.release_slots(h)
		h._batch.force_dirty()
	h._foot_pad_rig = h._line_pad()
	if h._joint_atlas != null:
		h._joint_atlas.ensure(build_specs(h))


## 图集规格（规范序）：身体件（树序，取自已解析部件——身体件恒可见、几何构建期
## 定格）+ 全量护甲件（部件表序）。每部件双格位：填充 + 描边（线宽 +2×eff /
## 圆半径 +eff，画布 stroke 公式同款；格位居中契约保证描边环与填充同心）。
## 契约见 char_joint_atlas.ensure 类头（name/circle + length,w_fill / r_fill）。
static func build_specs(h) -> Array:
	var specs := []
	var eff := maxf(h._eff_q, 0.5)
	for p in h._parts:
		var n := String(p.cont.name)
		if n.begins_with(Armor.PREFIX):
			continue   # 护甲件一律走下方表序全量申报
		if p.fill_p != null:
			specs.append({"name": n, "circle": true, "r_fill": p.r_fill})
			specs.append({"name": stroke_key(n), "circle": true, "r_fill": p.r_fill + eff})
		else:
			specs.append({"name": n, "circle": false, "length": p.length,
					"w_fill": p.fill_l.width})
			specs.append({"name": stroke_key(n), "circle": false, "length": p.length,
					"w_fill": p.fill_l.width + eff * 2.0})
	for a in Armor.atlas_specs():
		var n := String(a["name"])
		specs.append(a)
		if bool(a.get("circle", false)):
			specs.append({"name": stroke_key(n), "circle": true,
					"r_fill": float(a["r_fill"]) + eff})
		else:
			specs.append({"name": stroke_key(n), "circle": false,
					"length": float(a["length"]), "w_fill": float(a["w_fill"]) + eff * 2.0})
	return specs
