extends Node
## unit_one.gd —— 单套件快速跑工装（tests/dev）。
##
## 全量批跑（tests/batch_runner.tscn）一轮约两分钟；迭代单个 unit 套件时用本
## 工装，几秒出结果。机制与批运行器同款：实例化套件脚本、挂进树，套件在自己的
## _ready 里跑完并经 TestRunner.finish_process 退出进程（无 test_batch meta →
## 直接 quit(退出码)），本工装只负责装载。
##
## 固定跑法（产物 = stdout，退出码 0 全过 / 非 0 有失败）::
##   godot --headless --path . res://tests/dev/unit_one.tscn -- --suite=test_city_gen
##
## --suite 取 tests/unit/ 下的文件名（不含目录与 .gd 后缀）；可逗号分隔多个，
## 按序逐个跑（前一个退出进程即止——多写只是为了少改命令）。

var _suite := ""


func _ready() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--suite="):
			_suite = a.get_slice("=", 1).split(",")[0].strip_edges()
	if _suite.is_empty():
		push_error("[unit_one] 缺 --suite=<tests/unit 下的套件名>")
		get_tree().quit(2)
		return
	var path := "res://tests/unit/%s.gd" % _suite
	# load() 对解析失败的脚本照样返回非空脚本对象——须另查 can_instantiate 才算装载成功
	var script: GDScript = load(path) as GDScript
	if script == null or not script.can_instantiate():
		push_error("[unit_one] 套件加载 / 解析失败: " + path)
		get_tree().quit(2)
		return
	print("[unit_one] 跑 %s" % path)
	add_child(script.new())
