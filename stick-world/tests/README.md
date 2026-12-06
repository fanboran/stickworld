# 测试体系规范（v2 · 2026-08-01）

> 本规范取代旧的 `test_stage_NN` 数字标号体系（迁移已完成，见「迁移状态」T0-7）。
> 依据：docs/项目/归档/P0重审与稳定化方案.md §3「测试架构问题诊断与重新设计」
> （该方案 S0~S2 已执行完毕并归档，但其测试体系设计结论仍在役）。

---

## 一、测试体系总览（三层自动化 + 一层开发调试）

按**依赖深度与运行速度**分层（而非按开发阶段编号）：

| 层 | 目录 | 依赖 | 特征 | 示例 |
|----|------|------|------|------|
| **Unit 单元** | `tests/unit/` | 无 GameRoot，纯对象/纯函数（`.gd` 即套件，不放 `.tscn`） | 快、确定性、隔离、AAA | 指挥链延迟公式、战斗胜负判定、士气数值、资源扣减、编队增删 |
| **Integration 集成** | `tests/integration/` | 最小场景树 fixture（自建自毁） | await 就绪信号+超时 | 战斗循环、接管流程、跨图旅行、建造循环、近战剑击 |
| **Smoke 冒烟** | `tests/smoke/` | 完整 GameRoot | 数量少、每条带超时、只验"不崩+关键里程碑" | 新游戏启动 60s 零 ERROR、跨图旅行不崩 |
| **Dev 开发调试** | `tests/dev/` | 完整 GameRoot + 启动参数 | **不进 CI**，手动体验用 | 一键直达遭遇战（编队→跨图→4v4） |

**Dev 层说明**（为什么需要）：自动化测试验证逻辑正确性，但**手动体验**（打击感、走位、节奏）无法用断言覆盖。`tests/dev/dev_playtest.tscn` 用启动参数直接组装目标状态，免去"启动→村庄→编队→跨图"的手工流程，GameRoot 零改动。详见 [`tests/dev/README.md`](dev/README.md)。

**命名规则**：`test_<模块或特性>.gd`（如 `test_command_chain.gd`、`test_battle_lifecycle.gd`）。一个文件只属一个模块/特性；一个阶段可对应多个文件。**禁止**新增 `test_stage_NN` 命名文件。

**文件结构**（每个测试文件）：

```gdscript
extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费；独立跑无消费者）
signal test_done(code: int)
const TestRunner := preload("res://tests/core/test_runner.gd")
# 依赖纯逻辑/纯数据时用 const preload，禁止依赖 class_name 全局注册（headless 下不可靠）

func _ready() -> void:
	var runner := TestRunner.new()
	runner.add_test("CommandChain: 玩家直接指挥零延迟", _test_zero_delay)          # 同步用例直接传 Callable
	runner.add_test("BattleInstance: 全员溃散即结束", _test_rout_collapse, true)  # async 用例第三参传 true
	await runner.run_async()          # async 用例必须用 run_async()
	print(runner.summary())
	TestRunner.finish_process(self, 0 if runner.all_passed() else 1)
```

---

## 二、确定性原则（硬规矩）

1. **等就绪，不数帧**：禁止裸 `for i in N: await get_tree().process_frame` 等待游戏就绪。用 `TestHelpers.await_condition(cond, timeout, desc)` 或 `TestHelpers.await_signal(emitter, sig, timeout)`。
2. **必带超时**：任何等待必有超时上限；超时返回 `false` 而非挂死，调用方必须对返回值断言。
3. **用例隔离**：每个用例自建 fixture、自毁；禁止跨用例共享可变状态（旧 stage 的"unit 0 被上个用例杀死"式时序依赖是反面教材）。
4. **AAA 结构**：Arrange-Act-Assert，一个用例聚焦一个主题。
5. **确定性输入**：AI/随机类用例固定 `seed`；时间相关逻辑用可注入时钟。
6. **零断言即失败**：TestRunner 已内置零断言守卫——用例跑完 0 次断言直接判失败（防 `return` 静默通过）。
7. **一个用例一个异步生命周期**：async 用例注册时传 `true`，用 `run_async()`；禁止手动 `begin_test/end_test` 配对（旧接口仅兼容旧文件）。

---

### Fixture 生命周期（防进程退出泄漏）

用例自建、但既不进场景树也不由用例显式 `free()` 的 Node（FormationSystem / FakeUnit / WorldState …）会在进程退出时被 ObjectDB 记为 `Leaked instance`；其持有的 RefCounted 图（如 WorldState 的 1000+ CityState）会整片泄漏，把真实缺陷淹进退出噪音。约定：

1. **节点登记**：用例自建的节点一律 `runner.track_node(node)`（批量 `runner.track_nodes(array)`），API 返回原对象，可链式书写：

   ```gdscript
   var fs: Node = runner.track_node(ScriptFormationSystem.new())
   var units: Array = []
   for i in 3:
       units.append(runner.track_node(FakeUnit.new()))
   ```

2. **资源登记**：用例自建、需要 runner 放开的 Resource / RefCounted 用 `runner.track_resource(res)`。
3. **释放时机**：runner 在每个用例结束（`_finish`，含手工 `end_test()`）按登记**逆序**释放——节点先从场景树摘除再 `free()`，资源只清 runner 的强引用。已手动 `free()` 的节点重复登记无害（无效实例自动跳过）。
4. **不要登记共享对象**：`preload` 的 `.tres`、autoload 单例由进程/资源缓存管理；登记只会让生命周期含混。跨用例共享的 fixture 也不能登记（每用例结束会被释放）。
5. **未入树节点不要用 `queue_free()` 收尾**：进程通常在 `_ready` 末即退出，删除队列来不及 flush；直接交给 `track_node` 才是即时释放。
6. **统一出口**：`TestRunner.finish_process(emitter, code)` 会顺带停掉在播 SFX 声部（`AudioStreamPlayback` 由 AudioServer 持有，秒退会被记泄漏）；新套件一律走该出口。

验收口径：`tools/census_unit_leaks.sh` 逐套件单进程普查（`-Filter unit` 跑 unit 层，`-Filter integration` 逐个 headless 跑集成 .tscn，悬置套件天然跳过），除产品侧静态缓存/autoload 不可回收项外 `Leaked instance` 应为 0。

## 三、运行命令

标准命令（headless，必须带 `-- --fresh-start` 防存档污染）：

```
# unit 层：.gd 即套件，由 batch_runner 直接 load；unit/ 下不放 .tscn
bash tests/run_unit.sh
godot --headless --path <项目根> res://tests/batch_runner.tscn
# integration / smoke 层：场景入口
godot --headless --path <项目根> res://tests/integration/test_xxx.tscn -- --fresh-start
godot --headless --path <项目根> res://tests/smoke/test_xxx.tscn -- --fresh-start
```

退出码约定：`0` = 全部通过；`1` = 有失败。

**自动存档纪律**：`SaveManager._process` 是进程级计时，每 60 秒自动存 0 号槽（玩家「继续游戏」读的档）；
`--fresh-start` 只防开局读档，不拦自动存档。任何实例化 GameRoot 且可能跑超 60 秒的套件，必须在
`add_child(game_root)` 后 `SaveManager.set_auto_save_enabled(false)`——否则测试自身会覆盖玩家 0 号槽
（2026-12-06 P0 的工装入口；无 GameRoot 的场景已由 SaveManager 的 `game_root` 组闸门挡住）。

**脚本错误即失败**：`run_all.sh` 把套件输出里的 `SCRIPT ERROR:` 行判为失败（unit 批与单套件同口径，`[FAIL] <套件>（script-error）`）。
原因：用例跑到一半的脚本错误会把协程掐断，套件却照常打出「N / N 通过」——只是断言数变少、没人看。
所以套件里不许靠脚本错误走通路径：夹具要照生产顺序装配（缺的子系统就补桩），断言数写进回执时对照得上才算数。

**已知限制**（headless）：
- `class_name` 全局注册不可靠 → 测试内引用脚本一律显式 `const X := preload(...)`。
- `FileAccess` 打开新文件用 `WRITE`（`READ_WRITE` 对不存在文件返回 null）。
- 诊断输出写文件时用绝对路径 + `print` 双通道（stdout 可能被淹没/缓冲）。

---

## 四、迁移状态（渐进式，不破坏绿基线）

| 批次 | 内容 | 状态 |
|------|------|------|
| T0-1 | TestRunner 加固：零断言守卫 + async 内建 + 断言扩充 | ✅ |
| T0-2 | 本规范文档（三层体系 + 确定性硬规矩） | ✅ |
| T0-3 | unit：placement_grid/health/resource/command_chain/battle/formation/behavior_state_machine | ✅ 7 文件 52 用例 |
| T0-4 | integration：建造循环 + 室内系统（smoke） | ✅ |
| T0-5 | smoke：新游戏 60s 冒烟 + `run_all.ps1` 聚合器 | ✅ |
| T0-6 | 清理孤儿 uid、`*_result.txt`、硬编码路径 | ✅ |
| T0-7 | **数字标号全部清除**：test_stage_01~08 全部迁移完成——01→integration/test_game_root_assembly、02→integration/test_village_map、03→integration/test_ai_behaviors、05→integration/test_battle_lifecycle、06→integration/test_selection_formation、07→integration/test_user_control、08→smoke/test_cross_map_travel | ✅ |
| T0-8 | **单元覆盖补齐（2026-08 审计）**：organization_manager（15 用例，含 insert_tier 修复回归 + WorldState 容器同步 + 序列化 round-trip）、entity_states（7 用例，WorldState 状态类序列化）、resources_api（6 用例，信号转发层）——补测过程揪出并修复 2 个真实 bug：`get_child_orgs` 返回类型崩溃、`from_dict` typed Array 赋值崩溃 | ✅ 3 文件 28 用例 |

**当前结构（unit 批量 + integration + smoke 三层，`run_all.sh` 编排；套件数与结果以 Test Runner 实跑为准，integration 套件清单唯一真相源 = `run_all.sh` 的 `INTEGRATION_SUITES`；4 个集成校准待办见 [世界模型整合 §五](../../docs/项目/交接/世界模型整合.md)）**：
- `tests/unit/`：单进程批量跑（`batch_runner.tscn`），套件清单 = `batch_runner.gd` 的 `UNIT_SCRIPTS`。**unit 层以 `.gd` 为套件**：运行器直接 `load(.gd)` 并实例化，`.tscn` 壳不参与批跑；`_check_manifest()` 双向自检——盘上 `.gd` 未登记进清单判失败，盘上出现 `.tscn` 且不在 `TSCN_ALLOWLIST`（默认空，登记须写理由）同样判失败（世界模型：test_world_contract 政权/城装载+聚合+存档兼容、test_political_data 政权档案/LUT/ID mask 校验、test_world_ledger 离屏账面日推进/确定性/真源 365 日集成、test_world_state_view 账面只读视图（id 查找/聚合排序/缺失回退——战略图 UI 消费出口）；征服外壳：test_battle_outcome_sink 战斗结算消费端——守军等比扣减/打赢即易手/幂等/无语境零回归）
- `tests/integration/`（可跑 + 6 悬置，悬置名单见下方「悬置套件」）：battle_lifecycle、capture_pipeline（征服管线：结算→账面扣减→易手→染色，走生产反查路径）、recruit_flow*、town_life_harvest*、town_life_worksite*、save_roundtrip*、construction_cycle*、village_map*（* = 悬置）以及 org 系五套（org_panel/org_command_chain/org_e2e/org_report_narrator/org_panel_badges）、squad_card、music_director、sfx_policy、modal_stack、esc_key_input、ui_layout、settings_apply、notification_feed、debug_api、anim_finished、fx_damage_text 等
- `tests/smoke/`：new_game_smoke、cross_map_travel
- `tests/dev/`（不进 CI）：dev_playtest、battle_arena、各类 verify_*/探针场景

### 悬置套件（.tscn.suspended）

5 个 integration 套件的场景文件已改名为 `.tscn.suspended` 悬置（`test_construction_cycle` / `test_village_map` / `test_save_roundtrip` / `test_recruit_flow` / `test_town_life_worksite`）：

- **原因**：均为依赖旧 2D 村落/世界设施（village_a 系地图、旧世界链路）的**设施类套件**，随旧世界清退悬置，待 HD-2D 重建后恢复
- **登记**：仍保留在 `run_all.sh` 的 `INTEGRATION_SUITES` 清单中（挂起状态可见）
- **运行器现状**：`run_all.sh` 已识别 `.suspended` 后缀（跳过并输出 `[SKIP]`），悬置套件不产生假失败
- 清单自检（manifest_check）只扫 `*.tscn`，悬置文件不参与"盘上存在但未登记"校验

> 功能 ↔ 场景 ↔ 覆盖 的完整对应关系见 [`docs/技术/教程/测试矩阵.md`](../../docs/技术/教程/测试矩阵.md)。

> 后续轮次：巨型文件（village_map/selection_formation）内部继续按主题拆细、去除残留的用例间共享状态。

---

## 六、聚合运行

```
# 默认终端为 bash；聚合脚本为 run_all.sh（用法以其头部注释为准）
bash tests/run_all.sh                          # 全量
bash tests/run_all.sh -Filter unit             # 只跑 unit（批量，秒级；可选 unit|integration|smoke）
bash tests/run_all.sh -Filter integration      # 只跑 integration
bash tests/run_all.sh -Match combat            # 按套件名过滤（如 combat / world_map / org）
bash tests/run_all.sh -Changed HEAD~1          # 只跑 git diff 影响到的套件（含 unit 批量）
bash tests/run_all.sh -Parallel 8              # 调整并行度（1-8）
bash tests/run_all.sh -Report /tmp/report.json # 输出 JSON 报告
bash tests/run_unit.sh                         # unit 批量（单进程，秒级）
godot --headless --path <项目根> --script res://tests/lib/unit_suite_main.gd -- res://tests/unit/test_xxx.gd   # 单套件独立跑（逐套排障/普查宿主）
```

退出码：0 全过 / 1 有失败。`run_tests.gd`（旧入口）职责：仅 autoload 冒烟（EventBus/ConfigManager），不再是"全部测试入口"。

**类缓存预检**：`run_all.sh` / `run_unit.sh` 起跑前经 `tests/lib/class_cache_guard.sh` 校验 `.godot/global_script_class_cache.cfg`（盘上 class_name 全集 ⊆ 缓存注册集），不健康先 `--import` 重建——该缓存缺失/残缺会让套件在 load/编译层成片失败（`Identifier X not declared`），多会话共用工作区时由编辑器/import 重写引入（根因档案见 [测试假失败与不稳定项](../../docs/项目/待办/测试假失败与不稳定项.md)）。

---

## 五、关于 GdUnit4（P0-7 决策）

暂不迁移 GdUnit4（迁移成本高、会扰动未稳代码）；自研 TestRunner 已补零断言守卫/async/超时语义，满足 P0 最小可用。GdUnit4 列为 P1 引入项，待稳定后一次性迁移。
