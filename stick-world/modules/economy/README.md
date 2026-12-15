# economy — 焦点聚落实体经济

> 完整版蓝图 §3.3 的生产链层：建筑 × 人 × 工具，不是数值 tick。设计/契约见
> [`聚落经济内核`](../../docs/技术/架构/数据与契约/聚落经济内核.md)；机制草案原型的活体来源是
> [`tools/org_sim_web`](../../tools/org_sim_web/README.md)（sim.js），本模块是它的正片回铸。

## 入口

- `api.gd`：唯一对外面（Node）。信号 `settlement_changed` / `feed_posted` / `organization_ready` /
  `building_completed` / `person_joined` / `person_left` / `production_stalled`；
  方法见文件头。
- `setup.gd`：world 收尾装配器（创建 `EconomyAPI`，订阅 `WorldState.new_run_started`）。
- `ui/settlement_panel.gd`：B 键聚落管理面板——组织与城建的控制中枢（组织 / 生产 / 建造 / 运输 / 情报 五页，
  页签按槽位在编解锁，见下「管理面板」）。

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
│       ├── sim_followers.gd    # 雇佣候选 + 人望慕名来投
│       ├── sim_rng.gd          # 每域种子 RNG 派生（不读全局 RNG）
│       └── settlement_snapshot.gd # 权威状态规范快照 + SHA-256 摘要
└── ui/                     # 管理面板（宿主 settlement_panel + 视图层，见下）
```

数据表：`stick-world/config/economy/{goods,buildings,construction,orgs}.json`。运行时只认这些
表；sim.js 只作设计参考，改设计先改表并同步 `org_sim_web`（活体草案）与系统文档。

## 管理面板（`ui/`）

组织与城建的控制中枢；只读 api 状态 + 转发玩家操作，规则在 `scripts/sim/*`。各文件的职责与做法写在
文件头注；排印口径集中在 `settlement_type.gd`（引擎控件）与 `settlement_draw.gd`（自绘文字），
由 `tests/unit/test_settlement_ui_tokens.gd` 逐页守住：

- **字号阶梯** = 全局 Token 四档（`StickTokens`）：面板标题 FONT_TITLE / 卡片题 FONT_HUD（伪粗）/
  正文 FONT_BODY / 辅助与提示 FONT_HINT；面板里不出现 FONT_TINY。按钮 FONT_BODY，危险按钮 FONT_HUD，
  全面板按钮同高 BTN_H（危险钮字行高 + 上下 PAD_Y）。
- **行高**：清单行（一项一行的读数 / 操作行——槽位行 / 工序行 / 卡头 / 待业行 / 加层六环节 / 采集行 /
  运输页读数行 / 情报页题行与读数格）取 ROW_H，行内成员用 `TypeFace.mid()` 垂直居中、网格读数格用
  `TypeFace.cell()`；消息流（呈报流）一条一行，取正文字号行高 + 上下各 4；顶栏库存小字行是不可点的
  提示行，不占 ROW_H。
- **放不下就减密度**：说明文字在行里只留一句话要点（`Draw.gist()`，取到第一个分句号），整句在悬停；
  自绘文字放得下才画（`Draw.fits()`），引擎说明段换行（`TypeFace.note()`）——面板内不裁字、不出省略号。
- **用词**：任命类一律「任命」（点空槽＝自动任命），撤下类一律「撤下」；在编槽的行内操作位写「调配」；
  「操作」这类看不出动作的词不进按钮。

```
ui/
├── settlement_panel.gd          # 宿主（StickWindow）：顶部操作区 / 门控页签条 / 页面区 / 锁页蒙版挂点
├── settlement_veil.gd           # 锁页蒙版：页名（红）/ 锁因状态词 / 「去任命」钮（原句与「在编即解锁」在悬停）
├── settlement_gate.gd           # 页签门控（裁决43）与共享只读查询：槽位在编判定 / 设计岗 / 锁页状态词·原句·去处
├── settlement_tab_strip.gd      # 门控页签条：锁页压暗加锁标、解锁渐变过渡、悬停示因
├── settlement_type.gd           # 排印口径：字号阶梯（= StickTokens 四档）/ 按钮 / 说明段 / 清单行与读数格原语
├── settlement_model.gd          # 视图模型：结构指纹 / 组织分列 / 芯片聚合 / 构筑候选拒因 / 两步确认
├── settlement_header.gd         # 顶部操作区：时钟人口 / 库存芯片 / 随组织出现的操作位
├── settlement_stock_line.gd     # 顶栏库存小字行（整行自绘）：悬停单项见净流量与说明
├── settlement_draw.gd           # 自绘小件库：手绘字排版 / 放得下才画与一句话要点 / 状态图形 / 芯片底
├── settlement_chip.gd           # 独立芯片控件（容器内摆放的语义色小标签；min_w 定读数列宽）
├── settlement_bar.gd            # 自绘进度/容量条（目标值逐帧逼近）
│
│  # 组织页
├── settlement_view_org.gd       # 分列卡片（槽位板）+ 槽位操作条（点名任命 / 撤下 / 筹建）
├── settlement_slot_row.gd       # 槽位行（整行自绘，含工序态）：点空槽自动任命 / 筹建读条 / 先任命后构筑
├── settlement_row_state.gd      # 槽位行的行情（纯读）：首行几何 / 状态文案 / 次行有无
├── settlement_org_head.gd       # 组织卡头：入驻槽 / 所驻建筑 / 停摆徽标 / 解散两步确认
├── settlement_org_side.gd       # 右栏：待业名册 / 选中组织的控制面板（指令面板 + 构筑候选）
├── settlement_person_row.gd     # 待业名册行
├── settlement_line_rows.gd      # 产线工序行组（厂卡：卡头 + 逐道工序行 + 操作条）
│
│  # 建造页
├── settlement_view_city.gd      # 页面骨架：顶部一行提示 / 状态行 / 街景条行 / 下半区（现有建筑表 + 下一步能建清单 / 建筑详情）
├── settlement_city_model.gd     # 建造视图模型：材质定层 / 街带布局 / 落位锚点 / 环节态 / 工序态 / 剖视布局
├── settlement_city_overview.gd # 总览视图模型：楼的展示名 / 街序楼表 / 停摆的楼 / 现有建筑表行 / 街景条滚动位置
├── settlement_city_strip.gd     # 城市街景条（横向滚动内容，整条自绘）：排布 / 命中 / 悬停 / 落位预览的位
├── settlement_city_block.gd     # 街景条画法与几何：定宽楼块（匾位楼名 / 材质 / 状态）/ 工地 / 落位虚影 / 街道
├── settlement_city_anchor.gd    # 街景条两端的常驻扩建位（不随内容滚走）
├── settlement_city_status.gd    # 状态行的停摆段：停摆的楼逐栋写原因
├── settlement_city_row.gd       # 可点清单行（两栏共用）：手绘悬停底 / 整行置灰 / 说明文字按列宽取句
├── settlement_city_table.gd     # 左栏「现有建筑」表：楼名 / 为什么有 / 现状 / 可扩建，点行开详情
├── settlement_build_menu.gd     # 右栏「下一步能建」清单：楼名 / 做什么 / 已满足或缺什么 /「建」；办不动的置灰保留，接 queue_shell / queue_floor / install_equipment
├── settlement_next_rows.gd      # 下一步清单的行模型（纯读）：新楼候选 / 加层（并成一行）/ 软装，拒因一律走 CityModel.blocked
├── settlement_queue_bar.gd      # 施工队列条：队首逐环节态 + 进度 + 排队数 + 各工种在岗
├── settlement_building_detail.gd # 建筑详情：题下状态行（停摆原因 / 运转几道）/ 加层六环节步进条 / 软装设施槽 / 产线配置
├── settlement_cutaway.gd        # 剖视图：逐层内构格 + 设备块（按工序态上色）+ 工位人点 + 未建层虚影（设计岗门控，否则锁卡）
├── settlement_cutaway_ghosts.gd # 剖视的态与虚影（纯读）：设备块工序态取色（停摆红边 / 歇线压暗）、未建层行模型与命中几何
├── settlement_focus.gd          # 剖视图 → 右栏定位：点设备滚到工序行、点未建层滚到加层段（选中 + 短促高亮）
│
│  # 其余页
├── settlement_view_production.gd # 生产页：三线采集条 + 厂房线卡阵
├── settlement_view_stock.gd      # 运输页（仓库）：收货政策 / 分类容量 / 货物瓦片 / 场地堆 / 载具磨损
└── settlement_view_overview.gd   # 情报页（总览）：左栏读数（文书链 / 各线在编 / 快照库存 / 技能台账 / 施工队列）+ 右栏呈报流
```

## 测试/工装

- `tests/unit/test_settlement_sim.gd`：开局/锯木/施工/物流/移民/存档往返/样板 soak。
- `tests/unit/test_economy_db.gd`：四表装载/完整性/映射。
- `tests/unit/test_armor_production.gd`：护甲四档配方/停摆/工位/设备手艺门槛/采集副产/出库实例化。
- `tests/unit/test_settlement_panel_view.gd` / `test_settlement_row_state.gd`：面板装配与槽位行行情。
- `tests/unit/test_settlement_cutaway.gd`：剖视设备态取色（停摆红边 / 运转不描红 / 歇线压暗）与未建层虚影行模型。
- `tests/unit/test_settlement_ui_tokens.gd`：面板排印合规——五页与开局的各态（以 `_scenarios()` 为准）逐条查字号阶梯 / 按钮 /
  文字不出框不相叠 / 控件不出界 / 行高（自绘文字经 `settlement_draw` 的审计钩子登记，仅单测打开）；
  另有建造页四条红线——街景条每栋楼块宽 ≥ 110 且名行放得进块面、总览态页面区底部留白不超过页面高的 8%、
  停摆楼的详情在题下写整句停摆原因、下一步清单办得动的给「建」而办不动的整行置灰并写明缺什么。
- `tests/dev/settlement_view_shots.tscn`：五视图各一张 1920×1080（须带窗，经 `tools/dev/shot.sh`）。
- `tests/dev/armor_chain_e2e.gd`：护甲产线端到端样板（采集→纤维/兽皮→布/皮革→军械坊→出库）。
- `tests/dev/economy_smoke.gd`：headless 内核冒烟（开局/锯木/施工/物流/样板 600h）。
- `tests/dev/economy_panel_shots.tscn`：四页截图（需显示运行）。
- `tests/dev/org_civic_shots.tscn`：控制中枢逐态截图（页签门控 / 任命与筹建流程 / 建造 / 剖视 /
  运输 / 情报；须带窗，产物落 `temp/org-civic/`）；建造页段带点击链自检——点楼开详情 / 点「建」进入
  筹建 / 点停摆楼看到原因 / ESC 逐级退，逐条打 `[OK]` / `[FAIL]`，末行 `ORG-CIVIC-EXIT checks=N fails=M`。

## 当前边界

- 焦点城 = 出生聚落 + 玩家所在城；离屏城仍走 `core/entities/world_ledger.gd` 账面 tick。
- 场景村民 = 经济人口投影（`world/scripts/settlement_bridge.gd`）；在编岗位由 `world/scripts/settlement/` 投影到场景建筑工作点（`SettlementWorkPlanner` + `SettlementWorkforce` + `units` 的 `economy_work` 行为）：白天上班走到工作点播劳作动画、夜间归家，纯表现不推进产量；无场景实体的经济建筑走数值推进（口径见 `docs/技术/架构/场景与战斗/建筑与聚落.md` §4.3.5）。
- 七厂（六厂+军械坊第七产线）数据/工序已齐；工序只由同名槽位的人推动，工厂默认库存目标 `满80` 且只停主产物工序（`sim_production.step_target_hit`）——样板 720h 木炭/铁锭/铁剑/药水稳定封顶、木材持续供燃料线（数值标定看 `tests/dev/economy_balance_probe.gd`）。
- 建筑解锁门禁：smithy→`tech_smithing`、alchemy→`tech_medicine`、academy→`tech_education`、barracks/training_ground→`tech_military_1`；里程碑在 `world/scripts/settlement_objectives.gd` 发放，`SettlementState.unlock_checker` 由 API 绑 `WorldState.has_unlock`（单测未注入=全放行）。
- 旧 `town_life` 三职业与工时建造仍保留作 legacy 链路，正片入口走本模块面板。
