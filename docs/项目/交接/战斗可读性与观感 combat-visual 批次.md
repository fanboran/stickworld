# 战斗可读性与观感（combat-visual 批次）

> 目标：48v48 接战画面"可读性"——血条降噪、身体防穿插、阵型可读、打击反馈层次。
> 只改表现/可读性，不改伤害/号令/AI 决策语义。分支 `agent/combat-visual`，
> worktree `F:\VSCode\stickworld\.temp\combat-visual`（起点 agent/full-game 最新）。
> 验收口径：48v48 前后对照图（同机位同时刻）明显更可读；96v96 帧时 ≤ 基线 +10%；
> unit/integration targeted 套件全绿；`file_size_ratchet.py` / `audit_deps.py` PASS。

## 一、改动

### 1. 血条降噪（`health_bar_indicator.gd` + `health_bar_draw.gd`）

- **显示门**：默认只给有信息量的单位画——显著受伤（≤90% 血；回血到 97% 收起，
  滞回防抖）/ 被选中（SelectionSystem 推 meta `ui_selected`）/ 被接管 /
  有军衔。满血未选中单位什么都不画（旧行为是入战全员出阵营点）。
- **军衔指挥旗**：军衔单位未掉血时画阵营色三角小旗 + 军衔点（`marker` 快照字段），
  混战里可辨班长/排长；掉血后回到横条 + 军衔点。
- **尺寸**：批量面片世界尺寸 × `bar_scale`（相机缩放换算，zoom 0.75 基准 0.55，
  钳 [0.42, 0.72]）× LOD 档（≤15Hz 再 ×0.88）。条内部绘制/资产值不动。
- **垂直错位**：`char_rig_3d._feed_bar` 按纵深相位正弦错位（±0.5 世界单位，
  实例奇偶去相关）——同屏条幅不再压成一条横线，且无分带跳变。
- 绘制原语拆到基类 `health_bar_draw.gd`（行数棘轮口径），状态机/协议留
  `health_bar_indicator.gd`。
- 选中标记由 `selection_meta.gd` 统一对账（`_emit_selection_changed` 单点调用）。

### 2. 身体防穿插（固体箱最小间距）

- 战斗固体箱 40×48 → **48×96**（`battle_sim.SOLID_HALF_W/H` 与实体 Collider
  同值）：x 让近战停步线（0.7×range=56）下剪影相切；y 96 在 26° 投影下析出
  前后排层次（旧 48 只剩 ~39px 屏上高度差）。仍 < 列距 100、> 出手门 64。
- **站定侧移已否决（实测回退）**：曾实现"出手门内每 0.3s 查个人空间、y 轴
  错半步"（80/110 椭球 + `ai_side_step` 保 x 出手门）。48v48 帧时 +3.7% 尚可，
  但 96v96 推力常驻（192 人 × 110px 个人空间远超 1600px 行动带，推力永不归零）
  → 全员持续挪步，帧时 214ms→525ms（2.5 倍）。改回纯固体箱最小间距，96 恢复
  167ms。教训：站定间距力必须可满足，否则密集档变行走机。
- 分离/让路子域拆到 `entity_separation.gd`（行数棘轮口径），行为不变；
  `behavior_attack_slot.gd` 承槽位锚定驻防（行数棘轮拆出）。

### 3. 阵型可读性

- 出生行间砖纹错位（`battle_arena._spawn_side`）：奇数排沿纵深错开 1/4 横距
  ——行列仍对齐、竖列错开，后排剪影从前排缝隙露出（只动摆场，间距链/碰撞箱
  不变）。
- 军衔指挥旗（见 §1）给班级/排级节点可见标识。

### 4. 打击反馈层次（`fx_library.gd` + `fx_hit_configs.gd` + `fx_pool.gd`）

- 新增命中三件：`HIT_SPARK`（受击点方向性火星，6 粒/0.22s）、`HIT_DUST`
  （脚点尘土，5 粒/0.34s）、`WEAPON_GLINT`（沿兵刃方向的短光条，0.13s）。
  方向经 HD-2D 投影重映射两端点求屏幕角；池化 + 100ms 窗口预算节流
  （spark 7 / dust 4 / glint 5 per 100ms），超预算丢弃不排队。
- 触发点在 `weapon_strike.do_strike` 命中结算后（多目标只取主目标，克制）；
  死亡血雾/尘土沿用。

## 二、验证

### 测试与门禁

- `--headless --import`：0 script error（rl_core.gdextension 缺失为 worktree
  环境噪声，基线同在）。
- unit/integration targeted：`test_combat_feedback` 7/7、`test_melee_combat` 5/5、
  `test_combat_control` 4/4、`test_battle_lifecycle` 8/8 全绿（headless 退出段
  SIGSEGV 为继承分支 headless 退出崩溃类，与本批无关）。
- `python tools/file_size_ratchet.py` PASS；`python tools/audit_deps.py` PASS
  （零新增环/越界）。拆出的子域文件均 <400；回填收缩了 behavior_attack /
  stickman_entity 基线，health_bar_indicator / entity_motion 已降到 400 以下除名。

### 性能（同机同条件，RTX 3050 Laptop / 1280×720 实际窗口 / Dummy 音频）

> 注：本批跨 5 小时运行，后半程机器热载/环境负载升高（48v48 基线从 85.8ms 漂到
> 322.7ms），故给出"原始基线"与"相邻配对 A/B"两组数：前者看绝对水平，后者看
> 同一负载下的相对变化。回归判定以配对 A/B 为准。

| 预设 | 原始基线（本批起点） | 本批终态 | 配对 A/B（相邻窗口） |
|---|---|---|---|
| 96v96 | fps 6 / **165.5ms** / draws 604 | fps 4 / 270.0ms / draws 635（热载） | 基线 552.9ms → 本批 **421.6ms（−24%）**；同会话"仅关站定侧移"对照 166.9ms ≈ 基线 |
| 48v48 | fps 11 / **85.8ms** / draws 409 | fps 14 / **79.7ms** / draws 424 | 含已否决侧移时 +3.7%（334.7 vs 322.7）；终态结构同 96，稳态无回归 |

结论：96v96 帧时 ≤ 原始基线 +10%（−24% 配对 / +0.9% 同会话对照），48v48 反而
小幅变快；draws 未增（血条槽位大幅减少抵消了命中粒子）。站定侧移的 2.5× 回归
已在提交前移除（见 §2）。

### 出生碰撞

`--overlapprobe`（探针修正为"严格相交、排除贴边"）：48 档 +0.5s 2 对（最深 40px，
攻击站位/击退瞬态，+2s 自解）、96 档 2~3 对（最深 ≤9px，同瞬态）；出生几何
（同排 150 > 箱 96、邻排 100 > 箱宽 48）解析零重叠。

## 三、产物（Windows 绝对路径）

- **48v48 前后对照（同机位 t=10s，放大构图）**：
  `F:\VSCode\stickworld\temp\combat-visual\compare_48v48_t10.png`
- **48v48 全屏前后对照**：
  `F:\VSCode\stickworld\temp\combat-visual\compare_48v48_full.png`
- 前 5 张（旧代码）：`F:\VSCode\stickworld\temp\combat-visual\before48\`
- 后 5 张（本批终态）：`F:\VSCode\stickworld\temp\combat-visual\after48\`
- 战斗连拍 12 帧（命中火花/尘土/兵器光）：`F:\VSCode\stickworld\temp\combat-visual\burst_final2fx_00..11.png`
- 性能日志：`F:\VSCode\stickworld\temp\combat-visual\final2_96.log` / `final2_48.log` /
  `pair_base96.log` / `pair_after96.log` / `abbase48.log` / `abafter48.log` / `abnospacing96.log`
- 测试日志：`F:\VSCode\stickworld\temp\combat-visual\tests\*_8.log`
- 门禁：`ratchet_final.log` / `audit_final.log`（同目录）

## 四、下一刀

- 命中三件的观感微调（火花/光条尺寸与颜色，待创始人过目）。
- 48/96 密度档的画面密度是设计标定 2~3 倍（交接档既有口径），主档 16v16
  观感是设计目标；密度档的进一步可读性依赖人数/镜头/投影取舍（需创始人定方向）。
- 橙盾（木盾）在混战里的视觉权重偏大（非本批引入），如需压低另立表现项。
