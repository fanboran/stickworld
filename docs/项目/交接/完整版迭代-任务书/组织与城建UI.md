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
- 观感遗留：建造页的街景条上每栋楼只有几十像素宽、点不中，面板下方约四成留白，「这一页怎么用」是整段文字；
  没有「现有建筑为什么有 / 下一步能建什么」的清单。
- **O4 施工与筹建的时间预期已完成并提交**（`0b7752a1`）：施工估算与真推进共用同一单步函数
  （`sim_construction_eta.gd`），`api.build_eta` 给折合小时（-1 推不动 / -2 排队）；队列条总进度旁、
  街带工地块、筹建读条的悬停都带预期。第八个套件 `test_settlement_eta` 6 条 23 断言；八个套件全绿、
  棘轮与依赖审计 PASS。回执见 [五线回执-组织与城建UI](../五线回执-组织与城建UI.md)。
- 已定口径（创始人）：拼装件留展示位，不出填充入口。
- **面板现行排印口径**（后续任务照此，`tests/unit/test_settlement_ui_tokens.gd` 逐页守着）：字号阶梯 = 全局 Token 四档
  （面板 1560×880）；清单行取 `ROW_H`、行内成员垂直居中（`settlement_type.gd` 的 `row` / `mid` / `cell`）；放不下写一句话
  要点、整句在悬停，面板内不裁字不出省略号；按钮文案任命 / 撤下（在编槽行内操作位写「调配」）；
  `tests/dev/org_civic_shots.gd` 按节点名驱动（`Card_house` / `CityStrip` / `FloorOpen` / `FloorGo` 等），改名要同步。

## 任务

### O2【强】建造页重做成「现在有什么 → 下一步建什么」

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

### O4【中】施工与筹建的时间预期（O2 之后）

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

### O5【中】室内产线视图 → O6【中】操作反馈（**范围待 O3 定稿出图后按图定**）

读码核实的现状：这两项的主体也已经在——

- 室内产线：街带上点建筑块 → 建筑详情（`settlement_building_detail.gd`）= 剖视图 + 软装逐座装拆 + 加层六环节 + 产线配置（所驻组织的
  逐道工序行，与生产页同一张厂卡 `settlement_line_rows.gd`，每道工序带「运转中 / 缺原料 / 槽位空置…」的态）；剖视图里工序岗的人点
  站到他的设备格上（`settlement_city_model.gd::work_dots`）。
- 操作反馈：`settlement_panel.gd::notify(text, kind)` 在页签条右端出一条自动淡去的行内提示（全模块 8 处调用，**全是拒因 / 警示**）；
  页签角标报各页要紧数（停摆 / 堵 / 缺料缺工红、新呈报琥珀、在办施工中性）；api 有 `organization_ready / building_completed /
  production_stalled` 等差分信号。

所以剩下的是打磨而不是新建：O5 = 剖视图上哪台设备停了一眼看不出、点设备格能不能跳到那道工序（以 O3 定稿图为准）；
O6 = **成功**反馈（被改的那一行闪一下 + 一句结果）与提示里的直达入口（失败时点提示直接跳到能解决的地方）。
O3 并入后主协调看五视图原尺寸图，把这两项按图改到文件级再派。

顺带一处皮肤合规：班组卡 `modules/formation/ui/squad_card.tscn` 的根节点是裸 `PanelContainer`（`squad_card.gd` 直接继承 `PanelContainer`），
不是手绘面板——手绘控件族是全局唯一皮肤。做法：`squad_card.gd` 改为继承 `ui_global/scripts/sketch/sketch_panel.gd`，`_ready` 里先调
`super()`，场景根节点按需写 `tone` / `compact`（卡内文字是浅色，面板保持深色）；验收台 `tests/dev/verify_squad_card.tscn` 现在报
「SquadCard 未装配」，先修好它再出前后图确认观感（卡内的状态徽标 / 缺陷提示已经是手绘面板）。

### O7【弱】出图场景登记（**已完成**——主协调顺手登记，不烧代理）

`tests/dev/settlement_view_shots.tscn` 已在 `stick-world/tests/dev/README.md` 的「其他手动检查场景」表里。
