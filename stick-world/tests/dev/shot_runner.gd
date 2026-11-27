extends Node
## 带窗出图的 Godot 侧入口（与仓库根的 tools/dev/shot.sh 配套，不由人直接跑）：
## 先把窗口定成出图分辨率，再装 SHOT_SCENE 指定的出图 / 自检场景。
##
## 由 tools/dev/shot.sh 启动——它把 Godot 整个进程放在一张不可见桌面上跑：窗口不占屏、不抢焦点、
## 静音（`--audio-driver Dummy`）。纪律与机制见 shot_host.ps1 头注。
## 分辨率在这里统一设的原因：不可见桌面上引擎启动时不按 `--resolution` 建窗（实测落 1280×720），
## 定死在这里后，出图场景自己不必再设；场景透传参数照常走 `OS.get_cmdline_user_args()`。
##
## 环境变量：SHOT_SCENE = res:// 场景路径（必填）；SHOT_SIZE = 宽x高（缺省 1920x1080）。

const DEFAULT_SIZE := Vector2i(1920, 1080)


func _ready() -> void:
	var w := get_window()
	var size := DEFAULT_SIZE
	var size_env := OS.get_environment("SHOT_SIZE")
	if not size_env.is_empty():
		var parts := size_env.split("x")
		if parts.size() == 2:
			size = Vector2i(int(parts[0]), int(parts[1]))
	w.size = size

	var target := OS.get_environment("SHOT_SCENE")
	if target.is_empty():
		_fail("缺环境变量 SHOT_SCENE")
		return
	var ps: PackedScene = load(target)
	if ps == null:
		_fail("加载不出场景：" + target)
		return
	get_tree().root.add_child.call_deferred(ps.instantiate())


func _fail(why: String) -> void:
	push_error("[shot_runner] " + why)
	get_tree().quit(2)
