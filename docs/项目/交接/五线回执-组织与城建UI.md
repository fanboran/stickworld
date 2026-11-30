# 五线回执 · 组织与城建 UI

> 分支 `agent/org-civic`（worktree `.temp/org-civic`）。面板 = B 键「聚落管理」。

## O1 清晰度整改

- 改动：`modules/economy/ui/settlement_*`（24 个文件）——行状态机 `settlement_row_state.gd`、库存行
  `settlement_stock_line.gd`、类型定义 `settlement_type.gd` 新增；组织 / 城市 / 生产 / 库存 / 总览五个视图与
  面板骨架改写。新增单测 `test_settlement_panel_view`、`test_settlement_row_state` 与五视图出图场景
  `tests/dev/settlement_view_shots.tscn`。
- 实测（2026-11-26）：`test_settlement_panel_view` 15 / 15、`test_settlement_row_state` 6 / 6、
  `test_economy_feedback` 4 / 4、`test_economy_save` 2 / 2、`test_armor_production` 8 / 8、
  `test_battle_outcome_sink` 7 / 7；行数棘轮与依赖审计 PASS。
- 五视图截图：`F:\VSCode\stickworld\.temp\org-civic\temp\shots_org\01_org.png` ～ `05_overview.png`。
- 观感遗留（未做）：正文与行内字号在 1080p 下过小；建造页街景条上每栋楼只有几十像素宽、点不中，面板下方约
  四成留白，「这一页怎么用」是整段文字，没有「现有建筑为什么有 / 下一步能建什么」的清单。后续任务见
  [组织与城建UI 任务书](../完整版迭代-任务书/组织与城建UI.md)。

## O3 字号与密度提档

- 改动：`modules/economy/ui/settlement_*`——排印阶梯对齐全局 Token 四档（面板标题 24 / 卡片题 17 粗 / 正文 15 / 辅助 12，面板内无 `FONT_TINY`），按钮同高 30（字行高 + 上下 `PAD_Y`），清单行取 `ROW_H` 36；面板宽 1500 → 1560（组织页五列 216 不横滚）；新增单测 `tests/unit/test_settlement_ui_tokens.gd` 与验收图工装 `tools/dev/crop_zoom.py`、`tools/dev/before_after_sheet.py`。
- 实测（2026-11-28）：`test_settlement_ui_tokens` 7 / 7（208 断言）、`test_settlement_panel_view` 15 / 15、`test_settlement_row_state` 6 / 6、`test_economy_feedback` 4 / 4、`test_economy_save` 2 / 2、`test_armor_production` 8 / 8、`test_battle_outcome_sink` 7 / 7；行数棘轮与依赖审计 PASS。
- 单测原始输出：`=== 测试汇总: 7 / 7 通过（断言 208 次）===`。变异验证逐条把问题改回去共 12 条（辅助档退回 11 / 卡片题降档 / 按钮带省略号 / 标签开 clip_text / 卡头副标压到名字上 / 导览卡撑宽出界 / 清单行原语退回 24 / 队列条自绘字退回 11 / 槽位行首行退回 30 / 街带块名画出控件外 / 面板不挂皮肤 / 自绘字尾缀省略号），每条套件都转红，例：`assert_true 失败: 组织页·默认：⑦ 行高低于 ROW_H 违例 11 处：PageHost/PageScroll/Page/OrgBody/OrgScroll/Cols/Col2/Card_o017/CardBox/Slot_o017_守仓 高 30 < 36；…`。
- 图：改后 `F:\VSCode\stickworld\.temp\org-civic\temp\shots_org\01_org.png` ～ `05_overview.png`（`states\` 内 21 个态）；改前 `F:\VSCode\stickworld\.temp\org-civic\temp\shots_org_before\`；改前 / 改后对照 `F:\VSCode\stickworld\.temp\org-civic\temp\shots_org_compare\`（五张整图上下叠，`states\` 21 态，`detail\` 15 张局部放大）。
- 组织页：槽位行 36 / 30（首行 = ROW_H，次行放 24 高芯片）；卡头几何单出处（在编数左留位，副标 / 所驻建筑放不下就不画，「缺建筑」另起一行红字）；行里只留一句话要点（`Draw.gist()`，全文在悬停）；操作条改流式排布不撑列；行内操作位「调配」，空槽「任命」，撤下类一律「撤下」（有筹建在办＝「撤下·作废筹建」）。
- 生产页：采集三线行 36、收货开关定宽 108 不跳；线卡工序行同槽位行口径。
- 建造页（信息结构不动）：扩建卡改四列 376×88——料单与工序链各独占一行，单行放得下（五列要折行）；街带块名行 22、放得进块面才画（不溢出块面）；剖视图设备名放不进设备块就不画；六环节行 36；软装行状态列定宽、按钮按两步确认文案定宽；拆卸确认文案「再点确认拆（工序停摆）」→「再点确认拆卸」（后果在悬停）。
- 运输页：读数清单（分类容量 / 库存 / 场地堆 / 半成品 / 载具磨损）全取 36，读数列按最长文案定宽；情报页：改两栏，左栏题行与读数格 36、右栏整栏呈报流（消息行 24），二十条呈报与全部读数一屏放下不出滚动条。
- 与任务书不一致：①「五页各建一遍」实做十六个态（另含选中槽 / 操作条 / 筹建读条 / 扩建菜单 / 加层明细 / 开局聚落 / 锁页蒙版）；②单测给面板挂与游戏内同源的皮肤（不挂时标签走引擎兜底字体，量的尺子不对）；③既有单测两处断言随文案改（`先放人` → `先任命`）；④内核呈报文案（`sim_orgs.gd` 与网页模拟台的「放人」）未动——设计档术语，不在面板 UI 层。
- 没做的：建造页街景条块宽与下方留白、导览卡整段文字（O2）；组织页五列在默认窗高下放不下全部卡片，列区照旧纵向滚动（右缘有滚动条）；下拉弹出条的行高走全局皮肤（字号已是 `FONT_BODY`，面板不改）。

**主协调验收（O3）**：并 main 后复跑七个套件——`test_settlement_ui_tokens` 7 / 7（断言 208 次）、`test_settlement_panel_view` 15 / 15、`test_settlement_row_state` 6 / 6、`test_economy_feedback` 4 / 4、`test_economy_save` 2 / 2、`test_armor_production` 8 / 8、`test_battle_outcome_sink` 7 / 7，`SCRIPT ERROR` 均 0 行；棘轮与依赖审计 `[PASS]`；五视图改后图与左上角局部原尺寸亲看（正文可读、无裁字相叠；左上角小黑框是出图夹具里空的家庭事务面板，改前即有）。并入 main `ad0b4b31`。


## O2 建造页重做：「现在有什么 → 下一步建什么」

- 改动：`modules/economy/ui/` 建造页——街景条改定宽楼块（`settlement_city_strip.gd` + 画法几何 `settlement_city_block.gd` + 常驻扩建位 `settlement_city_anchor.gd` + 停摆行 `settlement_city_status.gd`）；左栏「现有建筑」表（`settlement_city_table.gd`，可点行 `settlement_city_row.gd`）；右栏「下一步能建」清单（`settlement_build_menu.gd` 重写，行模型 `settlement_next_rows.gd`）；总览视图模型 `settlement_city_overview.gd`；建筑详情加题下状态行；删扩建候选卡 `settlement_build_card.gd` 与「这一页怎么用」导览卡。
- 提交：`2a608530`（街景条）、`1f82d71d`（左栏）、`482da910`（右栏）、`7bd40900`（收尾）、`7b588d15`（表文案修正）。
- 实测（2026-11-28）：`test_settlement_ui_tokens` 11 / 11（234 断言）、`test_settlement_panel_view` 15 / 15、`test_settlement_row_state` 6 / 6、`test_economy_feedback` 4 / 4、`test_economy_save` 2 / 2、`test_armor_production` 8 / 8、`test_battle_outcome_sink` 7 / 7，全程无 `SCRIPT ERROR:`；行数棘轮与依赖审计 PASS。
- 新断言（`test_settlement_ui_tokens`）：⑨ 街景条每栋楼块宽 ≥ 110 且名行放得进块面、⑩ 总览态页面区底部留白 ≤ 8%——先红（`违例 20 块…宽 77` / `底部留白 325px，超过…8%（54px）`）后绿，变异红（`宽 90` / `名行要 111，块面内宽 110` / `缺名 12 块` / `底部留白 239px`）；⑪ 停摆楼详情题下写整句原因、⑫ 下一步清单办得动的给「建」、办不动的整行置灰并写明缺什么——变异红（`应有可见的题下状态行` / `整行不透明度 1.00（应 0.5）` ×10 / `办不动却给了「建」` ×10）。原始输出在 `F:\VSCode\stickworld\.temp\org-civic\temp\` 下的 `_o2_red_*.log` 与 `_o2_mut_*.log`。
- 点击链自检（`tests/dev/org_civic_shots.tscn` 建造页段，`Viewport.push_input`）：14 条全 `[OK]`，末行 `ORG-CIVIC-EXIT checks=14 fails=0`——点扩建位、点「建」进入筹建（新楼施工单 0 → 1 落右翼端）、点街上的楼开详情、点停摆楼详情题下写「缺原料——工序停摆」、ESC 三级逐退、收起回总览。
- 图：五视图 `F:\VSCode\stickworld\.temp\org-civic\temp\shots_org\01_org.png` ～ `05_overview.png`；改前 / 改后对照 `shots_org\o2_before_after_city.png`（整页）与 `o2_before_after_city_panel.png`（下半页）；原尺寸放大 `shots_org\o2_zoom_strip.png`（街景条）/ `o2_zoom_left_table.png`（左栏表）/ `o2_zoom_right_list.png`（右栏清单）；停摆楼详情与选定扩建位 `F:\VSCode\stickworld\.temp\org-civic\stick-world\temp\org-civic\08d_stalled_detail.png` / `08a_city_place_menu.png`。
- 取舍：①楼多放不下走横向滚动、两端扩建位常驻在滚动区两侧（不折行，保「城市一排」与常量高度；滚轮横滚、滚动位置记面板 meta、首开厅居中）；②「谁建的」经济状态没记录，不编，「为什么有」写归属（所驻组织的设施 / 村民居住 / 聚落公产 / 空置）；③加层并成一行（一型一行时样板里十二行「加层 缺 2木梁」把办得动的行埋掉），按钮落到街序上第一座办得动的（哪座写进悬停与提示）；④右栏排两栏（样板十八行不出滚动条），办不动的行收起按钮、状态格吃掉它的宽，带数量的缺项放得下；⑤左栏多一列「可扩建」作详情里加层 / 软装的入口提示；⑥行序固定不随状态重排（活刷新时行不跳位）；⑦歇线（主产物库存达标）是决策不算停摆，淡字不标红。
- 与任务书不一致：①节点改名——候选卡 `Card_<type>` → 清单行 `Next_<动作>_<类型>`（按钮 `Go`）、楼行 `Bld_<类型>_<座次>`、扩建位 `Anchor_左` / `Anchor_右`、提示行 `PageHint`，`org_civic_shots.gd` 已同步；②点击链加在 `org_civic_shots.gd`（五视图出图台只出图），并多出 ESC 三级逐退与「收起」两条；③合规单测另补 ⑪⑫ 两条行为红线与行高规则的两个前缀；④`settlement_build_card.gd` 在可动清单内，已删（料单 / 工序链 / 各工种工作量并入行的悬停）；⑤新楼候选在 `api.get_build_candidates()` 之外补了仓库（见下）。
- 没做的 / 遗留：①`api.get_build_candidates()` 不含预置类型，卫星区端只收仓库而候选表里没有它——面板自己从建筑表补了一行，API 候选表该补（`api.gd` 不在可动清单）；②「未解锁」行只写「未解锁：X」加悬停一句，没写「先做成什么」——解锁链在 world 模块，economy 的 UI 不反向依赖；③带窗出图（不可见桌面）下合成的 ESC 按下事件在 `_input` 之后、进 GUI 之前被收走（同场景 headless 下到得了 `_unhandled_input`，松开事件与别的键正常），没查明是谁收的——工装改为直接投给面板的 `_unhandled_input` 量逐级退，真机键盘 ESC 未验证；④`settlement_panel.gd` 注释里的「扩建菜单」措辞已过时（该文件不在可动清单）；⑤AGENTS.md 写的 Godot 文档路径 `F:\VSCode\godot-docs` 本机不存在，查 API 改用 `ClassDB` 探针。

**主协调验收（O2）**：并 main 后（分支 `c43b3936`）复跑七个套件——`test_settlement_ui_tokens` 11 / 11（断言 234 次）、`test_settlement_panel_view` 15 / 15、`test_settlement_row_state` 6 / 6、`test_economy_feedback` 4 / 4、`test_economy_save` 2 / 2、`test_armor_production` 8 / 8、`test_battle_outcome_sink` 7 / 7，`SCRIPT ERROR` 均 0 行；点击链 `ORG-CIVIC-EXIT checks=14 fails=0`；棘轮与依赖审计 `[PASS]`。改前改后对照、建造页整页、街景条 / 左栏 / 右栏三张局部放大、停摆楼详情五张图亲看原尺寸（楼名层数材质可读、停摆标红写原因、置灰行写明缺什么、底部留白没了）。并入 main `c43b3936`。

## O4 施工与筹建的时间预期

- 改动：新文件 `modules/economy/scripts/sim/sim_construction_eta.gd`——单步 `step`（真推进 `pay_now = true` 真扣料 / 估算 `false` 只查付不付得起，出力公式一份）、`estimate_hours`（环节深拷贝空推）、`phase_done / all_done / done_sum`、`ETA_BLOCKED / ETA_QUEUED`；`sim_construction.gd` 的 `advance_construction` 改调它并留 `estimate_hours` 转发；`api.gd` 新增 `build_eta(order_id)`；`settlement_state.gd` 新增 `work_mult()`（动员倍率单出处，`settlement_sim.advance` 与估算同读，`settlement_sim` 因此 409 → 407 行）。UI：队列条总进度旁「约 N 时 / 停：<环节><等料 | 缺工种>」+ 悬停整句（`settlement_queue_bar.gd`）；街带工地块的施工块标签与块底信息行带预计、悬停带原因（`settlement_city_block.gd` / `settlement_city_strip.gd`）；筹建读条悬停「还剩 N 时」（`settlement_slot_row.gd`）；视图模型 `settlement_city_model.order_eta_text / push_reason`、`settlement_model.task_remaining / hours_label`。
- 提交：`0b7752a1`（代码 + 内核文档 + 套件登记 + 棘轮基线）。
- 估算口径：步长 1 游戏小时（真推进 0.25 时一拍，同一函数同一公式，差别只在环节接续的量化粒度，显示一律取整到小时）；上限 720 时＝30 天（超了按 -1，防死循环）；材料只查真库存「现在付不付得起」、不预支（付不起 → 空推那一拍毫无推进 → -1）；`-2` = 排队单或查无此单（只估队首）；估算全程在环节副本上走——真库存 / 环节进度 / 付款标记都不动。筹建剩余 = `need − progress`（视图模型直算，没加接口）。
- 单测 `tests/unit/test_settlement_eta.gd`（登记 `tests/batch_runner.gd`，第八个套件）先红后绿：
  - 红（`estimate_hours` 先写成常数桩）：`=== 测试汇总: 1 / 6 通过（断言 20 次）===`，例 `assert_approx 失败: 12.0 vs 2.0 (ε=0.001) (单环节单工种：2 工作量 ÷ 1.3 出力 = 2 时)`、`assert_equal 失败: 12.0 vs -1.0 (缺工种＝现在推不动（-1）)`。
  - 绿（换上空推循环）：`=== 测试汇总: 6 / 6 通过（断言 23 次）===`。
  - 手算对账（夹具手搭属性已知的施工队，不从 sim 反推）：单环节 2 时（1 人 cft 10 → attr_mult 0.7 + 0.06×10 = 1.3）；同工种两环节 6 时（先各 0.65/拍，立架第 4 拍完 2.6 ≥ 2，之后铺椽独占 1.3/拍 → 5.2 ≥ 4）；依赖链 7 时（小工 2 人 str 5 → 2.0/拍，备料 3 在第 2 拍完 + 立架 6 走 5 拍）。
  - 变异（三条，逐条翻红后改回）：估算改回常数 `12.0` → 5 条红（`12.0 vs 2.0 / 6.0 / 7.0 / -1.0 / -2.0`）；去掉同工种平摊 `/ float(list.size())` → `assert_approx 失败: 4.0 vs 6.0 (同工种两环节…)`；`_is_front` 恒真 → `assert_equal 失败: 2.0 vs -2.0 (排队单只估队首（-2）)`。
- 八个套件（`SCRIPT ERROR` 均 0 行）：`test_settlement_ui_tokens` 11 / 11（244 断言）、`test_settlement_panel_view` 15 / 15（172）、`test_settlement_row_state` 6 / 6（80）、`test_economy_feedback` 4 / 4（12）、`test_economy_save` 2 / 2（4）、`test_armor_production` 8 / 8（75）、`test_battle_outcome_sink` 7 / 7（31）、`test_settlement_eta` 6 / 6（23）。原始输出在 `F:\VSCode\stickworld\.temp\org-civic\temp\` 的 `o4_final_test_*.log`。另跑既有 `test_settlement_sim` 16 / 16（施工全环节——`advance_construction` 抽成调 `Eta.step` 后的真推进回归，`o4_extra_settlement_sim.log`）。
- 点击链（`bash tools/dev/shot.sh res://tests/dev/org_civic_shots.tscn`）：14 条全 `[OK]`，末行 `ORG-CIVIC-EXIT checks=14 fails=0`；工装加一张 `03a2_founding_hover.png`（筹建读条的悬停「筹建还剩 2 时」，只出图不加断言，checks 不变）。
- 棘轮 `[PASS] 无未入册新超线文件，在册文件均未超基线`（`settlement_sim.gd` 基线 409 → 407）；依赖审计 `[PASS] 无新增环、越界未超基线`。
- 三张原尺寸裁切（源图 = 点击链工装产物）：队列条 `F:\VSCode\stickworld\.temp\org-civic\temp\o4_crop_queue_bar.png`；街带工地块 `F:\VSCode\stickworld\.temp\org-civic\temp\o4_crop_city_block.png`；筹建行 `F:\VSCode\stickworld\.temp\org-civic\temp\o4_crop_founding_row.png`。放大件同目录 `o4_zoom_queue_bar.png`（2×）/ `o4_zoom_city_block.png`（3×）/ `o4_zoom_founding_row.png`（3×）；源图 `F:\VSCode\stickworld\.temp\org-civic\stick-world\temp\org-civic\08c_city_placed.png`（队列条 + 工地块）与 `03a2_founding_hover.png`（筹建行）。
- 与任务书不一致：①估算上限取 30 天（任务书的「一年」是举例），挡住逐帧估算的开销——正常施工单以「时」计；②工地块的预计先拼「施工 N%·约 N 时」，116 px 的块放不下（`Draw.fits` 守着），实际落在块底信息行「木板房 … 约 8 时」（「新座」让位），整句在悬停；③筹建剩余除读条芯片的悬停外，也加进行本身的总悬停——只挂在芯片上时悬停空白处看不到、工装也点不准那枚芯片；④合规单测补一个「建造页·在办施工」态，断言 234 → 244（让队列条与工地块的新字进同一套叠字 / 出框检查）。
- 没做的：「停：<原因>」在队列条上只写第一条卡住的环节（逐环节态在悬停里）；估算不模拟仓储 / 物流补料——付不起料按「现在推不动」，补上料后自动转正；街带工地块的脸面不加「停」字标（块窄，原因在悬停与队列条）。

**主协调验收（O4）**：并 main 后（分支 `39a03e19`）复跑九个套件——`test_settlement_ui_tokens` 11 / 11（断言 244 次）、`test_settlement_panel_view` 15 / 15、`test_settlement_row_state` 6 / 6、`test_economy_feedback` 4 / 4、`test_economy_save` 2 / 2、`test_armor_production` 8 / 8、`test_battle_outcome_sink` 7 / 7、`test_settlement_eta` 6 / 6、`test_settlement_sim` 16 / 16，`SCRIPT ERROR` 均 0 行；点击链 `ORG-CIVIC-EXIT checks=14 fails=0`；棘轮与依赖审计 `[PASS]`。队列条、街带施工块、筹建行悬停三张放大图亲看（「约 8 时」「筹建还剩 2 时」可读）。并入 main `39a03e19`。约 19M token（中档）。

## O6a ESC 逐级退的真机验证

- 改动：新集成套件 `tests/integration/test_settlement_esc.gd` / `.tscn`（真 GameRoot + 真经济内核 + `Input.parse_input_event` 真视口输入管线，7 用例 53 断言）；`tests/run_all.sh` 登记（`INTEGRATION_SUITES` + 超时 150s）。修 `modules/debug_gui/scripts/dev_scene_escape.gd`：让位判据原按基类文件名 `resource_path.ends_with("stick_window.gd")` 认窗口，漏掉所有 `StickWindow` 子类——O2 工装「ESC 在进 GUI 前被吞」的真凶；改为按类型认（`is StickWindow` 且 `is_visible_in_tree`）。`tests/dev/org_civic_shots.gd` 的 `_press_esc` 随之改走真输入管线（原直投面板 `_unhandled_input`）。文档：`docs/技术/UI/布局规则与AI自检.md` §8.3 补真机 ESC 派发链、`docs/技术/教程/测试矩阵.md`「模态栈/ESC」行收录本套件。
- 提交：`32132d1a`（fix，开发场景 ESC 让位 + 工装改走真 ESC）、`4cc498d0`（test，套件 + 登记 + 文档同步）、`76ba4edf`（docs，接管 ESC 优先级注释）、本条回执（docs）。
- **ESC 在真游戏里经过哪几个节点、谁消费**（临时 `push_warning` 追踪原文，查完已删；EXPLORE、聚落面板可见、建造页三级同开，一发 ESC）：

  ```
  [ESC-TRACE] UserControlInterface._input mode=1 handled=false
  [ESC-TRACE] DevSceneEscape._input scene=res://tests/integration/test_settlement_esc.tscn handled=false
  [ESC-TRACE] StickWindow._unhandled_input node=DebugToolsPanel visible=false handled=false
  [ESC-TRACE] StickWindow._unhandled_input node=NpcDialoguePanel visible=false handled=false
  [ESC-TRACE] StickWindow._unhandled_input node=PublicLayerPanel visible=false handled=false
  [ESC-TRACE] SettlementPanel._unhandled_input visible=true handler_valid=true handled=false
  [ESC-TRACE] SettlementPanel escape_handler -> true
  ```

  第四发（页面已无级可退）把事件让给基类：

  ```
  [ESC-TRACE] SettlementPanel._unhandled_input visible=true handler_valid=true handled=false
  [ESC-TRACE] SettlementPanel escape_handler -> false
  [ESC-TRACE] StickWindow._unhandled_input node=SettlementPanel visible=true handled=false
  ```

  链路＝`_input`（`UserControlInterface` → autoload `DevSceneEscape`；GUI / `_shortcut_input` / `_unhandled_key_input` 无 ESC 消费者）→ `_unhandled_input` 按树序反序：其它 `StickWindow`（DebugToolsPanel / NpcDialoguePanel / PublicLayerPanel，都隐藏即回）→ 聚落面板 → 面板没消费才轮到 GameRoot 的 `ShortcutGate`。四发 ESC 里 `ShortcutGate._unhandled_input` 的追踪一次都没出现 = 面板先消费、ShortcutGate 根本没收到；第四发由 `StickWindow` 基类 `close()` + `set_input_as_handled()`，所以暂停菜单没被开。
- **接管模式的优先级（正当）**：`[ESC-TRACE] UserControlInterface._input mode=4 handled=false`（4 = USER_CONTROL）一发即消费，后面的 `DevSceneEscape` 与面板都不出现；再按才是 `mode=1`（EXPLORE）放行到面板。`_input` 早于 `_unhandled_input`，所以「接管中按 ESC 先退接管、再按才轮到面板」是设计使然——套件用例与 `user_control_interface.gd` 注释都按这个口径写。
- **O2 工装里收走 ESC 的节点**（带窗探针原文，`bash tools/dev/shot.sh res://temp/o6a_probe/probe_esc_game.tscn`，修前）：

  ```
  PROBE current_scene=res://tests/dev/shot_runner.tscn
  PROBE panel script=res://modules/economy/ui/settlement_panel.gd visible=true ends_with_stick_window=false
  -- parse_input_event ESC (panel visible=true)
  WARNING: [ESC-TRACE] DevSceneEscape._input scene=res://tests/dev/shot_runner.tscn handled=false
  WARNING: [ESC-TRACE] DevSceneEscape hit=true local_ui=false
     handled=true handler_hits=0
     after frame: handled=true handler_hits=0 panel_visible=true
  ```

  `shot.sh` 的 Godot 侧入口是 `tests/dev/shot_runner.tscn`（current_scene 命中 `res://tests/dev/` 前缀）；DevSceneEscape 的让位判据按基类文件名认窗口，聚落面板是子类认不出 → 它在 `_input` 层 `set_input_as_handled()` 并弹「回主菜单」确认框，面板与 GUI 都收不到。**不是「进 GUI 之前被引擎吞」，是一个 autoload 在 `_input` 层抢的。** 修后同一探针：`PROBE escape_handler hit` / `handled=true handler_hits=1`。
- 套件红绿（原始输出，`F:\VSCode\stickworld\.temp\org-civic\temp\o6a\`）：
  - 首跑（原始代码，只加追踪）：`=== 测试汇总: 7 / 7 通过（断言 53 次）===`——真机 ESC 链路没被误收，任务书的未知数答案是「本来就好」；四级逐退与接管优先级全绿。
  - 先红（变异 A＝把任务书假设的 bug 加回去：`escape_handler` 恒 `false`，ESC 绕过逐级退直关面板）：`=== 测试汇总: 2 / 7 通过（断言 53 次）===`；`[FAIL] ESC 第一级` 下 `assert_true 失败: 第一级 ESC 不关面板` / `assert_equal 失败: 右 vs  (扩建位已收起)`，`[FAIL] ESC 第四级` 下 `assert_false 失败: 暂停菜单没被开（ESC 到面板为止，没落到 ShortcutGate）`。改回 → `7 / 7 通过`。
  - 变异 B（只摘「收加层明细」一级，其余不动）：`=== 测试汇总: 3 / 7 通过（断言 53 次）===`；`[FAIL] ESC 第二级` 下 `assert_not_null 失败: 实际为空 (建筑详情还在)` / `assert_equal 失败:  vs town_hall (选中仍是市政厅)`，`[FAIL] ESC 第三级` 下 `assert_true 失败: 第三级 ESC 不关面板`。改回 → `7 / 7 通过`。
  - 日志：`run_trace1.log`（首跑 + 追踪）、`run_mutationA.log`、`run_mutationB.log`、`run_green_clean.log` / `run_green_final.log`。
- `bash tools/dev/shot.sh res://tests/dev/org_civic_shots.tscn`（工装改真 ESC 后）：`ORG-CIVIC-EXIT checks=14 fails=0`，ESC 三条（收扩建位 / 收建筑详情 / 收加层明细）全 `[OK]`；日志 `temp\o6a\org_shot_after.log`。
- `bash tests/run_all.sh -Filter integration`：`=== 汇总: 55 通过 / 1 失败 / 6 悬置跳过（并行 3）===`，`SCRIPT ERROR` 0 行；`[PASS] tests/integration/test_settlement_esc.tscn [44.8s]`（退出期 exit 139，汇总全绿按通过）。唯一失败 `test_anim_finished`（`攻击动画: attack 播完发射 animation_finished`）与本批无关：单独重跑两次都 `2 / 2 通过（断言 9 次）`，是并行争用下的动画时序 flake。日志 `run_all_integration.log`、`anim_finished_rerun1.log` / `anim_finished_rerun2.log`。
- 棘轮 `[PASS] 无未入册新超线文件，在册文件均未超基线`；依赖审计 `[PASS] 无新增环、越界未超基线`。
- 与任务书不一致：①真机 ESC 没被更早的节点误收——集成套件首跑即绿；「先红」用变异 A 复现任务书假设的 bug（ESC 绕过逐级退直关面板）拿到红，另用变异 B（单摘一级）验单级灵敏度。②任务书与 O2 注释里「带窗下 ESC 在 `_input` 之后、进 GUI 之前被收走」的表述不成立：真凶是 autoload `DevSceneEscape` 在 `_input` 层抢（判据漏子类），已修。③接管 ESC 优先不是「误收」而是正当优先级。
- 没做的：①移动端返回键语义未涉（只桌面键盘）；②`DevSceneEscape` 的修只在 debug 构建生效（发布构建它本来就零行为）；③「面板隐藏时 ESC 落到暂停菜单」由既有 `test_esc_key_input` 守着，本套件不重复断言（同一进程里关面板后 ESC 会开暂停菜单，再断言会让两套件语义纠缠）；④临时探针留在 gitignored 的 `stick-world/temp/o6a_probe/`，不进提交。

## O6a 主协调验收（并入 main `67251d6e`）

- 读改动：`dev_scene_escape.gd` 的让位判据改按类型认，只在 debug 构建 + `res://tests/dev/` 前缀的场景生效，发布构建零行为；套件逐级断言了「面板不关 / 旁的界面不动 / 第四发不开暂停菜单」。
- 工位重跑（合并 main 后的 `67251d6e`，`.temp/org-civic`）：集成 `test_settlement_esc` 7/7（53）、`test_esc_key_input` 1/1（13）、`test_weapon_items_equip` 3/3（15）；
  `org_civic_shots` → `ORG-CIVIC-EXIT checks=14 fails=0`（ESC 三条全 `[OK]`）；EU-8a 的 `equip_items_shot` → `EQUIP-SHOT-EXIT checks=25 fails=0`（同一出图宿主路径没被带坏）；
  棘轮 `[PASS]`；依赖审计 `[PASS]`；全程 `SCRIPT ERROR` 0 行。
- 变异日志核对：`temp\o6a\run_trace1.log` 7/7、`run_mutationA.log` 2/7（5 条 FAIL）、`run_mutationB.log` 3/7（4 条 FAIL）、`run_green_final.log` 7/7。
- 任务书订正：「带窗下 ESC 在 `_input` 之后、进 GUI 之前被收走」不成立，真凶是 `DevSceneEscape`——O6a 一节的立题段落与落地事实已按结论改写。
- 出图宿主的老毛病（与本批无关，主协调另修）：`shot_host.ps1` 在 Godot 退出期段错误时拿到的退出码是 `3221225477`，`[int]` 强转抛错，
  `shot.sh` 一律报 1——场景自检行（`ORG-CIVIC-EXIT` 等）才是准的。

## O5 回执（2026-11-29）

- 提交 `feat(economy): 剖视图设备态、未建层虚影、点设备直达工序`（本批，分支 `agent/org-civic`）。
- 改动：`settlement_cutaway.gd`（设备块按工序态上色 + 未建层虚影绘制/命中 + 点设备/虚影定位）、新增 `settlement_cutaway_ghosts.gd`（态色 / 虚影行模型 / 行几何）、新增 `settlement_focus.gd`（选中 + 滚动 + 短促高亮）、`settlement_panel.focus_step`、`settlement_slot_row.focus_flash`、`settlement_building_detail` 加层题行命名、`tests/dev/org_civic_shots.gd` 点击链、`tests/unit/test_settlement_cutaway.gd`（登记 `batch_runner`）、`聚落经济内核.md` 建筑详情段与模块 README。
- 门禁：`ORG-CIVIC-EXIT checks=18 fails=0`；unit 批量 `=== 批量汇总: 141 / 141 通过（243.0s）===`（含新套件 `[OK  ] test_settlement_cutaway 用例 6 / 断言 34`）；`SCRIPT ERROR` 0 行；棘轮 `[PASS] 无未入册新超线文件，在册文件均未超基线`；依赖审计 `[PASS]`。
- 先红后绿：桩实现 `=== 测试汇总: 0 / 6 通过（断言 28 次）===`（6 条 FAIL）；实装 `=== 测试汇总: 6 / 6 通过（断言 34 次）===`。
- 变异：去停摆红边 → `5 / 6 通过（断言 34 次）`（`(1,1,1,0) vs (0.9,0.34,0.3,1)` 两条 FAIL）；去未建层虚影 → `4 / 6 通过（断言 30 次）`（虚影层数 / 行数 / 层名 FAIL）；改回均绿。
- 出图（原尺寸）：停摆楼剖视局部 `F:\VSCode\stickworld\.temp\org-civic\stick-world\temp\org-civic\o5_08d_cutaway_crop.png`；1/3 层详情整页 `F:\VSCode\stickworld\.temp\org-civic\stick-world\temp\org-civic\11b_floor_in_progress.png`；点设备后右栏定位 `F:\VSCode\stickworld\.temp\org-civic\stick-world\temp\org-civic\08e_stall_device_focus.png`；另出点虚影定位 `11c_ghost_floor_focus.png`。
- 与任务书不一致：①任务书预期 checks 14→16；实为 18（两条点击链各多一条「量得到命中块」守卫，缺块即红而非静默跳过）。②`focus_floor` 未在面板加壳：面板加 `focus_step` 后 397 行，再加第二壳会顶到 402，虚影点击直接调 `settlement_focus.focus_floor(panel)`。③既有 `focus_building` 实际只选中 + 切页、没有滚动与高亮，本批的滚动 + 高亮是照着它的「选中」思路新做的。
- 没做的：设备悬停文案只拼进 `_get_tooltip`（未单独出悬停图）；虚影层不放设备 / 人点占位（布局只排已建层）。

## O5 主协调验收（并入 main `a8c32c3f`；聚合规则 `94d48c3f`）

- 亲看图（`F:\VSCode\stickworld\.temp\创始人验收-2026-11-28\O5\`）：停摆楼剖视——熔炉 / 铁砧 / 水槽 / 磨石红框压暗、风箱保持原色，2 / 3 层是虚线空层写「N 层 · 未建」，
  图例「红框＝设备停摆 · 虚线层＝未建」；点设备那一帧——右栏滚到「锻打」行、整行琥珀高亮、选中展开操作条。
- 工位重跑（合并 main 后，`.temp/org-civic`）：`test_settlement_cutaway` 6/6（34）、`test_settlement_ui_tokens` 11/11（244）、`test_settlement_eta` 6/6、
  `test_settlement_sim` 16/16；集成 `test_settlement_esc` 7/7、`test_city_live` 5/5；`ORG-CIVIC-EXIT checks=18 fails=0`；棘轮 `[PASS]`；依赖审计 `[PASS]`；
  `SCRIPT ERROR` 0 行。
- 主协调补刀：设备态原只看该设备的第一道工序，EU-8b 给铁砧 / 组装架各加了几道工序后会在共用设备上说错——改成按「设备有没有在动」聚合（`94d48c3f`）：
  新用例先红（锻打撤人、制矛在转时铁砧被标成「槽位空置」）后绿，`test_settlement_cutaway` 7/7（39），点击链 18/0。
- 任务书订正：既有 `focus_building` 只做选中 + 切页，没有滚动与高亮（原任务书说照它的做法）；`checks` 14 → 18（两条点击链各带一条命中块守卫）。

## O6b 回执（2026-11-29）

- 提交：`461b0e8b` feat(economy)（操作反馈 / 拒因直达 / 候选表）；`40e29218` fix(formation)（班组卡皮肤 + 验收台就绪等待）；本回执 docs(交接)。
- 改动：`settlement_city_row`（不整行压暗 + 行闪光）、`settlement_focus`（flash_slot/next/soft、goto_org_slot）、`settlement_view_org` / `settlement_org_head`（任命 / 撤下 / 解散结果提示）、`settlement_building_detail`（SoftRow 闪光 + 装拆提示）、`settlement_build_menu`（拒因分诊 + 开工闪光）、`settlement_next_rows`（unlock_target，撤 EXTRA_TYPES）、`api.get_build_candidates`（仓库在列、市政厅不在）、`settlement_panel` 过时注释；`squad_card` 继承 SketchPanel + `combat_test_setup` 等 `_initial_map_loaded`（修 verify 台「SquadCard 未装配」）。
- 门禁：`ORG-CIVIC-EXIT checks=24 fails=0`；unit 批量 `=== 批量汇总: 141 / 141 通过（160.6s）===`（`test_settlement_ui_tokens` 11/11、断言 246）；`test_squad_card` 13/13（52）；`SCRIPT ERROR` 0 行；棘轮 / audit `[PASS]`。
- 先红后绿：旧代码 `=== 测试汇总: 10 / 11 通过（断言 246 次）===`，`置灰行的原因文字不透明度 = 1` FAIL（缺料 0.50 / 未解锁 0.28）；修后 `11 / 11`。
- 变异：注释掉缺料行的 `set_tab("haul")` → `ORG-CIVIC-EXIT checks=24 fails=1`（`点缺料行…当前页「build」`）；改回 24/0。
- 出图（原尺寸）：任命行闪光 `F:\VSCode\stickworld\.temp\org-civic\stick-world\temp\org-civic\02b1_appoint_flash_row.png`；置灰右栏 `F:\VSCode\stickworld\.temp\org-civic\stick-world\temp\org-civic\07b_next_rows_lack.png`；跳运输页 `F:\VSCode\stickworld\.temp\org-civic\stick-world\temp\org-civic\07c_lack_jump_haul.png`；另出未解锁入口 `07d_unlock_jump_org.png`；班组卡前后 `F:\VSCode\stickworld\.temp\org-civic\stick-world\temp\shots_squadcard\before\` / `after\`（四态全过）。
- 与任务书不一致：①未解锁行按父组织 host 槽实现（`tech_medicine` 展示名「医药」而槽名「制药」，展示名不能直接当槽名；槽不存在退已建成组织卡）；②任务书指「UI.md 聚落面板一段」该文无此段，面板描述实际在 `聚落经济内核.md` §6.1，已同步那里；③`settlement_org_head` 无任命/撤下动作（只有解散），其反馈＝解散结果 + 闪被腾空的入驻槽；④预置类型只放开仓库，市政厅不开放再建（否则刷第二座中枢）。
- 没做的：未跑全量 integration 批（只跑 `test_squad_card` 与本线相关）；软装「撤单」成功未加提示（任务只点装/拆）；未解锁行在上级组织尚未建出时只留提示、不硬跳。


## O6b 主协调验收（并入 main `fb6fcaef`）

- 亲看图（`F:\VSCode\stickworld\.temp\创始人验收-2026-11-28\O6b\`）：右栏「下一步能建」——红字「缺 6 木梁 4 木瓦 1门扇 等5样」全亮、未解锁行淡字、栏头计数与底部图例；
  任命后「生产」槽整行琥珀闪光；班组卡是深底手绘面板，字号与内衬没变。
- 工位重跑（合并 main 后，`.temp/org-civic`）：unit 批 `[PASS] unit 批量（141 套）`、`SCRIPT ERROR` 0；integration 批 `57 通过 / 0 失败 / 6 悬置跳过`
  （`test_squad_card` PASS——本批改了共享测试辅助的开机就绪判据，全批重跑确认没带坏别的套件）；`ORG-CIVIC-EXIT checks=24 fails=0`；棘轮 `[PASS]`；依赖审计 `[PASS]`。
- 任务书订正：任命 / 撤下的写入点在 `settlement_view_org.gd`；`UI.md` 没有聚落面板段；`get_build_candidates()` 只放开仓库；点击链 18 → 24。

## O8 回执（2026-11-29）

- 提交：`a7955e48` feat(economy)（空态文案 + 五态出图工装 + 单测 + 文档）；本回执 docs(交接)。工位 `.temp/org-civic`（分支 `agent/org-civic`）。
- 改动：新建 `modules/economy/ui/settlement_empty_notes.gd`（文案表 + 去处 + 点注脚跳转）；接入运输页「产地场地堆 / 厂内半成品 / 运输队」、生产页「采集三线 / 厂房线卡」、情报页「人口与各线」；灰钮悬停补因（组织页点名任命下拉、运输队 载具 / 装卸规则 / 运输计划 三枚）；建筑详情无软装项的一型（市政厅 / 仓库 / 兵营）改说「这一型不设软装设备」、产线段的「软装照上面配」按有无软装项收放。
- 走查表（页 / 块 / 空因 → 改后文案；五态：start / dept / demo t=0 / live +24 时 / bare）：运输·产地场地堆（共 0 →「场地堆还空着——去「建造」页再建一座伐木小屋 / 矿洞 / 耕地」，无采集队改「还没有林间产地…点「建」」，建造页没开改「先去组织页「生产」槽筹建」）；
  运输·厂内半成品（只有栏头 →「工序在转才有——去「生产」页把产线开起来（缺什么行里写着）」）；运输·运输队（未成编制 →「运输队还没成编制——去组织页「运输」槽点「筹建 运输队」（3 时）」）；
  生产·采集三线（三线全无人 →「三条采集线都还没有在编——去组织页「生产 → 采集」点空槽派人」）；生产·厂房线卡（无厂卡 →「还没有厂房——先筹建工程队才建得起来：组织页「生产 → 建造」槽点「筹建 工程队」」，建造页开了改「去「建造」页建一座锯木坊，再回组织页「制造」槽筹建同名组织」）；
  情报·人口与各线（十六线全「-」→「各线都还没有组织——去组织页从「生产」槽起筹建；- ＝该线还没人」）。其余记录：建造页施工队列条已有「无在办施工…」注脚、停摆行无则整行不出、左右栏不会空（候选表恒非空）；库存 / 容量 / 在编的 0 是读数本身，不加注脚；呈报流开局必有一条（reset / load_demo 各写一条）。
- 点击链：+7 条 → `ORG-CIVIC-EXIT checks=31 fails=0`（空态注脚可见且写了「建造」/ 注脚 408 ≤ 卡内 424 / 半成品注脚 / 三枚灰钮悬停含「缺 / 等」/ 点注脚切到建造页 / 加层灰钮悬停「本形制上限 1 层」/ 跑到 12 时后注脚自动收起）。
- 门禁：unit 批 `[PASS] unit 批量（141 套） [116.0s]`、`=== 汇总: 1 通过 / 0 失败（并行 3）===`；`test_settlement_ui_tokens` 12/12（断言 275，新增「开局·运输页 / 情报页空态注脚」场景 + 右栏字宽守卫）；`SCRIPT ERROR` 0 行；棘轮 `[PASS] 无未入册新超线文件，在册文件均未超基线`；audit `[PASS] 无新增环、越界未超基线`。
- 变异：注脚文案置空 + 产地堆去处清空 → `ORG-CIVIC-EXIT checks=31 fails=3`（注脚文案两处 +「点注脚切建造页」）；注脚改长 → `测试汇总: 11 / 12 通过`、`夹具：空态注脚要一句话放进右栏（buffers 实测 648 px > 卡内 408 px）`；各还原后 31/0、12/12。
- 图（完整路径）：`F:\VSCode\stickworld\.temp\org-civic\temp\o8_compare\o8_before_5pages.png` / `o8_after_5pages.png`（开局样板五页前后两张）；`o8_zoom_1_haul_right.png`（运输页右栏三块空板 1:1 前后并排）、`o8_zoom_2_dept_prod.png`（只建生产局·生产页 1:1 前后）；五态原图 `…\temp\o8_before\<态>\` / `…\temp\o8_after\<态>\`；工装出图 `…\stick-world\temp\org-civic\03a_haul_empty_notes.png`、`07e_hall_detail.png`。
- 与任务书不一致：①「三种状态」与夹具描述互斥（`load_demo` 既称「刚开局」又与「全建齐（现有夹具）」同义）——按代码事实拆五态：start / dept / demo（现有夹具 t=0）/ live（样板 +24 时）/ bare（只派运输情报岗）；②「块高不因此变化」不能字面成立（440 宽右栏的标题行放不下这句，注脚只能占块内一行）；有内容即收起，有内容的块与改前逐像素一致；③「装具」不在聚落面板（属班组 / 装备面板），本面板灰钮是点名任命下拉与运输三钮；④点击链工装不认 `--out`，产物固定写 `stick-world/temp/org-civic/`。
- 没做的：integration / smoke 批未跑（本批只碰 economy UI 与 tests/dev 工装）；「装具」面板未动；未造「全建齐且全装完」夹具（右栏候选表恒非空，不存在空块）。

## O8 主协调验收（并入 main `374dee04`）

- 亲看图（`F:/VSCode/stickworld/.temp/创始人验收-2026-11-28/O8/`）：运输页右栏两块空板各多一行淡字说明去哪开，读数与「回运中」芯片原样；
  只建生产局的生产页两块各多一行；有内容的块与改前一致。
- 工位重跑（合并 main 后，`.temp/org-civic`）：unit 批 `[PASS] unit 批量（141 套）`、`SCRIPT ERROR` 0；`ORG-CIVIC-EXIT checks=31 fails=0`；
  棘轮 `[PASS]`；依赖审计 `[PASS]`。本批只动 `modules/economy/ui` 与 `tests/dev` 工装，集成批留给 main 的全量回归。
- 任务书订正：走查状态按代码事实拆成五态（原任务书把 `load_demo()` 同时称作「刚开局」和「全建齐」）；注脚是「空时多一行、有内容即收」而不是「块高不变」；
  「装具」不在聚落面板。
- 中档长任务再记一笔：约 98 分钟、52M token——「五态走查 + 逐块改」这类活该拆成「只走查出表」与「照表改」两段。

## UT-0 回执（2026-11-29）

- 提交：`5751e2d2` fix(ui)（6 个生产文件 + `tests/unit/test_ui_text_leaks.gd` 与 `.gd.uid`）；本回执 docs(交接)。工位 `.temp/org-civic`（分支 `agent/org-civic`，未并 main / 未 push）。
- 改动：样板钮门控 `OS.is_debug_build() and OS.get_environment("STICK_SETTLEMENT_DEMO") not in ["", "0"]`、悬停去「（开发工装）」；组建态只留「征募中」+ 置灰空进度条；删对话页脚实现说明；指挥链兵牌/悬停改「指挥官 ▲」「候补 ▲▲▲」；自主档下拉只出中文；战斗面板小队段走 `get_squad_name`（空名回落「小队」）。
- 新套件先红：`=== 测试汇总: 0 / 6 通过（断言 18 次）===`，六条全 FAIL（`STICK_SETTLEMENT_DEMO 未设时不得出 Op_demo` / `招兵进度 待兵营接线` / `对话只读` / `指挥官 ▲#130593851586` / `高自主（HIGH）|中自主（MEDIUM）|低自主（LOW）` / `org_1 (5人, 排长:无)`）。
- 改后绿：`=== 测试汇总: 6 / 6 通过（断言 18 次）===`。
- 变异红：把「征募中」改回「招兵进度 待兵营接线」→ `5 / 6 通过`、FAIL「组建态不得出待兵营接线」；改回 → `6 / 6` 绿。
- 相关既有套件 31 个全断言通过、`SCRIPT ERROR: 0`；其中 `test_org_prereqs` 4/4 通过但进程退出码 139（Godot 退出期段错误，与 `shot.sh` 头注同现象，非断言失败），其余 exit=0。
- 图（原尺寸 1920×1080）：聚落题头 `F:\VSCode\stickworld\.temp\org-civic\stick-world\temp\shots_ut0\settle\01_org.png`；班组卡组建态 `F:\VSCode\stickworld\.temp\org-civic\stick-world\temp\shots_squadcard\squad_card_forming.png`；对话面板 `F:\VSCode\stickworld\.temp\org-civic\stick-world\temp\npc_dialogue\01_smith_default.png`；组织管理弹窗（自主档） `F:\VSCode\stickworld\.temp\org-civic\stick-world\temp\shots_ut0\orgpanel\orgpanel_02_leaderless_detail.png`；战斗面板小队段 `F:\VSCode\stickworld\.temp\org-civic\stick-world\temp\shots_squadcard\squad_card_full.png`（底部选中栏放大核对「先锋班 (5人, 排长:战士)」）。
- 与任务书不一致：无——五处文案前提均与代码相符；聚落面板断言只走题头 `Header.build`（整面板需完整经济 API，非本用例范围），构造的是真题头 + 真 `SettlementState`。
- 没做的：组织面板树行 / 详情 / 补位候选 / 插入统辖下拉仍出 `▲#<id>`（审计 C1 ×6，任务清单只点了指挥链板与自主档）；战斗面板小队段括号内的人数与排长按任务书未动。

## UT-0c 回执（2026-11-29）

- 提交：`cebc5e14` fix(ui)（5 个组织 UI 生产文件 + 4 个既有集成套件断言 + `tests/unit/test_ui_text_leaks.gd` + `docs/技术/UI/组织界面与AI状态接线.md`）；本回执 docs(交接)。工位 `.temp/org-civic`（分支 `agent/org-civic`，未并 main / 未 push）。
- 改动（`▲#<单位内部 id>` → `▲`，单位无取名接口）：组织树行（`org_panel_vitals.compose_node_text`）、树悬停指挥官与补位候选序（`compose_node_tooltip`）、详情「指挥官：」（`org_panel_detail._render_org_detail`）、详情补位候选序（`_render_org_vitals`，`1. ▲`）、插入统辖指挥官下拉（`_render_insert_flow`，`1. ▲`，取值仍走 item metadata）；同面板的成员行 `成员 #<id>` → `▲成员` / `成员`、任命通知 `已任命 ▲ 为指挥官`。越出审计六处、同口径清掉组织模块其余内部 id：`org_report_narrator` 补位 toast（`排长 ▲ 自动接任`）与 `strategic_overview_panel` 的托盘芯片 / 拖动提示 / 调动通知 / 任命时间线 / 阵亡接任文案 / 行悬停（均为 `▲`）。
- 新断言先红（实现改动暂存后跑）：`=== 测试汇总: 6 / 7 通过（断言 28 次）===`，组织面板用例 6 条 `assert_false 失败`（可见文字含 `▲#` / 含 `130593851586`，悬停含 `▲#` / 含 id，下拉含 `▲#` / 含 id）。
- 改后绿：`=== 测试汇总: 7 / 7 通过（断言 28 次）===`。
- 变异红：把树行 `text += " ▲"` 改回 `text += " ▲#%s" % cmd` → `=== 测试汇总: 6 / 7 通过（断言 28 次）===`，FAIL「组织面板可见文字不得出「▲#」」；改回 → `7 / 7` 绿。
- 相关套件（全部 `SCRIPT ERROR: 0`）：`test_org_panel` 12/12（42 断言）、`test_org_panel_badges` 13/13（66）、`test_org_report_narrator` 6/6（18）、`test_org_e2e` 8/8（82，退出码 139）、`test_org_command_chain` 8/8（53，退出码 139）——两个 139 均为 Godot 退出期段错误，末尾汇总行为准。
- 行数棘轮：`python tools/file_size_ratchet.py` `[PASS]`（无未入册超线，在册未超基线）。
- 图（原尺寸 1920×1080，`bash tools/dev/shot.sh res://tests/dev/ui_orgpanel_shots.tscn`，`user://shots` 产物拷入工位）：树行 `F:\VSCode\stickworld\.temp\org-civic\stick-world\temp\shots_ut0c\orgpanel\orgpanel_01_tree.png`；空缺详情 + 补位候选 `F:\VSCode\stickworld\.temp\org-civic\stick-world\temp\shots_ut0c\orgpanel\orgpanel_02_leaderless_detail.png`；补位 toast `F:\VSCode\stickworld\.temp\org-civic\stick-world\temp\shots_ut0c\orgpanel\orgpanel_03_toasts.png`。核对：树行只剩 `▲`、候选只剩 `1. ▲`、toast 为 `排长 ▲ 自动接任`，全屏无 `▲#` 与单位数字 id。
- 与任务书不一致：①任务书只点名组织管理弹窗六处，实际同口径扩到组织模块内其余 `▲#`（toast 与战略总览）；②插入统辖下拉项显示 `序号. ▲`（若只显示裸 `▲` 各项无法区分，序号不是内部 id）；③成员行原 `成员 #<id>` 不在审计 C1 计数内，但同为弹窗内单位内部 id，一并清掉；④`ui_orgpanel_shots.tscn` 不解析 `--out`，图先落 `user://shots` 再拷贝到工位 `shots_ut0c/`。
- 没做的：组织行悬停里的 `组织 <org_id>`（`strategic_overview_panel._make_timeline_row`）是组织 id 而非单位 id，不在本任务口径内，保留。

## UT-2a 回执（2026-11-29）

- 提交：`3129b369` fix(ui)（`modules/economy/api.gd`、`modules/economy/ui/settlement_header.gd`、`modules/economy/README.md`、`config/dialogues/beginner_tips.json`、`tests/unit/test_ui_text_leaks.gd`、`tests/integration/test_npc_dialogue.gd`、`tools/dev/text_ratchet_baseline.json`）；本回执与 A 组审计标注 docs(交接)。工位 `.temp/org-civic`（分支 `agent/org-civic`，未并 main / 未 push）。
- 三处改动：①`api.gd` 删 `setup()` 里 `call_deferred("_post_intro_hint")` 的显示非 headless 门控两行与 `_post_intro_hint()`（原发「聚落 — 按 B 打开聚落管理（组织 / 建筑 / 仓库 / 总览）」）；②`settlement_header.gd` 删 `hint` label 及其悬停、`bind` 里的 `next_hint` 更新、`static func next_hint` 六句；文件头注「下一步提示」与行高注、`modules/economy/README.md` 的 `settlement_header.gd` 说明同步；③底部提示条文案在 `config/dialogues/beginner_tips.json` 的 `tips[id=street_first_enter].text`，只删「；按 {key:world/panel_settlement} 打开聚落管理」，留「这是你的聚落主街。走到有名字的人旁边按 {key:user_control/interact} 交谈。」。
- 断言（`tests/unit/test_ui_text_leaks.gd`，题头树 label 前缀 / economy 初始化前后 `ui_notification` 捕获 / 主街提示渲染后文本三处）：先红 `=== 测试汇总: 7 / 10 通过（断言 33 次）===`，FAIL「聚落题头不得再出「下一步」提示」（实测 `下一步：组织页点「生产」空槽任命，再筹建生产局（采集/建造/制造三线）`）、「economy 初始化不得再发「打开聚落管理」toast」（实测 `按 B 打开聚落管理（组织 / 建筑 / 仓库 / 总览）`）、「主街提示不得再教「按 B 打开聚落管理」」（实测 `这是你的聚落主街。走到有名字的人旁边按 F 交谈；按 B 打开聚落管理。`）；改后绿 `10 / 10 通过（断言 33 次）`；变异（题头回插 `下一步：变异回插` label）红 `9 / 10`、FAIL 题头一条（实测 `下一步：变异回插`）；改回绿 `10 / 10`。四跑 `SCRIPT ERROR: 0`。
- 既有套件（`SCRIPT ERROR: 0`）：`test_economy_roundtrip` 3/3（16 断言）、`test_economy_work_presence` 4/4（19）、`test_settlement_esc` 7/7（53）、`test_npc_dialogue` 6/6（60）、`test_dialogue_catalog` 7/7（103）；前三个里 roundtrip / esc 与 npc_dialogue 退出码 139 为 Godot 退出期段错误，末尾汇总行为准。
- 文字量棘轮：改前 `settle` 七态同基线（`settle_org_start` 10 块 / 124 字，余六态 160/811、36/293、131/587、148/619、10/95、16/168），`[PASS] 7 态均未超基线`；改后 `settle_org_start` 9 块 / 89 字（↓35 字），其余六态不变，`[PASS]` +「可收缩至 9 / 89」；`--update` 回填 → `[PASS] 基线已更新（18 态）`；全量 `[PASS] 18 态均未超基线`。HUD 态棘轮量不到，toast 与提示条靠上面三条断言钉住。
- 行数棘轮：`python tools/file_size_ratchet.py` `[PASS] 无未入册新超线文件，在册文件均未超基线`。
- 图（原尺寸 1920×1080，`bash tools/dev/shot.sh res://tests/dev/settlement_view_shots.tscn -- --state=start --out=...`）：`F:\VSCode\stickworld\.temp\org-civic\stick-world\temp\shots_ut2a\01_org.png`。核对：题头行只剩「聚落 / 时 0.0 / 人口 10 / 床位 0 / 待业 8 / 动员」，事实与操作位之间原「下一步：组织页点「生产」空槽任命，再筹建生产局（采集/建造/制造三线）」已无；其余行原样。
- 与任务书不一致：①`EconomyAPI` 按绝对路径取 `/root/EventBus`，duck 总线桩要挂到 `/root`，而场景初始化期间 root 拒收子节点（`add_child` busy 报错）——`test_ui_text_leaks` 的 `_ready` 先 `await get_tree().process_frame` 再跑用例，桩在用例里挂上、用完摘下并还原真总线；②任务书只点名 economy 面板相关套件，但删提示半句使 `test_npc_dialogue`（「新手提示: 进主街只播一次」用例）的「聚落面板提示键位来自 InputBindings」断言必红，已同步改成负断言「主街提示不再教聚落面板键（导航句已删）」，该套件 6/6 绿。
- 没做的：入口提示改走顶栏「组织」钮首见脉动（任务书明说另立项）；「按 F 交谈」的世界内键帽提示另立项；`hire_candidate` 提示里的「按 {key:…} 打开聚落管理，在总览页的「追随者」一栏…」未动（任务书只点三处，且它是收留候选的操作路径而非开局导航句）。

## UT-3a 回执（2026-11-29）

- 提交：`3c317318` fix(ui)（`modules/economy/ui/settlement_empty_notes.gd`、`settlement_view_overview.gd`、`settlement_view_production.gd`、`settlement_view_stock.gd`、`tests/dev/org_civic_shots.gd`、`tests/dev/settlement_view_shots.gd`、`tests/unit/test_settlement_ui_tokens.gd`、`tools/dev/text_ratchet_baseline.json`、`docs/技术/架构/数据与契约/聚落经济内核.md`）；本回执与 A 组审计标注 docs(交接)。工位 `.temp/org-civic`（分支 `agent/org-civic`，未并 main / 未 push）。
- 改动：`settlement_empty_notes.gd` 的 `attach` 返回 `HBoxContainer`（`Empty_<id>`，默认藏），内为状态词 label（`State`，AUX + `TEXT_DIM`）与去向钮（`Go`，`TypeFace.button`）；`sync` 按 `STATE_WORDS` 出状态词、按 `_link` 的落点出「去<页名> / 去<槽名>」钮（`set_list_icon` 挂目标页签母题图标，页签钮同一加载法），原整句只进钮的悬停（无钮时挂状态词）。`text()` / `_link()` / `jump()` 未动；六个调用处只随签名改（行内布局不变）。工装 `settlement_view_shots._shoot` 的锁页跳过不再计「正常」（dept 态末行由 5/5 改 2/5）。
- 六注脚实测（临时探针 `stick-world/temp/ut3a_probe/`，fresh = 开局四页锁；demo = 完全体样板；「去处」按 `_link` 结果）：

  | 注脚 id | 状态词 | 去处＝页 | 去处＝某组织的槽 |
  |---|---|---|---|
  | BUFFERS 产地场地堆 | 空 | 去建造（demo） | 去生产（fresh / dept 建造页锁） |
  | WIP 厂内半成品 | 无工序在转 | 去生产（demo） | 去生产（fresh 生产页锁） |
  | TEAM 运输队 | 未成编 | —（无页去处） | 去运输（fresh / demo） |
  | GATHER 采集三线 | 无人在编 | —（无页去处） | 去采集（demo）/ 去生产（fresh 无采集槽，兜底） |
  | FACTORY 厂房线 | 未建 | 去建造（demo） | 去生产（fresh）/ 去建造（dept：生产局有「建造」槽、建造页仍锁） |
  | LINES 人口与各线 | 各线无组织 | —（无页去处） | 去生产（fresh / demo） |

  图标：页去处挂该页母题（建造＝房屋），槽去处挂组织页母题（旗帜）——截图里两枚钮左侧分别是房屋 / 红旗，均出得来。
- 新断言先红（`test_settlement_ui_tokens` 新增「空态注脚: 状态词按表 / 常驻行不出整句 / 去向钮文字随去处」，把 `settlement_empty_notes.gd` 还原到 HEAD 旧版跑）：`SCRIPT ERROR: Parse Error: Static function "_fill()" not found in base "res://modules/economy/ui/settlement_empty_notes.gd".`、`[unit_one] 套件加载 / 解析失败`（旧版无 State / Go，新契约无法绑定，套件解析即红）。
- 改后绿：`=== 测试汇总: 13 / 13 通过（断言 319 次）===`，`SCRIPT ERROR` 0 行。
- 变异红（`sync` 把整句当状态词传进去）：`=== 测试汇总: 11 / 13 通过（断言 319 次）===`，14 条断言 FAIL——六 id「状态词应是…」+ 六条「常驻行不该出整句（含「——」）」+ `夹具：空态注脚（状态词 + 去向钮）要放进右栏（wip 实测 427 px > 卡内 408 px / team 441 > 408）`；改回绿 `13 / 13`、`SCRIPT ERROR` 0。
- 相关套件：`test_settlement_esc` 7 / 7（断言 53，`SCRIPT ERROR: 0`）；点击链工装 `ORG-CIVIC-EXIT checks=31 fails=0`（`SCRIPT ERROR` 0，含「注脚＝状态词「空」＋钮「去建造」」「空态注脚放得进卡片 408 ≤ 440 − 16」「点去向钮＝切到建造页」「跑起来后注脚自动收起」）；unit 批量 `[PASS] unit 批量（144 套） [149.1s]`、`=== 汇总: 1 通过 / 0 失败（并行 3）===`、`SCRIPT ERROR` 0（退出期 139 按通过处理）。
- 文字量棘轮：改前 `--only=settle` 七态同基线（160/811、36/293、131/587、148/619、10/95、9/89、16/168），`[PASS] 7 态均未超基线`；改后 `settle_haul` 131/587 → 133/542（字 ↓45、块 +2——每块空注脚由一句整话变成「状态词 + 钮」两枚控件），其余六态不变，`[FAIL] settle_haul 块数 131 → 133（+2）` +「可收缩至 133 / 542」；`--update` 回填 → `[PASS] 基线已更新（18 态）`（diff 只动 `settle_haul` 的 blocks/chars，note 补一句结构性说明）；全量 `[PASS] 18 态均未超基线`。块数上升是本任务口径的必然（一个 Label 换成两个含字控件），字数降 45，按任务书 `--update` 回填入册。
- 行数棘轮：`python tools/file_size_ratchet.py` `[PASS] 无未入册新超线文件，在册文件均未超基线`（`settlement_empty_notes.gd` 从 165 行到 199 行，未近 400 线）。
- 图（原尺寸 1920×1080，`bash tools/dev/shot.sh res://tests/dev/settlement_view_shots.tscn -- --out=... --state=<态>`）：
  「只建生产局」生产页 `F:\VSCode\stickworld\.temp\org-civic\stick-world\temp\shots_ut3a\dept\02_production.png`；
  运输页空态 `F:\VSCode\stickworld\.temp\org-civic\stick-world\temp\shots_ut3a\bare\04_stock.png`。
  核对：生产页「采集三线」块首行「无人在编 + 去采集（红旗钮）」、「厂房线卡」块首行「未建 + 去建造（红旗钮）」；运输页右栏三块首行「空 + 去生产」「无工序在转 + 去生产」「未成编 + 去运输」；界面上不再出现整句与「——」，整句只在钮的悬停（探针逐条打印了 tooltip 原文，见上表口径）。
- 与任务书不一致：①任务书写「去处为空（目标页没解锁）时钮不出现」，但现成 `_link` 在锁页时一律退到组织页的槽（`_slot_link` 还有根组织「生产」槽兜底），真实 api 下六 id 的落点永不为空、该分支到不了；`Go` 的显隐仍按 `dest.is_empty()` 实现，断言用直接驱动 `_fill(..., {})` 验「无钮 + 整句挂状态词」②出图按「只建生产局」语义用 `--state=dept`、运输页空态用 `--state=bare`（任务书只写了审计同态与「运输页空态」两句话，无指定夹具名）。
- 没做的：§3.4 的 C3 / C9 / C10（页签锁因与页锁遮罩）归 UT-3b，C11~C14 归 UT-3c；审计标注只点到 C1 / C2 / C4~C8。

## UT-3b 回执（2026-11-30）

- 提交：`dceb02f5` fix(ui)（`settlement_gate.gd`、`settlement_tab_strip.gd`、`settlement_panel.gd`、`settlement_empty_notes.gd`、新 `settlement_veil.gd` + `.gd.uid`、`tests/dev/org_civic_shots.gd`、`tests/unit/test_settlement_panel_view.gd`、`tests/unit/test_settlement_ui_tokens.gd`）；本回执与 A 组审计标注 docs(交接)。工位 `.temp/org-civic`（分支 `agent/org-civic`，未并 main / 未 push）。
- 改动：`Gate.tab_state` 的 `reason` 改状态词（无槽 `无「生产」槽` / 机构空编 `<机构名>空编` / 无人在编 `「运输」槽无人在编`），原三种整句移入新字段 `why`；新增 `dest = {org, slot}` 与 `Gate.slot_dest(api, gate)`（第一个带该槽的组织，全树无槽退根组织「生产」槽），`settlement_empty_notes._slot_link` 改调它（UT-3a 六注脚断言守着）。页签悬停锁页基础两行（状态词 / 去组织页「槽」），既有角标注解照旧追加；开页仍出 `TABS.hint` + 在编。点锁页签的行内提示只出状态词，`why` 挂提示悬停。锁页遮罩改 `Title`=页名（红）、`Reason`=状态词、钮「去任命」→`Focus.goto_org_slot(self, dest.org, dest.slot)`，`why` + 「在编即解锁」挂钮悬停；`Reason` 去掉 440 最小宽。
- 新断言先红（生产文件 stash 回 HEAD、留新测试）：`SCRIPT ERROR: Parse Error: Static function "slot_dest()" not found in base "res://modules/economy/ui/settlement_gate.gd".`、`ERROR: [unit_one] 套件加载 / 解析失败: res://tests/unit/test_settlement_ui_tokens.gd`。
- 改后绿：`=== 测试汇总: 14 / 14 通过（断言 342 次）===`（`test_settlement_ui_tokens`，新增「锁页文案」一例含三情形状态词 / dest / 遮罩三件 / 页签两行 / 行内提示不出整句 / 点「去任命」直达槽）；`=== 测试汇总: 15 / 15 通过（断言 172 次）===`（`test_settlement_panel_view`）；两跑 `SCRIPT ERROR` 0 行。
- 变异红（`settlement_veil.update` 把整句加回 `Reason`）：`=== 测试汇总: 13 / 14 通过（断言 342 次）===`，FAIL「锁页文案…」/ `assert_equal 失败: 聚落「生产」槽无人在编`；改回绿 `14 / 14`。
- 相关套件：集成 `test_settlement_esc` `=== 测试汇总: 7 / 7 通过（断言 53 次）===`；点击链工装 `ORG-CIVIC-EXIT checks=34 fails=0`（较 UT-3a 的 31 增 3 条：遮罩题 / 理由 / 钮三件、点锁页签行内提示只出状态词、点「去任命」＝组织页选中该槽）；全量 unit 批 `=== 批量汇总: 145 / 145 通过（186.7s）===`（退出期段错误 139 为引擎已知现象，按汇总行为准；各套件输出无 `SCRIPT ERROR:`）。
- 文字量棘轮：`python tools/dev/text_ratchet.py` 全量 `[PASS] 18 态均未超基线`——`settle_*` 七态与基线逐态相等（锁因只进悬停与遮罩，棘轮量不到），无需 `--update`。
- 行数棘轮：`python tools/file_size_ratchet.py` `[PASS] 无未入册新超线文件，在册文件均未超基线`。依赖审计：`python tools/audit_deps.py` `[PASS] 无新增环、越界未超基线`。
- 图（原尺寸 1920×1080，`bash tools/dev/shot.sh res://tests/dev/org_civic_shots.tscn`；工装产物固定写 `stick-world/temp/org-civic/`，两张拷入验收目录）：
  页锁遮罩 `F:\VSCode\stickworld\.temp\org-civic\stick-world\temp\shots_ut3b\ut3b_page_locked_veil.png`（2× 局部 `...\shots_ut3b\zoom_veil_card.png`）；
  点锁页签的行内提示 `F:\VSCode\stickworld\.temp\org-civic\stick-world\temp\shots_ut3b\ut3b_locked_tab_notice.png`（3× 局部 `...\shots_ut3b\zoom_inline_notice.png`）。
  核对：遮罩为窄卡「生产（红）/「生产」槽无人在编 / 去任命」，无整句、无 440 留白；页签行右端红字「「生产」槽无人在编」，高亮淡去前抓拍。
- 与任务书不一致：①任务书称 `TABS[*].hint` 只被锁因拼句用到，实际 `settlement_tab_strip._get_tooltip` 开页第一行也用它（`在编` 之前），故保留 `hint`；②遮罩建 / 更逻辑抽到新文件 `settlement_veil.gd`（RefCounted，节点名 `Veil / Title / Reason / Go` 不变）——`settlement_panel.gd` 原 398 行，按任务书原地改会越 400 行棘轮；抽出后 374 行；③审计 C3 行标 `3c317318`（该句由 UT-3a 的空态注脚口径改掉），C9 / C10 标本批 `dceb02f5`；④`Reason` 去掉最小宽后窄卡内状态词换两行显示（未裁切 / 未溢出），不是一行。
- 没做的：未跑全量 integration 批（只跑本线 `test_settlement_esc`）；未 push / 未并 main。

