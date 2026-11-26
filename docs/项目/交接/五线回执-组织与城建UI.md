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
