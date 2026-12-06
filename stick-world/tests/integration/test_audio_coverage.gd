extends Node
## 集成测试：音频覆盖自检（headless、零出声）。
##
## 运行：
##   godot --headless --path stick-world res://tests/integration/test_audio_coverage.tscn
##
## 与 test_sfx_policy 的分工：那套测**行为**（节流/合并/预算/定位/压限）；
## 本套测**覆盖与总线链路**——任何"表里有、资产没有""事件有、没人触发"
## "音乐情境有、曲目没有""响度越顶"的缺口都在这里现形：
##
##   1. SFX 覆盖：每个事件的全部变体可加载；WAV 采样峰值 ≤ -0.5dBFS 且零削波
##   2. SFX 接线：每个事件键在项目脚本里至少一处调用点（排除 AudioManager 自身，
##      生命周期事件按 EventBus 接线记在允许表里并写明理由）
##   3. 孤儿资产：交付目录里每个 wav 都被某张表引用（雨声走天气通道，单独登记）
##   4. 音乐覆盖：菜单/聚落昼/聚落夜/户外昼/户外夜/战场荒原/室内/大建筑/战略图/
##      战斗 十个情境都能解析到清单里的 cue；四个标点齐备；层文件真实存在
##   5. 环境音：每个情境解析出的环境层文件存在；雨天让位给天气通道
##   6. 总线链路：Master/BGM/SFX 三总线、BGM/SFX → Master、SFX 限幅器、BGM 侧链；
##      总线音量 = 通道线性音量（+压限），不存在双重衰减
##   7. 昼夜/雨天判定：EnvironmentAPI.is_night 与雨声资产在位
##
## 客观响度（L_evt/LUFS）在离线管线判定：python tools/sfx/qa_sfx.py --check、
## python tools/sfx/normalize_delivery.py --check；本套只管"不削波、能加载"。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const Rules := preload("res://core/services/music_context_rules.gd")

const SFX_DIR := "res://assets/audio/sfx/"
const AMBIENCE_DIR := "res://assets/audio/ambience/"
const MANIFEST_PATH := "res://assets/audio/bgm/music_manifest.json"
const BGM_DIR := "res://assets/audio/bgm/"
const RAIN_LOOP := "res://assets/audio/sfx/rain_loop.wav"

## SFX 接线扫描的允许表：这些事件的调用点写在 AudioManager 的 EventBus 接线里
##（扫描刻意排除 audio_manager.gd 本身，否则"表定义"会被误当成"有人调用"）。
const WIRING_ALLOWLIST := {
	"game_saved": "EventBus.game_saved → AudioManager._wire_event_bus",
	"battle_ended_win": "EventBus.battle_ended(victory=true) → AudioManager（动态选键）",
	"battle_ended_lose": "EventBus.battle_ended(victory=false) → AudioManager（动态选键）",
	# 野外资源点随 95777ca7 整块撤除（resource_node.gd 已删），采集链路与它的
	# 敲击/伐木音一起预埋；接回资源点时由资源点模型层触发（见覆盖与响度报告）。
	"harvest_hit": "预埋：野外资源点已撤除，resource_node 恢复时接线",
	"harvest_wood": "预埋：野外资源点已撤除，resource_node 恢复时接线",
}

## 情境覆盖表：名 / 情境字典 / 期望 cue。覆盖到每一种"该有音乐的时刻"。
const MUSIC_CONTEXTS := [
	["主菜单", {"menu": true}, "menu_title"],
	["聚落·白天", {"started": true, "map_type": 0}, "village"],
	["聚落·夜晚", {"started": true, "map_type": 0, "night": true}, "village_night"],
	["户外·白天", {"started": true, "map_type": 2}, "field_day"],
	["户外·夜晚", {"started": true, "map_type": 2, "night": true}, "field_night"],
	["战场荒原", {"started": true, "map_type": 1}, "battlefield"],
	["室内·小房间", {"started": true, "map_type": 3}, "interior"],
	["室内·大建筑", {"started": true, "map_type": 4}, "interior_hall"],
	["战略图", {"started": true, "strategic": true}, "strategic"],
	["战斗", {"started": true, "battle": true}, "battle"],
]

const STINGERS := ["sting_victory", "sting_defeat", "sting_conquest", "sting_arrival"]

var _runner: TestRunner
var _manifest: Dictionary = {}


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("SFX: 全部变体可加载且不削波", _test_sfx_assets, false)
	_runner.add_test("SFX: 每个事件至少一处调用点", _test_sfx_wiring, false)
	_runner.add_test("SFX: 交付目录无孤儿资产", _test_no_orphan_assets, false)
	_runner.add_test("音乐: 十情境都有曲目且层文件在位", _test_music_contexts, false)
	_runner.add_test("音乐: 四个标点齐备", _test_stingers, false)
	_runner.add_test("环境音: 情境映射到在位资产、雨天让位", _test_ambience, false)
	_runner.add_test("总线: 三总线链路与效果器不叠挂", _test_bus_chain, false)
	_runner.add_test("总线: 音量只由 AudioManager 写一次（无双重衰减）", _test_bus_gain, false)
	_runner.add_test("昼夜: 夜景判定与雨声资产在位", _test_day_night_rain, false)
	_run_tests_async()


func _run_tests_async() -> void:
	await _runner.run_async()
	await get_tree().process_frame
	await get_tree().process_frame
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _load_manifest() -> Dictionary:
	if not _manifest.is_empty():
		return _manifest
	if not FileAccess.file_exists(MANIFEST_PATH):
		return {}
	var f := FileAccess.open(MANIFEST_PATH, FileAccess.READ)
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) == TYPE_DICTIONARY:
		_manifest = parsed
	return _manifest


func _cue_entry(cue_id: String) -> Dictionary:
	return (_load_manifest().get("cues", {}) as Dictionary).get(cue_id, {})


# ─────────────────────────────── SFX 资产 ────────────────────────────────

## 全部变体逐个加载（不是"至少一个"）：变体池"部分缺失"会让随机抽到缺件时静默丢音。
## 同时读 WAV 的 PCM 数据做峰值/削波守卫——响度层目标由离线 qa 判定，这里只守
## "绝不削波、绝不越顶"的硬门槛。
func _test_sfx_assets() -> void:
	var missing: Array = []
	var hot: Array = []
	for event_name in AudioManager.SFX_EVENTS.keys():
		var entry: Variant = AudioManager.SFX_EVENTS[event_name]
		var paths: Array = entry if entry is Array else [entry]
		for p in paths:
			if not ResourceLoader.exists(String(p)):
				missing.append("%s → %s" % [event_name, p])
				continue
			var stream: AudioStream = load(String(p))
			_runner.assert_not_null(stream, "事件 %s 的资产应可加载：%s" % [event_name, p])
			# 峰值/削波读**源文件字节**，不读导入缓存：SFX 的 .import 是 QOA 压缩
			#（compress/mode=2），解码后的 PCM 已不是交付字节，量测会被压缩器改写。
			var pcm := _read_pcm16(String(p))
			_runner.assert_false(pcm.is_empty(), "应能解析 WAV 头：%s" % p)
			if pcm.is_empty():
				continue
			_runner.assert_equal(int(pcm["format"]), 1, "%s 应是 PCM 编码" % p)
			_runner.assert_equal(int(pcm["bits"]), 16, "%s 应是 16bit" % p)
			var peak_db: float = 20.0 * log(float(pcm["peak"]) / 32768.0) / log(10.0)
			if peak_db > -0.5:
				hot.append("%s（%.1f dBFS）" % [p, peak_db])
			_runner.assert_true(int(pcm["clips"]) == 0,
				"%s 不应有削波样点（音效削波 = 炸耳朵）" % p)
	_runner.assert_true(missing.is_empty(),
		"以下 SFX 资产缺失（事件会静默丢音）：%s" % str(missing))
	_runner.assert_true(hot.is_empty(),
		"以下 SFX 采样峰值 > -0.5dBFS（留给叠加/限幅余量）：%s" % str(hot))


## 读源 WAV 的 fmt/data 块，返回 {format, bits, channels, peak, clips}（PCM16）。
## 只认 canonical RIFF；遇到非 PCM/非 16bit 由调用方断言失败（交付格式统一）。
func _read_pcm16(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var head := f.get_buffer(12)
	if head.size() < 12 or head.slice(0, 4).get_string_from_ascii() != "RIFF" \
			or head.slice(8, 12).get_string_from_ascii() != "WAVE":
		return {}
	var out := {"format": 0, "bits": 0, "channels": 0, "peak": 0, "clips": 0}
	while f.get_position() + 8 <= f.get_length():
		var chunk_id := f.get_buffer(4).get_string_from_ascii()
		var size := f.get_32()
		if chunk_id == "fmt ":
			out["format"] = f.get_16()
			out["channels"] = f.get_16()
			f.get_32()                        # sample rate
			f.get_32()                        # byte rate
			f.get_16()                        # block align
			out["bits"] = f.get_16()
			var rest: int = size - 16
			if rest > 0:
				f.seek(f.get_position() + rest)
		elif chunk_id == "data":
			var bytes: PackedByteArray = f.get_buffer(size)
			var i: int = 0
			while i + 1 < bytes.size():
				var v: int = bytes.decode_s16(i)
				out["peak"] = maxi(int(out["peak"]), absi(v))
				if absi(v) >= 32767:
					out["clips"] = int(out["clips"]) + 1
				i += 2
			break
		else:
			f.seek(f.get_position() + size)
		# RIFF 块按偶数字节对齐（奇数长度补 1 字节）
		if size % 2 == 1:
			f.seek(f.get_position() + 1)
	f.close()
	return out


# ─────────────────────────────── SFX 接线 ────────────────────────────────

## 静态接线扫描：事件键是调用点与事件表之间的契约。缺调用点 = 资产永远不响
## （unit_hurt 曾因三个文件不存在而静默多年；这里防的是反向：文件在、没人叫）。
func _test_sfx_wiring() -> void:
	var files: Array = []
	_collect_gd("res://", files)
	var corpus := ""
	for path in files:
		corpus += FileAccess.get_file_as_string(String(path)) + "\n"
	var unwired: Array = []
	for event_name in AudioManager.SFX_EVENTS.keys():
		if WIRING_ALLOWLIST.has(event_name):
			continue
		if not corpus.contains("\"%s\"" % event_name):
			unwired.append(event_name)
	_runner.assert_true(unwired.is_empty(),
		"以下事件没有任何调用点（加了音效但没人触发）：%s" % str(unwired))


## 递归收集项目脚本，排除测试与 AudioManager 自身（见 WIRING_ALLOWLIST 注释）。
func _collect_gd(dir_path: String, out: Array) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	d.list_dir_begin()
	var f := d.get_next()
	while f != "":
		if d.current_is_dir():
			if not f.begins_with(".") and not f.begins_with("themes"):
				_collect_gd(dir_path.path_join(f), out)
		elif f.ends_with(".gd"):
			var full := dir_path.path_join(f)
			if not full.begins_with("res://tests/") \
					and full != "res://core/services/audio_manager.gd":
				out.append(full)
		f = d.get_next()
	d.list_dir_end()


## 反向对账：交付目录里的 wav 必须被 SFX_EVENTS 或天气通道引用。
## 孤儿资产不是"多余"，而是"做了却没人用"——通常代表一条漏接的触发链。
func _test_no_orphan_assets() -> void:
	var referenced := {}
	for event_name in AudioManager.SFX_EVENTS.keys():
		var entry: Variant = AudioManager.SFX_EVENTS[event_name]
		var paths: Array = entry if entry is Array else [entry]
		for p in paths:
			referenced[String(p).get_file()] = event_name
	referenced[RAIN_LOOP.get_file()] = "天气通道（EnvironmentSystem）"
	var orphans: Array = []
	var d := DirAccess.open(SFX_DIR)
	if d == null:
		_runner.assert_true(false, "找不到音效交付目录：%s" % SFX_DIR)
		return
	d.list_dir_begin()
	var f := d.get_next()
	while f != "":
		if not d.current_is_dir() and f.ends_with(".wav") and not referenced.has(f):
			orphans.append(f)
		f = d.get_next()
	d.list_dir_end()
	_runner.assert_true(orphans.is_empty(),
		"以下音效资产不被任何表引用（孤儿）：%s" % str(orphans))


# ─────────────────────────────── 音乐覆盖 ────────────────────────────────

func _test_music_contexts() -> void:
	for row in MUSIC_CONTEXTS:
		var ctx: Dictionary = row[1]
		var want: String = row[2]
		var got: String = Rules.base_cue(ctx)
		_runner.assert_equal(got, want, "%s 应解析到 %s（实际 %s）"
			% [row[0], want, got])
		var entry := _cue_entry(want)
		_runner.assert_false(entry.is_empty(), "清单里应有 cue：%s（%s）" % [want, row[0]])
		for layer in entry.get("layers", []):
			var p := BGM_DIR + str(layer.get("file", ""))
			_runner.assert_true(FileAccess.file_exists(p),
				"%s 的层文件应存在：%s" % [want, p])
	# 雨不改曲目（只让环境层让位）——把这条契约写死在测试里
	_runner.assert_equal(Rules.base_cue({"started": true, "map_type": 2, "rain": true}),
		"field_day", "雨天不换曲目（天气只影响环境层）")


func _test_stingers() -> void:
	for sid in STINGERS:
		var entry := _cue_entry(sid)
		_runner.assert_false(entry.is_empty(), "清单里应有标点：%s" % sid)
		for layer in entry.get("layers", []):
			var p := BGM_DIR + str(layer.get("file", ""))
			_runner.assert_true(FileAccess.file_exists(p),
				"%s 的层文件应存在：%s" % [sid, p])


# ─────────────────────────────── 环境音 ────────────────────────────────

func _test_ambience() -> void:
	for row in MUSIC_CONTEXTS:
		var ctx: Dictionary = row[1]
		var name: String = Rules.ambience(ctx)
		if name.is_empty():
			continue
		var p := AMBIENCE_DIR + name + ".wav"
		_runner.assert_true(ResourceLoader.exists(p),
			"%s 应解析到在位的环境音 %s（缺文件会静默无环境层）" % [row[0], p])
	# 雨天：环境层让位（雨声由天气通道负责，不能同时有鸟/虫）
	_runner.assert_equal(Rules.ambience({"map_type": 2, "rain": true}), "",
		"雨天不应再叠环境层（雨里鸟叫 = 穿帮）")
	# 战斗/室内/菜单也不该有环境层
	for ctx in [{"battle": true}, {"interior": true}, {"menu": true}]:
		_runner.assert_equal(Rules.ambience(ctx), "", "该情境不应有环境层：%s" % str(ctx))


# ─────────────────────────────── 总线链路 ────────────────────────────────

func _test_bus_chain() -> void:
	var master := AudioServer.get_bus_index(AudioManager.BUS_MASTER)
	var bgm := AudioServer.get_bus_index(AudioManager.BUS_BGM)
	var sfx := AudioServer.get_bus_index(AudioManager.BUS_SFX)
	_runner.assert_true(master >= 0, "Master 总线应存在")
	_runner.assert_true(bgm >= 0, "BGM 总线应存在")
	_runner.assert_true(sfx >= 0, "SFX 总线应存在")
	if bgm >= 0:
		_runner.assert_equal(String(AudioServer.get_bus_send(bgm)), AudioManager.BUS_MASTER,
			"BGM 应送到 Master（送到别的总线会绕过总音量）")
		_runner.assert_equal(_count_effects(bgm, "AudioEffectCompressor"), 1,
			"BGM 应恰有一台侧链压缩机（重复叠挂会二次压限）")
	if sfx >= 0:
		_runner.assert_equal(String(AudioServer.get_bus_send(sfx)), AudioManager.BUS_MASTER,
			"SFX 应送到 Master")
		_runner.assert_equal(_count_effects(sfx, "AudioEffectHardLimiter"), 1,
			"SFX 应恰有一台限幅器")
	# 幂等：重复确保总线不应改变效果器数量（_ensure_buses 会被反复调用）
	AudioManager._ensure_buses()
	_runner.assert_equal(_count_effects(bgm, "AudioEffectCompressor"), 1,
		"重复 _ensure_buses 不应叠挂压缩机")
	_runner.assert_equal(_count_effects(sfx, "AudioEffectHardLimiter"), 1,
		"重复 _ensure_buses 不应叠挂限幅器")
	# 常驻播放器必须挂对总线（挂错 = 设置面板的滑条对它无效）
	var bgm_player := AudioManager.get("_bgm_player") as AudioStreamPlayer
	var weather := AudioManager.get("_weather_player") as AudioStreamPlayer
	_runner.assert_not_null(bgm_player, "BGM 常驻播放器应存在")
	_runner.assert_not_null(weather, "天气常驻播放器应存在")
	if bgm_player != null:
		_runner.assert_equal(bgm_player.bus, AudioManager.BUS_BGM, "BGM 播放器应挂 BGM 总线")
		_runner.assert_approx(bgm_player.volume_db, 0.0, 0.001,
			"BGM 播放器自身不应再叠音量（音量只在总线上算一次）")
	if weather != null:
		_runner.assert_equal(weather.bus, AudioManager.BUS_SFX, "天气播放器应挂 SFX 总线")


func _count_effects(bus_idx: int, type_name: String) -> int:
	var n: int = 0
	for i in AudioServer.get_bus_effect_count(bus_idx):
		var fx := AudioServer.get_bus_effect(bus_idx, i)
		if fx != null and fx.get_class() == type_name:
			n += 1
	return n


## 音量唯一消费方：总线 dB 必须等于 AudioManager 的线性音量换算（BGM 再加压限）。
## 若某处又给播放器叠了一次音量，这里会看到"总线 -3dB 但播放器 -3dB"的双重衰减。
func _test_bus_gain() -> void:
	var bgm := AudioServer.get_bus_index(AudioManager.BUS_BGM)
	var sfx := AudioServer.get_bus_index(AudioManager.BUS_SFX)
	var master := AudioServer.get_bus_index(AudioManager.BUS_MASTER)
	_runner.assert_approx(AudioServer.get_bus_volume_db(master),
		AudioManager._to_db(AudioManager.get_volume("master")), 0.01,
		"Master 总线音量应等于通道线性音量换算")
	_runner.assert_approx(AudioServer.get_bus_volume_db(sfx),
		AudioManager._to_db(AudioManager.get_volume("sfx")), 0.01,
		"SFX 总线音量应等于通道线性音量换算")
	_runner.assert_approx(AudioServer.get_bus_volume_db(bgm),
		AudioManager._to_db(AudioManager.get_volume("bgm")) + AudioManager.get_music_duck_db(),
		0.01, "BGM 总线音量应等于通道音量 + 压限（压限只在这里算一次）")


# ─────────────────────────────── 昼夜与雨 ────────────────────────────────

func _test_day_night_rain() -> void:
	_runner.assert_true(EnvironmentAPI.is_night(22.0), "22 点应判为夜晚")
	_runner.assert_true(EnvironmentAPI.is_night(2.0), "2 点应判为夜晚")
	_runner.assert_false(EnvironmentAPI.is_night(12.0), "12 点应判为白天")
	_runner.assert_false(EnvironmentAPI.is_night(6.0), "6 点应是白天起点（>=6 不算夜）")
	_runner.assert_true(EnvironmentAPI.is_night(20.0), "20 点应是夜晚起点")
	_runner.assert_true(ResourceLoader.exists(RAIN_LOOP), "雨声循环资产应存在")
	_runner.assert_true(ResourceLoader.exists(AMBIENCE_DIR + "night_insects.wav"),
		"夜间环境层 night_insects 应存在")
	_runner.assert_true(ResourceLoader.exists(AMBIENCE_DIR + "village_ambience.wav"),
		"聚落环境层 village_ambience 应存在")
