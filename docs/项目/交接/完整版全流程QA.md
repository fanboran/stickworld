# 完整版全流程 QA（新游戏→立国→建军→出征→占领→终局）

> 分支 `agent/campaign-qa`，worktree `F:\VSCode\stickworld\.temp\campaign-qa`，基线 `agent/full-game`（`cd3fcf48`）。
> 本档只记事实/状态/路径：怎么跑、覆盖到哪、本批修复、发现的问题、产物绝对路径。

## 一、工装清单

| 工装 | 路径 | 作用 | 入口 |
|---|---|---|---|
| 全流程集成套件 | `stick-world/tests/integration/test_full_campaign.gd/.tscn` | 真 GameRoot 走完「部落新开局 → 立国 → 招募换装 → 编队 → EventBus 出征 → 战斗结算 → 易手 → 反哺 → 80% 城终局」 | `tests/run_all.sh -Match full_campaign`（已登 integration 清单，超时 360s） |
| 30 日 soak | `stick-world/tests/dev/test_campaign_soak.gd/.tscn` | 真 GameRoot 加速推进 30 游戏日，断言经济产出/人口/战争账本/节点/内存，输出 markdown 快照报告 | `stick-world/tools/dev/soak_campaign.sh`（包装器含日志错误扫描） |
| 导出包全流程冒烟 | `stick-world/tools/dev/export_full_flow.sh` + `modules/world/scripts/setup/campaign_smoke.gd` | 导出 Windows release 包 → 包内 `--smoke-campaign` 主菜单新开局 → 地图/经济就绪 → PASS/FAIL 结果文件 + 退出码 | `stick-world/tools/dev/export_full_flow.sh` |
| 包内完整六拍（QA 包） | `stick-world/tools/dev/export_full_campaign.sh` | 临时放开 `tests/*` 排除导出 QA 包，包内直接跑 `test_full_campaign`（5 用例/111 断言），按测试汇总判定，结束恢复预设 | `stick-world/tools/dev/export_full_campaign.sh` |

## 二、怎么跑

```bash
# 1) 全流程通关（targeted，不跑全量）
cd F:/VSCode/stickworld/.temp/campaign-qa
bash stick-world/tests/run_all.sh -Match full_campaign -Parallel 1
# 或直接 headless：
# "F:/SteamLibrary/.../godot.windows.opt.tools.64.exe" --headless \
#   --path F:/VSCode/stickworld/.temp/campaign-qa/stick-world \
#   res://tests/integration/test_full_campaign.tscn -- --fresh-start

# 2) 30 日 soak（约 2~3 分钟，含日志扫描与交付报告）
bash stick-world/tools/dev/soak_campaign.sh

# 3) 导出包全流程冒烟（首次/换 worktree 需导入缓存；约 2~4 分钟）
bash stick-world/tools/dev/export_full_flow.sh
#   换过 .import 压缩参数时：tools/dev/export_full_flow.sh -Reimport
```

## 三、覆盖到哪

### 3.1 `test_full_campaign`（5 用例 / 110 断言，实测 60~75s）

1. **新游戏**：真 `game_root.tscn`、`WorldState.player_origin="tribal"`、`_boot_world_phase=false`、地图/玩家实体在场、`EconomyAPI.is_initialized()`、出身/人口/市政厅/仓库。
2. **立国**：战略图 `get_player_settlement()` → `PlayerPolityService` 把出生聚落 `owner_state_id` 改 `player`，玩家政权 `capital_settlement_id` 对齐。
3. **建军**：库存直给（测试授权）→ `economy.api.start_org_task("军事","standing_army")` + `advance(3.2)` 落编制 → `recruit_soldier()` 8 次（全部村民入伍） → 断言人口 `soldier=true`、场景实体 `is_villager=false`/`faction_id=0`/`economy_soldier` 标记/武器 `weapon_type=1`（铁矛）→ `FormationSystem.create_squad` 成班（跨图携带载体）。
4. **出征**：从真账面 + 战略图 `get_settlement_ref` 里选「有已注册 L1 map_id、守军非零、非玩家」的最弱敌城（本批实测 `settlement_city_330` 东德德栈，守军 2 矛士）→ `can_attack` 放行 → `EventBus.conquest_requested` → 旅行抵达 → `battle_started`；测试给活动战斗设 `duration_limit=25s`（既有「相持超时按剩余兵力判胜」规则，防追逃/地形导致长跑不收束）。
5. **占领**：`battle_settled`（攻方胜）→ `BattleOutcomeSink` 写回 `owner_state_id=player` + `territory_captured` → `SettlementConquestRewards` 归附者 +2、铜币 +20；玩家城数 +1。
6. **终局**：脚本把玩家城数推到 ≥80%（测试授权）→ `EventBus.world_day_advanced` → `WorldState.has_unlock("world_unified")` + `WorldVictoryPanel` 挂上 `UIRoot.ModalOverlay` 且可见。

测试授权捷径仅限资源/时间/账面归属：直给库存、直接 `advance()` 小时、脚本改城归属；招募/编队/出征/战斗/结算/易手/反哺/终局判定全部走真实 API 与真 GameRoot。

### 3.2 `test_campaign_soak`（3 用例 / 23 断言，实测 ~2m30s）

- 真 GameRoot 新开局；根「生产」槽建伐木队并派满全部村民（真实 `start_org_task`/`put_person`），先推 2 游戏时让采集线出活。
- 加速：`EnvironmentSystem.seconds_per_day=30` + `TimeManager X4` + headless `Engine.time_scale=2`（≈6.4 游戏时/墙钟秒），跑满 30 日（经济小时 716）。
- 断言：日脉冲 ≥30、经济时钟 ≥684h、人口 >0、伐木场地堆单调增长、木材小时流量 >0、战争账本 `day≥30`、1036 城无空 owner、节点增长 ≤600、静态内存增长 ≤512MB。
- 报告模板：`# 完整版长跑 Soak 报告` + 汇总 + 数值快照表（游戏日/游戏时/人口/闲置/铜币/原木/林地堆/木材/节点/内存/进行战争/累计开战/累计易手）+ 节点构成增量 Top10 + 日事件流水 + 判定明细。
- 包装器另按 `check_godot_errors.sh` 同款模式扫本次日志（`known_log_noise.txt` 白名单；仅剔除启动前 10 行的 `rl_core` GDExtension 未编译三连），任一段红即 exit 1。

### 3.3 导出包冒烟

- 导出 Windows release（`Windows Desktop` 预设）到 `temp/export-smoke/<时间戳>/`，检查 exe + pck 生成。
- 包内以 `--headless -- --smoke-campaign` 启动：`MainMenuDev` 跳过菜单直开部落新局；`campaign_smoke.gd` 驱动等地图 + `_boot_world_phase=false` + 经济初始化 + 玩家实体 + 市政厅，写 `user://campaign_smoke_result.txt`（`PASS ...`）并 exit 0；失败写 FAIL 并 exit 1。
- 实测包：`stick-world.exe` 105MB + `stick-world.pck` 298MB + `libgdsqlite...dll`，包内冒烟 exit 0、结果文件 PASS（`map=hd2d_street origin=tribal population=10`）。

## 四、本批修复（QA 发现的真实断链，单独提交）

1. **跨图携行丢装具**（`formation/scripts/squad_snapshot.gd` + `world/scripts/game_root_map_flow.gd`）：编队快照原先只带 `iid/role`，过图后随行单位按默认火柴人重刷、武器挂载丢失——招募士兵出征即赤手空拳，兵少且赤手空拳时 6 兵攻 2 矛士必败。快照成员现携带 `def_id/weapon_type/faction_id/is_villager`，新图 spawn 时还原兵种档案、武器、阵营与村民标记。
2. **战报结算类型错误**（`ui_global/scripts/narrative/narrative_service.gd`）：`String(summary.get("player_faction"))` 对 int 槽位调用 String 构造器，每场 `battle_settled` 刷 SCRIPT ERROR；且槽位 int 与政权 id `"player"` 比较恒不等，玩家战报从未生成。改为读 `BattleContext`：`is_player_attacker` 或 `defender_faction_id=="player"` 判定玩家参战。
3. **AI 目标锁失效**（`units/scripts/ai/target_acquire.gd`）：目标实体被 free 后仍留在 `_target`，传入 `_target_ok(t: Node)` 先触发「previously freed 不是 Node 子类」类型错误，函数体进不去、每物理帧刷屏。形参改 `Variant`，交给 `is_instance_valid` 处理。

## 五、验收证据（本批实跑）

- `tests/run_all.sh -Match full_campaign -Parallel 1`：`[PASS] unit 批量（113 套，115.4s）` + `[PASS] test_full_campaign.tscn (51.5s)`；汇总 2 通过 / 0 失败。
- 受影响集成套件单跑全绿：`test_squad_travel` 4/4、`test_formation_system_assembly` 9/9、`test_battle_lifecycle` 8/8、`test_conquest_entry` 4/4、`test_capture_pipeline` 1/1、`test_occupation_sync` 7/7、`test_save_completeness` 3/3。
- `python tools/audit_deps.py`：PASS（零新增环/越界；3 处既有行内豁免）。
- `python tools/file_size_ratchet.py`：**FAIL（既有基线漂移，与本批无关）**——`modules/hd2d/scripts/placer/hd2d_street_placer.gd 546 > 基线 523（+23）`，该文件在本批未改，`agent/full-game` HEAD 已如此；基线不许上调，需该线负责人拆子域后回填。本批新增/修改的 production 文件均 <400 行且不在册。
- soak 交付报告：`F:\VSCode\stickworld\.temp\campaign-qa\stick-world\temp\campaign-qa-progress\soak_20261123-183113.md`（PASS；快照报告同目录 `soak_snapshot_20261123-183113.md`）。
- 导出包冒烟报告：`F:\VSCode\stickworld\.temp\campaign-qa\stick-world\temp\export-smoke\20261123-182649\report.md`（PASS；exe/pck 同目录）。

## 六、已知限制 / 后续余项

- ~~导出包冒烟只覆盖最小链路~~：已补 `tools/dev/export_full_campaign.sh`（QA 专用包临时包含 tests，包内直接跑 `test_full_campaign`）。实测 release 二进制 5/5、111 断言；正式发行包仍用 `export_full_flow.sh` 的最小链路冒烟，两者分工见工具表。
- **soak 未进 `run_all`**：单次 ~2.5 分钟且依赖 `seconds_per_day` 加速参数，走 `tools/dev/soak_campaign.sh`；需要长跑门禁时再决定是否入册。
- **编辑器 headless `--smoke-campaign` 退出期段错误**：world 子树建成后 quit 偶发 exit 139（导出 release 包为 0；测试套件以 `TestRunner.finish_process` 的清理链退出为 0）。冒烟以结果文件为权威判据；导出脚本在结果 PASS 时正常 PASS（实测包 exit 0）。
- ~~经济士兵跨图后 entity_id 失联~~（已修）：编队快照携带 `economy_person_id`，兵役桥 `map_loaded` 按实体 meta 反查新实例并 `bind_entity`；单测 `test_military_service_rebind` 3/3，全流程套件复跑 5/5。
- **攻城可选目标受已注册地图限制**：仅 8 张 `l1_settlement_00~07` 可进入；其余 1036 城只能走离屏战争账本（W7/W8）。
- ~~导出包启动告警~~（已修）：根因是导出包内 `.tres` 被改名为 `.tres.remap`、目录扫描只认 `.tres` 导致整表为空；扫描器已识别 `.remap` 并去后缀 load（单测覆盖），包内平衡数据恢复。
- **终局**用例以脚本直接改城归属模拟 80% 控制（测试授权），非真实逐城征服；真实逐城链路已在第 4~5 步单城验证。
