# 兵种 AI 复刻执行计划（剩余批次）

> 兵种 AI 复刻的剩余批次。覆盖率与逐函数对账以[翻译缺口总账](审计/总账/翻译缺口总账.md)为准。
> 配套任务记录：[待办事项.md](待办事项.md)。工作方式：**全程 Vibe Coding**，估算口径 = 会话轮次（非人天），见 §五。

---

## 一、总览与执行顺序

| 顺序 | 批次 ID | 内容 | 估算（轮次） | 状态 |
|---|---|---|---|---|
| P11 | 4 | 法术一部分（**Spell 基类先行**；建议 ArrowVolley + HealSpell） | 1~2 | 用户确认范围后做 |
| P12 | 3 | 阵营皮肤（不复制素材，自绘；代码侧皮肤槽 1~2 轮，美术另计） | — | 排后 |
| 随手 | — | 矛兵一次性掷矛（`EnableASingleSpearThrow`，复用箭矢投射物） | 0.5 | 未做，可随时插队 |

执行顺序 = 表中 P11 → P12 自上而下；掷矛可插队。

---

## 二、批次逐项拆解

### P11 · 批次 4：法术一部分（1~2 轮，用户确认范围后）

- **结构**：先立 **Spell 基类**（统一冷却/耗金/施放动画/效果，原版 15 法术全继承它）→ 再挂 ArrowVolley 箭雨 + HealSpell 群疗。
- **验收**：战场施放两法术观感对齐原版；其余法术可按基类低成本追加。

### P12 · 批次 3：阵营皮肤（排后）

- 不复制素材，学原版组织方式自绘；代码侧皮肤槽系统 1~2 轮，美术工时另计。

### 掷矛（0.5 轮）

- `SpeartonAi.EnableASingleSpearThrow` 直译，复用箭矢投射物。

---

## 三、关键路径与数据源

| 资源 | 路径 |
|---|---|
| universal 主骨架（剑矛弓镐杖全动画） | `F:\VSCode\stickworld-aux\external\decompiled\legacy\spine_raw\核心单位骨架\[skeleton].txt`（100 动画全量清单用 python 读 `animations` 键） |
| 巨人/祭司/僵尸等骨架 | 同目录 `[giant].txt` `[meric].txt` `[zombie].txt` 等 |
| legacy dump（14 个 Ai 类签名） | `F:\VSCode\stickworld-aux\external\decompiled\legacy\dump\legacy_AI_classes.cs` |
| legend dump（组件/系统清单） | `F:\VSCode\stickworld-aux\external\decompiled\legend\dump\` |
| 动画导入输出 | `res://modules/stick_rig/animations/`（spine_import 缺省目录） |
| 两代对比分析（机制清单） | `F:\VSCode\stickworld-aux\external\decompiled\两款解包游戏完整代码分析与移植决策.md` |
| 行为参数档案（兵种个性唯一入口） | `res://modules/units/scripts/ai/behavior_profiles.gd`（RWR 式基线+覆盖） |

## 四、验收工具与命令

```bash
# 战斗仿真统计器（每轮改完必跑；输出行为占比/发呆检测/远程交战距离/收敛）
godot --headless --path . res://tests/dev/battle_sim.tscn
# 场景矩阵在 battle_sim.gd SCENARIOS 常量，可增删

# 观察场（人工验收）：主菜单 → 战斗演练 → 大乱斗观察场（R 重开 · 空格暂停 · 滚轮缩放）
# 当前观察场参数：镜头 0.55 · 两军间距 800 · 行距 90/110 · 战场 6144×(432~1674)

# 动画增量导入（--only 后跟逗号分隔的映射键名）
godot --headless --path . res://tools/baking/spine_import.tscn -- --only=dead_v2,hit_block_1

# 单脚本语法检查（报错白名单=autoload 误报：EventBus/TimeManager/BalanceConfig/WorldState/ConfigManager/depended）
godot --headless --path . --check-only --script res://<脚本路径>

# 测试（unit 批量秒级；-Match 按套件名过滤）
bash tests/run_all.sh
```

## 五、工作方式约定（新对话必读）

1. **轮次口径**：直译/接线类一轮 3~5 子项；新机制 1 轮 1 主体 + ~30% 返工率。用户验收节奏决定日历时间。
2. **新调 API 先 grep 方法签名**（教训：`register_unit` 不存在，真名 `add_unit(unit, faction)`）。
3. **跨类引用一律显式 preload**（防 headless `class_name` 未注册误报；先例见 weapon_mount 的 ScriptBehaviorProfiles/ScriptStatusEffects）。
4. **类型化数组常量不经三元表达式**（退化为 untyped Array 运行时报错，先例 stickman_anims.pick_hit_anim）。
5. **用户已定决策（勿反转）**：盾牌只绑矛兵；staff 不风筝（召唤护卫方案）；法术只要一部分；皮肤不复制素材。
6. **每轮改完**：语法检查全部 touched 文件 → battle_sim 回归 → 用户游戏内验收；新发现缺口补进[翻译缺口总账](审计/总账/翻译缺口总账.md)。
7. 行为改动尽量进 **behavior_profiles 参数**而非硬编码（RWR 制度）；新机制做成能力开关（档案字段）。
8. 批量测试进程内 autoload 全局状态会跨套件残留（教训 2026-09-01：battle_started 自动暂停把 TimeManager 置 PAUSED → 后续武器/投射物套件的 TimeManager 门禁全部空转）——batch_runner 每套件前重置 TimeManager；新增依赖全局状态的门禁时必查批量污染。
9. **先查解包再写复刻**（教训 2026-09-01：召唤位置按想象做错两轮）：新增机制先 grep `legacy_AI_classes.cs`/`legacy_animation_and_entities.cs` 字段与方法签名，标注 dump 真值依据；无真值的近似值须注明"待实测校准"并挂总账。
