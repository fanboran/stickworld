extends Node3D
## char_rig_3d.gd —— 关节烘焙路线的角色视觉宿主（HD-2D 角色渲染唯一路线，
## 2026-10-10 创始人观感验收通过后整卡烘焙退役、本路线转正）。
##
## 是什么：每实体一个本实例。持有一份真 StickmanRig（Skeleton2D +
## AnimationTree + 程序化叠加全照旧，藏在隐藏 CanvasLayer 里只解算不绘制
## ——CanvasItem 隐藏只停绘制，_process/动画推进不受影响）：晚优先级
## _process（1100 = rig 推进(0) 与俯仰叠加(1000) 之后，写序铁律）把部件
## 折进 26° 取景平面，逐行写入 char_direct_buckets 的全局 3D MultiMesh 桶。
## 零逐帧视口、零逐帧回读（预烘贴图一次性离线生成）。
##
## 部件来源（忠实搬运立项时的矢量渲染架构，stickman_skeleton.build_limbs）：
## rig 因 STICK_BATCH_RIG=0 真建了矢量部件节点（sprite_* 容器 + stroke/fill
## 两层 Line2D/Polygon2D）——逐件读它们的变换/宽度/半径/颜色，一对一搬成
## 3D quad（形状 = char_joint_atlas 预烘的关节贴图）。
##
## 规模化批（本文件 + char_rig_3d_batch 子域）：身体行改**槽位制**（每宿主
## 一块固定行段，跳写帧保持上帧姿态）+ **变化门控**（姿态/摆位/外观全不变
## 的帧整段跳写零成本）+ 隐藏 rig 接 LOD 推进频率（set_perf_tier）——密度档
## 下行写频率随姿态推进率自然下降。槽位簿记/门控/行写热环在子域文件
## char_rig_3d_batch.gd（行数棘轮口径拆出），本文件只留装配/feed 薄壳。
##
## 尺寸契约（历史沿革出自整卡烘焙的视口契约，现由本路线独承）：
##   rig px → 世界单位 S = RIG_SCALE(0.35625) × PX(1/24) = 0.01484375；
##   FOOT_ANCHOR(3,141) 钉在角色世界脚点；depth 纵深缩放乘进 S。
## tilt 基：X=(1,0,0) 右，Y=(0,cos t,−sin t) 上仰，Z=(0,sin t,cos t) 朝相机。
## rig 空间 y-down，折 3D 时 y 取负。
## feed API（set_world_pos/set_anim/set_weapon_type/…）由
## hd2d_map_base._sync_character_render 逐帧驱动。
##
## 血条：原版 health_bar_indicator 的驱动镜像画进共享图集视口
##（char_bar_atlas，原版 HealthBarIndicator 同一 apply_bar_state 协议），3D 面片贴头顶锚点。
## 血条/劳作条均为单位 HUD 层语义：免深度测试恒浮于单位件之上（char_bar_atlas 头注）。
##
## 尸体：死亡动画由 rig 播完停尾帧（状态机 dead 态），实体淡出期
## set_master_alpha<1 把部件段迁入渐隐桶逐帧压 alpha——rig 姿态 + 插箭，
## 图片卡渐隐不再存在。

const StickRigAPI := preload("res://modules/stick_rig/api.gd")
const StickProf := preload("res://core/services/stick_prof.gd")
const ANIMS := preload("res://modules/stick_rig/api.gd").ANIMS_SCRIPT
## 装备皮肤子域（spec 落地/重收集/图集护甲格位申报）
const SkinDomain := preload("res://modules/hd2d/scripts/char_stage/char_rig_3d_skin.gd")
const SHADOW_SHADER := preload("res://modules/hd2d/shaders/char_shadow.gdshader")
## 槽位写入子域（RefCounted；宿主实例持有、随宿主释放——实例成员生命周期）
const BATCH_SCRIPT := preload("res://modules/hd2d/scripts/char_stage/char_rig_3d_batch.gd")
const RIG_SCENE_PATH: String = StickRigAPI.RIG_SCENE_PATH

const RIG_SCALE := 0.35625   # rig px → SV px（SV px → 世界 = PX；比例锚见类头）
const PX := 1.0 / 24.0
const S := RIG_SCALE * PX    # rig px → 世界单位
const FOOT_ANCHOR := Vector2(3.0, 141.0)
const SIZE_K := 1.0
## 血条锚点高度（沿 26° 上仰轴，随 depth 缩放）：卡顶留白 8 原生行 = 条中心
const BAR_H := (144.0 - 8.0) * PX
## 血条垂直错位分档（2026-11-24 可读性批）：条幅按纵深相位错开高度——同屏
## 成片血条不再压成一条横线。用正弦波而非硬分带：纵深连续移动时条高平滑
## 过渡，无分带跳变；相位 1.35/3D 格（2D 纵深约 190px 一周期）跨 3~4 排。
## 幅度 0.5 世界单位 ≈ 屏上 22px（zoom 0.75），小于整条高，不脱头。
const BAR_STAGGER_RANGE := 0.5
const BAR_STAGGER_PHASE := 1.35
## 同纵深相邻单位的错位去相关（实例奇偶相位差；防同排条完全等高）
const BAR_STAGGER_ID_PHASE := 1.7
## 武器/盾的深度微移：恒在全部身体部件之上（原版树序「武器/盾盖头」）
const ZB_WEAPON := 0.008
## 描边行的深度垫后（沿 26° 法线）：同角色填充恒比描边近此量 → 深度缓冲
## 天然实现「填充盖描边、只在剪影外轮廓出线」（画布描边 z=-1/填充 z=0
## 的等价物；正交沿法线视角下 zb 无屏内位移，纯深度语义）。跨角色间距
## （量级 ~0.3+）远大于此值，前角色连描边整体压后角色（画布 y-sort 等价）。
const ZB_STROKE := -0.06

# ─────────────────────────── 部件记录（rig 实建矢量节点 → 3D 实例） ───────────────────────────

## 一个 sprite_* 容器的搬运表：容器引用 + 父骨走查下标 + 几何/颜色。
## 描边层节点只作配对存在性校验（部件对 = stroke+fill 两层），几何不读
## ——描边行 = 同容器变换 + 加宽格位（宽 +2×eff / 半径 +eff，画布公式）。
## 颜色构建期定格（运行期无 apply_colors 触发源）并转线性域（spatial ALBEDO）。
class Part:
	var cont: Node2D = null
	var fill_l: Line2D = null      # 线段肢体填充层（圆肢体为 null）
	var fill_p: Polygon2D = null   # 圆肢体填充层（线段肢体为 null）
	var pidx := 0                  # 容器父骨的走查下标
	var length := 0.0              # 线段长（fill points 跨度，恒定）
	var r_fill := 0.0              # 圆半径（构建期定格）
	var col_fill := Color.WHITE
	# 帧环静态量缓存（P0 帧成本治理）：描边键名/格位尺寸/UV 全是图集静态量，
	# 图集版本变化时由子域 refresh_statics 刷新——每帧每部件的字符串拼接 +
	# 字典查找全部出环。
	var sk := ""                   # 描边格位键（name + "#s"）
	var cs_s := Vector2.ZERO       # 描边格位尺寸
	var uv_s := Rect2()            # 描边格位 UV
	var cs := Vector2.ZERO         # 填充格位尺寸
	var uv := Rect2()              # 填充格位 UV
	# 槽位制静态量（规模化批）：容器局部变换（挂在骨上不随动画变）、
	# custom 打包色（UV 子矩形→Color，逐帧等价重建是纯分配浪费）、
	# 填充实例色（填充色×tint×alpha——tint/alpha 变化时重建）
	var cont_xf := Transform2D()
	var cus_s := Color.BLACK
	var cus_b := Color.BLACK
	var col_body := Color.WHITE

var _parts: Array = []              # Array[Part]
var _joint_atlas: Node = null       # char_joint_atlas（build 时取引）
## 部件静态量已刷版本（图集 publish 版本号；-1 = 未刷，首帧必刷）
var _parts_statics_ver := -1
## 描边单侧宽当前档（rig px，0.5 量化——档变才重报图集规格；裁决#24）
var _eff_q := -1.0
## 填充实例色随 tint/alpha 变脏（批量子域 _write_body 写行前重建各部件 col_body）
var _body_cols_dirty := true
## 脚底接地垫（rig px）：FOOT_ANCHOR 量到脚**骨线**，但线肢圆头半径 + 描边
## 环会探出骨线之下（描边回归后白环压过地面线才显眼——创始人 2026-10-12
## 点正「脚底穿模到地面以下」）。垫 = 最宽线肢半宽 + 当前描边档，几何两遍
## 描边行同吃此垫（环外底贴地）。随 eff 档重算；不动 FOOT_ANCHOR 跨文件
## 契约（hd2d_map_base 50.23 同步值/test_hd2d_projection 断言不受影响）。
var _foot_pad_rig := 0.0
## 槽位写入子域（RefCounted 实例成员，随宿主释放；簿记状态全在子域侧）
var _batch = null
## rig 可见性探针：上次采样值
var _last_rig_visible := true

# ─────────────────────────── 装配 ───────────────────────────

var _buckets: Node = null          # char_direct_buckets
var _rig_parent: Node2D = null     # 隐藏画布里的 rig 挂点
var _rig: Node2D = null            # StickmanRig（骨架解算真源）
var _pure_sim := false
var _tilt_deg := 26.0

## 骨骼先序（Bone2D 树走查）+ 父下标
var _bones: Array = []             # Bone2D 先序
var _pidx: PackedInt32Array = PackedInt32Array()
var _acc: Array[Transform2D] = []

## 武器/盾挂载记录（无节点实例：贴图 + 手骨 + 挂点补偿，逐帧算 2D 变换）
var _weapon: Dictionary = {}
var _shield: Dictionary = {}
var _weapon_type_cached: int = -1

## feed 状态
var _anim := "idle"
var last_fed_xz := Vector2.ZERO
var _flip := false
var _depth := 1.0
var _pos := Vector3.ZERO
var _master_alpha := 1.0
var _tint := Color(1, 1, 1)
var _hidden := false
var _bar_state: Dictionary = {}
var _shadow: MeshInstance3D = null
var _shadow_mat: ShaderMaterial = null

# 镜像通道缓存
var _anim_seq: int = -2
var _swap_state := ""
var _swap_anim := ""
var _anim_speed_sent: float = -1.0
var _aim_pitch_sent: float = NAN
var _stance_walk := ""
var _stance_idle := ""
var _stable_idle_variant := ""
var _shield_on := false
## 装备皮肤子域（spec 状态在子域，feed 每帧幂等调用）
var _skin = SkinDomain.new()

# 渲染帧插值（#9：sim 30Hz 写位置 → 渲染帧插值）
var _pos_prev := Vector3.ZERO
var _pos_cur := Vector3.ZERO
var _pos_pf := -1
var _pos_valid := false
var _moved_this_tick := false

# 折算参数（帧首定格，子域 _fold3d 共用——避免十参长传）
var _f_ct := 1.0
var _f_st := 0.0
var _f_s := 0.0
var _f_sfx := 0.0
var _f_p := Vector3.ZERO


func build(world: Node, buckets: Node, rig_parent: Node2D, anim: String, tilt_deg: float) -> void:
	_buckets = buckets
	_rig_parent = rig_parent
	_tilt_deg = tilt_deg
	_pure_sim = DisplayServer.get_name() == "headless"
	_batch = BATCH_SCRIPT.new()
	OS.set_environment("STICK_BATCH_RIG", "0")  # 矢量部件真建（读节点搬运的唯一来源）
	var inst: Node2D = load(RIG_SCENE_PATH).instantiate()
	inst.set_script(null)  # 摘掉演示控制器
	_rig_parent.add_child(inst)
	_rig = inst.get_node("OutlineGroup/StickmanRig") as Node2D
	_rig.play(anim)
	_walk_bones()
	_collect_parts()
	if _pure_sim:
		return
	_joint_atlas = buckets.get("joint_atlas")
	if _joint_atlas != null:
		_eff_q = roundf(float(buckets.get("outline_eff")) * 2.0) * 0.5
		_foot_pad_rig = _line_pad()
		var specs := _build_specs()
		if OS.get_environment("STICK_TRACE_ATLAS") == "1":
			print("[AtlasTrace] f=%d iid=%d parts=%d specs=%d" % [
					Engine.get_process_frames(), get_instance_id(), _parts.size(), specs.size()])
		_joint_atlas.ensure(specs)
	_build_shadow()


## 骨骼树先序走查（父必先于子）——batch_rig._rebuild_instance_data 同式
func _walk_bones() -> void:
	_bones.clear()
	_pidx = PackedInt32Array()
	_walk_bones_rec(_rig, -1)
	_acc.resize(_bones.size())


func _walk_bones_rec(node: Node, parent_idx: int) -> void:
	for child in node.get_children():
		if child is Bone2D:
			var idx := _bones.size()
			_bones.append(child)
			_pidx.append(parent_idx)
			_walk_bones_rec(child, idx)


## 收集 rig 实建矢量部件（sprite_* 容器）。DFS 按画布树序遍历——
## 骨先容器后（build_limbs 在建骨之后追加容器），子骨 subtree 先于本骨容器
## 的兄弟序天然保持。层序（描边底/填充顶）不在此编序——由写段的遍序 +
## 实深度分离承担（见子域 _write_body）。
## 护甲部件（sprite_armor_*）：不可见/零缩放（未出场档位）不进表；可见件
## 排到表尾——行写序即覆盖序，护甲恒压身体填充（与 2D 批渲染两遍扫描同语义）。
func _collect_parts() -> void:
	_parts.clear()
	_walk_parts(_rig, -1)
	# 覆盖序三组：behind 护甲（头盔壳，垫在身体之下）→ 身体 → 前层护甲。
	# 填充行同 zb=0，写行序即绘制序（画布 z 层序的 3D 等价物）。
	var behind: Array = []
	var body: Array = []
	var armor: Array = []
	for p in _parts:
		if not String(p.cont.name).begins_with("sprite_armor_"):
			body.append(p)
		elif p.cont.has_meta("armor_behind"):
			behind.append(p)
		else:
			armor.append(p)
	behind.append_array(body)
	behind.append_array(armor)
	_parts = behind


func _walk_parts(node: Node, widx: int) -> void:
	for child in node.get_children():
		if child is Bone2D:
			_walk_parts(child, _bones.find(child))
		elif child is Node2D and String(child.name).begins_with("sprite_"):
			var ci := child as CanvasItem
			if ci != null and not ci.visible:
				continue   # 护甲未出场档位不收集（图集格位仍在，见 _build_specs）
			var c2 := child as Node2D
			if absf(c2.scale.x) < 0.001 or absf(c2.scale.y) < 0.001:
				continue
			_parse_part(child, widx)


func _parse_part(cont: Node2D, widx: int) -> void:
	var stroke_n: Node = cont.get_node_or_null("stroke")
	var fill_n: Node = cont.get_node_or_null("fill")
	# stroke+fill 两层同在 = rig 实建部件的配对信号（描边层不再搬运，裁决#20）
	if stroke_n == null or fill_n == null:
		return
	var p := Part.new()
	p.cont = cont
	p.pidx = widx
	if fill_n is Line2D:
		p.fill_l = fill_n
		var pts := p.fill_l.points
		if pts.size() < 2:
			return
		p.length = absf(pts[pts.size() - 1].x - pts[0].x)
		p.col_fill = p.fill_l.default_color.srgb_to_linear()
	elif fill_n is Polygon2D:
		p.fill_p = fill_n
		p.col_fill = p.fill_p.color.srgb_to_linear()
		var pts_f := p.fill_p.polygon
		p.r_fill = pts_f[0].length() if pts_f.size() > 0 else 0.0
	else:
		return
	_parts.append(p)


## 从实建部件拼图集规格（char_joint_atlas.ensure 的输入契约见其类头）。
## 几何两遍（裁决#24）：每部件双格位——填充 + 描边（线宽 +2×eff / 圆半径
## +eff，画布 stroke 公式同款；格位居中契约保证描边环与填充同心，环带宽
## 恒为 eff）。eff 用量化档（_eff_q），指纹随档稳定。
func _build_specs() -> Array:
	var specs := []
	var seen := {}
	var eff := maxf(_eff_q, 0.5)
	for p in _parts:
		var n: String = p.cont.name
		seen[n] = true
		if p.fill_p != null:
			specs.append({"name": n, "circle": true, "r_fill": p.r_fill})
			specs.append({"name": _stroke_key(n), "circle": true, "r_fill": p.r_fill + eff})
		else:
			specs.append({"name": n, "circle": false, "length": p.length,
					"w_fill": p.fill_l.width})
			specs.append({"name": _stroke_key(n), "circle": false, "length": p.length,
					"w_fill": p.fill_l.width + eff * 2.0})
	_skin.append_atlas_specs(specs, seen, eff)
	return specs


static func _stroke_key(name: String) -> String:
	return name + "#s"


func _build_shadow() -> void:
	var sq := QuadMesh.new()
	sq.size = Vector2(4.2, 2.6) * SIZE_K
	var sh := MeshInstance3D.new()
	sh.mesh = sq
	_shadow_mat = ShaderMaterial.new()
	_shadow_mat.shader = SHADOW_SHADER
	sh.material_override = _shadow_mat
	sh.rotation = Vector3(deg_to_rad(-90), 0, 0)
	sh.name = "Shadow"
	sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sh)
	_shadow = sh


func _exit_tree() -> void:
	if _pure_sim:
		return
	if _batch != null:
		_batch.release_slots(self)   # 身体行段还池（行写退化隐形，防幽灵残留）
	if _buckets != null and is_instance_valid(_buckets):
		if _buckets.get("bar_atlas") != null:
			(_buckets.get("bar_atlas") as Node).release(get_instance_id())

# ─────────────────────────── feed API（hd2d_map_base 逐帧驱动） ───────────────────────────

## 逐帧世界摆位：x/z 格坐标、朝向、纵深缩放、地面抬升
func set_world_pos(x: float, z: float, flip: bool, depth: float = 1.0,
		ground_lift: float = 0.0) -> void:
	_flip = flip
	_depth = depth
	last_fed_xz = Vector2(x, z)
	var target := Vector3(x, ground_lift, z)
	_pos = _interp_render_pos(target)
	if _shadow != null:
		_shadow.position = Vector3(_pos.x, ground_lift + 0.09, _pos.z)
		_shadow.scale = Vector3(depth * SIZE_K, depth * SIZE_K, 1.0)
	_layout_work_bar()


func set_anim(anim: String, seq: int = -1, swap: String = "") -> void:
	if _rig == null:
		return
	if not swap.is_empty():
		if _swap_state != anim or _swap_anim != swap:
			if _rig.has_method("set_state_anim"):
				_rig.set_state_anim(anim, swap)
			_swap_state = anim
			_swap_anim = swap
			if _batch != null:
				_batch.force_dirty()   # 变体换装即时可见（越过写行帽）
	elif _swap_state == anim:
		if _rig.has_method("set_state_anim"):
			_rig.set_state_anim(anim, anim)
		_swap_state = ""
		_swap_anim = ""
		# 变体收场随下一姿态拍即可，不强制写
	# seq 变更检测走 rig.play（同名重播恢复；无烘焙节拍差异）
	if anim == _anim and seq == _anim_seq:
		return
	_anim = anim
	var seq_bumped: bool = seq != _anim_seq
	_anim_seq = seq
	_rig.play(anim)
	# 动画切换/同名重播（攻击/受击起手）越过写行帽即时可见——手感优先，
	# 频率低（每次攻击一写），不构成成本
	if _batch != null and seq_bumped:
		_batch.force_dirty()


func set_anim_speed(scale: float) -> void:
	if _rig == null or is_equal_approx(scale, _anim_speed_sent):
		return
	_anim_speed_sent = scale
	_rig.set_anim_speed(scale)


func set_aim_pitch(rad: float) -> void:
	if _rig == null or is_equal_approx(rad, _aim_pitch_sent):
		return
	_aim_pitch_sent = rad
	_rig.set_aim_pitch(rad)


## 整卡透明度（尸体渐隐）：实例色 alpha 逐帧压低（桶材质透明混合，不换桶）
func set_master_alpha(a: float) -> void:
	if is_equal_approx(a, _master_alpha):
		return
	_master_alpha = a


## 武器镜像（挂点补偿口径与 WeaponMount._mount_one 同式）：读武器场景
## Sprite 贴图 + GripPoint 补偿 + 手骨下标，不建可见节点（贴图分桶直渲）。
func set_weapon_type(wt: int) -> void:
	if _pure_sim or _weapon_type_cached == wt:
		return
	_weapon_type_cached = wt
	if _batch != null:
		_batch.force_dirty()   # 武器行内容变了，下一帧强制全写（不等姿态拍）
	if _rig != null and _rig.has_method("set_state_anim"):
		_rig.set_state_anim("walk", ANIMS.walk_for_weapon(wt))
		_rig.set_state_anim("run", ANIMS.run_for_weapon(wt))
		_stance_walk = ""
		_stable_idle_variant = ""
	_weapon = _mount_weapon_scene(str(StickRigAPI.WEAPON_SCENE_PATHS.get(wt, "")),
			"hip/spine_root/lower_torso/chest_mid/upper_torso/upper_arm_inner/forearm_inner/hand_inner/weapon_hand")


func set_shield_visible(on: bool) -> void:
	if _pure_sim or on == _shield_on:
		return
	_shield_on = on
	if _batch != null:
		_batch.force_dirty()   # 盾行增删，下一帧强制全写
	_shield = {} if not on else _mount_weapon_scene(StickRigAPI.WEAPON_SHIELD_PATH,
			"hip/spine_root/lower_torso/chest_mid/upper_torso/upper_arm_outer/forearm_outer/hand_outer/shield_hand")


## 装备皮肤镜像（护甲/头盔分档外观；feed 每帧轮询实体 get_equip_skin）。
## 落到本宿主的隐藏 rig，换装后重收集可见件（图集全量护甲格位恒申报，零重烘）。
func set_equip_skin(spec: Dictionary) -> void:
	_skin.apply(self, spec)


## 装载武器场景数据（贴图/尺寸/挂点补偿/手骨走查下标）；空路径返回空字典
func _mount_weapon_scene(scene_path: String, bone_path: String) -> Dictionary:
	if scene_path.is_empty():
		return {}
	var bone: Node2D = _rig.get_node_or_null(bone_path) as Node2D
	if bone == null:
		return {}
	var hand_idx := _bones.find(bone)
	if hand_idx < 0:
		return {}
	var scene: PackedScene = load(scene_path)
	if scene == null:
		return {}
	var inst: Node2D = scene.instantiate()
	var grip := inst.get_node_or_null("GripPoint") as Marker2D
	var spr := inst.get_node_or_null("Sprite") as Sprite2D
	if grip == null or spr == null or spr.texture == null:
		inst.free()
		return {}
	var tex: Texture2D = spr.texture
	var tsz: Vector2 = tex.get_size()
	var offset := -(grip.position * spr.scale).rotated(spr.rotation)
	var spr_xf: Transform2D = spr.transform
	inst.free()   # 读全再释放——free 连子节点一并销毁，之后 spr 引用即悬空
	return {
		"tex": tex,
		"tex_path": tex.resource_path,
		"tex_size": tsz,
		"hand": hand_idx,
		"attach": Transform2D(0.0, offset),
		"sprite_xf": spr_xf,
	}


func set_stance_anims(walk_anim: String, idle_anim: String) -> void:
	if walk_anim == _stance_walk and idle_anim == _stance_idle:
		return
	_stance_walk = walk_anim
	_stance_idle = idle_anim
	if _rig == null or not _rig.has_method("set_state_anim"):
		return
	if walk_anim.is_empty():
		_rig.set_state_anim("walk", ANIMS.walk_for_weapon(_weapon_type_cached))
	else:
		_rig.set_state_anim("walk", walk_anim)
	if idle_anim.is_empty():
		if _stable_idle_variant.is_empty():
			_stable_idle_variant = ANIMS.pick_stand_variant_for(_weapon_type_cached)
		_rig.set_state_anim("idle", _stable_idle_variant)
	else:
		_rig.set_state_anim("idle", idle_anim)
	# 换装不重播（churn 治理：重播会把 walk/idle 拉回第 0 帧）


func apply_health_state(s: Dictionary) -> void:
	_bar_state = s


func set_light(tint: Color, _add: Color) -> void:
	_tint = tint
	if _shadow_mat != null:
		_shadow_mat.set_shader_parameter("blob_color",
				Color(0.06, 0.05, 0.05, 0.50 * clampf(tint.get_luminance() + 0.25, 0.0, 1.0)))


## 显示/隐藏全部角色部件（A/B 对照出图用）：隐藏 = 还槽停写 + 释放血条槽
func set_chars_visible(v: bool) -> void:
	_hidden = not v
	if _hidden:
		if _batch != null:
			_batch.release_slots(self)
		_release_bar_slot()
	elif _batch != null:
		_batch.force_dirty()   # 重见后首帧强制全写（槽可能已换主）


## LOD 档位下发（hd2d_map_base._sync_character_render 逐帧透传实体侧 LOD 状态）：
## hz>0 时切隐藏 rig 到 LOD 驱动推进（AnimationTree 自动处理停用，按节流频率
## 手动 advance——与 2D 链 UnitLodDirector 同一机制），程序化叠加同档节流。
## 槽位制下行写频率随姿态推进率自然下降（变化门控），跳写帧保持上帧姿态。
## hz<=0（未接入 LOD 的实体/桩）零动作，保持全速。档位（近/中/远）当前只承载
## 频率策略（hz 单一真相源在 UnitLodDirector），远档隐藏语义留给后续批次。
func set_perf_tier(_tier: int, anim_hz: float) -> void:
	if _pure_sim or _rig == null:
		return
	if anim_hz <= 0.0 or is_equal_approx(anim_hz, _hz_lod_sent):
		return
	_hz_lod_sent = anim_hz
	if _batch != null:
		_batch.set_rate_hz(anim_hz)   # 写行频率帽 = 档位 hz（跳写帧保持上帧姿态）
	if _rig.has_method("set_anim_update_hz"):
		# 分桶关（第二参 false）：分桶会把推进率压到 fps/k，低帧下姿态率
		# 不升反降；写行帽/槽位门控已把跳帧行写成本归零（见 stickman_rig 参数注）
		_rig.set_anim_update_hz(anim_hz, false)


## 最近一次下发的 LOD 动画频率（-1 = 未下发）
var _hz_lod_sent: float = -1.0
## parts 空自愈节流戳（msec；_process_inner 用）
var _recollect_at: int = 0


# ── 3D 头顶劳作进度条 + 接管四角框（quad 方案）──

const WP_SIZE := Vector2(1.3, 0.16)
const WP_LIFT := -0.15
var _wp_bg: MeshInstance3D = null
var _wp_fill: MeshInstance3D = null
var _wp_ratio: float = -1.0

func set_work_progress(ratio: float) -> void:
	if _pure_sim or is_equal_approx(_wp_ratio, ratio):
		return
	_wp_ratio = ratio
	if ratio >= 0.0:
		_ensure_work_bar()
	_layout_work_bar()


func _ensure_work_bar() -> void:
	if _wp_bg != null:
		return
	_wp_bg = _make_flat_quad(WP_SIZE, Color(0.08, 0.08, 0.10, 0.72), 6)
	_wp_fill = _make_flat_quad(WP_SIZE, Color(0.95, 0.72, 0.18, 0.95), 7)
	_wp_bg.visible = false
	_wp_fill.visible = false


func _make_flat_quad(size: Vector2, color: Color, priority: int) -> MeshInstance3D:
	var q := QuadMesh.new()
	q.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = q
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	# HUD 语义（与血条面片同批裁定）：免深度测试，浮于单位身体之上
	m.no_depth_test = true
	m.render_priority = priority
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


func _layout_work_bar() -> void:
	if _wp_bg == null:
		return
	var show: bool = _wp_ratio >= 0.0
	_wp_bg.visible = show
	_wp_fill.visible = show
	if not show:
		return
	var d := _depth
	var ct := cos(deg_to_rad(_tilt_deg))
	var stn := sin(deg_to_rad(_tilt_deg))
	var b := Basis(Vector3(1, 0, 0), Vector3(0, ct, -stn), Vector3(0, stn, ct)).scaled(
			Vector3(d, d, 1.0))
	var anchor := Vector3(_pos.x, _pos.y + (6.0 + WP_LIFT) * d, _pos.z)
	_wp_bg.basis = b
	_wp_bg.position = anchor
	var r := clampf(_wp_ratio, 0.0, 1.0)
	_wp_fill.basis = Basis(Vector3(1, 0, 0), Vector3(0, ct, -stn), Vector3(0, stn, ct)).scaled(
			Vector3(d * r, d, 1.0))
	_wp_fill.position = Vector3(anchor.x - WP_SIZE.x * 0.5 * (1.0 - r) * d, anchor.y, anchor.z + 0.02)


## 接管四角框（user_controlled 玩家专用，贴地 quad）
static var _bracket_tex: ImageTexture = null

static func _get_bracket_tex() -> ImageTexture:
	if _bracket_tex == null:
		var w := 96
		var h := 64
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		var arm := 18
		var t := 4
		var white := Color(1, 1, 1, 0.95)
		for k in range(4):
			var cx := 8 if k % 2 == 0 else w - 8
			var cy := 8 if k < 2 else h - 8
			var dx := 1 if k % 2 == 0 else -1
			var dy := 1 if k < 2 else -1
			for i in range(arm):
				img.set_pixel(cx + dx * i, cy, white)
				for tt in range(t):
					img.set_pixel(cx + dx * i, cy + tt if dy > 0 else cy - tt, white)
			for j in range(arm):
				for tt in range(t):
					img.set_pixel(cx + tt if dx > 0 else cx - tt, cy + dy * j, white)
		_bracket_tex = ImageTexture.create_from_image(img)
	return _bracket_tex


var _bracket_quad: MeshInstance3D = null

func set_bracket_visible(v: bool) -> void:
	if _pure_sim:
		return
	if v and _bracket_quad == null:
		var q := QuadMesh.new()
		q.size = Vector2(3.4, 2.2)
		var mi := MeshInstance3D.new()
		mi.mesh = q
		var m := StandardMaterial3D.new()
		m.albedo_texture = _get_bracket_tex()
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.render_priority = 5
		mi.material_override = m
		mi.rotation = Vector3(deg_to_rad(-90), 0, 0)
		mi.position = Vector3(0, 0.10, 0.35)
		mi.name = "FootBracket"
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_bracket_quad = mi
	if _bracket_quad != null:
		_bracket_quad.position = Vector3(_pos.x, _pos.y + 0.10, _pos.z + 0.35)
		_bracket_quad.scale = Vector3(_depth, _depth, 1.0)
		_bracket_quad.visible = v


# ─────────────────────────── 渲染帧插值（#9，烘焙路线同机制） ───────────────────────────

func _interp_render_pos(target: Vector3) -> Vector3:
	if not _pos_valid:
		_pos_prev = target
		_pos_cur = target
		_pos_pf = Engine.get_physics_frames()
		_pos_valid = true
		_moved_this_tick = false
		return target
	var pf := Engine.get_physics_frames()
	if pf != _pos_pf:
		_pos_prev = _pos_cur
		_pos_pf = pf
		_moved_this_tick = false
	if target != _pos_cur:
		if _moved_this_tick:
			_pos_prev = target
			_moved_this_tick = false
		else:
			_moved_this_tick = true
		_pos_cur = target
	return _pos_prev.lerp(_pos_cur, Engine.get_physics_interpolation_fraction())


# ─────────────────────────── 晚帧写入（1100 = 动画推进/叠加之后） ───────────────────────────

func _ready() -> void:
	process_priority = 1100


func _process(_delta: float) -> void:
	var _pt := StickProf.t0()
	_process_inner(_delta)
	StickProf.t1("rig宿主", _pt)


func _process_inner(_delta: float) -> void:
	if _pure_sim or _buckets == null or not is_instance_valid(_buckets) or _rig == null:
		return
	# rig 可见性边沿探针（STICK_PROBE=1 才开）：LOD 导演 T2 档会翻 rig.visible
	# ——vanish 类报障与此的相关性一眼可判（每个宿主每次翻转一行）
	if _rig.visible != _last_rig_visible:
		_last_rig_visible = _rig.visible
		if StickProf._probe_on():
			print("[RigVisProbe] f=%d iid=%d rig.visible=%s" % [
					Engine.get_process_frames(), get_instance_id(), _rig.visible])
	if _hidden:
		_release_bar_slot()
		return
	# parts 空自愈（1s 节流）：build 期骨架部件尚未建好（加载竞态）时
	# _collect_parts 得到空表 → 规格/槽块全空、整场隐形。重收集 + 重报图集 +
	# 旧槽作废重领（行数从 0 变实数）
	var now_ms := Time.get_ticks_msec()
	if _parts.is_empty() and now_ms - _recollect_at > 1000:
		_recollect_at = now_ms
		_collect_parts()
		if not _parts.is_empty():
			_batch.release_slots(self)   # 0 行旧槽作废，重见后按实数重领
			_batch.force_dirty()
			if _joint_atlas != null:
				_eff_q = roundf(float(_buckets.get("outline_eff")) * 2.0) * 0.5
				_foot_pad_rig = _line_pad()
				_joint_atlas.ensure(_build_specs())
	# 槽位懒领（重见/首帧；领不到 = 桶侧异常，本帧静默）
	if not _batch.ensure_slots(self):
		return
	# 变化门控（子域）：姿态/摆位/外观全不变的帧整段跳写——槽位行跨帧持久，
	# 跳写帧显示上帧姿态（无闪断），零成本
	var dirty: bool = _batch.gate(self)
	# 血条喂条与门控无关（血条面片行有自己的逐帧游标制，锚点随插值摆位逐帧动）
	var _pt3 := StickProf.t0()
	_feed_bar()
	StickProf.t1("rig喂条", _pt3)
	if dirty:
		_batch.solve_and_write(self)


## 描边宽档监视（裁决#24）：相机缩放改档（0.5 rig px 量化）时重报图集
## 规格——格位 4px 量化下多数缩放不换格位尺寸（零 UV 闪变），跨档才异步
## 重烘（旧贴图原子换新前照常服务）。子域 gate() 每帧调（缩放换档入口）。
func _watch_stroke_eff() -> void:
	if _joint_atlas == null or _buckets == null:
		return
	var q := roundf(float(_buckets.get("outline_eff")) * 2.0) * 0.5
	if q > 0.0 and q != _eff_q:
		_eff_q = q
		_foot_pad_rig = _line_pad()
		_joint_atlas.ensure(_build_specs())


## 脚底接地垫：最宽线肢半宽（圆头探出量）+ 当前描边档（环带外沿）——
## 视觉脚底（描边环外底）恰好落在世界脚点/地面上。
func _line_pad() -> float:
	# 只量身体件：护甲件（护胫/肩甲）比肢体宽，混进来会把脚底垫到悬空
	var wmx := 0.0
	for p in _parts:
		if p.fill_l != null and not String(p.cont.name).begins_with("sprite_armor_"):
			wmx = maxf(wmx, p.fill_l.width)
	return wmx * 0.5 + maxf(_eff_q, 0.5)


func _release_bar_slot() -> void:
	var atlas: Node = _buckets.get("bar_atlas")
	if atlas != null:
		atlas.release(get_instance_id())


## 血条喂图集：锚点 = 脚点 + 上仰轴 ×(FOOT_ROW−8)×PX×depth（卡顶留白行中心）
## + 纵深相位错位（BAR_STAGGER_*：按单位 y 分档抬高/压低条幅，防同屏叠条）。
func _feed_bar() -> void:
	var atlas: Node = _buckets.get("bar_atlas")
	if atlas == null:
		return
	if _bar_state.is_empty():
		return
	var t := deg_to_rad(_tilt_deg)
	var ct := cos(t)
	var stn := sin(t)
	# 错位相位：纵深 z（3D 格）×相位 + 实例奇偶去相关，正弦落 [0, RANGE]
	var phase: float = _pos.z * BAR_STAGGER_PHASE \
			+ (BAR_STAGGER_ID_PHASE if (get_instance_id() & 1) == 1 else 0.0)
	var stagger: float = (0.5 + 0.5 * sin(phase)) * BAR_STAGGER_RANGE
	var h := BAR_H * _depth + stagger
	atlas.feed(get_instance_id(), _bar_state,
			Vector3(_pos.x, _pos.y + h * ct, _pos.z - h * stn),
			_tilt_deg, _depth, _master_alpha, _tint, _flip)
