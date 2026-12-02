extends Node
## 游戏配置管理（音量、显示、语言等用户设置）。
##
## 使用 Godot 内置的 ConfigFile（类 INI 格式）将玩家设置持久化到 user://settings.cfg。
## 任何设置的变更都会发出对应信号，方便 UI/音频/渲染等系统即时响应。

const SETTINGS_PATH := "user://settings.cfg"

# 音量通道
const VOLUME_CHANNELS := ["master", "bgm", "sfx"]

# 默认值表。首次启动用这些值初始化。
# 音量出厂值按 BGM 交付响度标定（全层叠加实测 -15.65 LUFS）：master 满格不预压
# （防削波由素材真峰值上限与 SFX 限幅器承担），bgm 0.7（-3.1dB）让游戏内音乐
# 落在"背景"带（全层 ≈ -18.8 LUFS），比前景音效低 4dB 以上。
var _defaults: Dictionary = {
	"audio/master_volume": 1.0,
	"audio/bgm_volume": 0.7,
	"audio/sfx_volume": 0.9,
	"display/fullscreen": false,
	"display/vsync": true,
	"display/resolution_width": 1280,
	"display/resolution_height": 720,
	"game/language": "zh",
	"game/auto_save_interval_sec": 60,
}

# 内存副本
var _data: Dictionary

# 是否自动落盘（测试进程关闭，避免污染 user://settings.cfg）
var _auto_save: bool = true

# 设置变更信号。
signal config_changed(key: String, value)
signal volume_changed(channel: String, value: float)
signal display_changed(key: String, value)


# ─────────────────────────────── 生命周期 ────────────────────────────────

func _ready() -> void:
	_data = _defaults.duplicate(true)
	load_from_disk()
	apply_startup_display()


## 启动时应用画面类设置（video/window_mode、video/ui_scale、display/vsync）。
## 键未存储（首次启动）时保持引擎默认，避免强改用户环境；headless 测试跳过。
func apply_startup_display() -> void:
	if DisplayServer.get_name() == "headless":
		return
	# Web：画布尺寸与缩放由浏览器/导出壳决定，不套桌面窗口、UI 缩放与分辨率存档。
	# 强设 window.size 会让引擎窗口小于画布，内容缩在左下角且输入坐标错位
	# （战略图 HUD 点不动的根因）。
	if OS.has_feature("web"):
		return
	if _data.has("video/window_mode"):
		apply_window_mode(int(_data["video/window_mode"]))
	if _data.has("video/ui_scale"):
		get_window().content_scale_factor = float(_data["video/ui_scale"]) / 100.0
	if _data.has("display/vsync"):
		DisplayServer.window_set_vsync_mode(
				DisplayServer.VSYNC_ENABLED if bool(_data["display/vsync"])
				else DisplayServer.VSYNC_DISABLED)
	# 窗口化时恢复上次窗口尺寸；全屏模式由 apply_window_mode 接管，不改尺寸
	if not is_fullscreen() and _data.has("display/resolution_width") 			and _data.has("display/resolution_height"):
		get_window().size = get_resolution()


## 应用窗口模式：0=窗口化，1=无边框全屏，2=独占全屏（设置面板 video/window_mode）。
func apply_window_mode(mode: int) -> void:
	var w: Window = get_window()
	if w == null:
		return
	match mode:
		0:
			w.mode = Window.MODE_WINDOWED
		1:
			w.mode = Window.MODE_FULLSCREEN
		2:
			w.mode = Window.MODE_EXCLUSIVE_FULLSCREEN


## 从磁盘加载配置。文件不存在或损坏则使用默认值并立即写一份。
func load_from_disk() -> void:
	_data = _defaults.duplicate(true)
	var cfg: ConfigFile = ConfigFile.new()
	var err: int = cfg.load(SETTINGS_PATH)
	if err != OK:
		save_to_disk()
		return
	# 合并：文件中的值覆盖默认值
	for section_key in cfg.get_sections():
		for key in cfg.get_section_keys(section_key):
			var full_key: String = "%s/%s" % [section_key, key]
			var def_val = null
			if _defaults.has(full_key):
				def_val = _defaults[full_key]
			_data[full_key] = cfg.get_value(section_key, key, def_val)


## 立即把当前内存中的配置写入磁盘。
func save_to_disk() -> void:
	if not _auto_save:
		return
	var cfg: ConfigFile = ConfigFile.new()
	for key in _data.keys():
		var s: String = key
		var idx: int = s.find("/")
		if idx < 0:
			continue
		var section: String = s.substr(0, idx)
		var k: String = s.substr(idx + 1, -1)
		cfg.set_value(section, k, _data[key])
	var err: int = cfg.save(SETTINGS_PATH)
	if err != OK:
		push_warning("[ConfigManager] 保存配置失败: %s" % SETTINGS_PATH)


## 重置为默认值并立即落盘。
func reset_to_defaults() -> void:
	_data = _defaults.duplicate(true)
	save_to_disk()
	config_changed.emit("", null)


# ─────────────────────────────── 通用读写 ───────────────────────────────

## 读取任意键的值。
func get_value(key: String) -> Variant:
	if _data.has(key):
		return _data[key]
	return null


## 设置任意键的值，自动落盘并发出 config_changed。
func set_value(key: String, value) -> void:
	if (not _data.has(key)) or _data[key] != value:
		_data[key] = value
		save_to_disk()
		config_changed.emit(key, value)


## 键是否存在。
func has_key(key: String) -> bool:
	return _data.has(key)


## 开关自动落盘（测试进程使用，避免测试写入污染玩家配置；关闭后 set_value 仅改内存）
func set_auto_save(enabled: bool) -> void:
	_auto_save = enabled


# ─────────────────────────────── 音量相关快捷函数 ─────────────────────────────

func get_volume(channel: String) -> float:
	var key: String = "audio/%s_volume" % channel
	if _data.has(key):
		return float(_data[key])
	return 0.8


## 设置音量（通道：master/bgm/sfx，线性 0~1）。本方法只负责存储与信号，
## 总线应用由订阅 volume_changed 的 AudioManager 统一执行（单一写者）。
func set_volume(channel: String, value: float) -> void:
	if VOLUME_CHANNELS.find(channel) == -1:
		push_warning("[ConfigManager] 未知音量通道: %s" % channel)
		return
	var clamped: float = clamp(value, 0.0, 1.0)
	var key: String = "audio/%s_volume" % channel
	set_value(key, clamped)
	volume_changed.emit(channel, clamped)


static func linear_to_db(value: float) -> float:
	if value <= 0.0:
		return -80.0
	return 20.0 * (log(value) / log(10.0))


# ─────────────────────────────── 显示相关快捷函数 ─────────────────────────────

func is_fullscreen() -> bool:
	if _data.has("display/fullscreen"):
		return bool(_data["display/fullscreen"])
	return false


func set_fullscreen(value: bool) -> void:
	set_value("display/fullscreen", value)
	display_changed.emit("fullscreen", value)
	if value:
		get_window().mode = Window.MODE_FULLSCREEN
	else:
		get_window().mode = Window.MODE_WINDOWED


func is_vsync() -> bool:
	if _data.has("display/vsync"):
		return bool(_data["display/vsync"])
	return true


func set_vsync(value: bool) -> void:
	set_value("display/vsync", value)
	display_changed.emit("vsync", value)
	if value:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
	else:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)


func get_resolution() -> Vector2i:
	var w: int = 1280
	var h: int = 720
	if _data.has("display/resolution_width"):
		w = int(_data["display/resolution_width"])
	if _data.has("display/resolution_height"):
		h = int(_data["display/resolution_height"])
	return Vector2i(w, h)


func set_resolution(size: Vector2i) -> void:
	set_value("display/resolution_width", size.x)
	set_value("display/resolution_height", size.y)
	display_changed.emit("resolution", size)
	if not is_fullscreen():
		get_window().size = size


# ─────────────────────────────── 游戏相关快捷函数 ─────────────────────────────

func get_language() -> String:
	if _data.has("game/language"):
		return String(_data["game/language"])
	return "zh"


func set_language(lang: String) -> void:
	set_value("game/language", lang)


func get_auto_save_interval() -> int:
	if _data.has("game/auto_save_interval_sec"):
		return int(_data["game/auto_save_interval_sec"])
	return 60


func set_auto_save_interval(sec: int) -> void:
	set_value("game/auto_save_interval_sec", int(clamp(sec, 0, 3600)))