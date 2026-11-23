# 战斗 96 规模化与观感（agent/steam-combat 批次）

> 目标：96v96 战斗规模化到可玩验收线。分支 `agent/steam-combat`（worktree
> `.temp/steam-combat`）。上游交接：[战斗渲染规模化](../待办/战斗渲染规模化.md)、
> [战斗规模化30fps](战斗规模化30fps.md)、[性能量测规范](../../技术/规范/性能量测规范.md)。

## 一、交付内容（全部语义保持：号令/AI/伤害/结算不动，测试绿）

### 1. 报错与探针治理（确定性问题清零）

- **武器桶逐帧报错修复**（`char_direct_buckets.gd`）：`RowBucket` 记录
  `use_custom`，end_tick 的行 0 回读探针只在 custom 桶跑——武器桶此前每帧
  4-6 次 `get_instance_custom_data` ERROR（含 backtrace 打印）刷屏。
- **vanish 类取证探针全部入闸**（`stick_prof.gd` 新增 `STICK_PROBE=1` 总闸）：
  RowProbe/BucketsProbe/RigVisProbe/PartsProbe 平时零输出、零回读成本。
- 血条图集（`char_bar_atlas.gd`）空槽期跳过视口渲染与回读；回读/mip 各自
  入 StickProf 账（血条mip 段新增）。

### 2. 视觉链规模化地基（HD-2D char 链）

- **槽位桶**（`char_direct_buckets.gd` RowBucket）：身体两桶（描边/填充）从
  「逐帧紧凑游标+清尾」改为「每宿主固定槽块」——跳写帧行内容**跨帧保持**
  （无闪断），跳帧节流从机制上可行；槽位簿记与 char_bar_atlas 的 slot 池
  同款纪律（release 即退化行 + 还池）。槽位批量写 `slot_rows` 单次调用
  省逐行方法调用税。武器桶保持紧凑游标（每单位 1-2 行，无需槽位）。
- **变化门控**（`char_rig_3d_batch.gd` 新子域）：姿态推进帧戳（stickman_rig
  新增 `last_advance_frame`）/插值摆位/翻面/纵深/透明度/tint/描边档/图集
  版本全不变的帧整段跳写，槽位行保持上帧姿态。**写行频率帽** `set_rate_hz`：
  LOD 档位 hz 折算最小写间隔（跳写帧零成本），位移超阈值（~8px）与动画
  变体（攻击/受击 seq 换）越过帽即时写（跑动平滑与出手手感优先）。
- **LOD 链贯通**：`entity_lod` 把解析后档位频率镜像到实体 `lod_anim_hz`，
  `hd2d_map_base._sync_character_render` 透传 `char_rig_3d.set_perf_tier`
  → 隐藏 rig `set_anim_update_hz(hz, false)`（HD-2D 链关分桶——分桶会把
  推进率压到 fps/k，该链槽位门控已把跳帧行写成本归零）。密度档（96 档
  15Hz）下写行频率随推进率自然下降。接管单位恒全速。
- 行写热环类型化重构（`char_rig_3d_batch.solve_and_write/_write_body`）：
  acc/bones/pidx 出动态域、折算内联（与 `_fold3d` 逐位同式）、色/UV 全走
  部件静态量。

### 3. 实体物理热路径（语义不变）

- **分离扫描降拍**（`entity_motion`）：sim 链椭圆分离扫描（96v96 实测
  155µs/tick、占实体物理 55%）降为 AI 决策拍（10Hz）重算拍间复用——与
  非 sim 链既有「分离扫描隔物理帧跑+相位错开」同口径；让路闸门四级反射链
  同拍缓存；聚拢转向建议同拍缓存。
- 反射缓存：AIController.physics_update 存在性（实体侧）、visual.play 的
  is_dead（组件侧）。
- **密度档刻率带**（`unit_lod_director`）：N > 96 时自适应物理刻率带底
  20→12Hz——破「每帧 8 物理步 × 全场实体 tick」的低帧螺旋（低帧下每帧
  步数 = tps/fps 与 8 取小）。

### 4. 接战相「肢体压饼」根修 + 间歇性「整批身体隐形」根修（两项独立故障）

- **接战压饼（主因，行写热环引入）**：槽位直写内联折算的**列缩放轴混用**——
  X 列 y/z 分量按 cs.y、Y 列 x 分量按 cs.x（正确语义：X 列全按 cs.x、Y 列
  全按 cs.y）→ 大角度姿态（接战挥砍/受击）肢体压成横条团块，行军小角度
  不显。并行会话 FoldCmp 逐位对齐 `_fold3d` 查明并修复（已随 3ddb638d 入库）。
  教训：热环手写内联必须附逐位对齐参考断言工装。
- **整批身体隐形/团块（次因，预存在）**：关节图集 `_bake` 异步回读失败
  （低帧率开机回读 6 拍皆空）→ 旧实现只清指纹等「宿主下帧重报」——spawn
  级联结束后无人再调 ensure → **整场停在占位贴图**（`cell_size` 全 (1,1)、
  `uv_rect` 全零）。多次运行随机命中（与帧时机相关）。
- 修复（`char_joint_atlas.gd`）：失败自动 `call_deferred` 续烘 pending 规格
  （重试 4→6 拍）；宿主侧（`char_rig_3d.gd`）parts 空时 1s 节流自愈重收集
  +重报图集+槽块重领。两项修复后连续多轮运行渲染完好（像素统计校验）。

### 5. 工位

- `arena_flickerprobe` 看门狗 45s→150s（低帧率下 boot+采样超出旧窗）。
  **遗留**：96 档 2-3fps 下 flickerprobe 仍超时（boot 4200 帧等待在极低帧
  不可达），描边闪烁取证改用 burstcapture 连拍承担。

## 二、量化结果（RTX 3050 Laptop / 1920×1080 / Dummy 音频 / debug 构建）

### StickProf 受控分账（同窗内归因，最可靠——机器噪声 ±30% 下 fps 对比只能作参考）

| 项 | 优化前 | 优化后 | 备注 |
|---|---|---|---|
| 分离转向 | 155µs/tick（实体物理 55%） | ~59µs/tick（-62%） | 降拍：AI 决策拍重算 |
| 实体物理合计 | 283µs/tick | 148µs/tick（-48%） | 含上项 |
| rig行写 | 315µs/宿主/写帧 | ~150-210µs | 热环类型化+批量落桶；写行帽在 fps>帽率后进一步压写频率 |
| 桶清尾 | 最多 12.6ms/帧（含报错打印） | ~0.1ms/帧 | 报错门控+槽位桶免逐帧清尾 |
| 物理档（96 档低帧） | 20Hz（每帧 8 步封顶） | 12Hz（每帧 ~6 步） | 密度带底 |

### 背靠背配对 fps（渲染完好性经逐像素校验，非损坏样本）

**第一批（3ddb638d）同窗配对**：

| 预设 | 基线 | 本批 | 备注 |
|---|---|---|---|
| 96v96 | 2.4-2.9 avg / 2.0-3.0 med | 3.0-4.7 avg（+25~62%） | 同窗背靠背，两轮 |
| 48v48 | 9.2 avg | 11.2-11.8 avg（+22~28%） | 同窗背靠背 |

**终值同窗配对（2026-11-23 安静机位，基线 = 80d5d3b5 检出直跑）**：

| 预设 | 基线（80d5d3b5） | 当前（含全批） | 变化 |
|---|---|---|---|
| 96v96 | 3.1 avg / 3.0 med（101 采样，draws 587） | **5.9-7.4 avg / 6.0-7.0 med**（118-147 采样，draws 601） | **+90%**（安静窗复测 7.3-7.4fps） |
| 48v48 | 9.4 avg / 10.0 med（187 采样，draws 403） | **14.9-15.9 avg / 15.0-16.0 med**（301 采样，draws 396） | **+59%**（安静窗复测 15.9fps） |

draws 持平（96: 587→601、48: 403→396，噪声内）——纯 CPU 侧收益。

### 第二批（572095f5）增量

- 血条图集 mip 链生成转 WorkerThreadPool（CPU mip ≈12ms/拍、96 档
  0.27 CPU-s/s 出主线程；主线程轮询完成再 update，滞后 ≤1 拍）。
- battle_sim 空间网格键 Vector2i→int 编码（逐格构造+哈希是扫描热环成本）。
- 分离椭圆扫描**行收窄**：椭球横轴 56px ≪ 外接圆 220px，按行取最近 |dy|
  的 x 半宽（保守超集，逐对判定不变 = 结果逐位一致），49 格探查→~18 格。
  受控分账：分离转向 155→**23µs/tick**（累计 -85%）。

### 当前终值分账（96v96，安静窗，帧 ≈ 146ms @ 6fps）

process 99ms + physics 41ms（物理档 12）≈ 帧时全额对上账：
rig宿主 ~128µs/宿主/帧（行写 76µs、骨骼 20µs、喂条 15µs）、AI思考
~90µs/AI 拍、实体物理 ~104µs/tick（分离转向仅 23）、战团 tick 4.75ms/刻、
血条回读 6ms/拍（mip 已出主线程）。

诚实结论：**「96v96 ≥30fps」未达**（终值 6-7.4fps），48 档 15-16fps。
剩余墙（按占比）：①行为更新/AI 思考 ~90µs/AI 拍（行为库逐 tick
duck-typing + 目标打分，D 刀批 3 级架构刀——全敌打分批化/目标缓存）；
②rig宿主行写 ~128µs/宿主/帧（fps≥15 后写行帽兑现可再压，但先要把 fps
抬过 15）；③战团 tick 4.75ms/刻（网格探查/阻挡内联）；④渲染提交/同步
~20-25ms/帧（720p 实测不变 → 非 GPU 填充率；需 RenderDoc 级归因）。
每刀都属「需要单独立项的架构批」，本会话内逐项微调已到边际收益区。

## 三、下一刀排序（新会话从这接）

1. **行为更新批处理**（AI 思考 90µs/AI 拍）：behavior_attack/update 热路径
   目标距离计算与全敌打分批化（阵营敌表按决策拍缓存/距离平方比较/行为
   update 频次再分档）——收益预估 96 档 +20-30%，是当前最大单项。
2. **渲染提交归因**：PerfProbe `sysoff` 差分「char_direct_buckets 全体」
   vs「战场天卡/云/雨」定位 ~20-25ms/帧提交成本的归属，再决定桶 buffer
   直写（交接档 §二b-1 裁定重审）或视图提交节流。
3. **写行帽收益兑现验证**：帧率到 15+ 后帽才生效——fps 抬过 15 后，
   槽位+门控+帽是现成的第二段收益（96 档 rig宿主 ~128µs/宿主/帧 → 帽后
   按密度档 15Hz 计可再省约 2/3）。
4. **战团 tick 4.75ms/刻**：网格探查（int 键已做）+ 阻挡双轴循环内联/
   跳过无移动单位。
5. flickerprobe 低帧适配（boot 等待按秒数而非帧数；96 档 2-7fps 下
   4200 帧等待不可达——burstcapture 已承担取证）。
6. **HUD/血条镜像**（血条镜像 ~17ms/帧）：feed 侧 apply_bar_state Dictionary
   逐帧分配——按 bar 状态脏标记节流。

## 四、验证记录

- gate `-Changed`：编译 13 文件全过；45/46 套件绿（`test_conquest_entry`
  并行 TIMEOUT，隔离重跑 PASS——已知并行 flake 类，交接档 §六同款）。
- 棘轮 PASS（3 个新子域文件：`char_rig_3d_batch` / `stickman_rig_stagger` /
  `entity_steering_math`，均 <400 行；在册文件无净增行）。
- audit_deps PASS（零新增环、越界未超基线）。
- 可见性取证：burstcapture 12 连帧全员在册（`temp/burst_after/`）；
  after/before 截图组见 §五。
- 已知残留：flickerprobe 96 档超时（工位遗留）；`rl_core.gdextension`
  加载报错为 worktree 环境噪声（与本批无关，基线同在）。

## 五、产物（Windows 绝对路径，worktree 存续期有效）

- **最终 after 48**：`F:\VSCode\stickworld\.temp\steam-combat\temp\观察场快照\20261123_144251_p1\`
- **最终 after 96**：`F:\VSCode\stickworld\.temp\steam-combat\temp\观察场快照\20261123_144347_p2\`
- before（基线 80d5d3b5）48/96：`F:\VSCode\stickworld\.temp\steam-combat\temp\观察场快照\20261122_230127_p1\`、`...\20261122_230233_p2\`
- 连拍（最终代码，96 档接战 12 帧，全员在册）：`F:\VSCode\stickworld\.temp\steam-combat\temp\burst_after\`
- 同机位放大对照（内联折算修复前后 + 基线 vs 最终）：`F:\VSCode\stickworld\.temp\steam-combat\temp\crop_before18.png` / `crop_after18.png`（压饼回归证据）、`final_before96_18_crop.png` / `final_after96_18_crop.png`（终值对照）、`side_by_side_96_full.png`

⚠ 截图判读注意：2026-11-22 深夜的 after 截图/连拍命中过两项渲染故障
（接战压饼=列缩放轴 + 图集竞态=烘焙失败占位贴图，均已修），**判读以
2026-11-23 144251/144347 组与本日 burst 重拍组为准**。
