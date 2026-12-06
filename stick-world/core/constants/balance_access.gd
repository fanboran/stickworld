class_name BalanceAccess
extends RefCounted
## BalanceConfig autoload 的 static 上下文稳健入口（全项目唯一一份）。
##
## static 上下文不直引 autoload 标识符；主循环未就绪 / 非 SceneTree 返回 null，
## 调用方按空档案例外兜底（软依赖语义，非异常）。各模块不再各写一份。

static func config() -> Node:
	var loop := Engine.get_main_loop()
	if loop == null or not (loop is SceneTree):
		return null
	return (loop as SceneTree).root.get_node_or_null("BalanceConfig")
