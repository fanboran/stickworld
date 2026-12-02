extends RefCounted
## hd2d_wild_backdrop.gd —— 野外背景层占位（旧卡片拼贴方案已整体删除）。
##
## 旧实现（自然物卡树线/远林/山脊/蘑菇/坑）已被创始人判废并从仓库删除；野外视觉
## 按 `docs/设计/参考/野外与街景/01_森林_雨.png` 重做。Stage/parallax 契约仍由
## `hd2d_stage_model.gd` 提供；新分层 matte 资产就位后在本文件重新实现 build()。
##
## 现接口只保留宿主需要的空壳，避免旧资产/旧选池被再次引用。

var w: Node3D = null


func build() -> void:
	pass


func update_parallax(_cam_x: float) -> void:
	pass


func visual_root() -> Node3D:
	return null


func apply_light(_mode: String) -> void:
	pass
