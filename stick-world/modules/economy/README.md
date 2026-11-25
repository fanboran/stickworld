# economy — 焦点聚落实体经济

> 完整版蓝图 §3.3 的生产链层：建筑 × 人 × 工具，不是数值 tick。设计/契约见
> [`聚落经济内核`](../../docs/技术/架构/数据与契约/聚落经济内核.md)；机制草案原型的活体来源是
> [`tools/org_sim_web`](../../tools/org_sim_web/README.md)（sim.js），本模块是它的正片回铸。

## 入口

- `api.gd`：唯一对外面（Node）。信号 `settlement_changed` / `feed_posted` / `organization_ready` /
  `building_completed` / `person_joined` / `person_left` / `production_stalled`；
  方法见文件头。
- `setup.gd`：world 收尾装配器（创建 `EconomyAPI`，订阅 `WorldState.new_run_started`）。
- `ui/settlement_panel.gd`：B 键聚落管理面板（组织 / 建筑 / 仓库 / 总览四页）。

## 结构

```
economy/
├── api.gd                  # Node 门面（状态查询/玩家操作/存档/时钟驱动）
├── setup.gd                # 装配器
├── scripts/
│   ├── economy_db.gd       # config/economy 四表装载 + validate
│   ├── settlement_state.gd # 全部状态与 JSON 往返
│   ├── settlement_sim.gd   # advance 编排 + 开局/样板
│   └── sim/
│       ├── sim_orgs.gd         # 人员/组织模板/槽位/筹建/工种
│       ├── sim_production.gd   # 采集/停摆/库存目标/工序可跑判据
│       ├── sim_factory.gd      # 工厂工序推进（按同名槽位/WIP/库容/提速）
│       ├── sim_gear_quality.gd # 装备产线品质台账（手艺/完整工序链/精料路线→普通/精良/上乘）
│       ├── sim_logistics.gd    # 产地堆/仓库拉动/载具磨损
│       ├── sim_construction.gd # 环节 DAG/工种班组/落成/加层/软装
│       ├── sim_population.gd   # 移民/离乡/人事补员/自动扩建/训练
│       ├── sim_research.gd     # 科研院产技能（长在实验员身上）
│       └── sim_followers.gd    # 雇佣候选 + 人望慕名来投
└── ui/                     # 四页渲染（宿主 settlement_panel + 三子域）
```

数据表：`stick-world/config/economy/{goods,buildings,construction,orgs}.json`。运行时只认这些
表；sim.js 只作设计参考，改设计先改表并同步 `org_sim_web`（活体草案）与系统文档。

## 测试/工装

- `tests/unit/test_settlement_sim.gd`：开局/锯木/施工/物流/移民/存档往返/样板 soak。
- `tests/unit/test_economy_db.gd`：四表装载/完整性/映射。
- `tests/unit/test_armor_production.gd`：护甲四档配方/停摆/工位/设备手艺门槛/采集副产/出库实例化。
- `tests/dev/armor_chain_e2e.gd`：护甲产线端到端样板（采集→纤维/兽皮→布/皮革→军械坊→出库）。
- `tests/dev/economy_smoke.gd`：headless 内核冒烟（开局/锯木/施工/物流/样板 600h）。
- `tests/dev/economy_panel_shots.tscn`：四页截图（需显示运行）。

## 当前边界

- 焦点城 = 出生聚落 + 玩家所在城；离屏城仍走 `core/entities/world_ledger.gd` 账面 tick。
- 场景村民 = 经济人口投影（`world/scripts/settlement_bridge.gd`）；在编岗位由 `world/scripts/settlement/` 投影到场景建筑工作点（`SettlementWorkPlanner` + `SettlementWorkforce` + `units` 的 `economy_work` 行为）：白天上班走到工作点播劳作动画、夜间归家，纯表现不推进产量；无场景实体的经济建筑走数值推进（口径见 `docs/技术/架构/场景与战斗/建筑与聚落.md` §4.3.5）。
- 七厂（六厂+军械坊第七产线）数据/工序已齐；工序只由同名槽位的人推动，工厂默认库存目标 `满80` 且只停主产物工序（`sim_production.step_target_hit`）——样板 720h 木炭/铁锭/铁剑/药水稳定封顶、木材持续供燃料线（数值标定看 `tests/dev/economy_balance_probe.gd`）。
- 建筑解锁门禁：smithy→`tech_smithing`、alchemy→`tech_medicine`、academy→`tech_education`、barracks/training_ground→`tech_military_1`；里程碑在 `world/scripts/settlement_objectives.gd` 发放，`SettlementState.unlock_checker` 由 API 绑 `WorldState.has_unlock`（单测未注入=全放行）。
- 旧 `town_life` 三职业与工时建造仍保留作 legacy 链路，正片入口走本模块面板。
