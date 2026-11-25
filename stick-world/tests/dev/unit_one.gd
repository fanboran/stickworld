extends SceneTree
## 单套件快跑（tests/dev 工装）：只跑一个 unit 套件，几秒出结果——批量跑一遍要两分钟，
## 调试单个套件时用。整批回归仍走 tests/run_all.sh -Filter unit + world_culture_unit_check.sh。
##
## 用法（项目根 stick-world/ 下）：
##   UNIT_SCRIPT=res://tests/unit/test_xxx.gd \
##     godot --headless --path . -s res://tests/dev/unit_one.gd
## 退出码 = 套件 test_done 的码；套件装载 / 解析失败直接非零退出——不静默算通过
## （load() 对解析失败的脚本照样返回非空，须另查 can_instantiate）。

const EXIT_NO_SCRIPT := 2
const EXIT_BROKEN := 3


func _initialize() -> void:
	var path := OS.get_environment("UNIT_SCRIPT")
	if path.is_empty():
		push_error("unit_one: 未设置 UNIT_SCRIPT（要跑的套件路径）")
		quit(EXIT_NO_SCRIPT)
		return
	var script: GDScript = load(path)
	if script == null or not script.can_instantiate():
		push_error("unit_one: 套件装载 / 解析失败 " + path)
		quit(EXIT_BROKEN)
		return
	var node: Node = script.new()
	root.add_child(node)
	if not node.has_signal("test_done"):
		push_error("unit_one: 套件没有 test_done 信号 " + path)
		quit(EXIT_BROKEN)
		return
	node.connect("test_done", func(code: int) -> void:
		quit(code))
