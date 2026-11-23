class_name SettingsSchema
extends RefCounted
## 设置项数据表（SettingsMenuPanel 的 schema 单一真相源）。
##
## 加一项设置 = 在本表加一行 Dictionary，不写 UI 代码：
##   key（ConfigManager 键）/ label / type（slider|option|toggle）/ min|max|step /
##   options / default / implemented（false = 灰显「未实装」）。
## 分类 id 与按钮顺序 = 本表顺序；按键分类无字段，内容由 KeybindSettingsView 自建。

const CATEGORIES: Array[Dictionary] = [
	{
		"id": "game", "title": "游戏", "icon": &"罗盘",
		"fields": [
			{"key": "game/auto_save_interval_sec", "label": "自动存档间隔（秒）", "type": "slider", "min": 30, "max": 600, "step": 30, "default": 60},
			{"key": "game/auto_pause_battle", "label": "战斗开始时自动暂停", "type": "toggle", "default": true},
			{"key": "game/slow_on_user_control", "label": "接管微操时自动减速", "type": "toggle", "default": true},
			{"key": "game/ui_fade_zoom", "label": "缩放时 UI 渐隐渐显", "type": "toggle", "default": true, "implemented": false},
		],
	},
	{
		"id": "video", "title": "画面", "icon": &"望远镜",
		"fields": [
			{"key": "video/window_mode", "label": "窗口模式", "type": "option", "options": ["窗口化", "无边框全屏", "独占全屏"], "default": 0},
			{"key": "display/resolution", "label": "窗口分辨率", "type": "option", "options": ["1280×720", "1600×900", "1920×1080", "2560×1440"], "default": "1280×720"},
			{"key": "display/vsync", "label": "垂直同步", "type": "toggle", "default": true},
			{"key": "video/ui_scale", "label": "界面缩放", "type": "slider", "min": 75, "max": 150, "step": 5, "default": 100},
			{"key": "video/show_fps", "label": "显示 FPS", "type": "toggle", "default": false},
		],
	},
	{
		"id": "audio", "title": "音频", "icon": &"哨子",
		"fields": [
			{"key": "audio/master_volume", "label": "主音量", "type": "slider", "min": 0, "max": 100, "step": 1, "default": 100},
			{"key": "audio/bgm_volume", "label": "音乐", "type": "slider", "min": 0, "max": 100, "step": 1, "default": 70},
			{"key": "audio/sfx_volume", "label": "音效", "type": "slider", "min": 0, "max": 100, "step": 1, "default": 90},
			{"key": "audio/mute_when_unfocused", "label": "失焦时静音", "type": "toggle", "default": true},
		],
	},
	{
		"id": "control", "title": "控制", "icon": &"按按钮小手",
		"fields": [
			{"key": "control/edge_scroll", "label": "屏幕边缘滚动镜头", "type": "toggle", "default": true},
			{"key": "control/edge_scroll_speed", "label": "边缘滚动速度", "type": "slider", "min": 1, "max": 10, "step": 1, "default": 5},
			{"key": "control/zoom_speed", "label": "缩放速度", "type": "slider", "min": 1, "max": 10, "step": 1, "default": 5},
			{"key": "control/middle_drag", "label": "中键拖拽平移", "type": "toggle", "default": true},
		],
	},
	{
		"id": "keys", "title": "按键", "icon": &"按按钮小手",
		"fields": [],
	},
	{
		"id": "debug", "title": "调试", "icon": &"放大镜",
		"fields": [
			{"key": "debug/overlay", "label": "调试覆盖层（F3）", "type": "toggle", "default": false},
			{"key": "debug/legend", "label": "常驻调试图例", "type": "toggle", "default": true},
			{"key": "debug/log_level", "label": "日志级别", "type": "option", "options": ["ERROR", "WARN", "INFO", "DEBUG"], "default": 2, "implemented": false},
		],
	},
]
