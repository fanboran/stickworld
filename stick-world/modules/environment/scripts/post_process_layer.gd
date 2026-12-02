class_name PostProcessLayer
extends CanvasLayer
## 全屏后处理层 —— "精品小游戏"质感渲染（Demo P3）。
##
## 六层后处理一次采样完成（见 post_process.gdshader）：暖色分级 / 顶部天光 /
## 太阳炫光(glow+streak+ghost) / 渐晕 / 边缘色差 / 胶片颗粒。
##
## 摆放：layer = 0.5 —— 压在游戏世界（默认画布）之上、UIROOT（layer=1）之下，
## UI 永不受后处理污染。由 SystemSetup 装配，bind_env 注入环境系统做昼夜联动
## （夜晚太阳炫光与天光淡出，白天恢复）。

const PostShader: Shader = preload("res://modules/environment/shaders/post_process.gdshader")

var _rect: ColorRect = null
var _mat: ShaderMaterial = null
var _env_system: Node = null
var _time_acc: float = 0.0
## 颗粒强度覆盖（>=0 生效）：录 GIF 用——颗粒是逐帧噪声，会让 GIF 增量压缩失效
var _grain_override: float = -1.0


## 覆盖胶片颗粒强度（录屏/截图场景降噪用；负值恢复昼夜自动）
func set_grain_override(v: float) -> void:
	_grain_override = v


func _ready() -> void:
	# 例外节点（process_mode 分层表）：本节点 ALWAYS——炫光"暂停淡出/恢复淡入"
	# 是暂停状态的视觉反应（is_paused 查询保留），冻结期间不 tick 就永远淡不出去
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 0.5
	add_to_group("post_process_layer")
	_rect = ColorRect.new()
	_rect.name = "PostProcessRect"
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	_mat.shader = PostShader
	_rect.material = _mat
	add_child(_rect)


## 屏幕太阳位置（UV 0~1）：HD-2D 天体弧线等外部系统驱动用；
## 不调用则保持 shader 默认右上角（0.78, 0.16）
func set_sun_uv(uv: Vector2) -> void:
	_mat.set_shader_parameter("sun_uv", uv)


## 注入环境系统（昼夜联动数据源）；null 时炫光恒定白天强度
func bind_env(env_system: Node) -> void:
	_env_system = env_system


## 天气压光因子（0 晴 ~1 全量雨，hd2d 雨层逐帧推送）：雨天太阳炫光压掉、
## 饱和度降档、顶部天光收量——"太阳底下下雨"的穿帮由这里兜住
var _weather_factor: float = 0.0


## 由雨层（hd2d_rain.gd）按视觉雨强逐帧推送；无雨层时不调（恒 0 = 晴天）
func set_weather_factor(f: float) -> void:
	_weather_factor = clampf(f, 0.0, 1.0)


## 野外档开关（战场/资源图）：关掉太阳炫光与暖调顶光，暖色 tint 归中性；
## 城市场景关闭后回到原昼夜联动。
func set_wild_tone(on: bool) -> void:
	_wild_tone = on


## 炫光淡入淡出系数（暂停淡出/恢复淡入——全屏光斑压在 ESC 菜单面板周围很扎眼）
var _flare_fade: float = 1.0
## 野外档（战场/资源图）：漫射林光，不要太阳炫光/暖调顶光；由 hd2d 野外背景层写
var _wild_tone: bool = false


func _process(delta: float) -> void:
	_time_acc += delta
	_mat.set_shader_parameter("time_seed", _time_acc)
	# 暂停（ESC 菜单/模态）时炫光快速淡出，恢复时淡入
	if TimeManager != null and TimeManager.is_paused():
		_flare_fade = maxf(0.0, _flare_fade - 4.0 * delta)
	else:
		_flare_fade = minf(1.0, _flare_fade + 2.0 * delta)
	if _env_system == null or not _env_system.has_method("get_current_light_color"):
		# 无环境绑定（独立渲染/工装）：天气因子仍然生效（雨天炫光照压、饱和照降）
		_mat.set_shader_parameter("flare_intensity", (1.0 - 0.85 * _weather_factor) * _flare_fade)
		_mat.set_shader_parameter("saturation", 1.08 - 0.30 * _weather_factor)
		_apply_wild_tone()
		return
	# 环境亮度（CanvasModulate luminance）：白天≈1，夜晚被压暗
	var lum: float = _env_system.get_current_light_color().get_luminance()
	var day_t: float = clampf((lum - 0.55) / 0.35, 0.0, 1.0)
	var rain_k: float = 1.0 - 0.85 * _weather_factor
	_mat.set_shader_parameter("flare_intensity", (0.22 + 0.78 * day_t) * _flare_fade * rain_k)
	# 顶部天光：白天 0.14 峰值，夜晚压到 0.02 残辉（夜空底色已由清屏色接管，
	# 暖调天光叠黑天会发脏——2026-09-06 夜空压暗配套调整）；雨天折半收量
	_mat.set_shader_parameter("top_light", (0.02 + 0.12 * day_t) * (1.0 - 0.5 * _weather_factor))
	# 夜晚整体冷暗，颗粒稍增（胶片夜戏感）
	_mat.set_shader_parameter("warm_tint", Vector3(1.045 - 0.05 * (1.0 - day_t), 1.0, 0.945 + 0.07 * (1.0 - day_t)))
	# 雨天降饱和（阴天色感；晴天不触碰该 uniform，维持 shader 默认 1.08）
	if _weather_factor > 0.003:
		_mat.set_shader_parameter("saturation", 1.08 - 0.30 * _weather_factor)
	# 胶片颗粒已移除（2026-09-06 用户指示：白色噪点观感差；参数保留兼容，
	# 恒 0 强度——shader 与录屏 override 接口不再动）
	_mat.set_shader_parameter("grain_strength", 0.0)
	_apply_wild_tone()


## 野外档覆盖（放在昼夜/天气写入之后）：无太阳盘、无暖顶光、tint 归中性
func _apply_wild_tone() -> void:
	if not _wild_tone:
		return
	_mat.set_shader_parameter("flare_intensity", 0.0)
	_mat.set_shader_parameter("top_light", 0.0)
	_mat.set_shader_parameter("warm_tint", Vector3(1.0, 1.0, 1.0))
