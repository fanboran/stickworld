extends SceneTree
## 实测：QOA 导入（compress/mode=2，项目全量 wav 的默认）下，
## 在役 loop 数学（loop_end = data.size()/2）行为如何。
## 对象：真实经 .import 导入的 rain_loop.wav（4s，44.1k 单声道）。
##   打印 format/data.size()/帧数 → 判断 loop_end 落点；
##   播放并采样位置 → 找回绕点（首现"位置变小"）。
##
## 运行：<godot> --headless --path stick-world -s res://tests/dev/audio_qoa_loop_probe.gd

var _last_pos := -1.0
var _wrap_at := -1.0
var _p: AudioStreamPlayer
var _t := 0.0


func _init() -> void:
	var stream: AudioStream = load("res://assets/audio/sfx/rain_loop.wav")
	if stream is AudioStreamWAV:
		var w := stream as AudioStreamWAV
		var frames := int(w.get_length() * w.mix_rate)
		print("[qoa_probe] format=%d (1=PCM16) stereo=%s data=%d bytes/2=%d frames=%d"
			% [w.format, w.stereo, w.data.size(), w.data.size() / 2, frames])
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = w.data.size() / 2     # 复刻在役数学
		print("[qoa_probe] loop_end=%d (%.2fs 处回绕,若 < %.2fs 则提前截断)"
			% [w.loop_end, float(w.loop_end) / w.mix_rate, w.get_length()])
	_p = AudioStreamPlayer.new()
	root.add_child(_p)
	_p.stream = stream
	_p.play()


func _process(delta: float) -> bool:
	_t += delta
	if _t >= 0.5:
		_t = 0.0
		var pos := _p.get_playback_position()
		if _last_pos >= 0.0 and pos < _last_pos and _wrap_at < 0.0:
			_wrap_at = _last_pos
			print("[qoa_probe] 回绕点 ≈ %.2fs (playing=%s)" % [_wrap_at, _p.playing])
		if pos > 0.05 or _last_pos > 0.0:
			print("[qoa_probe] t pos=%.2fs" % pos)
		_last_pos = pos
		if _wrap_at > 0.0 and pos > _wrap_at * 0.5 and pos < _wrap_at * 2.0 + 2.0:
			return true   # 已见到第二轮，收工
	return false
