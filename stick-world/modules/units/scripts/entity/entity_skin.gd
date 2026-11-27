extends RefCounted
## entity_skin.gd —— 个体装备皮肤子域（StickmanEntity 的护甲外观状态/落地）。
##
## 职责：spec 归一化 + 幂等；2D rig 就绪时直接落地；建树前收到的 spec 由
## replay 补应用；refresh 从个体 loadout 重算（接管结束还原 NPC 自己的外观）。
## 几何/档位/归一化真相源在 stick_rig（stickman_armor.gd，经 RigApi.ARMOR_SCRIPT
## 取用）；HD-2D 镜像走实体 get_equip_skin 观测口（hd2d_map_base 逐帧拉取），
## 本子域不管渲染。
##
## 生命周期：实体成员持有（RefCounted 随实体释放）。

const RigApi := preload("res://modules/stick_rig/api.gd")
const EntityLoadout := preload("res://modules/units/scripts/entity/entity_loadout.gd")

var _spec: Dictionary = {}


## 设置 spec（缺键 = 无护甲）。同 spec 幂等；rig 未就绪只记下。
func set_skin(entity, spec: Dictionary) -> void:
	var norm: Dictionary = RigApi.ARMOR_SCRIPT.normalize_spec(spec)
	if norm == _spec:
		return
	_spec = norm
	if entity.rig != null and is_instance_valid(entity.rig) \
			and entity.rig.has_method("apply_equip_skin"):
		entity.rig.apply_equip_skin(norm)


func get_spec() -> Dictionary:
	return _spec


## 从个体 loadout 重算（接管结束还原：玩家背包的护甲外观不留给 NPC）
func refresh(entity) -> void:
	set_skin(entity, EntityLoadout.skin_from_loadout(entity._loadout))


## 建树后补应用（读档/工装常在建树前先 set_loadout，那时 rig 为 null）
func replay(entity) -> void:
	if entity.rig != null and not _spec.is_empty() \
			and entity.rig.has_method("apply_equip_skin"):
		entity.rig.apply_equip_skin(_spec)
