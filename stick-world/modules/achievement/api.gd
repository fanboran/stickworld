## Achievement 模块公共接口契约
##
## 成就图章：平权手工清单（config/achievements/achievements.tres，无稀有度）
## + 幂等解锁记录 + 事件计数器 + 落档（图章存档绑定）。
## 结构/机制边界与升格路径见 AchievementManager 类头；设计真相源 =
## docs/设计/系统/07-成就系统.md（逐枚条目为 AI 提案，标注「提案/待定」）。
##
## 外部模块经本契约交互（禁 preload 模块内部脚本；存档走模块自订阅
## game_saving/game_loaded 直写 world_state 模块行——inventory/WorldState 同款契约）：
##   - AchievementAPI.mount(root)
##       装配解锁服务（world 组合根调用一次；幂等）：EventBus/economy 订阅 +
##       图章墙接管顶栏 "collection" 预设 + 解锁播报。
##   - AchievementAPI.unlock(def_id, empire_snapshot) -> Dictionary
##       解锁一枚图章（幂等；Result；时刻取 WorldState.game_time）。
##   - AchievementAPI.is_unlocked(def_id) -> bool
##   - AchievementAPI.get_achievement_defs()/get_achievement_def(def_id)
##   - AchievementAPI.get_records()
##   - AchievementAPI.increment_counter(key, amount)/get_counter(key)
##       事件计数器（战斗胜利/占领等累计值，随档保存——服务端语义）。
##   - AchievementAPI.get_save_data()/load_save_data(data)/reset_for_new_run()
class_name AchievementAPI
extends RefCounted

## static var 生命周期（原型转正门槛③）：进程级单例（ItemDB 同模式）——运行态
## 有解锁记录与事件计数器（图章存档绑定，覆盖存档重新收集）；读档经 game_loaded
## 回调重置、新开局经 reset_for_new_run 重置（system_setup_core_systems 组织
## 装配步调用）。存档事件在单例首建时挂接（数据只能经单例产生 ⇒ 有数据 ⇒
## 已挂接），reset 时对称摘除连接，不留僵尸订阅。
static var _mgr: AchievementManager = null

## 解锁服务节点（mount 挂进树；组 achievement_service）
static var _service: Node = null


static func _instance() -> AchievementManager:
	if _mgr == null:
		_mgr = AchievementManager.new()
		_hook_save_events()
	return _mgr


## 装配解锁服务（幂等；服务脚本属本模块内部，外部不引用）。
static func mount(root: Node) -> void:
	if _service != null and is_instance_valid(_service):
		return
	const ServiceScript := preload("res://modules/achievement/scripts/achievement_service.gd")
	var svc: Node = ServiceScript.new()
	svc.name = "AchievementService"
	root.add_child(svc)
	if svc.has_method("setup"):
		svc.setup(root)
	_service = svc


static func reset_for_new_run() -> void:
	if _mgr != null:
		_unhook_save_events()
		_mgr = null
	# 服务节点不随本局重置销毁：它持有 UIAPI 的 collection 预设工厂 Callable
	# 与 EventBus/经济信号订阅。queue_free 后工厂变失效 Callable，图章墙在新开局
	# 后永久打不开（审计实测：collection 取到 !is_valid 的工厂，回退占位）；
	# 放在这里只清数据层（_mgr），服务继续按需懒建新 manager 并重估一次。
	if _service != null and is_instance_valid(_service):
		_service.call_deferred("_evaluate")


static func _hook_save_events() -> void:
	if EventBus != null and EventBus.has_signal("game_saving"):
		EventBus.game_saving.connect(_mgr._on_game_saving)
	if EventBus != null and EventBus.has_signal("game_loaded"):
		EventBus.game_loaded.connect(_mgr._on_game_loaded)


static func _unhook_save_events() -> void:
	if EventBus == null or _mgr == null:
		return
	if EventBus.game_saving.is_connected(_mgr._on_game_saving):
		EventBus.game_saving.disconnect(_mgr._on_game_saving)
	if EventBus.game_loaded.is_connected(_mgr._on_game_loaded):
		EventBus.game_loaded.disconnect(_mgr._on_game_loaded)


## 解锁一枚图章（生产入口：时刻取 WorldState.game_time）。
static func unlock(def_id: String, empire_snapshot: Dictionary = {}) -> Dictionary:
	return _instance().unlock(def_id, WorldState.game_time, empire_snapshot)


static func is_unlocked(def_id: String) -> bool:
	return _instance().is_unlocked(def_id)


static func get_achievement_defs() -> Array:
	return _instance().get_achievement_defs()


static func get_achievement_def(def_id: String) -> Dictionary:
	return _instance().get_achievement_def(def_id)


static func get_records() -> Array:
	return _instance().get_records()


## 事件计数器（战斗胜利/占领等累计值；随档保存，阈值类成就读档不重数）。
static func increment_counter(key: String, amount := 1) -> void:
	_instance().increment_counter(key, amount)


static func get_counter(key: String) -> int:
	return _instance().get_counter(key)


static func get_save_data() -> Dictionary:
	return _instance().to_dict()


static func load_save_data(data: Dictionary) -> void:
	_instance().from_dict(data)
