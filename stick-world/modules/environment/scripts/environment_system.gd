class_name EnvironmentSystem
extends Node
## 环境系统 —— 跨场景保持的环境效果。
##
## P0 阶段实现：
##   - 时间推进（接 WorldState.game_time）
##   - 时间映射到 CanvasModulate.color（按关键帧插值）
##
## 天气（clear/rain，可扩雪/雾）：状态机在本节点（跨场景保持），视觉由消费方
## 拉取（HD-2D 雨层经 environment_system 组逐帧轮询），声音由本系统直接驱动
## AudioManager 天气循环播放器（雨声淡入/转晴淡出）。
## 后续阶段扩展：雪/雾、天气随剧本自动演变、地面震动、生物群落。
## 详见 docs/技术/架构/场景与战斗/场景与战斗架构.md §环境系统。

# EnvironmentAPI 是全局 class_name，无需 preload

# ─────────────────────────────── Inspector 参数 ────────────────────────────────
## 时间推进速度（现实秒 : 游戏小时）。默认 600 秒 = 24 小时（一昼夜 10 分钟；
## 60 秒过快，观察不到建筑灯火与 NPC 生活节律）
@export var seconds_per_day: float = 600.0

## 跟随玩家的营火光开关（默认关：2026-09-06 用户指示去掉角色夜晚自发光，
## 泰拉瑞亚夜晚无随身光源，地表靠剪影+星光辨识；P2 逐光源布点时再启用）
@export var camp_light_enabled: bool = false

## 新游戏开局时刻（清晨 8 点，昼夜档位=白天；GameRoot 新游戏分支经
## reset_to_new_run_clock 播种，与 tscn 内 time_of_day=8.0 同源）
const MORNING_HOUR := 8.0

## 当前时间（0.0 ~ 24.0）
@export var time_of_day: float = MORNING_HOUR:
	set(v):
		time_of_day = fposmod(v, 24.0)

## 上一次推给音乐总监的昼夜档（避免每帧 set_context；null = 尚未推过）。
## None 用 Variant 表示而不是 false，否则首帧的 00:00 会被"与 false 相同"吞掉。
var _music_night: Variant = null

# ─────────────────────────────── 天气状态机 ────────────────────────────────
## 天气是跨场景保持的全局环境态（与时间同级）：状态只存本节点，消费方拉取
## ——HD-2D 雨层（hd2d_rain.gd）经 "environment_system" 组找到本节点逐帧轮询；
## 声音反方向：本系统切换天气时直接推给 AudioManager 天气循环播放器。
## 默认按游戏小时自动在晴/雨间轮换（weather_auto）；剧本/调试面板可 set_weather
## 抢占一个完整天气时段，或 set_weather_auto(false) 完全交给剧本驱动。

## 天气变化信号（模块节点信号；未走 EventBus——消费方经组轮询或直连本节点）
signal weather_changed(weather: String, intensity: float)

const WEATHER_CLEAR := "clear"
const WEATHER_RAIN := "rain"
## 已登记天气类型（雪/雾在数组追加即可，视觉侧按类型消费）
const WEATHER_TYPES: Array = [WEATHER_CLEAR, WEATHER_RAIN]

## 强度档（轻/中/重 → 线性 0~1）。set_weather 第二参可传档名字符串或数值；
## 数值直接钳 0~1，供剧本需要连续强度时用。
const INTENSITY_PRESETS := {
	"light": 0.35,
	"normal": 0.65,
	"heavy": 1.0,
}

## 雨声循环资产（在役；导入已改 PCM16 单声道，AudioManager 侧按帧数设 WAV 循环）
const RAIN_AUDIO_PATH := "res://assets/audio/sfx/rain_loop.wav"
## 雨声音量随强度线性映射（线性 0~1 通道音量；轻雨垫底、重雨明显）
const RAIN_VOL_MIN := 0.22
const RAIN_VOL_MAX := 0.62
## 雨声淡入/淡出时长（s）：转晴时雨声先收，视觉雨丝随消费方自己的平滑系数收
const WEATHER_AUDIO_FADE_S := 2.0
## 自动演变：晴 8~16 小时 ↔ 雨 3~7 小时（游戏小时；一昼夜 24h ≈ 现实 10 分钟）
const AUTO_CLEAR_HOURS := Vector2(8.0, 16.0)
const AUTO_RAIN_HOURS := Vector2(3.0, 7.0)
## 自动落雨的强度区间（轻到中重；避免每场雨都是暴雨）
const AUTO_RAIN_MIN := 0.35
const AUTO_RAIN_MAX := 0.85

## 当前天气名（WEATHER_TYPES 之一；默认晴）
var weather: String = WEATHER_CLEAR
## 当前天气强度 0~1（clear 恒 0；rain 由档位/数值给定）
var weather_intensity: float = 0.0
## 自动天气演变开关（默认开；关掉后完全由 set_weather 驱动）
@export var weather_auto: bool = true


# ─────────────────────────────── 内部状态 ────────────────────────────────
var _canvas_modulate: CanvasModulate = null

## 自动天气计时（游戏小时）与随机源（本局种子播种，多局天气不同）
var _weather_hours_left: float = 0.0
var _weather_rng := RandomNumberGenerator.new()

## 跟随玩家（接管实体）的暖光（PLACEHOLDER 素材 2026-08-22；替换项 P2）：
## 夜晚玩家自带的营火/灯笼光。位置跟踪玩家而非镜头——玩家不在场（主菜单/战斗空场）
## 时降为微光并在玩家出现前不移动。贴图为运行时生成的径向渐变，非手绘资产。
var _camp_light: PointLight2D = null

## 玩家实体查询（装配期下行注入：SystemSetup 注入 GameRoot.get_player_entity 的
## Callable）。environment 是 L1，不自行向上遍历找 L3 组装根；未注入（测试裸树/
## 主菜单）时返回 null → 营火光静止。查询应返回 Node2D 或 null。
var _player_query: Callable = Callable()


# ─────────────────────────────── 生命周期 ────────────────────────────────

func _ready() -> void:
	# 登记组：消费方（HD-2D 雨层等表现层）经 "environment_system" 组发现本节点
	# 拉取天气/时间态——L1 表现侧不向上遍历场景树（同 post_process_layer 组语义）
	add_to_group("environment_system")
	_ensure_canvas_modulate()
	_ensure_camp_light()
	_seed_weather_rng()
	_schedule_weather()
	if WorldState:
		# WorldState.game_time 单位为小时（0~24），存档加载后已有值则恢复，
		# 否则以本节点初始 time_of_day 为准
		if WorldState.game_time > 0.0:
			time_of_day = WorldState.game_time
		else:
			WorldState.game_time = time_of_day
	# 读档不重载本场景（SaveHandler 原地换地图）：game_loaded 发射时 WorldState.game_time
	# 已恢复为存档时刻，本地时钟须回读对齐——否则 _process 下一帧会用读档前的旧值
	# 覆盖掉刚恢复的时间，读档永远回不到存档时刻
	if EventBus and EventBus.has_signal("game_loaded"):
		EventBus.game_loaded.connect(_on_game_loaded)
	# 新开局信号在 WorldState.start_new_run 内、run_seed 已刷新后发射——此时用本局
	# 种子重排天气，保证同种子开局天气序列一致（GameRoot 的时钟重置早于该信号）
	if WorldState and WorldState.has_signal("new_run_started"):
		WorldState.new_run_started.connect(_on_new_run_started)
	# 立即设置初始光照，避免首帧白屏
	_update_lighting()
	# 初始昼夜/雨天推给音乐总监（读档恢复的时刻也要让夜曲/虫鸣立刻对上）
	_sync_music_context()


func _on_new_run_started() -> void:
	_seed_weather_rng()
	_schedule_weather()
	_sync_music_context()


## 读档时钟对齐。WorldState 在 autoload 阶段先连接 game_loaded（恢复 game_time），
## 本节点场景加载时后连——信号按连接顺序派发，本回调进入时恢复已完成。
## game_time==0 与 _ready 同约定视为"无时间信息"（旧档缺字段），维持当前时钟不跳 0 点。
func _on_game_loaded(_slot_index: int) -> void:
	if WorldState and WorldState.game_time > 0.0:
		time_of_day = WorldState.game_time
	_sync_music_context()


## 新开局时钟重置（GameRoot 新游戏分支调用）。本节点 _ready 只在场景加载时跑一次，
## 同进程重开一局时 _ready 已把上一局残留时刻采纳进本地时钟，须显式重置回清晨；
## 同时写回 WorldState，避免 GameRoot 归零值（0 点）在中间帧被地图读到判成黑夜。
func reset_to_new_run_clock() -> void:
	time_of_day = MORNING_HOUR
	if WorldState:
		WorldState.game_time = time_of_day
	# 新局天气从晴开始（若上一局正在下雨，信号会让雨层/雨声同步收掉）
	set_weather(WEATHER_CLEAR)
	_seed_weather_rng()
	_schedule_weather()
	_sync_music_context()


func _process(delta: float) -> void:
	# 昼夜推进：本节点 PAUSABLE，暂停冻结由引擎总闸负责（原 is_paused 自查已删）；
	# 步长经 sim_delta 携带速度档——修复「倍速不作用于昼夜」的节律脱钩
	var advanced_hours: float = 0.0
	if TimeManager:
		var hours_per_second: float = 24.0 / seconds_per_day
		var prev_time := time_of_day
		advanced_hours = hours_per_second * TimeManager.sim_delta(delta)
		time_of_day += advanced_hours
		if WorldState:
			WorldState.game_time = time_of_day
		# 跨 24 回绕 = 新的一天：发日脉冲（M2 世界账面 tick 锚，无参纯节拍；
		# 严格小于判定——零推进量不误报，单帧步长远小于 24h 无多重回绕）
		if time_of_day < prev_time:
			if EventBus and EventBus.has_signal("world_day_advanced"):
				EventBus.world_day_advanced.emit()
	# 天气按游戏小时轮换（暂停/倍速经 sim_delta 已折算；零推进不推进计时）
	_advance_weather(advanced_hours)
	# 更新光照
	_update_lighting()
	_update_camp_light()
	# 昼夜跨档（白天↔夜晚）时推音乐总监：同主题换调式的夜曲 + 虫鸣环境层。
	# 每帧只比较一个 bool，不做字符串/dB 计算。
	var night: bool = EnvironmentAPI.is_night(time_of_day)
	if _music_night == null or bool(_music_night) != night:
		_sync_music_context()


## 昼夜/雨天 → MusicDirector 情境（跨场景常驻的总监由世界侧推送，core 不反向依赖模块）。
## 雨天只影响环境层：雨声循环已由本系统的天气通道负责，音乐总监把鸟/虫让位。
func _sync_music_context() -> void:
	if MusicDirector == null:
		return
	_music_night = EnvironmentAPI.is_night(time_of_day)
	MusicDirector.set_time_of_day(bool(_music_night))
	MusicDirector.set_context("rain", weather == WEATHER_RAIN)


# ─────────────────────────────── 夜间光源（PLACEHOLDER）────────────────────────────────

func _ensure_camp_light() -> void:
	_camp_light = PointLight2D.new()
	_camp_light.name = "CampLight"
	var tex := GradientTexture2D.new()
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	tex.width = 512
	tex.height = 512
	var grad := Gradient.new()
	grad.set_color(0, Color(1.0, 0.82, 0.55, 0.9))
	grad.set_color(1, Color(1.0, 0.75, 0.45, 0.0))
	tex.gradient = grad
	_camp_light.texture = tex
	_camp_light.texture_scale = 3.0
	_camp_light.energy = 0.0
	add_child(_camp_light)


## 光强随环境亮度反相（越夜越亮），位置跟踪玩家（接管实体）脚下。
## 默认关闭（camp_light_enabled=false）：energy 归零，仅保留节点供调试面板读取。
func _update_camp_light() -> void:
	if _canvas_modulate == null or _camp_light == null:
		return
	if not camp_light_enabled:
		_camp_light.energy = 0.0
		return
	var brightness: float = _canvas_modulate.color.get_luminance()
	var t: float = clampf((0.72 - brightness) / 0.34, 0.0, 1.0)
	_camp_light.energy = lerpf(_camp_light.energy, t * 1.1, 0.08)
	var player: Node2D = _find_player_entity()
	if player == null:
		return
	# 玩家脚下 + 轻微上移（光心在人物重心而非脚底板）
	var target_pos: Vector2 = player.global_position + Vector2(0, -24.0)
	_camp_light.global_position = _camp_light.global_position.lerp(target_pos, 0.12)


## 找玩家（接管）实体：经装配期注入的查询 Callable 取值（environment 与 world
## 无静态/运行时上行依赖）。未注入或查询无结果返回 null → 营火光静止。
func _find_player_entity() -> Node2D:
	if not _player_query.is_valid():
		return null
	var p: Variant = _player_query.call()
	if p != null and is_instance_valid(p) and p is Node2D:
		return p as Node2D
	return null


# ─────────────────────────────── 内部 ────────────────────────────────

func _ensure_canvas_modulate() -> void:
	_canvas_modulate = get_node_or_null("CanvasModulate") as CanvasModulate
	if _canvas_modulate == null:
		_canvas_modulate = CanvasModulate.new()
		_canvas_modulate.name = "CanvasModulate"
		add_child(_canvas_modulate)


func _update_lighting() -> void:
	if _canvas_modulate == null:
		return
	_canvas_modulate.color = EnvironmentAPI.sample_light_color(time_of_day)
	# 天空底色走清屏色（Terraria ColorOfTheSkies 同构）：不经过 CanvasModulate，
	# 星/月在黑天上保持亮度、云与背景贴图仍由 CanvasModulate 染色
	RenderingServer.set_default_clear_color(EnvironmentAPI.sample_sky_bg_color(time_of_day))


## 按关键帧插值采样光照颜色
static func _sample_light_color(hour: float) -> Color:
	return EnvironmentAPI.sample_light_color(hour)


# ─────────────────────────────── 公共 API ────────────────────────────────

## 注入玩家实体查询（装配期下行注入；返回 Node2D 或 null）。测试/裸树不注入即可，
## 营火光保持静止，不回退到全树查找。
func set_player_query(query: Callable) -> void:
	_player_query = query


## 设置一天的现实秒数
func set_seconds_per_day(seconds: float) -> void:
	seconds_per_day = maxf(1.0, seconds)


## 直接设置时间（0~24）
func set_time_of_day(hour: float) -> void:
	time_of_day = hour


## 获取当前时间
func get_time_of_day() -> float:
	return time_of_day


## 获取当前 CanvasModulate 颜色（供测试验证）
func get_current_light_color() -> Color:
	if _canvas_modulate == null:
		return Color.WHITE
	return _canvas_modulate.color


# ─────────────────────────────── 天气公共 API ────────────────────────────────

## 设置天气。name ∈ WEATHER_TYPES（未登记名 push_warning 并忽略，防剧本侧拼错
## 静默落到晴）；intensity 可传档名（"light"/"normal"/"heavy"）或 0~1 数值。
## clear 强度恒 0。同天气同强度幂等（不重发信号/不重启雨声）。
func set_weather(name: String, intensity: Variant = "normal") -> void:
	if not (name in WEATHER_TYPES):
		push_warning("[Environment] 未登记的天气类型: %s（忽略）" % name)
		return
	var inten: float = _resolve_intensity(intensity)
	if name == WEATHER_CLEAR:
		inten = 0.0
	if name == weather and absf(inten - weather_intensity) < 0.001:
		return
	weather = name
	weather_intensity = inten
	weather_changed.emit(weather, weather_intensity)
	_apply_weather_audio()
	# 雨/晴同步给音乐总监：雨天环境层让位（鸟叫不能出现在雨里），音乐本身不变
	_sync_music_context()
	# 手动设定同样占一个完整天气时段（晴 8~16h / 雨 3~7h），到点后自动轮换；
	# 剧本要永久锁定某天气时调 set_weather_auto(false)。
	_schedule_weather()


## 自动天气演变开关。关闭后 set_weather 仍立即生效，但不再自动轮换。
func set_weather_auto(enabled: bool) -> void:
	weather_auto = enabled
	if enabled:
		_schedule_weather()


## 当前天气剩余游戏小时（自动轮换倒计时；调试/测试可读）
func get_weather_hours_left() -> float:
	return _weather_hours_left


## 当前天气名
func get_weather() -> String:
	return weather


## 当前天气强度（0~1；clear 恒 0）
func get_weather_intensity() -> float:
	return weather_intensity


## 自动轮换推进：active 游戏小时耗尽后晴↔雨切换，并重排下一时段。
func _advance_weather(advanced_hours: float) -> void:
	if not weather_auto or advanced_hours <= 0.0:
		return
	_weather_hours_left -= advanced_hours
	if _weather_hours_left > 0.0:
		return
	if weather == WEATHER_RAIN:
		set_weather(WEATHER_CLEAR)
	else:
		set_weather(WEATHER_RAIN, _weather_rng.randf_range(AUTO_RAIN_MIN, AUTO_RAIN_MAX))


## 按当前天气排下一段停留时长（游戏小时）
func _schedule_weather() -> void:
	var span := AUTO_RAIN_HOURS if weather == WEATHER_RAIN else AUTO_CLEAR_HOURS
	_weather_hours_left = _weather_rng.randf_range(span.x, span.y)


## 随机源播种：优先本局种子（同局同天气序列），无种子时随机（测试/裸树）
func _seed_weather_rng() -> void:
	var seed_value: int = WorldState.run_seed if WorldState != null else 0
	if seed_value != 0:
		_weather_rng.seed = seed_value
	else:
		_weather_rng.randomize()


## 强度入参归一：档名字符串查 INTENSITY_PRESETS（未登记档名回落 normal 并警告），
## 数值钳 0~1
func _resolve_intensity(intensity: Variant) -> float:
	if intensity is String:
		if INTENSITY_PRESETS.has(intensity):
			return float(INTENSITY_PRESETS[intensity])
		push_warning("[Environment] 未登记的强度档: %s（回落 normal）" % str(intensity))
		return float(INTENSITY_PRESETS["normal"])
	return clampf(float(intensity), 0.0, 1.0)


## 天气 → 雨声：rain 淡入（音量随强度），clear/其他淡出转晴。
## AudioManager 缺席（裸最小树）时静默跳过——声音是增强，不是状态机的依赖。
func _apply_weather_audio() -> void:
	if weather == WEATHER_RAIN:
		var vol: float = lerpf(RAIN_VOL_MIN, RAIN_VOL_MAX, weather_intensity)
		AudioManager.play_weather(RAIN_AUDIO_PATH, vol, WEATHER_AUDIO_FADE_S)
	else:
		AudioManager.stop_weather(WEATHER_AUDIO_FADE_S)
