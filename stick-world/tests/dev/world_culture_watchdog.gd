extends Node
## world_culture_shots 场景看门狗（零依赖小脚本）：主脚本解析失败时根节点 _ready 不执行、
## 进程会空跑挂死——本节点到点强制退出（exit 3），让启动器的超时兜底不必等满。
## WC_WATCHDOG_SEC 可调（默认 240s；0 = 关闭看门狗）。

func _ready() -> void:
	var sec := 240.0
	var env := OS.get_environment("WC_WATCHDOG_SEC")
	if not env.is_empty():
		sec = float(env)
	if sec <= 0.0:
		return
	get_tree().create_timer(sec).timeout.connect(func() -> void:
		push_error("WC_SHOTS watchdog timeout, force quit")
		get_tree().quit(3))
