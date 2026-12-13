extends RefCounted
## hd2d_char_stage.gd —— HD-2D 角色舞台组件（hd2d_world 职责拆分）。
##
## 职责：把 2D 逻辑火柴人搬上 3D 街景的唯一装配口——纯程序化 SDF MultiMesh 路线
##（1:1 复刻 stickman_3d_proto.html 程序化骨架、2-Bone IK、无缝外轮廓 + 裁根内白边
## 与左上高光；零隐藏 2D Skeleton、零贴图烘焙、千人单 DrawCall 实例化），以及相机
## 缩放时的描边宽同步。
## 实体容器（_char_entities_root）的创建归门面 _build_world（小地图烘焙排除层按容器
## 整体归层，桶与宿主均挂其下）。
##
## 约定：w = 宿主门面（hd2d_world）回引，_ready 时注入；组件间经 w 互访成员属
## 模块内部自由域，模块对外契约仍只有 modules/hd2d/api.gd 的 duck 面。

const ProcStickHost := preload("res://modules/hd2d/scripts/char_stage/proc_stick_host.gd")
const PROC_STICK_BUCKETS := preload("res://modules/hd2d/scripts/char_stage/proc_stick_buckets.gd")

## 宿主门面（hd2d_world）回引：门面 _ready 时注入。禁循环 preload（门面 preload 本文件），
## 故不标类型。
var w: Node3D = null

## 全局程序化火柴人 MultiMesh 桶（按需懒装配一次）
var _proc_buckets: Node = null
## 实体序号（宿主命名用）
var _char_seq: int = 0


## 游戏接入：生成一个独立角色实例（纯程序化骨架/动作，零 2D 节点），由宿主逐帧驱动。
func spawn_character() -> Node:
	return _spawn_proc_character()


## 相机缩放镜像入口（门面 set_cam_zoom 调）：桶未装配（尚无角色）时静默跳过
func update_outline_eff(user_zoom: float) -> void:
	if _proc_buckets != null:
		_proc_buckets.update_outline_eff(user_zoom)


func _spawn_proc_character() -> Node:
	var host_parent: Node = w._char_entities_root if w._char_entities_root != null else w
	if _proc_buckets == null:
		var b: Node = PROC_STICK_BUCKETS.new()
		b.name = "ProcStick3D"
		host_parent.add_child(b)
		if w._last_user_zoom > 0.0:
			b.update_outline_eff(clampf(w._last_user_zoom, 0.25, 8.0))
		_proc_buckets = b
	var h: Node = ProcStickHost.new()
	h.name = "Char%d" % _char_seq
	_char_seq += 1
	host_parent.add_child(h)
	h.build(w, _proc_buckets, "idle", w.TILT_DEG)
	return h
