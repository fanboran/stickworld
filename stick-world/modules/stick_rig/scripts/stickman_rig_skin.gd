extends RefCounted
## stickman_rig_skin.gd —— StickmanRig 的装备皮肤子域（RefCounted，持宿主回引）。
##
## 职责：护甲部件表构建/按 spec 落地/幂等去重，以及批渲染实例表重建触发。
## 宿主只留薄壳（apply_equip_skin/get_equip_skin）与 `_armor` 表引用；几何/档位
## 真相源在 stickman_armor.gd，本子域不画不发信号。
##
## 生命周期：宿主 _init_bones 里 `install(host)` 建全量护甲部件（隐藏起步），
## 实例随宿主释放（RefCounted 成员）。

const Armor := preload("res://modules/stick_rig/scripts/stickman_armor.gd")

var _spec: Dictionary = {}


## 建全量护甲部件并重放已收到的 spec（实体在建树前先 set_loadout 的场景）。
## 宿主需先建好骨骼与身体部件。
func install(h) -> void:
	h._armor = Armor.build(h, h._bones)
	if not _spec.is_empty():
		Armor.apply(h._armor, _spec)


## 应用 spec（归一化 + 幂等）：未建骨时只记下，install 时重放。
## 批渲染路径重建实例表（可见护甲件增减）；矢量路径只改节点显隐/颜色。
func apply(h, spec: Dictionary) -> void:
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
	if (h._armor as Dictionary).is_empty():
		return   # 骨/护甲未建：install 会用 _spec 重放
	Armor.apply(h._armor, _spec)
	if h._batch != null:
		h._batch.rebuild_for_skin()


func get_spec() -> Dictionary:
	return _spec
