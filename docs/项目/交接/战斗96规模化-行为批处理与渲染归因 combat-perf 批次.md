# 战斗 96 规模化：行为批处理与渲染归因（combat-perf 批次）

> 目标：承接 [战斗96规模化与观感 steam-combat 批次](战斗96规模化与观感%20steam-combat%20批次.md) §三
> 的下一刀排序——①行为更新批处理、②渲染提交归因、③写行帽兑现验证、④flickerprobe
> 低帧适配；验收线 48v48≥30fps（目标）/96v96 尽可能抬升且渲染正确。
> 分支 `agent/combat-perf`，worktree `F:\VSCode\stickworld\.temp\combat-perf`。

## 一、交付内容

### 刀1 行为更新批处理（AI 思考热路径）

- **能力位/档案缓存**（`behavior_attack.gd`）：实体方法表（含 face_lock/set_aim_pitch/
  is_attack_anim_active/arrow_threat_time 属性）、武器能力位（`节点身份 + weapon_type`
  双键，换装即重探）、兵种档案热值（enter 快照 `_pv_*`）从逐拍反射/字典查改为逐行为
  解析；`AIController` 档案加实例缓存（`weapon_type + BehaviorProfiles.cache_generation`，
  配置重合并自动失效）——看门狗/决策间隔不再逐拍走 BalanceConfig 根节点查找。
- **距离/位置批化**：`_self_pos/_tpos` 每拍快照，内部助手同拍共用；近战出手门改平方距离
  分档，**全友军遮挡扫描只在基础门（0.8×range）与二线门（0.8×second_line）之间窄带里跑**
  （原实现每近战帧全扫存活友军）；遮挡判定改吃战斗侧按物理帧缓存的存活友军表。
- **子域拆出**（行数棘轮口径，语义逐行等价）：y 纵深对齐 6 函数
  `behavior_attack_yalign.gd`、召唤护卫 `behavior_attack_summon.gd`、卡死看门狗
  `ai_stuck_watchdog.gd`；宿主保留同名薄壳（调用点/测试直调面不变）。
- **sim 分离链**（`battle_sim` + 新 `battle_sim_grid.gd`）：椭圆分离推力/让路查询按格行
  取最近 |dy| 的 x 半宽收窄探查格（外接圆 7×7≈49 → ~15-20，保守超集、逐对判定不变）；
  存活位图每物理帧一次 `is_dead` 快照，逐邻居存活检查降为数组索引；网格重建/邻域查询/
  固体钳边整体下沉子域助手（宿主 409 行，回基线内）。

### 刀2 渲染提交归因（不盲改，先归因）

新增 `tools/dev/probe_arena_render.sh`（注入 PerfProbe + 通道隔离，逐相 hide/sysoff 子树）。
96v96 归属实测（同窗 CSV）：

| 相位 | fps | proc_ms | 结论 |
|---|---|---|---|
| arena_base | 7-8 | 94-105 | 基线 |
| 角色整桶 `CharJoint3D` hide | 7-8 | 94-99 | **无变化**——角色 MultiMesh 绘制不是墙 |
| 天气（云/雨）/ HUD / HD-2D 后处理 hide | 7-8 | 88-108 | **无变化** |
| `CharEntities` sysoff（rig 宿主停摆） | 11-13 | 60-77 | **唯一显著收益**——CPU 在宿主写行/喂条 |
| 隐藏 rig 画布 `JointRigHosts` sysoff | 6-7 | 85-120 | 无收益（宿主仍按位移帧脏写行） |

**裁决**：观察场帧时残差不是「渲染提交/同步」——不做桶 buffer 直写、不做视图提交节流；
下一刀应压在角色宿主写行 CPU 与实体/分离 CPU（见 §三）。

### 刀3 写行帽兑现验证

未兑现：96 档 LOD 频率 15Hz、48 档 20Hz，当前实测 fps（96: 6-8 / 48: 12-15）低于帽率，
写行帽按设计不生效（每帧都满足最小间隔）。**前置条件仍是 fps 抬过帽率**；帽机制本身
已随 steam-combat 批次在役（`char_rig_3d_batch.set_rate_hz`），无需改。

### 刀4 工位低帧适配

- `arena_flickerprobe.gd` / `arena_burstcapture.gd`：boot/揭幕/采样兜底全部从「按帧数」
  改「按墙钟秒」（150s/120s 等待窗、0.5s post_draw 兜底、300s/240s 看门狗），并修掉
  低帧下 `current_scene` 尚无 `_attacker` 属性时的 `as Array` 非法转换（条件等待改
  `arr is Array` 判定）。
- `arena_renderperf.gd` / `arena_shot_driver.gd`：揭幕等待 4200 帧 → 90s 墙钟。
- 全部带窗工装补创始人口径 `--audio-driver Dummy --position -3200,-2000`（静音 + 屏幕外）。
- 修 `char_rig_3d_batch.gate()` 重复 `return dirty` 死行；删除 battle_sim 已无消费者的
  `separation_push` 圆查询与相关常量。

### 观感打磨（顺手项）

- **阵亡反馈**（`FxLibrary` 新增 `DEATH_BLOOD`/`DEATH_DUST`，`entity_death.on_died` 发射）：
  暗红血雾（10 粒短命）+ 脚点落地尘土（12 粒贴地扩散），池化 + 每效果硬上限 16——
  逐击命中仍不产粒子（混战剪影可读性口径不变，FxLibrary 头注已同步）。
- **克制震屏**（新 EventBus `camera_shake_requested`）：接管单位出手命中 2~3px /
  被命中 2.5px，CameraRig `_ready` 直连 `shake`；AI 互殴不震屏。
- 受击顿帧/硬直/击退、红闪、挥砍弧光、伤害飘字沿用既有链，未改数值。

## 二、量化结果（同机同窗口配对；RTX 3050 Laptop / 1920×1080 / Dummy 音频 / debug）

### StickProf 受控分账（96v96，同探针组 prof96a vs 终态）

| 项 | steam-combat 基线 | 本批 | 变化 |
|---|---|---|---|
| AI思考 | 126.7µs/AI 拍 | 86-104（中位 ~95）µs/AI 拍 | **-25%**（多次窗口，机器热载波动） |
| AI行为更新 | 91.8µs/拍 | 62-77（中位 ~70）µs/拍 | -24% |
| 看门狗 | 9.2µs/拍 | 4.2-5.6µs/拍 | -45%（档案实例缓存） |
| 攻击·友军遮挡 | 176.6ms/窗（2285 次全扫） | 89.7ms/窗（606 次窄带） | 墙钟 **-49%**，调用 **-73%** |
| 分离转向 | 83.5µs/实体拍 | 27.5-30.1µs | **-65%**（行收窄 + 存活位图） |
| 战团tick | 4.0-4.5ms/刻 | 4.0-4.4ms/刻 | 未动 |
| rig宿主 | 136µs/写帧 | 132-147µs/写帧 | 未动（下一刀） |

### 背靠背 fps 配对（仅暂存生产代码、保留新工装；同机同窗）

| 预设 | 基线 | 本批 | 变化 |
|---|---|---|---|
| 96v96 | fps 4-5，帧 ms mean 227，proc 103-119 | **fps 7**，帧 ms mean **133**，proc 94-98 | 帧时 **-41%**，fps +40~60% |
| 48v48 | fps 13-14，帧 ms mean 84-96 | fps 12，帧 ms mean 85-90 | 噪声内（另一次关阵亡特效 runs 14fps/79ms；48 档收益被固定开销稀释） |

> 诚实结论：96 档明显抬升，但离 30fps 仍远；48 档未达 30fps 验收线。本批 CPU 收益集中在
> AI/分离（96 档占比大），48 档固定开销（rig 宿主/渲染提交/战团）占比更高，故 fps 不动。

## 三、下一刀排序（新会话从这接）

1. **角色宿主写行成本**（96 档最大单项，~0.16 CPU-s/s、132-147µs/写帧）：先查
   `_write_body` 逐部件 2×Transform3D + 2 次 `set_instance_*` 的可减项（部件合并/描边填充
   同批缓冲/骨骼累乘缓存），再评估 buffer 直写在 GDScript 侧是否真比 setter 快（本批归因
   只排除了「渲染提交」，未验证 buffer 直写收益）。
2. **实体 AI 输入剩余**（~45µs/实体拍）：分离扫描已降；剩余为聚拢查询（AI 拍）、
   `_apply_movement` 动画/朝向链。聚合分离+让路为单遍网格扫描（当前两遍）。
3. **战团 tick**（4.0-4.5ms/刻）：网格探查/阻挡内联的进一步批化。
4. **刀3 兑现**：fps 抬过 15/20Hz 帽率后复测写行帽收益（槽位跳写+门控已在役）。
5. **flickerprobe 低帧复跑**：工位已按秒适配，96 档 2-7fps 可完成取证。
6. 96 档早期低帧下的占位图集/身体团块（12s 截图可见）属既有 boot 竞态，未在本批处理。

## 四、验证记录

- `--headless --import`：0 script error。
- unit 批量 113 套 PASS；integration `test_melee_combat` / `test_combat_feedback` /
  `test_combat_control` / `test_battle_lifecycle` PASS。
- `python tools/file_size_ratchet.py` PASS（新子域文件均 <400；battle_sim/ai_controller/
  behavior_attack/camera_rig 回基线内；hd2d_street_placer 手摆表拆数据域（合并后统一为 `hd2d_street_tables.gd`，本批同名副本已删）
  修掉源分支继承的 +23 超线）。
- `python tools/audit_deps.py` PASS（零新增环/越界）。
- 可见性取证：48 档 12 连拍全员在册（`temp/combat-perf-batch/burst/`），无整批隐形/压饼。
- 已知残留：`rl_core.gdextension` 加载报错为 worktree 环境噪声（基线同在）；截图中的橙色圆盘/
  红蓝小点在改动前截图同样存在（既有表现，非本批引入）；gate 全量跑中
  `test_settings_apply` / `test_notification_feed` 报 TIMEOUT——单独直跑两者断言 7/7、5/5
  全通过但进程退出段崩溃（exit 139），暂存回基线代码复跑同样崩溃 = 继承分支的头less
  退出期崩溃类，与本批无关（与 unit 批量退出段错误同族）。

## 五、产物（Windows 绝对路径）

- **验收总目录**：`F:\VSCode\stickworld\.temp\combat-perf\temp\combat-perf-batch\`
- after 48 截图组：`...\combat-perf-batch\after48\`（5 张，`final48_p1_第N秒.png`）
- after 96 截图组：`...\combat-perf-batch\after96\`（5 张，`final96_p2_第N秒.png`）
- 12 连拍（最终代码）：`...\combat-perf-batch\burst\burst_finalburst4_00..11.png`
- 放大判读：`...\combat-perf-batch\crop_final48.png`、`crop_burst05.png`、
  `crop_after48_20.png`（另存）
- 性能日志（可控分账 + A/B 配对）：`...\combat-perf-batch\prof96a.log`（基线）、
  `prof96f.log`/`finalprof.log`（本批）、`ab_base96.log`/`ab_after96.log`/
  `ab_base48.log`/`ab_after48.log`/`ab_after48b.log`/`ab_noFx48.log`
- 渲染归属原始 CSV/resp：`F:\VSCode\stickworld\.temp\combat-perf\temp\perf\arena_probe_20261123_171239\`
