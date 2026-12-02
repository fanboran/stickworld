extends Node
## 演示视频录制（dev 层）——配合 --write-movie PNG 序列 + PIL 合成 GIF。
## 流程：开局（提示+目标卡）→ 向右移动（天空/远景/贴图/后处理全程入镜）。
## 旧资源点采集段已随野外资源点重置删除。
## 用法：godot --path . --write-movie F:/tmp/frames/rec.png --fixed-fps 24
##       --quit-after 220 res://tests/dev/record_demo.tscn

const GameRootScene := preload("res://modules/world/scenes/game_root.tscn")

var _game_root: Node = null
var _frame: int = 0


func _ready() -> void:
	_game_root = GameRootScene.instantiate()
	add_child(_game_root)


func _physics_process(_delta: float) -> void:
	_frame += 1
	match _frame:
		45:
			_hold_key(KEY_D, true)
		205:
			_hold_key(KEY_D, false)


## 合成按键按下/抬起（项目用 Input.is_key_pressed 轮询，parse_input_event 可更新状态）
func _hold_key(keycode: Key, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = pressed
	ev.echo = false
	Input.parse_input_event(ev)
	print("[REC] key ", keycode, " ", "down" if pressed else "up", " @frame ", _frame)
