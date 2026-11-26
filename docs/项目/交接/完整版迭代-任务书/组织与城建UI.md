# 组织与城建 UI · 任务书

> [完整版迭代-细分任务队列](../完整版迭代-细分任务队列.md)的组织线。规格＝[01-组织系统](../../../设计/系统/01-组织系统.md)、界面语言 [01-设计语言](../../../设计/UI/01-设计语言.md)；组织域活体设计见 [组织模拟台](../../../tools/org_sim_web/README.md)。
> 一个任务一个新代理，做完提交即退出。**弱**＝照做；**中**＝要读代码；**强**＝要界面设计判断。通用约束见队列档「调度方式」。

## 工位与通用事实

- 工位 `F:\VSCode\stickworld\.temp\org-civic`（`agent/org-civic`），Godot 工程在其下 `stick-world\`。开工先 `git merge main`（被未跟踪的 `tests/dev/audit_city_variety.gd.uid` 挡住就删掉它再并）。
- 面板代码在 `stick-world/modules/economy/ui/settlement_*.gd`：五个视图 `settlement_view_org / city / production / stock / overview`，建造相关 `settlement_build_menu / build_card / building_detail`，行状态机 `settlement_row_state`。**面板是 economy 模块的 UI；对外只经 `modules/economy/api.gd`。**
- **验收台**＝`tests/dev/settlement_view_shots.tscn`：造一份完全体样板经济，五个视图各截一张 1920×1080。跑法（仓库根，Git Bash）：
  ```
  "$GODOT" --audio-driver Dummy --position -3200,-2000 --path stick-world res://tests/dev/settlement_view_shots.tscn -- --out=F:/VSCode/stickworld/.temp/org-civic/temp/shots_org > temp/org_shot.log 2>&1
  ```
  （退出时段错误 exit 139 是 Godot 已知现象，只要日志里没有 `SCRIPT ERROR`、五张图都在即可。它**不驱动鼠标**。）
- 单测：`test_settlement_panel_view`、`test_settlement_row_state`、`test_economy_feedback`、`test_economy_save`、`test_armor_production`、`test_battle_outcome_sink`。

## 现状

- **O1 清晰度整改已完成并提交**（`649c2e9d`）：六个套件全绿，棘轮与依赖审计 PASS；五视图图在 `F:\VSCode\stickworld\.temp\org-civic\temp\shots_org\`。
- 观感遗留：字号过小（1080p 下正文十来像素）；建造页的街景条上每栋楼只有几十像素宽、点不中，面板下方约四成留白，「这一页怎么用」是整段文字；没有「现有建筑为什么有 / 下一步能建什么」的清单。组织页卡片密、底部有裁切，按钮文案混用「操作 / 放人」。
- 已定口径（创始人）：拼装件留展示位，不出填充入口。

## 任务

### O2【强】建造页重做成「现在有什么 → 下一步建什么」

目标结构（自上而下）：

1. **街景条**：每栋楼宽 ≥ 110 像素，楼名、层数、材质可读；点楼 = 打开该建筑详情；两端是扩建位。上方一行状态（在施工的读条、停摆的楼直接标红并写原因）。
2. **左栏「现有建筑」表**：每行 = 楼名 ｜ 为什么有（哪个组织的设施 / 谁建的）｜ 现状（在编人数、产出、停摆原因）。
3. **右栏「下一步能建」**：按前提条件列清单，每项写明「已满足」或「缺什么」（材料 / 组织 / 人口），满足的给「建」按钮接现有筹建流程；不满足的整行置灰但保留可见（让玩家知道路线）。
4. 「这一页怎么用」整段文字删掉，换成顶部一行提示；面板高度用满，不留大片空白。

做法约束：布局以场景为真相源，代码建控件只走 `UIKit.full_rect()` / `widget()`；数据只经 `EconomyAPI`。只动 `settlement_view_city.gd`、`settlement_build_menu.gd`、`settlement_build_card.gd`、`settlement_building_detail.gd` 与新子文件（单文件一次新增超约 100 行就落子域助手）。

验收：五视图重出，建造页与改前并排的对照图；给 `settlement_view_shots.gd` 加三条点击链自检（点楼开详情 / 点「建」进入筹建 / 点停摆楼看到原因，照 `tests/dev/equip_items_shot.gd` 的做法用 `Viewport.push_input`），全 `[OK]`；六个单测套件仍绿；棘轮 `[PASS]`。

### O3【中】字号与密度整体提档（五个视图一起）

正文、行内数值、按钮字号提到设计语言的正文档；组织页卡片去掉底部裁切（可滚动或自适应高度）；按钮文案统一（任命类一律「任命」、撤下类一律「撤下」，具体用词按 [命名与数值口径](../../../设计/命名与数值口径.md)）。验收：五张图重出 + 与改前并排的对照图；单测全绿。

### O4【中】主管制 + 筹建读条

主管到岗后设施才转起来的那条链，在面板上要看得见：没有主管的设施卡片置灰并写「缺主管」，点了直达任命；筹建中的楼在街景条上显示进度读条与预计完工时间。验收：出图 + 点击链自检两条（点缺主管卡直达任命 / 筹建读条随时间推进）。

### O5【中】室内产线视图 → O6【中】操作反馈

室内产线：点开一栋生产类建筑，看到里面的工位、在岗的人、当前工序与卡在哪一步。操作反馈：面板里的每个操作（任命 / 放人 / 建造 / 撤下）点下去后，被改的那一行立刻高亮并在底部状态条写一句结果；失败时写清原因并给出直达入口。**派之前由主协调先读对应代码再细化到文件。**

### O7【弱】出图场景登记

把 `settlement_view_shots.tscn` 登记进 `stick-world/tests/dev/README.md` 的「其他手动检查场景」表（照既有行的格式：场景 / 用途 / 运行命令）。
