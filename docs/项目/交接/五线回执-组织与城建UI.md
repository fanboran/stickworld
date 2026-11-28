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
