extends RefCounted
## stickman_rig_stagger.gd —— 低帧率分桶子域（行数棘轮口径从 stickman_rig 拆出）。
##
## 机制与两坑（完整设计史见 docs/项目/交接/战斗规模化30fps.md §十二）：
## LOD 节流的累积器在 fps << hz 时每帧都满足（帧 delta 0.7s >> 1/hz），节流失效
## = 全单位每帧走完整渲染管线。补偿：按全局渲染帧号把单位分桶错峰，每帧只让
## 1/k 桶位的单位走推进分支；跳过帧姿态冻结（槽位/批渲染保持推进帧姿态，显示
## 连续无闪烁——解算墙时代的「跳解算帧=肢体飞」已随修改器栈禁用不复存在）。
## 桶相位 seed 每单位随机，群体跳步帧互相错开不出现全体同步定格。
## 收益史：headless 96 分桶 9.6 vs 基线 9.5 ticks/s（刀③禁栈后 14.7）——
## advance/叠加/批写三块合计占比 ≈0，收益来自跳过帧整链停跑。
## HD-2D 宿主链经 set_anim_update_hz(hz, false) 关闭本机制（该链槽位门控已把
## 跳帧行写成本归零，分桶只剩姿态冻结帧的代价；r.enabled=false 即永久关闭）。

const StickProf := preload("res://core/services/stick_prof.gd")

## 分桶阈值：fps < K4 → 4 桶、fps < K2 → 2 桶，否则关闭。阈值取「幻灯片区」
## 下沿：48v48 可玩基线（fps 7~8）不受影响，96 满编（1.4fps）全档生效。
const STAGGER_K2_FPS: float = 6.0
const STAGGER_K4_FPS: float = 3.0
## 重估间隔（s）：fps 引擎侧每秒更新，1s 重估防档位抖动
const STAGGER_REEVAL: float = 1.0

## 桶相位（rig 持有镜像；set_anim_update_hz 时随机化）
var seed_v: int = 0
## 当前桶数（1 = 关闭）
var k: int = 1
## 重估计时器
var timer: float = 0.0
## 总开关（HD-2D 链 false）
var enabled: bool = true


## 重估桶数（rig._process 驱动，STAGGER_REEVAL 节拍）。环境变量
## STICK_RIG_STAGGER=0 强制关闭（A/B 实测用）。
func reeval(r) -> void:
	if not r._stagger_enabled:
		_set_k(r, 1)
		return
	if OS.get_environment("STICK_RIG_STAGGER") == "0":
		_set_k(r, 1)
		return
	var kk := 1
	if r._anim_driven and r._adv_hz < 60.0:
		var fps := Engine.get_frames_per_second()
		if fps < STAGGER_K4_FPS:
			kk = 4
		elif fps < STAGGER_K2_FPS:
			kk = 2
	if kk != r._stagger_k:
		_set_k(r, kk)


## 桶数落地 + 同步叠加层（overlay 的 _on_frame 与推进同桶错峰，跳过帧不叠加）
func _set_k(r, kk: int) -> void:
	r._stagger_k = kk
	var overlay = r._overlay
	if overlay != null and is_instance_valid(overlay) and overlay.has_method("set_stagger"):
		overlay.set_stagger(r._stagger_seed, kk)


## hz 下发时的相位随机化 + 桶数重置（rig.set_anim_update_hz 调）
func on_hz_set(r) -> void:
	r._stagger_seed = randi()
	r._stagger_k = 1
	r._stagger_timer = 0.0
	_set_k(r, 1)


## hz=0 停档时的桶数复位（rig.set_anim_update_hz 调）
func on_hz_stop(r) -> void:
	r._stagger_k = 1
	_set_k(r, 1)
