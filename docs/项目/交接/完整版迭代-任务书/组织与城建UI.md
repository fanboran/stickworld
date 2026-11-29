# 组织与城建 UI · 任务书

> [完整版迭代-细分任务队列](../完整版迭代-细分任务队列.md)的组织线。规格＝[01-组织系统](../../../设计/系统/01-组织系统.md)、界面语言 [01-设计语言](../../../设计/UI/01-设计语言.md)；组织域活体设计见 [组织模拟台](../../../tools/org_sim_web/README.md)。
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

- **O1 清晰度整改已完成并提交**（`649c2e9d`）：六个套件全绿，棘轮与依赖审计 PASS；五视图图在 `F:\VSCode\stickworld\.temp\org-civic\temp\shots_org\`。
- **O3 字号与密度提档已完成并提交**（单测 `0899a6ca` 起，视图提交 `f3041d2b` / `13f42e16` / `69194ee2` / `faeb5d71` /
  `8eaf2ddf` / `635b52c4`）：七个套件全绿，棘轮与依赖审计 PASS。改后五视图图在 `F:\VSCode\stickworld\.temp\org-civic\temp\shots_org\`，
  改前图在 `…\temp\shots_org_before\`，改前 / 改后对照图在 `…\temp\shots_org_compare\`。回执见
  [五线回执-组织与城建UI](../五线回执-组织与城建UI.md)。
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

## 任务

### O2【强】建造页重做成「现在有什么 → 下一步建什么」（**已完成**，并入 main `c43b3936`）

**落地事实**（回执核实）：四块各自成笔——`2a608530` 街景条、`1f82d71d` 左栏、`482da910` 右栏、`7bd40900` 收尾，另有 `7b588d15` 表文案、`2c365ff4` 文档。

- 街景条：定宽楼块 116 像素（名行放得进块面），楼名写在顶层匾位，材质与层数在块下；停摆的楼红名并写原因，歇线是淡字；两端常驻扩建位；楼多放不下走横向滚动（滚轮横滚、滚动位置记在面板 meta、首开滚到市政厅居中）。文件 `settlement_city_strip.gd` / `settlement_city_block.gd` / `settlement_city_anchor.gd` / `settlement_city_status.gd`。
- 左栏「现有建筑」表（`settlement_city_table.gd` + `settlement_city_row.gd`）：楼名 / 为什么有（所驻组织的设施、村民居住、聚落公产、空置）/ 现状 / 可扩建，行序＝街序，点行开详情。「谁建的」经济状态里没有记录，留空不编。
- 右栏「下一步能建」（`settlement_build_menu.gd` 重写 + 行模型 `settlement_next_rows.gd`）：行序固定；新楼按建筑表序；加层并成一行（按钮落到街序上第一座办得动的楼）；软装一型一行。办得动给「建 / 装」，办不动的整行置灰并在行里写缺什么，料单与工序链进悬停。候选卡 `settlement_build_card.gd` 与「这一页怎么用」导览卡删除。
- 建筑详情题下一行状态（停摆写整句原因）；ESC 逐级退：收扩建位 → 收加层明细 → 收建筑详情 → 关面板。
- 合规单测 `test_settlement_ui_tokens` 加到 11 条 234 断言（楼块宽 ≥ 110、底部留白 ≤ 8%、停摆楼详情题下原因、下一步清单的置灰与按钮）；点击链在 `tests/dev/org_civic_shots.tscn`，14 条。
- 图：`F:/VSCode/stickworld/.temp/org-civic/temp/shots_org/`（五视图、改前改后对照、街景条 / 左栏 / 右栏三张局部放大）；改前基线在同目录的 `shots_org_before_o2/`。
- 留给后面的：真机键盘 ESC 未验证（O6a）；预置类型的候选该进 API 候选表（面板自己补了仓库一行，O6b）；置灰行的红字原因跟着变暗（O6b）。

以下为派单时的任务书原文，留作依据：

目标结构（自上而下）：

1. **街景条**：每栋楼宽 ≥ 110 像素，楼名、层数、材质可读；点楼 = 打开该建筑详情；两端是扩建位。上方一行状态（在施工的读条、停摆的楼直接标红并写原因）。
2. **左栏「现有建筑」表**：每行 = 楼名 ｜ 为什么有（哪个组织的设施 / 谁建的）｜ 现状（在编人数、产出、停摆原因）。
3. **右栏「下一步能建」**：按前提条件列清单，每项写明「已满足」或「缺什么」（材料 / 组织 / 人口），满足的给「建」按钮接现有筹建流程；不满足的整行置灰但保留可见（让玩家知道路线）。
4. 「这一页怎么用」整段文字删掉，换成顶部一行提示；面板高度用满，不留大片空白。

做法约束：布局以场景为真相源，代码建控件只走 `UIKit.full_rect()` / `widget()`；数据只经 `EconomyAPI`。只动 `settlement_view_city.gd`、`settlement_build_menu.gd`、`settlement_build_card.gd`、`settlement_building_detail.gd` 与新子文件（单文件一次新增超约 100 行就落子域助手）。

验收：五视图重出，建造页与改前并排的对照图；给 `settlement_view_shots.gd` 加三条点击链自检（点楼开详情 / 点「建」进入筹建 / 点停摆楼看到原因，照 `tests/dev/equip_items_shot.gd` 的做法用 `Viewport.push_input`），全 `[OK]`；六个单测套件仍绿；棘轮 `[PASS]`。

### O3【强】字号与密度整体提档（五个视图一起；O2 之前先把字放大）——**已完成**，并入 main `ad0b4b31`，以下留作做法与验收口径

**落地事实**（回执核实）：分支上 11 个提交（单测先红 → 阶梯与骨架 → 组织 / 生产 / 建造 / 运输 / 情报各页 → 单测挂真皮肤 → 验收图工装）。新套件 `tests/unit/test_settlement_ui_tokens.gd` 7 条 208 断言、十六个态，12 处变异逐条翻红；面板宽 1500 → 1560；情报页改两栏（左读数、右整栏呈报流）；扩建卡五列改四列；按钮文案 任命 / 撤下 / 调配。图：`F:\VSCode\stickworld\.temp\org-civic\temp\shots_org\`（改后五视图 + `states\` 21 态）、`shots_org_before\`、`shots_org_compare\`（五张上下叠 + `detail\` 15 张局部）。留给后面的：建造页街景条 / 留白 / 导览卡（O2）；总览页左栏下方约三分之一空着、冶炼坊卡的「内部结构」钮悬在卡中部（观感小项，并 O6）；组织页五列在默认窗高下纵向滚动。

**动手前的事实**（主协调读码与看图，2026-11-28）：

- 现状图：`F:\VSCode\stickworld\.temp\org-civic\temp\shots_org\01_org.png` ~ `05_overview.png`（1920×1080）。通病：正文 11~13 号、
  按钮 13 号；组织页槽位说明被省略号截断、按钮「操作 / 放人 / 撤…」混用；生产页「缺原料」标签与「操作」按钮文字叠在一起、按钮文案被截。
- 面板是 `stick-world/modules/economy/ui/settlement_panel.gd`（`extends StickWindow`，`window_size = Vector2(1500, 880)`，FLOATING）：
  顶部操作区 → 门控页签条 → 滚动页面 → 页脚。五个视图各是一个 `build(panel, parent)` 静态装配函数（`settlement_view_org /
  production / city / stock / overview.gd`）；卡片与行在 `settlement_org_head / org_side / slot_row / person_row / stock_line /
  line_rows / city_strip / cutaway / queue_bar.gd`。
- 字号阶梯集中定义：`settlement_type.gd` 的 `SIZES = [18, 15, 13, 11]`（面板标题 / 卡片标题 / 正文 / 辅助）、`BTN_FS = 13`、
  `DANGER_FS = 14`、`BTN_H = 26`；自绘文字（`settlement_draw.gd` 的 `Draw.text*`）用同值的 `FS_TITLE / FS_CARD / FS_BODY / FS_AUX`，
  另有不少处直接写 `StickTokens.FONT_TINY`（11）。行高、列宽等常量是按这套小字号定的（如组织页的 `COL_MIN = 196`）。
- 全局字号 Token（`stick-world/modules/ui_global/scripts/theme/stick_tokens.gd`）：`FONT_TITLE 24 / FONT_HUD 17 / FONT_BODY 15 /
  FONT_SECTION 14 / FONT_HINT 12 / FONT_TINY 11`，`ROW_H 36`、`PAD_X 12`、`PAD_Y 6`。
  设计依据：[01-设计语言](../../../设计/UI/01-设计语言.md)（稀疏、字大、微观层级只显示个体相关信息）。
- 验收台 `tests/dev/settlement_view_shots.tscn`：五个视图各出一张 1920×1080，不驱动鼠标。单测六个套件见「工位与通用事实」；
  合规单测的范本：`tests/unit/test_inventory_ui_tokens.gd`（遍历可见控件查字号与皮肤）。

**目标**：

- 字号阶梯对齐全局 Token：面板标题 `FONT_TITLE`、卡片标题 `FONT_HUD`（粗）、正文 `FONT_BODY`、辅助与提示 `FONT_HINT`；
  按钮 `FONT_BODY`、危险按钮 `FONT_HUD`。`settlement_type.SIZES` 与 `settlement_draw.FS_*` 改成直接引用 `StickTokens` 的常量
  （两处同值，但不再各写一份数字）；`modules/economy/ui/` 里不再出现 `FONT_TINY`。
- 行与按钮跟着字号长高（按钮高度 = 字的行高 + 上下 `PAD_Y`；行高按各视图自定，不低于 `ROW_H`，取值与理由写进注释）。
- 放不下就减密度，不许靠缩小字或截字解决：说明性文字（槽位的技能要求、工序说明一类）在行里只留一句话的要点，完整的移到悬停详情；
  卡片的列宽下限按新字号重定；页面区的滚动照旧。
- 五个视图里不出现：文字被父节点裁掉、两个控件的文字相叠、按钮文案被省略号截断（单行列表的名称列允许截断，且悬停能看全文）。
- 按钮文案统一：任命类一律「任命」、撤下类一律「撤下」（现在混用「操作 / 放人 / 撤…」）；「操作」这种看不出动作的词换成具体动词。
  用词依据 [命名与数值口径](../../../设计/命名与数值口径.md)（通用描述性称谓）。

**做法约束**：数据只经 `EconomyAPI`；不改面板的装配方式（不做场景化重做）；不动建造页的信息结构（那是 O2）；布局数值从 Token 取。
**先写合规单测再改**（验收第 1 条），让它在现状上先红。每修完一个视图单独提交一次（提交信息带视图名），全做完再写回执。

**验收**：

1. 新单测 `stick-world/tests/unit/test_settlement_ui_tokens.gd`（登记进 `tests/batch_runner.gd`）：用 `EconomyAPI.load_demo()` 造完全体
   样板经济，把面板五个页签各建一遍，逐页断言——可见 `Label` 的字号 ≥ `FONT_HINT`；末段是 `Title` / `Name` / `Value` 这类正文名的
   ≥ `FONT_BODY`；可见按钮的字号 ≥ `FONT_BODY` 且文字不以省略号结尾；每个可见控件的矩形不超出它所在卡片 / 页面区的可视矩形
   （页脚提示、滚动区里滚出去的不算）。每条断言把违例的节点路径列进失败信息。
2. 五张图重出 + 与改前并排的对照图（动手前先把现有的五张图另存到 `temp/shots_org_before/`）。主协调与创始人看图。
3. 六个单测套件与新套件全绿；`python tools/file_size_ratchet.py` `[PASS]`；`python tools/audit_deps.py` `[PASS]`。

**收尾**：提交 `feat(economy): 聚落面板字号与密度提档——阶梯对齐全局 Token、行与按钮跟着长高、按钮文案统一`；回执追加到
`docs/项目/交接/五线回执-组织与城建UI.md`（≤15 行：单测原始输出、图的完整绝对路径、每个视图做了什么取舍、没做的）。

### O4【中】施工与筹建的时间预期（**已完成**，并入 main `39a03e19`）

**落地事实**（回执核实；提交 `0b7752a1`）：新 `modules/economy/scripts/sim/sim_construction_eta.gd`——单步 `step`（真推进 `pay_now = true` 真扣料 / 估算 `false` 只查付不付得起，出力公式只有一份）、`estimate_hours`（环节深拷贝向前空推）；`sim_construction.gd::advance_construction` 改调它；`api.build_eta(order_id)` 给折合小时（`>0` 小时数、`-1` 现在推不动、`-2` 排队或查无此单）；动员倍率收成单出处 `settlement_state.work_mult()`。界面：施工队列条总进度旁「约 N 时 / 停：<环节> <原因>」、街带工地块底「约 N 时」、筹建读条悬停「筹建还剩 N 时」。估算口径：步长 1 游戏小时、上限 720 时（30 天）、材料只查真库存现在付不付得起、全程在副本上走（真库存 / 进度 / 付款标记不动）。单测 `test_settlement_eta` 6 条 23 断言（先红后绿，三处变异红），合规单测加「建造页·在办施工」一态（断言 234 → 244）。图：`F:/VSCode/stickworld/.temp/org-civic/temp/`（`o4_zoom_queue_bar.png` / `o4_zoom_city_block.png` / `o4_zoom_founding_row.png`）。
- 与任务书不一致：上限取 30 天不是一年；工地块的预计落在块底信息行（116 像素块面放不下「施工 N% · 约 N 时」）；筹建剩余同时挂进行本身的悬停。
- 没做的：队列条的「停」只写第一条卡住的环节（逐环节在悬停）；街带工地块脸面不加「停」字标；估算不模拟仓储 / 物流补料。

以下为派单时的任务书原文，留作依据：

**现状（主协调读码核实）**：原任务书写的「主管制 + 筹建读条」绝大多数已经在——

- 主管：每个组织有一个主管岗（★；`sim_orgs.gd::_lead_slot`，无显式 lead 的模板首槽即主管），筹建时在编首位者转任主管，槽位行上
  主管岗琥珀星标（`settlement_draw.gd::glyph_star`）。
- 筹建读条：槽位行次行「筹建 <名>」芯片 + 读条 + 百分比（`settlement_slot_row.gd::_draw_task`），随拍推进（`tick_org_tasks`）。
- 施工：在途的楼在街带上有进度条与「施工 N%」（`settlement_city_strip.gd`），施工队列条摊开逐环节状态（`settlement_queue_bar.gd`）。
- **模拟里没有「主管空缺就停摆」这条规则**：工序只由同名槽位的在编人推动（`sim_factory.gd`），主管岗是干活的岗（锻造坊的风箱给
  熔炼提速两成）；设计口径是「关键岗位属性不足＝降速运转而非停摆」（[01-组织系统](../../../设计/系统/01-组织系统.md) §2.5）。
  所以不做「缺主管置灰」。

**还缺的**：时间预期——施工单与筹建任务都只给百分比，不告诉玩家「还要多久」；环节卡住时队列条给了原因，但没说这一单因此不算了。

**做什么**：
1. `modules/economy/scripts/sim/sim_construction.gd`：把 `advance_construction` 里「按工种并行出力推进一拍」那段抽成可复用的单步函数
   （真推进与估算同一份公式，不许各写一遍），加 static `estimate_hours(state, order) -> float`：拿该单的环节副本从当前进度向前空推到
   完工，返回折合小时；该单当前不可能再推进（需要的工种都没人、或有环节等料且补不上）返回 `-1`。只估队首，排队单返回 `-2`。
   `modules/economy/api.gd` 暴露 `build_eta(order_id) -> float`；筹建任务剩余 = `need − progress`（视图模型直算，不加接口）。
2. 施工队列条：总进度旁加「约 N 时」（`-1` 显示「停：<`phase_state` 的原因>」；`-2` 不显示）；街带施工块的「施工 N%」标签与悬停带
   预计；筹建读条的悬停带「还剩 N 时」。
3. 单测 `tests/unit/test_settlement_eta.gd`（登记 batch_runner）：固定一组工种与属性，单环节单的估算 = 手算值；多环节同工种平摊的
   估算 = 手算值；把该工种的人清空必须得 `-1`（变异验证：估算改回常数必须红）；筹建剩余随拍递减。

**验收**：出图三张原尺寸裁切（队列条 / 街带施工块 / 筹建行），回执贴完整 Windows 绝对路径；单测先红后绿原始输出；六个套件不新增失败、
无 `SCRIPT ERROR:`；`python tools/file_size_ratchet.py` `[PASS]`。

**收尾**：提交 `feat(economy): 施工与筹建的时间预期`；回执追加 `docs/项目/交接/五线回执-组织与城建UI.md`；
[聚落经济内核](../../../技术/架构/数据与契约/聚落经济内核.md)补估算函数一段。

### O5【中】剖视图：设备态、未建层虚影、点设备直达工序（**已完成**，并入 main `a8c32c3f`；提交 `898db9d8`）

**落地事实**（回执核实）：态色 / 虚影行模型 / 命中几何落 `settlement_cutaway_ghosts.gd`（纯读），选中 + 右栏滚动 + 短促高亮落 `settlement_focus.gd`
（`focus_step` / `focus_floor`；既有 `focus_building` 只做选中 + 切页，滚动与高亮是新做的），面板只留 `focus_step` 一行壳（397 行）。
设备态按「设备有没有在动」聚合（主协调补，`94d48c3f`）：一台设备带多道工序时任一道在转＝运转，都不在转才取第一道停摆工序的原因描红；
点设备定位到停摆的那道（否则第一道）。单测 `tests/unit/test_settlement_cutaway.gd` 7 条 39 断言（登记 `batch_runner`）；两处变异红
（去掉停摆红边 5/6、去掉虚影 4/6），聚合规则先红后绿。点击链 `ORG-CIVIC-EXIT checks=18 fails=0`（两条点击链各带一条「量得到命中块」守卫）。
图：`F:\VSCode\stickworld\.temp\创始人验收-2026-11-28\O5\`。

**现状（主协调按 O2 定稿图与代码核实）**：建筑详情（`settlement_building_detail.gd`）的剖视图是 `settlement_cutaway.gd` 单控件自绘——逐层内构格 +
软装设备块 + 工位人点；布局与工序态都在视图模型 `settlement_city_model.gd`（`cutaway_layout` / `work_dots` / `step_state` / `step_state_color`：
running / no_worker / no_input / target …）。定稿图 `F:/VSCode/stickworld/.temp/org-civic/stick-world/temp/org-civic/08d_stalled_detail.png` 上两处问题：

1. 停摆的楼（锻造坊缺原料）点开详情，剖视图里的熔炉 / 铁砧 / 水槽 与正常运转的楼画得一模一样——哪台设备停了，要往下滚到「产线配置」逐行看才知道。
2. 只建了 1 / 3 层的楼，剖视图只画地面层一行，下面约 500 像素是空的——这栋楼还能长几层，图上没说。

**做什么**：

1. **设备态上色**：`settlement_cutaway.gd::_draw` 里每个设备块按它所辖工序的态取色——运转＝现状；停（`no_building / no_worker / no_input / no_equip / no_art / wip_full`）
   ＝设备块描红边、填充压暗；歇线（`target`）＝压暗不描红（是决策不是故障）。态与色只取 `settlement_city_model.step_state / step_state_color`，不另写判据。
   悬停（`_get_tooltip`）在设备名与效果后面接一句态的文案。
2. **点设备直达工序**：`_gui_input` 点中设备块 → 面板滚到右栏「产线配置」里这道工序的行并短促高亮（`settlement_panel.gd` 加 `focus_step(org_id, step_id)`，
   与既有 `focus_building` 同一种做法：选中 + 滚动 + 高亮）。多台设备对应多道工序时按点中的设备归并，找得到几道就滚到第一道。
3. **未建层虚影**：`_sync_size` 的行数取「已建层数」与「层数上限（`settlement_city_model.floor_cap`）」里较大的那个，已建之上的每层画成虚线空层，
   层名列写「N 层 · 未建」；该座加层在办时这一层画成施工态（读 `settlement_city_model.floor_order_on`，写「加层施工 N%」）。
   点虚影层＝滚到右栏「加层」那一段（`_floor`）。层数上限已满的楼不出虚影。

**行数预算**：`settlement_panel.gd` 现 391 行、`settlement_city_model.gd` 375 行，棘轮红线 400——新增的滚动 + 高亮 / 虚影层的几何与命中逻辑落子域助手（新建文件，如 `settlement_focus.gd`、`settlement_cutaway_ghosts.gd`），宿主文件里每个入口只留一两行壳；`settlement_cutaway.gd`（249 行）放得下的绘制改动就地写。

**验收**：出图三张原尺寸（停摆楼的剖视图局部、1 / 3 层楼的详情整页、点设备后右栏滚到工序行并高亮的那一帧），回执贴完整 Windows 绝对路径；
`tests/dev/org_civic_shots.tscn` 点击链加两条——「点停摆设备 → 产线配置滚到对应工序行并高亮」「点未建层虚影 → 右栏滚到加层」；
单测 `tests/unit/test_settlement_cutaway.gd`（登记 batch_runner）：停摆设备的态色 = `step_state_color` 对应色、运转设备不描红；
虚影层数 = 层数上限 − 已建层数，上限已满时 0 层。先红后绿 + 变异验证（把上色去掉必须红）。`ORG-CIVIC-EXIT` 行保持 `fails=0`；
`python tools/file_size_ratchet.py` `[PASS]`。

**收尾**：提交 `feat(economy): 剖视图设备态、未建层虚影、点设备直达工序`；回执追加 `docs/项目/交接/五线回执-组织与城建UI.md`；
[聚落经济内核](../../../技术/架构/数据与契约/聚落经济内核.md)的建筑详情一段同步。

### O6a【中】ESC 逐级退的真机验证（**已完成**，并入 main `67251d6e`）

**落地事实**（回执核实）：真机链路本来就没坏——ESC 走 `_input`（`UserControlInterface` → autoload `DevSceneEscape`）→ `_unhandled_input` 按树序反序
（其它 `StickWindow` → 聚落面板的 `escape_handler` 逐级消费 → 面板没消费才轮到 `GameRoot.ShortcutGate`）；四级都由面板消费，`ShortcutGate` 一次都没收到；
接管中 ESC 先退接管是 `_input` 早于 `_unhandled_input` 的正当优先级。O2 工装里收走 ESC 的是 `DevSceneEscape`（让位判据按基类文件名认窗口、漏掉
`StickWindow` 子类），已改为 `is StickWindow` + `is_visible_in_tree()`；`org_civic_shots.gd::_press_esc` 随之改走 `Input.parse_input_event` 真输入管线。
集成套件 `tests/integration/test_settlement_esc.tscn`（7 条 53 断言，登记 `run_all.sh`，超时 150s）首跑即绿；「先红」由两处变异拿到
（`escape_handler` 恒 false → 2/7；单摘「收加层明细」一级 → 3/7）。真机派发链写进 `docs/技术/UI/布局规则与AI自检.md` §8.3。

**为什么要单独做**：O2 做了 ESC 逐级退（收扩建位 → 收加层明细 → 收建筑详情 → 关面板），但只在工装里把合成的 ESC 事件**直接投给面板的
`_unhandled_input`** 验证过——带窗出图下正常投到视口的 ESC 事件收不到，谁收的没查明，真游戏里 ESC 会不会绕过逐级退直接关面板（或先关掉别的东西）
当时是未知数。（答案见落地事实：收走它的是出图宿主场景里的 autoload `DevSceneEscape`，真机链路无恙。）
真游戏里 ESC 会不会绕过逐级退直接关面板（或先关掉别的东西），现在是未知数。

**已核实的落点**：基类 `modules/ui_global/scripts/stick_window.gd::_unhandled_input` 在可见时吃 ESC 并 `close()`；
`settlement_panel.gd::_unhandled_input` 先调 `escape_handler`（建造页在 `settlement_view_city.gd` 里赋值），没消费才走基类；
`modules/player_control/scripts/user_control_interface.gd::_input` 在「接管模式」下吃 ESC 退出接管（比 `_unhandled_input` 早）。

**做什么**：

1. 查明：起真 `GameRoot` 的场景里，ESC 从 `Input.parse_input_event` 进来后一路经过哪些节点、谁先消费（在候选节点临时加 `push_warning` 追踪，查完删掉）。
   O2 工装里收走 ESC 的那个节点也查出来（`tests/dev/org_civic_shots.tscn` 用的 `ui_root.tscn` 一路）。
2. 新集成套件 `tests/integration/test_settlement_esc.tscn`（照 `tests/integration/test_city_live.tscn` 起真 `GameRoot`，跑法带 `-- --fresh-start`）：
   打开聚落面板 → 进建造页 → 开扩建位 / 开加层明细 / 开建筑详情，用 `Input.parse_input_event` 投 ESC，逐级断言面板的态
   （先收扩建位、再收加层明细、再收建筑详情、最后关面板），并断言此前没有别的界面被关。
3. 结论落码：若真游戏里 ESC 被更早的节点误收 → 修到逐级退成立（例如把建造页的逐级退前移到面板的 `_input` 并在消费后 `set_input_as_handled()`，
   但必须守住「面板不可见时不吞 ESC」——`stick_window.gd` 头注写了这条：隐藏时吞 ESC 会把 GameRoot 暂停菜单的 ESC 吃掉）；
   若接管模式的 ESC 优先退接管是正当优先级 → 写进注释与套件（接管中按 ESC 先退接管、再按才轮到面板）。

**验收**：集成套件先红后绿原始输出 + 一处变异（把逐级退的某一级摘掉必须红）；`ORG-CIVIC-EXIT` 行不变；
`bash tests/run_all.sh -Filter integration` 不新增失败、无 `SCRIPT ERROR:`；回执写明「ESC 在真游戏里经过哪几个节点、谁消费」。

**收尾**：提交 `test(economy): ESC 逐级退的真机集成套件`（有修复则另起一笔 `fix`）；回执追加 `docs/项目/交接/五线回执-组织与城建UI.md`。

### O6b【中】操作反馈：成功也说话、拒因能点过去（**已完成**，并入 main `fb6fcaef`；提交 `461b0e8b` + `40e29218`）

**落地事实**（回执核实）：成功反馈复用 O5 的短促高亮（`settlement_focus.gd`、`settlement_slot_row.gd` 的 `flash` / `focus_flash`），任命 / 撤下 / 装拆 / 开工 / 解散后
被改的那一行闪一下并 `notify(结果, "ok")`；右栏「下一步能建」（`settlement_next_rows.gd`）置灰行只压暗名称与按钮位、原因文字全亮，栏头「能开工 N / 缺料 N /
未解锁 N」带图例；点缺料行＝切到「运输」页（库存清单所在），点未解锁行＝切到「组织」页并选中对应槽（`UNLOCK_SLOTS` 映射：展示名与槽名不一一对应）；
`get_build_candidates()` 只放开仓库（市政厅仍排除，否则会刷第二座中枢）。班组卡 `squad_card.gd` 改继承 `sketch_panel.gd`（前后 rect 均 228×353）；
验收台「SquadCard 未装配」的真因是共享测试辅助 `tests/helpers/combat_test_setup.gd` 的开机就绪判据（窗口化启动被误判为已就绪），改为同时等 `_initial_map_loaded`。
与任务书不一致：任命 / 撤下的写入在 `settlement_view_org.gd`（`settlement_org_head.gd` 只有解散）；`UI.md` 没有聚落面板段，文档同步在
[聚落经济内核](../../../技术/架构/数据与契约/聚落经济内核.md) §6.1。单测 `test_settlement_ui_tokens` 11 条 246 断言（新断言先红后绿），
点击链 `ORG-CIVIC-EXIT checks=24 fails=0`。图：`F:\VSCode\stickworld\.temp\创始人验收-2026-11-28\O6b\`。

**现状（主协调按 O2 定稿图与代码核实）**：

- `settlement_panel.gd::notify(text, kind)` 的行内提示在页签条右端自动淡去；O2 之后「建」成功已提示一句（`settlement_build_menu.gd` 的 `"ok"`），
  但任命 / 撤下 / 装 / 拆 / 开工成功都没有反馈，被改的那一行也不变样。
- 右栏「下一步能建」里办不动的行整行置灰（不透明度 0.5），缺料的红字跟着变暗，一行小暗红字读着吃力
  （定稿图 `F:/VSCode/stickworld/.temp/org-civic/temp/shots_org/o2_zoom_right_list.png`）。
- `modules/economy/api.gd` 的 `get_build_candidates()` 不含预置类型，卫星区端只收仓库而候选表里没有它——面板自己补了一行。

**O5 之后的补充事实（主协调核实）**：短促高亮已经有了——`settlement_focus.gd`（选中 + 右栏滚动 + 短促高亮）与 `settlement_slot_row.gd` 的 `flash` / `focus_flash`，
成功闪光复用它们，**不另建 `settlement_flash.gd`**；`settlement_panel.gd` 已 397 行（棘轮红线 400），面板上不再加函数，新入口一律经 `settlement_focus.gd`
或别的子域助手；库存清单（`settlement_view_stock.gd`）挂在「运输」页签下，「切到物资页」即切到它所在的页签。

**做什么**：

1. **成功反馈**：复用 O5 的短促高亮（约 0.4 秒内一行底色从琥珀淡回原色，`settlement_slot_row.flash` 一类，不建新节点树）；
   任命 / 撤下（`settlement_slot_row.gd`、`settlement_org_head.gd`）、装 / 拆（`settlement_building_detail.gd::_soft`）、开工
   （`settlement_build_menu.gd`）成功后，被改的那一行闪一下，并 `panel.notify(一句结果, "ok")`（写做成的事，如「已任命 1 名木匠」）。失败路径的提示不变。
2. **拒因能点过去**：右栏清单里置灰行的红字原因保持全亮（只暗名称与按钮位，不暗原因）；点带「缺 …」的行＝切到「物资」页
   （`settlement_view_stock.gd`，缺什么在那里看库存与缺口）；点「未解锁：X」的行＝切到「组织」页并选中 X 对应的入口。
3. **收尾小项**：`modules/economy/api.gd` 的 `get_build_candidates()` 补上预置类型（卫星区端只收仓库那张）；
   `settlement_panel.gd` 里「扩建菜单」的过时注释改成现状。

**验收**：出图三张原尺寸（任命成功那一行的闪光帧、置灰行红字全亮的右栏、点拒因跳到物资页），回执贴完整 Windows 绝对路径；
`tests/unit/test_settlement_ui_tokens.gd` 加「置灰行的原因文字不透明度 = 1」一条（先红后绿）；点击链加「点缺料的行 → 切到物资页」；
`ORG-CIVIC-EXIT` 行 `fails=0`；`python tools/file_size_ratchet.py` `[PASS]`；`python tools/audit_deps.py` 零环。

**收尾**：提交 `feat(economy): 操作反馈——成功闪光与结果提示、拒因直达、候选表补预置类型`；回执追加
`docs/项目/交接/五线回执-组织与城建UI.md`；[UI](../../../技术/架构/场景与战斗/UI.md) 的聚落面板一段同步。

顺带一处皮肤合规：班组卡 `modules/formation/ui/squad_card.tscn` 的根节点是裸 `PanelContainer`（`squad_card.gd` 直接继承 `PanelContainer`），
不是手绘面板——手绘控件族是全局唯一皮肤。做法：`squad_card.gd` 改为继承 `ui_global/scripts/sketch/sketch_panel.gd`，`_ready` 里先调
`super()`，场景根节点按需写 `tone` / `compact`（卡内文字是浅色，面板保持深色）；验收台 `tests/dev/verify_squad_card.tscn` 现在报
「SquadCard 未装配」，先修好它再出前后图确认观感（卡内的状态徽标 / 缺陷提示已经是手绘面板）。

### O8【中】聚落面板空态走查：没有东西的块写一句话说「为什么空、去哪开」（**已完成**，并入 main `374dee04`；提交 `a7955e48`）

**落地事实**（回执核实）：文案表落 `settlement_empty_notes.gd`（纯数据 + 取文案 + 点注脚跳转，面板零新增函数）；运输页「产地场地堆 / 厂内半成品 / 运输队」、
生产页「采集三线 / 厂房线卡」、情报页「人口与各线」的空块各给一句淡字注脚——**只在空时多出一行，有内容立即收起**（有内容的块与改前一致；
任务书「块高不因此变化」字面不成立：440 宽右栏的标题行放不下注脚句）；置灰的运输队三条设置钮与点名任命下拉补悬停原因；建筑详情无软装项的一型改说
「这一型不设软装设备」。出图工装 `settlement_view_shots.tscn` 加 `--state=start|dept|demo|live|bare` 五态夹具。单测 `test_settlement_ui_tokens`
12 条 275 断言（含「注脚放得进卡片」字宽守卫），两处变异红；点击链 `ORG-CIVIC-EXIT checks=31 fails=0`。没动：「装具」面板（不在本面板五页内）。
图：`F:/VSCode/stickworld/.temp/创始人验收-2026-11-28/O8/`。

**为什么（主协调看图）**：运输页右栏在开局样板里是三块空板——「产地场地堆 共 0」只有一行灰字提示、「厂内半成品」只有栏头、「运输队」是三条置灰按钮；
情报页、生产页在刚开局、组织还没建全时也有类似的空块或全灰块。玩家第一眼看到空块，分不清是「坏了」还是「还没到」。

**做什么**：

1. 走查五个页签（组织 / 生产 / 建造 / 运输 / 情报）在三种状态下出图：刚开局（`api.load_demo()` 的样板）、只建了生产局、全建齐（现有夹具）。
   逐块记录「空块 / 全灰块 / 0 计数」：哪一页、哪一块、空的原因。
2. 每个空块给一句话：**是什么 + 为什么现在空 + 下一步去哪**（例：「产地场地堆：还没有林间产地——去「建造」页伐木小屋那行点「建」」；
   「厂内半成品：工序在转才有——先把上面的产线开了」）。文案走 Token 的淡字档，放在块内第一行，块高不因此变化（不撑开布局）；
   能点过去的那半句沿用 O6b 的直达做法（点行＝切页 + 选中）。
3. 全灰按钮补悬停原因（置灰的「装具 / 载具」「分运规则」「运输计划」之类：为什么灰——缺什么 / 等什么）。
4. 点击链加三条：开局样板运输页「产地场地堆」块里量得到空态文案、点它切到建造页、全灰按钮的悬停文案非空。
5. 文档：[聚落经济内核](../../../技术/架构/数据与契约/聚落经济内核.md) 的面板一段补「空态文案」一句。

**行数预算**：`settlement_panel.gd` 已 397 行（棘轮红线 400），面板上不加函数；文案表落子域助手（如 `settlement_empty_notes.gd`，纯数据 + 一个取文案函数）。

**验收**：走查表（页 / 块 / 空因 / 文案）贴回执；改前改后对照图（开局样板五页各一张拼成的前后两张，原尺寸局部另给两张）；`ORG-CIVIC-EXIT` 行 `fails=0`；
`bash stick-world/tests/run_all.sh -Filter unit` 汇总全绿；`python tools/file_size_ratchet.py` `[PASS]`；`python tools/audit_deps.py` 零环。
回执贴完整 Windows 绝对路径。

**收尾**：提交 `feat(economy): 聚落面板空态文案——空块写明为什么空、去哪开`；回执追加 `docs/项目/交接/五线回执-组织与城建UI.md`（≤15 行）。

### O7【弱】出图场景登记

`tests/dev/settlement_view_shots.tscn` 已在 `stick-world/tests/dev/README.md` 的「其他手动检查场景」表里。
