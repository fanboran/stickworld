extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：MapBase.spawn_entity 先定位后入树
##
## 实体入树那一刻（_ready 被调时）就必须在目标位。实体场景根的默认位姿下碰撞体落在
## 世界原点——若「先入树、后设坐标」，首个物理步会按默认位姿做重叠判定，被平面图放大
## 后的楼交互区扫到就误报 interior_entered（玩家开局即被切进 INDOOR 的元凶之一）。
##
## 1. 宿主为单位变换：入树瞬间与调用结束后都在目标位
## 2. 宿主带平移：目标位按世界坐标给，入树瞬间仍准确

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")

## 取自 stickman_entity.tscn 根节点的默认位（故意不等于任何出生点）
const SCENE_DEFAULT_POS := Vector2(-8.5, -130.0)
const TARGET := Vector2(0.0, 757.5)

var _runner: TestRunner


## 记下入树瞬间位置的最小实体
class ProbeEntity extends CharacterBody2D:
	var ready_global := Vector2.INF

	func _ready() -> void:
		ready_global = global_position


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("spawn_entity: 入树瞬间即在目标位（宿主单位变换）", _test_identity_host)
	_runner.add_test("spawn_entity: 入树瞬间即在目标位（宿主带平移）", _test_offset_host)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _probe_scene() -> PackedScene:
	var proto := ProbeEntity.new()
	proto.position = SCENE_DEFAULT_POS
	var ps := PackedScene.new()
	var err := ps.pack(proto)
	proto.free()
	_runner.assert_equal(err, OK, "探针场景应可打包")
	return ps


func _spawn_with_host(host_offset: Vector2) -> Node2D:
	var map: MapBase = MapBase.new()
	var host := Node2D.new()
	host.position = host_offset
	add_child(host)   # 宿主进树：spawn 时实体的 _ready 才会跑
	map.entity_host = host
	var inst: Node2D = map.spawn_entity(_probe_scene(), TARGET)
	_runner.assert_not_null(inst, "spawn_entity 应返回实体")
	if inst != null:
		_runner.assert_equal(inst.get("ready_global"), TARGET, "入树瞬间（_ready）就应在目标位")
		_runner.assert_equal(inst.global_position, TARGET, "调用结束后应在目标位")
	map.free()
	return inst


func _test_identity_host() -> void:
	var inst := _spawn_with_host(Vector2.ZERO)
	if inst != null:
		inst.free()


func _test_offset_host() -> void:
	var inst := _spawn_with_host(Vector2(120.0, -40.0))
	if inst != null:
		inst.free()
