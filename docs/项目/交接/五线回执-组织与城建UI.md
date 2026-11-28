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
