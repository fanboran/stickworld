# 游戏AI集大成

> **用途**：跨会话交接的单一入口。新会话恢复本任务时**从本文件开始读**，不重新摸底。
> **编号约定**：`A<n>` 是本线批次；`WB<n>` 是设计文档 §2.4 的 WorldBox 机制批次（即 `W1~W10` 的别称）；`UI-W<n>` 是[组织界面与 AI 状态接线](../../技术/UI/组织界面与AI状态接线.md)的界面批次；`C`/`R`/`S`/`W` 后接数字是设计文档复刻登记表里的**机制编号**（CoH / RWR / SWL / WorldBox），不是任务批次。
> **真相源**：[`docs/设计/系统/12-游戏AI系统.md`](../../设计/系统/12-游戏AI系统.md)（设计基线：分层范式 + 复刻登记表 + 批次表）；逆向笔记 [`docs/项目/审计/英雄连AI逆向_2026-09-11.md`](../../项目/审计/英雄连AI逆向_2026-09-11.md)（CoH，L4/L2）与 [`docs/项目/审计/小兵步枪AI逆向_2026-09-11.md`](../../项目/审计/小兵步枪AI逆向_2026-09-11.md)（RWR，L1）；[`docs/技术/架构/组织系统架构.md`](../../技术/架构/组织系统架构.md)（L3 层基建）。

---

## 快速恢复（新会话从这里开始）

- **状态**：校准轮。跨任务总 DAG 与推进序唯一真相源 = 设计文档 12 号 §五「跨任务总 DAG」（本档不复制）
- **自检**：`bash stick-world/tools/check_godot_errors.sh`；测试 `bash stick-world/tests/run_all.sh`
- **开闸/校准入口**：设计文档 §七「机制开关总表」——全部机制开关（层/默认/开闸后可观测差异/观察入口）+ 开闸纪律，校准轮按表逐项开、逐项看
- **当前阶段**：**校准轮**——机制开关已全部按 §七 清单开闸（唯一留位关：`vp_rule_enabled`）；观测位 `TeamAi.get_default_behavior_choices()` / `FormationSystem.get_authority_switch_state()`（带档案实值镜像）就绪，等观感/分布数据调数值；**全部数值为逆向锚点/保守初值【提案/待定】**。剩余可选尾巴（均无阻塞）：①组织界面图标缺口母题立项（指挥链/补位/在途命令/权威值缺精确命中枚，走 `图标清单与缺口.md` 流程）；②battle_id 现为 `battle_<instance_id>` 不跨运行稳定——若要跨存档同战斗同相位需给 battle_instance 持久化 id；③`tests/dev` 段工作区首次 import 偶发段错误（借主工作区缓存可绕过）；④WB3~WB5/WB7~WB10 仍分流各任务线。
- **开场白**：「继续 AI集大成 批次 N」——先读本档 + 设计文档 12-游戏AI系统.md，再动手。
- **任务分级**：Pro = 需设计判断/跨模块契约；Flash = 规格明确单模块实现。
- **通用验收**：check 干净 + run_all 与基线零回归 + 更新本档未完成项 + 中文提交。**rehearsal worktree 须知**：新建 worktree 必须先用正确路径显式导入（`"/f/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" --headless --path stick-world --import`，Git Bash 下 `$HOME/../../..` 拼接 F: 盘的写法会静默解析失败）——未导入直接跑并行全量会三实例竞态建缓存，首轮大面积假失败且毒化缓存延续到后续轮次（本任务三轮门禁实证）；门禁判定以导入后的热机轮为准。

## 任务边界

- **范围**：把业界验证的 AI 机制复刻进本项目（复刻机制不复刻代码，红线见设计文档 §二），按层集成；其他游戏的引入逐个逆向→笔记→批次化。
- **边界外**：个体行为机重构（现状基线不动，L1 只增不改）；信使实体（组织任务边界外）；A7 依赖的经济域自动产出（挂 town-life/economy 任务）。

## 批次拆分（详设计文档 §六）

| 批次 | 级别 | 任务 | 依赖 | 新会话必读 |
|---|---|---|---|---|
| A1 | Flash | 节拍+难度参数化（team_ai 分帧 + personality 进 BalanceConfig category=ai） | 无 | 设计文档 §2.1 的 C1/C2、§四 + `team_ai.gd`/`team_ai_profiles.gd` 现状 |
| A2 | Flash | 任务槽+目标评分+攻击百分比（task_board.gd） | A1 + 3-F2 | 设计文档 §2.1 的 C3~C5 + `strategy_military.ai` 逆向笔记 |
| A3 | Flash | 自主撤退/后撤（概率调制） | A2 | 设计文档 §2.1 的 C6 + `personality.ai` 撤退参数段 |
| A4 | Flash | default_behavior v2 效用打分 | A2 | 设计文档 §2.1 的 C7 + `tactics.ai` |
| A5 | Flash | 小队相位计划 v1（角色+跃进+接敌反应） | A2 | 设计文档 §2.1 的 C8 + `infantry-plan.squadai` |
| A6 | Flash | 压制=定时锁死 | A3 | 设计文档 §2.1 的 C9 + `pinned-reaction-plan.squadai` |
| A7 | Pro | 战略域预算切分 | 经济域 | 设计文档 §2.1 的 C10 |
| A8+ | Pro | 其他游戏逐个引入（候选见设计文档 §2.4） | 创始人裁决 | 设计文档 §2.4 |
| A9 | Flash | 个体 AI 参数面板（R1~R5：决策间隔族/带方差开火/兵种覆盖档/权威值择班/互助阈值，与 SWL 直译合流） | A1 | 设计文档 §2.2/2.3 + `小兵步枪AI逆向_2026-09-11.md` + `target_finder.gd`/`team_ai.gd` 直译先例 |
| WB1~WB10 | 见设计文档 §2.4 | WorldBox W1~W10 批次化：WB1（softmax 选优）/WB2（冷却错峰）/WB6（评分留痕）归 AI 线；WB4（行为机重构）留 AI 线待立项；WB3/WB9 分流 30fps 线、WB5 组织线、WB7/WB8 出征线、WB10 town-life/inventory 线 | 见设计文档 §2.4 | 设计文档 §2.4 批次归属表 + `docs/项目/审计/worldbox-reverse/`（0-代码地图/1-个体AI内核/2-任务编排/3-外交组织军事/4-调度与物品） |

**依赖图**：A1→A2→{A3,A4,A5}→A6；A9 依赖 A1（与 A3~A5 并行可行）；A7/A8 独立线；A2 起依赖组织批次 3-F2。

## 挂起批次

| 批次 | 状态 | 备注 |
|---|---|---|
| A7 | ⬜ 挂起 | 待经济域立项 |
| A8+ | ⬜ 挂起 | 待创始人裁决 |

## 关键决策速查

| 决策 | 结论 |
|---|---|
| 集成原则 | 每层一个范式骨架，层间只走 EventBus/组织数据；玩家干预永远只落一层 |
| 撤退/技能概率 | 概率是执行机制（消除阈值机械感），因果仍是真实战况（铁律派生） |
| AI 数值落点 | 全进 BalanceConfig（category=ai / command），热重载可调 |
| A1 确定性 | 默认随机种子固定（`DEFAULT_RANDOM_SEED`）：单测可锁掷骰、battle_sim 可复现；需要逐局差异时显式传 `overrides.random_seed` |
| A1 难度选择 | setup overrides["difficulty"]（默认 standard）；全局难度选择 UI 挂开放问题#3（调试菜单先行） |
| A9 R4 边界 | 自主跳槽已实装（档案 `ai.formation_authority`）：班长·指挥官·玩家本体不动，溃逃/被压制/接战中/玩家号令保护期内不换，单拍单来源班至多放走 1 人；数值待校准 |
| A9 R5 简化 | 防扎堆=登记时间戳（being_healed_until 过期即失效），RWR 的 10m 距离维度省略（治疗本有 heal_range 约束）；求援/增援族（force_comparison_multiplier 等）挂 A5/A8 |
| A9 R3 昼夜 | 夜间判定=EnvironmentSystem 光照亮度<0.55（与 fx 视觉层同源同分界）；查询不可用（测试桩/未装配）=白天，保守零回归 |
| A9 覆盖链 | BehaviorProfiles 缓存以 .tres 行数组引用比对失效（reload 重建 data 触发重合并）——static 上下文免连 EventBus，测试同式注入 |
| A2 内核开关 | `slot_kernel_enabled` 默认 true（CoH 槽内核为主）；false=SWL 退化路径，也是槽内核异常时的回退闸门 |
| A2 VP 规则 | §2.1 的 C5 规则一「胜利目标危急」缺省关闭（`vp_rule_enabled`=false，**开放问题#1 无 VP 等价物【提案/待定】**）；实现钩子 `_apply_victory_objective_rule` 留位，旗/区域控制接入后回填 |
| WB1 选择规则开关 | `softmax_enabled` 默认 true；CoH 分域→WorldBox 权重域靠 `softmax_weight_scale` 归一 + `exp(w−max)` 稳态份额实现，不靠调小 demand_increment |
| WB2 时钟口径 | 世界时刻 = delta 累加的**内部世界时钟**（非引擎实时钟）——暂停/hitstop 下冻结，保「关开关时与旧累加器逐位等价」 |
| WB6 留痕口径 | 留痕常开、不设开关；纯留痕不改评分数值与选择（`score_target` 与 `score_target_detail` 单点真相 + 回归锁用例坐实），trace 返回深拷贝防消费端污染内核 |
| 校准取值 | 每个值写出来源（RWR/CoH 逆向真值直译、按节拍比换算、或明确的保守初值）并标注「待校准」；兵种相关机制优先落兵种覆盖档行，不无差别写进 baseline 行 |
| 证据口径 | 能给量化指标就给（触发次数/分布/离散度/信号序列）；确实没有测量手段就写「仅机制触发 + 零回归，无量化指标」，不假装有数据 |
| 改默认值 | 单测里「开关关=零回归」的用例锁的是旧默认值——逐条改成锁新默认或显式注入覆盖后测两态，禁止为变绿放宽断言强度 |
| 验收方式 | 不实机验收；机制开闸按设计文档 §七 清单逐层开闸并留档，创始人看报告判读 |
| §七 开关表读法 | 「默认」列读作**生效默认**——合并序为 代码 BASELINE ← 代码兵种覆盖档 CLASS_PROFILES ← .tres 行，故某键「baseline 里是关」不代表没生效 |
| 开闸前置 | 新增档案键必须同时登记：设计文档 §七 开关总表 + 消费侧装载路径（`get_profile` 白名单补挂或 `BehaviorProfiles` 行合并） |
