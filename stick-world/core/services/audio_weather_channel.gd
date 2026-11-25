extends RefCounted
## audio_weather_channel.gd —— AudioManager 天气循环播放通道（子域助手）。
##
## 职责：天气 loop（rain_loop.wav 等环境层）的加载与 WAV 无缝循环设档、
## 音量淡入/淡出/强度刷新补间（PROCESS 模式补间：暂停中淡出也能收尾）。
## 播放器**节点**仍归 AudioManager（挂 SFX 总线、暂停 stream_paused 处置、
## 测试经 get("_weather_player") 观测）——本助手只持引用，管
## "播什么、多响、怎么过渡"，不碰总线与生命周期。

## 淡入起点音量（dB）：比可听阈值更低，保证"从无到有"的听感
const FADE_FROM_DB := -60.0
## 淡出终点音量（dB）：静音底线，到点回调 stop
const FADE_OUT_TARGET_DB := -80.0

var _player: AudioStreamPlayer = null
var _tween: Tween = null


func _init(player: AudioStreamPlayer) -> void:
	_player = player


## 循环播放天气音（雨声）；volume_linear 随强度刷新，切 asset 幂等；
## fade_s > 0 音量走补间淡入（起播从 FADE_FROM_DB 爬到目标；已在播同资产时
## 只平滑刷新到新强度），0 = 立即生效。
func play(path: String, volume_linear: float, fade_s: float) -> void:
	if _player == null or not ResourceLoader.exists(path):
		return
	var stream: AudioStream = _player.stream
	if stream == null or stream.resource_path != path:
		stream = load(path)
		if stream == null:
			return
		if stream is AudioStreamWAV:
			# WAV 无缝循环：loop_end=帧数（16bit 单声道 → 字节数/2）
			(stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
			(stream as AudioStreamWAV).loop_begin = 0
			(stream as AudioStreamWAV).loop_end = (stream as AudioStreamWAV).data.size() / 2
		_player.stream = stream
	kill_tween()
	if fade_s > 0.0:
		if not _player.playing:
			_player.volume_db = FADE_FROM_DB
			_player.play()
		_tween = _player.create_tween()
		_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_tween.tween_property(_player, "volume_db",
				_to_db(clampf(volume_linear, 0.001, 1.0)), fade_s)
	else:
		_player.volume_db = _to_db(clampf(volume_linear, 0.001, 1.0))
		if not _player.playing:
			_player.play()


## 停天气音。fade_s > 0 先淡出到静音再 stop（转晴雨声不戛然而止），
## 0 = 立即停。淡出期间重复调用的幂等由 kill_tween 保证。
func stop(fade_s: float) -> void:
	if _player == null or not _player.playing:
		return
	if fade_s <= 0.0:
		kill_tween()
		_player.stop()
		return
	kill_tween()
	_tween = _player.create_tween()
	_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	_tween.tween_property(_player, "volume_db", FADE_OUT_TARGET_DB, fade_s)
	_tween.tween_callback(_player.stop)


## 淡入/淡出补间是否在跑（测试断言"走补间"用）
func is_fading() -> bool:
	return _tween != null and _tween.is_valid()


## 杀掉进行中的音量补间（新过渡/直切音量前调用，防两条补间打架）
func kill_tween() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null


static func _to_db(linear: float) -> float:
	if linear <= 0.0:
		return -80.0
	return 20.0 * (log(linear) / log(10.0))
