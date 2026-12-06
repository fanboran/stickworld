# 组织与城建 UI · 任务书

> 施工规格附件，非任务真相源；任务状态与编号见 [待办事项](../../待办事项.md)。

> 完整版迭代组织线。规格＝[01-组织系统](../../../设计/系统/01-组织系统.md)、界面语言 [01-设计语言](../../../设计/UI/01-设计语言.md)；组织域活体设计见 [组织模拟台](../../../../tools/org_sim_web/README.md)。
> 一个任务一个新代理，做完提交即退出。**弱**＝照做；**中**＝要读代码；**强**＝要界面设计判断。通用约束见队列档「调度方式」。

## 工位与通用事实

- 工位 `F:\VSCode\stickworld\.temp\org-civic`（`agent/org-civic`），Godot 工程在其下 `stick-world\`。开工先 `git merge main`（被未跟踪的 `tests/dev/audit_city_variety.gd.uid` 挡住就删掉它再并）。
- 面板代码在 `stick-world/modules/economy/ui/settlement_*.gd`：五个视图 `settlement_view_org / city / production / stock / overview`，建造相关 `settlement_build_menu / build_card / building_detail`，行状态机 `settlement_row_state`。**面板是 economy 模块的 UI；对外只经 `modules/economy/api.gd`。**
- **验收台**＝`tests/dev/settlement_view_shots.tscn`：造一份完全体样板经济，五个视图各截一张 1920×1080。跑法（仓库根，Git Bash）：
  ```
  bash tools/dev/shot.sh res://tests/dev/settlement_view_shots.tscn -- --out=F:/VSCode/stickworld/.temp/org-civic/temp/shots_org > temp/org_shot.log 2>&1
  ```
  （退出时段错误 exit 139 是 Godot 已知现象，只要日志里没有 `SCRIPT ERROR`、五张图都在即可。它**不驱动鼠标**。）
- 单测：`test_settlement_panel_view`、`test_settlement_row_state`、`test_economy_feedback`、`test_economy_save`、`test_armor_production`、`test_battle_outcome_sink`。

## 现状

- 本线现有批次均已并入 main，无待派任务。
- 已定口径（创始人）：拼装件留展示位，不出填充入口。
- **面板现行排印口径**（后续任务照此，`tests/unit/test_settlement_ui_tokens.gd` 逐页守着）：字号阶梯 = 全局 Token 四档
  （面板 1560×880）；清单行取 `ROW_H`、行内成员垂直居中（`settlement_type.gd` 的 `row` / `mid` / `cell`）；放不下写一句话
  要点、整句在悬停，面板内不裁字不出省略号；按钮文案任命 / 撤下（在编槽行内操作位写「调配」）；
  `tests/dev/org_civic_shots.gd` 按节点名驱动（楼行 `Bld_<类型>_<座次>`、清单行 `Next_<动作>_<类型>`、扩建位 `Anchor_左` / `Anchor_右`、`CityStrip` / `FloorOpen` / `FloorGo` 等），改名要同步。
- **回执里未解决的三件事**（接手者处理）：
  - `config/economy/buildings.json` 的军械坊（`armorer`）行缺 `material`，面板经 `CityModel.material_of` 取不到材质、走回退显示；
    单测 `test_settlement_panel_view` 的 `NO_MATERIAL_YET` 允许名单钉着它——补字段后从名单移除。
  - `SimOrgs.DEFAULT_SETTINGS` 的键是中文组织名，而 `add_org_raw` 按模板 id 查表：sim 侧新建组织拿不到指令默认档，界面靠
    `Model.setting_of` 按中文名回退才显示对（经济内核范围，改键名即可）。
  - `CityModel.shell_text`（待建清单行头「占 N 格·形制·材质·上限 N 层」）仍按「整栋壳体 = 材质 × 宽度 × 层数」拼文案，注释引的
    设计已被 19 号文取代——按「拼装件留展示位」的已定口径与文字最少化重做展示位。
