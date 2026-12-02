extends RefCounted
## 角色 V2 运行时对外契约。
##
## 跨模块只允许引用本文件（audit_deps 口径，同 Hd2dAPI/StickRigAPI）。
## 内部实现见 scripts/；数据契约见 data/character_pose_table.json。

const POSE_TABLE_SCRIPT: GDScript = preload("res://modules/character/scripts/character_pose_table.gd")
const SOA_SCRIPT: GDScript = preload("res://modules/character/scripts/character_soa.gd")
const KERNEL_SCRIPT: GDScript = preload("res://modules/character/scripts/character_kernel.gd")
const RENDER_SCRIPT: GDScript = preload("res://modules/character/scripts/character_batch_render.gd")
const V2_LAYER_SCRIPT: GDScript = preload("res://modules/character/scripts/character_v2_layer.gd")

## 武器贴图 / 握点 / Sprite 变换经 stick_rig 的 api.gd 单一通道取，
## 渲染器不持有跨模块贴图路径（audit_deps 越界口径）。
const RigAPI := preload("res://modules/stick_rig/api.gd")

## 视觉规格只解析一次场景并缓存（否则 196 单位每帧 instantiate 会拖到 500ms）。
static var _weapon_visuals: Dictionary = {}


static func weapon_visual(kind: String) -> Dictionary:
	if not _weapon_visuals.has(kind):
		_weapon_visuals[kind] = RigAPI.weapon_visual(kind)
	return _weapon_visuals[kind] as Dictionary


## 显式总开关：默认关闭，旧 billboard 链路行为逐字不变。
static func is_enabled() -> bool:
	return V2_LAYER_SCRIPT.is_enabled()


static func set_enabled(value: bool) -> void:
	V2_LAYER_SCRIPT.set_enabled_global(value)


## 主地图每帧调用的桥接入口。返回 true = 角色 V2 已整条接管，
## 调用方应跳过旧 billboard 同步（不再 spawn / 不再回切 / 不再镜像动画）。
## 状态存 map 的 meta，主地图不需新增任何成员变量或行数。
static func bridge_sync(map: Node) -> bool:
	if not is_enabled():
		return false
	var hd: Variant = map.get("_hd")
	if hd == null or not is_instance_valid(hd):
		return true   # 3D 世界未就绪也先拦截，避免旧链抢先生成 billboard
	var layer: Variant = map.get_meta("char_v2_layer", null)
	if layer == null or not is_instance_valid(layer):
		var inst: Node = V2_LAYER_SCRIPT.new()
		inst.set("map_node", map)
		inst.set("hd_node", hd)
		map.add_child(inst)
		map.set_meta("char_v2_layer", inst)
	if not bool(map.get_meta("char_v2_billboards_hidden", false)):
		var char_map: Dictionary = map.get("_char_map")
		for id in char_map.keys():
			var ch: Variant = char_map[id]
			if is_instance_valid(ch):
				(ch as Node3D).visible = false
		map.set_meta("char_v2_billboards_hidden", true)
	return true
