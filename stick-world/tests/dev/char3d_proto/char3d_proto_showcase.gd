extends Node3D
## 程序化 3D 火柴人演示与性能测试台（直接实例化主线 proc_stick_buckets + proc_stick_host）。
##
## 打开 char3d_proto_showcase.tscn 按 F6 运行：
## - 默认正交 26° 俯角展示 1 个主线程序化火柴人，支持切换网页全部程序化动作与游戏战斗动作；
## - 支持「200 人同屏压测」按钮直接校验单 MultiMesh 桶的帧率与内存表现。

const BUCKETS_SCRIPT := preload("res://modules/hd2d/scripts/char_stage/proc_stick_buckets.gd")
const HOST_SCRIPT := preload("res://modules/hd2d/scripts/char_stage/proc_stick_host.gd")

const TILT_DEG := 26.0
const DEMO_ANIMS: PackedStringArray = [
	"idle", "walk", "run", "slide", "work_hammer", "work_shake", "clerk",
	"attack", "attack_spear", "attack_bow", "block", "hit", "dead",
]

var _buckets: Node = null
var _hosts: Array[Node3D] = []
var _cam: Camera3D = null
var _ortho_size := 10.0
var _active_anim := "idle"
var _anim_seq := 0
var _crowd_on := false


func _ready() -> void:
	_setup_env()
	_buckets = BUCKETS_SCRIPT.new()
	add_child(_buckets)
	_spawn_demo_hosts(1)
	_setup_ui()


func _setup_env() -> void:
	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.50, 0.62, 0.76)
	env_node.environment = env
	add_child(env_node)

	_cam = Camera3D.new()
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.size = _ortho_size
	_cam.rotation = Vector3(deg_to_rad(-TILT_DEG), 0.0, 0.0)
	_cam.position = Vector3(0.0, 14.0, 26.0)
	add_child(_cam)

	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(60.0, 40.0)
	ground.mesh = plane
	var g_mat := StandardMaterial3D.new()
	g_mat.albedo_color = Color(0.58, 0.55, 0.51)
	g_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ground.material_override = g_mat
	add_child(ground)


func _spawn_demo_hosts(count: int) -> void:
	for h in _hosts:
		if is_instance_valid(h):
			h.queue_free()
	_hosts.clear()
	var cols := maxi(1, int(ceil(sqrt(float(count)))))
	for i in count:
		var h: Node3D = HOST_SCRIPT.new()
		add_child(h)
		h.build(self, _buckets, _active_anim, TILT_DEG)
		var gx := (float(i % cols) - float(cols - 1) * 0.5) * 2.2
		var gz := (float(i / cols) - float(count / cols) * 0.5) * 1.8
		h.set_world_pos(gx, gz, false, 1.0, 0.0)
		_hosts.append(h)
	_ortho_size = 10.0 if count == 1 else 36.0
	_cam.size = _ortho_size


func _setup_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var bar := HFlowContainer.new()
	bar.position = Vector2(12.0, 12.0)
	bar.size = Vector2(1000.0, 120.0)
	layer.add_child(bar)
	for a in DEMO_ANIMS:
		var b := Button.new()
		b.text = a
		b.pressed.connect(func() -> void:
			_active_anim = a
			_anim_seq += 1
			for h in _hosts:
				h.set_anim(a, _anim_seq, "")
		)
		bar.add_child(b)
	var crowd_btn := Button.new()
	crowd_btn.text = "切换 200 人压测"
	crowd_btn.pressed.connect(func() -> void:
		_crowd_on = not _crowd_on
		_spawn_demo_hosts(200 if _crowd_on else 1)
	)
	bar.add_child(crowd_btn)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_ortho_size = clampf(_ortho_size - 1.2, 4.0, 50.0)
			_cam.size = _ortho_size
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_ortho_size = clampf(_ortho_size + 1.2, 4.0, 50.0)
			_cam.size = _ortho_size
