extends RefCounted
## char_rig_3d_skin.gd —— char_rig_3d 的装备皮肤子域（RefCounted，宿主回引 h）。
##
## 职责：护甲 spec 归一化/幂等落地、换装后重收集可见部件与槽位重领、
## 关节图集护甲格位补申报（全量恒申报，跨单位共享指纹）。
##
## 为什么图集恒含全量护甲格位：char_joint_atlas 每个 hd2d_world 一份、全场景
## 共享指纹；按单位档位增减部件会让图集在布甲/锁甲单位间反复重烘并互相缺
## 格位。可见件才写行（_collect_parts 过滤），隐藏件零行成本。
##
## 生命周期：宿主成员持有（RefCounted 随宿主释放），状态 `_spec` 随之。

const Armor := preload("res://modules/stick_rig/api.gd").ARMOR_SCRIPT

var _spec: Dictionary = {}


## 部件覆盖序（行写序即绘制序）：behind 护甲（头盔壳等垫在身体下）→ 身体 →
## 前层护甲。可见护甲件排到表尾恒压身体填充（与 2D 批渲染两遍扫描同语义）。
static func reorder_parts(parts: Array) -> Array:
	var behind: Array = []
	var body: Array = []
	var armor: Array = []
	for p in parts:
		if not String(p.cont.name).begins_with("sprite_armor_"):
			body.append(p)
		elif p.cont.has_meta("armor_behind"):
			behind.append(p)
		else:
			armor.append(p)
	behind.append_array(body)
	behind.append_array(armor)
	return behind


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
## 图集规格重报幂等（指纹不变立即返回，不重烘）。
func recollect(h) -> void:
	h._collect_parts()
	h._parts_statics_ver = -1
	h._body_cols_dirty = true
	if h._batch != null:
		h._batch.release_slots(h)
		h._batch.force_dirty()
	h._foot_pad_rig = h._line_pad()
	if h._joint_atlas != null:
		h._joint_atlas.ensure(h._build_specs())


## 护甲全量格位补申报（_build_specs 尾部调）：seen 里已有（可见件按自身尺寸
## 登记过）的跳过；其余补未出场档位形状 + 描边格位。
func append_atlas_specs(specs: Array, seen: Dictionary, eff: float) -> void:
	for a in Armor.atlas_specs():
		var n: String = str(a["name"])
		if seen.has(n):
			continue
		seen[n] = true
		if bool(a.get("circle", false)):
			var r: float = float(a["r_fill"])
			specs.append({"name": n, "circle": true, "r_fill": r})
			specs.append({"name": n + "#s", "circle": true, "r_fill": r + eff})
		else:
			var length: float = float(a["length"])
			var w: float = float(a["w_fill"])
			specs.append({"name": n, "circle": false, "length": length, "w_fill": w})
			specs.append({"name": n + "#s", "circle": false, "length": length,
					"w_fill": w + eff * 2.0})
