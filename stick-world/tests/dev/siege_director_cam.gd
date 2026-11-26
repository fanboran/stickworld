extends Camera2D
## 攻城分镜导演相机 —— hd2d 3D 侧缩放镜像依赖 `base_zoom` 属性
## （`set_cam_zoom(cam2d.zoom.x / base_zoom)`），CameraRig 自带该属性；
## 本相机为演练场分镜专用独立相机，补齐同款属性（base = 视口高/1080）。
## 详见 tools/blender_buildings 同目录的烘卡管线与 HD-2D坐标与投影契约.md。

## 缩放基准（CameraRig 同款口径：base_zoom = 视口高 / 1080）
var base_zoom: float = 0.667


func _ready() -> void:
	# 与 CameraRig 同步 base：视口高 / 1080（1280×720 窗 → 0.667）
	if get_viewport() != null:
		base_zoom = get_viewport().get_visible_rect().size.y / 1080.0
