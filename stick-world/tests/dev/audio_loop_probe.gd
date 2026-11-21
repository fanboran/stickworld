extends Node
## 实测：AudioStreamWAV.loop_end 的单位语义——立体声下 loop_end = data.size()/2
## （= 帧数×2）是否成立。战斗氛围层加载处（music_director._start_battle_ambience）
## 对任意声道都写 data.size()/2，此探针裁决立体声件会不会在帧末与 loop_end 之间
## 读出一段越界（静音/噪声）空洞。
##
## 判据：播放位置回绕点。
##   回绕 ≈ 数据末尾（3s）      → 引擎按帧数夹取 loop_end，立体声写法成立
##   回绕 ≈ loop_end/帧率（6s） → loop_end 按写值生效，立体声件有 3s 越界空洞
##
## 运行：
##   <godot> --headless --path stick-world res://tests/dev/audio_loop_probe.tscn
## （headless 的 Dummy 驱动同样推进播放位置，audio_pause_probe 已实测；若不推进
##  则去 --headless 带窗口跑）

const SR := 48000
const DUR_S := 3.0


func _ready() -> void:
	print("[loop_probe] begin")
	await _probe_stereo_overlong_loop_end()
	await _probe_mono_exact_loop_end()
	_report_real_ambience_files()
	print("[loop_probe] done")
	get_tree().quit(0)


## 在代码里造一段 3s 立体声正弦（不必落 wav 文件），loop_end 写成字节数/2
## （= 帧数×2，复刻 music_director 的加载写法），观察回绕点。
func _probe_stereo_overlong_loop_end() -> void:
	var frames := int(SR * DUR_S)
	var data := PackedByteArray()
	data.resize(frames * 4)   # 16bit 立体声：帧数×2声道×2字节
	for i in frames:
		var v := int(12000.0 * sin(TAU * 440.0 * float(i) / SR))
		var lo := v & 0xFF
		var hi := (v >> 8) & 0xFF
		data.encode_s8(i * 4 + 1, hi)
		data.encode_s8(i * 4 + 0, lo)
		data.encode_s8(i * 4 + 3, hi)
		data.encode_s8(i * 4 + 2, lo)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.stereo = true
	stream.mix_rate = SR
	stream.data = data
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = stream.data.size() / 2     # 复刻在役加载写法
	print("[loop_probe] stereo: frames=%d data_bytes=%d loop_end=%d get_length=%.3fs"
		% [frames, stream.data.size(), stream.loop_end, stream.get_length()])
	var p := AudioStreamPlayer.new()
	p.stream = stream
	add_child(p)
	p.play()
	# 采样播放位置 7s：看回绕发生在 3s（数据末尾夹取）还是 6s（loop_end 写值生效）
	for k in 28:
		await get_tree().create_timer(0.25, true, false, true).timeout
		print("[loop_probe] stereo t=%.2fs pos=%.3fs playing=%s"
			% [(k + 1) * 0.25, p.get_playback_position(), p.playing])
	p.stop()


## 对照组：单声道正弦 2s，loop_end = 字节数/2 = 帧数（数学上恰好正确）。
func _probe_mono_exact_loop_end() -> void:
	var frames := int(SR * 2.0)
	var data := PackedByteArray()
	data.resize(frames * 2)
	for i in frames:
		var v := int(12000.0 * sin(TAU * 330.0 * float(i) / SR))
		data.encode_s8(i * 2 + 1, (v >> 8) & 0xFF)
		data.encode_s8(i * 2 + 0, v & 0xFF)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.stereo = false
	stream.mix_rate = SR
	stream.data = data
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = stream.data.size() / 2
	print("[loop_probe] mono: frames=%d data_bytes=%d loop_end=%d get_length=%.3fs"
		% [frames, stream.data.size(), stream.loop_end, stream.get_length()])
	var p := AudioStreamPlayer.new()
	p.stream = stream
	add_child(p)
	p.play()
	for k in 16:
		await get_tree().create_timer(0.25, true, false, true).timeout
		print("[loop_probe] mono t=%.2fs pos=%.3fs playing=%s"
			% [(k + 1) * 0.25, p.get_playback_position(), p.playing])
	p.stop()


## 在役环境音件的帧数账目（只打印，不播放）：验证 data.size()/2 对它们的实际含义。
func _report_real_ambience_files() -> void:
	for path in ["res://assets/audio/ambience/birds_day.wav",
			"res://assets/audio/sfx/rain_loop.wav"]:
		var stream: AudioStream = load(path)
		if stream is AudioStreamWAV:
			var w := stream as AudioStreamWAV
			print("[loop_probe] %s: stereo=%s mix_rate=%d bytes=%d bytes/2=%d get_length=%.3fs"
				% [path, w.stereo, w.mix_rate, w.data.size(), w.data.size() / 2, w.get_length()])
