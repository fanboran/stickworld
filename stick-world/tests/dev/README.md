# Dev 开发调试场景（dev_playtest）

> 用途：**手动体验**目标游戏状态（打击感/走位/战斗节奏），免去"启动→村庄→编队→跨图"手工流程。
> 定位：与自动化测试（unit/integration/smoke）互补——自动化验证"逻辑正确"，本场景验证"好不好玩"。
> **不进 CI**（run_all.sh 不包含）。

## 快速开始

本页这个场景是**给人亲手玩的**：窗口可见、带声音，由人自己起。
代理出图 / 带窗自检则一律经仓库根的 `tools/dev/shot.sh` 启动（不可见桌面：不占屏、不抢焦点、静音，
见 `docs/技术/教程/带窗出图.md`）——下文场景表里的命令都属于这一类。

```bash
# 一键直达遭遇战：3 人战斗班（跟随玩家）vs 4 敌人
godot --path stick-world res://tests/dev/dev_playtest.tscn -- --map battlefield --party 3 --follow

# 加压测试：5 人 vs 8 敌人
godot --path stick-world res://tests/dev/dev_playtest.tscn -- --map battlefield --party 5 --enemies 8 --follow

# 只进主街（默认）
godot --path stick-world res://tests/dev/dev_playtest.tscn
```

> **ESC 退回主菜单**：debug 构建下任意 dev 场景（含界面模板陈列页）按 ESC 弹
> 确认框，确认后回主菜单，由 `DevSceneEscape` autoload 实现
> （`modules/debug_gui/scripts/dev_scene_escape.gd`）。本地 ESC 语义优先：
> 有可见 StickWindow 时先关窗、模态栈开着时先退栈；确认框开着时 ESC = 取消。

## 参数

| 参数 | 默认 | 说明 |
|---|---|---|
| `--map <id>` | hd2d_street | 目标地图：hd2d_street / battlefield / road_a_b / village_b |
| `--party <N>` | 0 | 随行战斗班人数（战斗班预设，跨图自动携带） |
| `--enemies <N>` | 4 | 遭遇战敌方数量（仅 battlefield 生效） |
| `--follow` | 关 | 队伍自动开启"跟随玩家" |

## 游戏内操作速查

| 按键 | 动作 |
|---|---|
| Q | 切换建造/战斗模式（战斗模式左键挥砍） |
| 左键 | 战斗模式挥砍攻击；探索模式交互 |
| WASD/方向键 | 移动（Alt 切散步/奔跑） |
| E | 交互（取放材料/建造敲击） |
| H | 脱困 |
| 顶栏"编制" | 编制管理窗口（编队/职责/跟随/任命） |
| F5/F9/Ctrl+S | 快速存档/读档/存档面板 |

## 实现说明

- `dev_playtest.gd`：解析启动参数 → 实例化正式 GameRoot（零改动）→ 村庄生成战斗班（编队+跟随）→ travel 到目标地图（编队快照机制自动携带）
- battlefield 刷敌走 `initial_content.spawn_battlefield_enemies` 直达入口（战场已退役自动刷敌，dev 验证不进旅行链）
- headless 下自动 2s 退出（供 CI 验证场景可跑，不产生断言）

## 新增调试需求

需要新的"一键状态"时：在 `dev_playtest.gd` 追加参数分支（如 `--map mega_interior`、`--no-enemies`），保持 GameRoot 零改动原则；无法零改动时优先给 GameRoot 加**默认值安全的公开字段**（参照 `dev_enemy_count`）。

## 其他手动检查场景

### M0 主路—街屋空间灰盒

用 Godot 编辑器打开 `res://tests/dev/m0_room_blockout.tscn`，按 F6 运行当前场景。WASD 或方向键移动，从主路穿门进入 7 米进深的街屋；Esc 退出。也可由人从仓库根启动：

```bash
godot --path stick-world res://tests/dev/m0_room_blockout.tscn
godot --headless --audio-driver Dummy --path stick-world res://tests/dev/m0_room_blockout.tscn -- --check
godot --headless --audio-driver Dummy --path stick-world res://tests/dev/m0_room_blockout.tscn -- --check-traffic
godot --headless --audio-driver Dummy --fixed-fps 60 --path stick-world res://tests/dev/m0_room_blockout.tscn -- --check-crowd
bash tools/shot_3d.sh --scene res://tests/dev/m0_room_blockout.tscn
```

正常试玩有一位住户沿门洞左侧固定路线来回走。站在他前面会挡住他；退一步或靠门洞右侧让行，就能继续通行。进门后走到前墙内侧，双脚可见，墙仍会挡住角色，必须回到门洞才能出去。剖视随穿门进度双向变化，在门外经过不会触发。

`--check` 检查主路、前后墙碰撞、门槛折返、室内两侧脚底视线与出门复原；`--check-traffic` 用两只实体胶囊走主路迎面互挡和纵深错身、门洞迎面互挡和分流，再用试玩的固定路线复验挡路及让路。静默出图包含同机位下的单人路线和两人门洞让行。双人灰盒不验证人群规模、自动避让、屋顶与楼板，也不启动 GameRoot 或保存进度，不作正式 M0 街景验收。

**32 人街道探针**：打开 `res://tests/dev/m0_street_crowd.tscn` 按 F6，按原键位操控带金色描边的角色；普通双人灰盒不变。30 位行人按各自步速在街边四个区域间循环，每段重新选择落脚点，途中会绕开慢行者，到达后可能短暂停步。随机种子固定，方便复测。另两人是玩家和住户。玩家停在门前人流中时，靠门一排行人朝街心绕行。松开方向键即可观察。人流把角色挤偏时，先对准门洞右侧再继续向上。`--check-crowd` 要求玩家停留 5 秒时至少 3 名左侧行人越过玩家，中心间距至少为角色直径减 5 毫米。玩家进屋再返回主路后，每位行人须在 3 秒内走过 2 米。随后连续观察 24 秒，每人须再到达至少两个落脚点，至少两人完成停步再出发。

角色根据碰撞后的实际速度调节步频，起停和跑走切换使用不同的加减速阈值。纵深移动保留朝向，持续横移才翻身。`--check-crowd` 同时检查步态切换、转向、步速和落脚点差异。

同条件帧时对照（1080p、项目默认 30Hz 物理、关闭垂直同步、静音不可见窗口）：

```bash
bash tools/shot_3d.sh --scene res://tests/dev/m0_room_blockout.tscn --size 1920x1080 -- --crowd-bench=2
bash tools/shot_3d.sh --scene res://tests/dev/m0_room_blockout.tscn --size 1920x1080 -- --crowd-bench=32
```

`[m0-crowd]` 输出预热后用八向移动横穿、调整对准门洞并进出期间的 p50/p95/p99 帧间隔、超 16.67ms 帧占比、角色接触、进屋时间和行人位移。退出码 1 表示路线和位移未达探针要求，帧时只记录、不作跨设备硬门槛。没有正式街景的材质、天气、角色装备、模拟和固定验收机，不能拿此数字当成正式 M0 的 60 FPS 通过。

### M0 双层街屋

`res://tests/dev/m0_stairs.tscn` 保留 32 人街面。穿过门洞后立即右转，沿右墙向里上楼，从后平台左转进入二层。金色角色使用贴地胶囊，踏步下的连续斜面与平台相接。住户仍在一层往返，其他行人沿街循环。

楼板、侧墙按玩家穿门进度和实际脚底高度从前往后剖开。二层临街墙单独控制，站到楼上时保持剖开。剖视只改变渲染，楼板支撑和楼梯井边界始终参与碰撞。

```bash
godot --headless --audio-driver Dummy --fixed-fps 60 --path stick-world res://tests/dev/m0_stairs.tscn -- --check-stairs
bash tools/shot_3d.sh --scene res://tests/dev/m0_stairs.tscn --size 1920x1080
```

两条命令沿同一路线检查穿门、半坡停步、侧挡、折返、跨入二层房间、下楼和出门复原。出图命令额外记录沿途视角。

### M0 住户通勤

`res://tests/dev/m0_commute.tscn` 使用同一名蓝色住户，从二层床边下楼，穿过主路到左邻工坊，在工位劳动后沿原路返家。按移动键切回金色玩家，Tab 切换观察对象。住户按试块中的通行点走，遇阻等待，街面行人会向路中让行。

```bash
godot --headless --audio-driver Dummy --fixed-fps 60 --path stick-world res://tests/dev/m0_commute.tscn -- --check-commute
bash tools/shot_3d.sh --scene res://tests/dev/m0_commute.tscn
```

无界面检查用玩家在楼梯口挡路后移开，连续走两个班次，验证沿途高度、位置连续性、到岗和归家。出图走正常班次。

### M0 锯木坊

`res://tests/dev/m0_sawmill.tscn` 沿用通勤试块。蓝色住户每班加工一根原木。进门左侧取料，左后锯架锯解，右后刨台刨光，右前成品架交货。床位、站位、料架和机具共用场景坐标。实际到位才累计工时，运输中货物随人移动。工坊内镜头自动拉近。

金色玩家用 WASD 移动，到左前料架旁按 E 补满原木，到右前料架旁按 E 取走木板。Tab 切回住户。缺料或满架时住户在料架前等待。两架容量各三件，补料和取走模拟外部物流边界。订单读取 `config/economy/orgs.json` 的 `sawmill_shop` 工序，试块只维护本地货物数量，不写聚落存档。

```bash
godot --headless --audio-driver Dummy --fixed-fps 60 --path stick-world res://tests/dev/m0_sawmill.tscn -- --check-sawmill
bash tools/shot_3d.sh --scene res://tests/dev/m0_sawmill.tscn --size 1920x1080
```

无界面测试先核配方、离岗暂停和物料守恒，再跑四班。第四班分别验证远处按键无效、缺料停工、补料后满架等待、提货后复工与返家。测试在两架前放置玩家触发 E，住户全程自行步行。出图记录正常一班。

### M0 双人锯木班组

`res://tests/dev/m0_crew.tscn` 保留锯木坊的玩家操作。蓝色锯工先出门，绿色刨工跟进。两人共用楼梯和街面通行点，进坊后分走左右两侧。锯工取料、锯解，两人在工坊中间同时站定才交接木材。刨工负责刨光和入架，交货后两人依次回到各自床边。镜头跟随锯工。街面行人为两人让路。

```bash
godot --headless --audio-driver Dummy --fixed-fps 60 --path stick-world res://tests/dev/m0_crew.tscn -- --check-crew
bash tools/shot_3d.sh --scene res://tests/dev/m0_crew.tscn --size 1920x1080
```

无头测试在首班堵梯并延迟刨工到场，检查排队、交接前工序暂停、连续两班的物料守恒与归家。出图走正常班次。

### M0 两户与双工坊

`res://tests/dev/m0_block.tscn` 让红色木匠住在东侧单人住宅，独立出门到木器坊等料。西侧锯木坊存够两块板后，木匠穿过主路到成品架提板，搬回木工台配一锭铁备料，再带车料到组装架装成手推车。原料数量与中间品按 `config/economy/orgs.json` 的 `woodcraft_shop` 校验。玩家提板、跨坊发货各自计账。两户与行人共用同一条街，Tab 轮看木匠、锯工和玩家。玩家可在木工台旁按 E 补铁、在组装架旁按 E 提车。铁锭和成车各有一个存放位，成车提走且有铁时木匠才开始下一班。

```bash
godot --headless --audio-driver Dummy --fixed-fps 60 --path stick-world res://tests/dev/m0_block.tscn -- --check-block
bash tools/shot_3d.sh --scene res://tests/dev/m0_block.tscn --size 1920x1080 --timeout 360
```

订单测试先模拟玩家在木匠赶到前取光木板，验证空手返回、重新取货和离岗暂停。场景测试跟踪等料、携板过街、车料转运、整车产出和归家，逐步检查两坊库存守恒。跨街搬货沿住宅门外侧走，普通行人按转弯线换向，逐人记录最长单段用时与转弯次数。

街景回归入口为 `python stick-world/tools/dev/m0_check.py`，可追加 `crew block` 选跑班组和双工坊。追加 `delivery` 运行 `--check-delivery`，测试玩家在架边连按 E 和远处按 E，核对待提车、缺铁、补料、复工与两班成车去向。

### M0 原木补给

`res://tests/dev/m0_freight.tscn` 沿用双工坊。锯工缺料时，木匠从东侧木堆给西侧锯木坊补货。原木架与成品架容量独立。单趟能徒手搬完的小单直接走，大单优先领车。玩家提前按 E 提车后，木匠徒手往返。运量见 `m0_log_run.gd`，货堆和车斗按捆显示，实际数量以库存为准。

车轴和木匠共用固定曲线，沿曲线相隔车柄长度。每步分别检测车身和人体，任一遇阻即停，路通后续行。车轮按行程转动。试块使用有限本地货源，车身碰撞用轮轴处的圆柱近似。

```bash
python stick-world/tools/dev/m0_check.py bootstrap manual freight diversion
bash tools/shot_3d.sh --scene res://tests/dev/m0_freight.tscn --size 1920x1080 --timeout 540 -- --fast-warmup
```

`--empty-mill` 从空原木架开局。锯工到架缺料、木匠在木工台等板时，木匠先徒手送一批原木，再回木工台等板。两块板入架后，木匠照常跨街提板、备料和装配。`--bootstrap` 自动检查从空架到首车归家的全过程。

`--check-manual` 模拟玩家先取车，验证徒手多趟送齐。`--check-freight` 验证整车运输、堵路停车、送木复工和还车归家。`--check-diversion` 在卸货前补满料架，验证余货退回木堆。各场逐步检查物料守恒。出图可加 `--manual` 选择徒手，`--fast-warmup` 在备运前等比例提高物理频率与时间倍率。

### 其他调试场景表

分两类：**人要亲手点的**（下表标「人操作」的行）由人直接起可见窗口；其余出图 / 断言类场景自己会退出，
一律经仓库根的 `tools/dev/shot.sh` 起在不可见桌面上（不占屏、不抢焦点、静音）。

| 场景 | 用途 | 运行 |
|---|---|---|
| `skeleton_systems.tscn` | 【人操作】程序先行骨架灰盒验收台（logistics/skill/achievement/blueprint＋组织槽位板——占位表装载、CRUD/习得、机制守卫拒绝口径，一屏五列按钮触发、日志面板打印 Result；内容全占位） | `godot --path stick-world res://tests/dev/skeleton_systems.tscn`（人操作，不自动退出） |
| `test_ui_overlap.tscn` | 【人操作】HUD 部件两两不重叠检查（自 tests/integration/ 下沉：非 TestRunner 规范套件、不进任何 CI 清单；断言口径停留在 zone 制之前的老布局，结果仅供参考） | `godot --path stick-world res://tests/dev/test_ui_overlap.tscn --resolution 1920x1080`（人操作，不自动退出） |
| `verify_hud_zones.tscn` | HUD zone 落位与顶部跨度合同验收（多分辨率截图 + 断言：小地图/缩放条居中、不压顶栏按钮群与右上时钟、放大版展开）；出图 `temp/shots_b/` | `bash tools/dev/shot.sh res://tests/dev/verify_hud_zones.tscn` |
| `verify_minimap_battle.tscn` | 战场图小地图验收（宽度随地图自适应、双方阵营点红蓝可分、点位反映实际纵深）；出图 `temp/shots_b/minimap_battle.png` | `bash tools/dev/shot.sh res://tests/dev/verify_minimap_battle.tscn` |
| `verify_minimap_rebake.tscn` | 照片底图运行期重烘验收（低占用实时管线：昼夜拨档真链路 → 脏信号 → 防抖重烘换图；烘焙确定性/火柴人排除/排除根 visible 全程不被触碰）；出图 `temp/shots_b/minimap_rebake_*` | `bash tools/dev/shot.sh res://tests/dev/verify_minimap_rebake.tscn` |
| `probe_minimap_cull.tscn` | 烘焙剔除层诊断（实体 billboard 父节点链 / 排除根 layers 真值 / cull_mask=0 全空对照）——**烘焙再漏东西先用它定位**；出图 `temp/shots_c/` | `bash tools/dev/shot.sh res://tests/dev/probe_minimap_cull.tscn` |
| `probe_hud_bands.tscn` | 顶栏按钮群 / 右上时钟区实测矩形打印——`hud_zone_layout.gd` 顶部跨度常数的来源，**顶栏增删按钮后用它复测回填** | `bash tools/dev/shot.sh res://tests/dev/probe_hud_bands.tscn` |
| `probe_minimap_geom.tscn` | 小地图几何真值打印（横纵比例尺、各世界线落点、建筑真占地、实体落点）——**核对"位置/比例对不对"用** | `bash tools/dev/shot.sh res://tests/dev/probe_minimap_geom.tscn` |
| `probe_minimap_bake.tscn` | 小地图烘焙可行性（全宽取景整条街、隐藏天幕/背景排、关后处理 → 出"照片式"候选图）；结论与四条前提见脚本头注 | `bash tools/dev/shot.sh res://tests/dev/probe_minimap_bake.tscn` |
| `probe_armor_skin.tscn` | 装备皮肤 2D 画布四档对照（裸/布/皮/锁子并排；批渲染与矢量路径各出一张）；出图 `temp/armor_probe_{batch,vector}.png`；`STICK_BATCH_RIG=0` 切矢量路径 | `bash tools/dev/shot.sh res://tests/dev/probe_armor_skin.tscn` |
| `portfolio_shots.tscn` | 验收图集（主菜单/载入/街景/设置/建造/编制 + 顶部小地图区裁剪与放大版）；出图 `user://shots/` | `bash tools/dev/shot.sh res://tests/dev/portfolio_shots.tscn` |
| `audit_city_variety.tscn` | 城市多样性审计（与宿主同一生成链逐档逐 seed 实测《19-建筑规制与模块化拼接》§十一 指标：平均面宽/面宽分布/体量级合规/贴建率与间距/相邻雷同/一屏重复）；参数 `--tiers=hamlet,town --seeds=11,22`；退出码 = 四条硬指标的与——**改布局/选池/卡库后跑它，改造前后各出一份** | `godot --headless --path stick-world res://tests/dev/audit_city_variety.tscn` |
| `probe_projection.tscn` | 投影对账探针（包着攻城演练场，打 结构/单位 的 画布域→场景域→屏幕 三列对账表，判 A 双相机对齐 / B 落地 / C 左攻右守 / D 墙贯穿；带窗跑另出与对账表同帧的截图 `temp/probe/projection_lineup.png`）——**改相机、放置逻辑、攻城布局后的验收门**，契约见 `docs/技术/架构/场景与战斗/HD-2D坐标与投影契约.md` | `godot --headless --path stick-world res://tests/dev/probe_projection.tscn` |
| `probe_hud_gates.tscn` | HUD 顶栏组织门控探针（开局读锁定态 → 建军事组织 → 验证对应按钮点亮且示因恢复原文） | `godot --headless --path stick-world res://tests/dev/probe_hud_gates.tscn` |
| `city_tier_shots.tscn` | 八档城市街景批量出图（CityGen 现场生成 plan → 独立 HD-2D 世界摆街，与游戏宿主同一生成链；逐档逐 seed 沿街多机位截 1920×1080）；参数 `--out=<目录> --tiers=all\|hamlet,town\|none --seeds=11,22,33 --cams=3`；`--demand=6,30 --demand-tiers=townlet,city` 出合成需求街（验证「建筑数量决定街长」：6 栋的街短、30 栋的街长；配 `--zoom=0.5 --camx=0` 同机位对照）；`--focus=<卡名>` 改为逐个对准前排里该卡的建筑（新卡入库后的游戏内特写，产物名带卡名）；`--maps=all\|<map_id,…>` 出**游戏内真实街**（档与种子取自 Hd2dStreetMap，与进图同源）；`--camx=0,120` 固定机位（改前/改后同机位对照）；**改选池/摆街/卡库后的验收出图入口** | `bash tools/dev/shot.sh res://tests/dev/city_tier_shots.tscn -- --out=<绝对目录>` |
| `city_live_shot.tscn` | 玩家主街随建成生长的验收出图（与主街宿主同一条生成链 `CityGen.generate_from_city`：街心＝行政厅、两翼＝经济清单、每栋真实建筑都上街；三档清单逐档运行期 relayout——开局 2 栋 / +3 栋 / +8 栋——每档沿前排跨度取 1~3 个机位截 1920×1080；两种模式都自检：各档栋数 / 已有楼不挪位 / 前排卡已烘，`--check` 无窗模式另逐节点核对「重建后的场景树＝全新世界」；出图可复现——冻结胶片颗粒种子与云牌漂移，跨进程逐像素可比，`--freeze=0` 关）；产物 `temp/shots_c5/live_<档>_cam<i>.png`，对照图用 `tools/dev/contact_sheet.py` 拼；`--out=<目录> --zoom=1.0 --seed=N --freeze=0` | 带窗：`bash tools/dev/shot.sh res://tests/dev/city_live_shot.tscn --timeout 900 -- --out=<绝对目录>`；无窗：`godot --headless --path stick-world res://tests/dev/city_live_shot.tscn -- --check` |
| `hd2d_dof_probe.tscn` | 景深远焦起点数值探针（裸装配主街世界，倍率 1 / 0.8 / 0.6 / 0.45 / 0.3 / 2 各打一行：相机位置、远焦起点、天际线基线点 / 前排第一栋 / 第二排第一栋沿视轴的深度；`--check` 判三条——远焦起点 − 天际线点深度 六档相等、远焦起点在前排之后、光照域重写后同值，不过退出码 1）；**改相机取景 / 景深后的回归口** | `godot --headless --path stick-world res://tests/dev/hd2d_dof_probe.tscn -- --check` |
| `card_import_probe.tscn` | 卡图导入压缩选型的量测 + 出图探针（PB-10a）：把 `--cards=` 下的一组卡（albedo/glow/night）按生产装配摆上一条真实街（整座 `hd2d_world`：地面/光照/后处理/景深/相机全走生产），逐卡 `--zoom=` 各出一张 1920×1080 + 一张全街全景；同时打三类数——12 张 `.ctex` 的磁盘大小、加载前后 `RENDERING_INFO_TEXTURE_MEM_USED` 差值、真加载到的格式/尺寸/mip。贴图**走导入产物**（`load` res:// 路径）而不是生产解析器的工作区直读兜底——量的是 `.import` 参数；参数 `--cards=` `--json=` `--out=` `--tag=` `--zoom=1,2` `--lineup=0.5` `--only=<子串,…>` `--check`（自检：12 张可加载/尺寸对元数据（含 `process/size_limit` 缩放）/ctex 齐全/三通道格式一致/显存差值在格式理论 ±50% 带内）。推荐参数见 `tools/dev/card_import_template.txt` | 带窗 `bash tools/dev/shot.sh res://tests/dev/card_import_probe.tscn -- --cards=res://temp/pb10a/cards --json=res://temp/pb10a/cards.json --out=<绝对目录> --tag=A`；无窗 `godot --headless --path stick-world res://tests/dev/card_import_probe.tscn -- --check` |
| `city_variety_audit.tscn` | 城市街景体量与多样性审计（只读 plan 不渲染：每条街的栋数 / 平均宽度（米，1 格 0.42 米）/ 宽度与层数分布 / 功能种类 / 沿街覆盖率 / 相邻间距分布 / 单卡最大重复 / 最长同宽同层连续段 / 一屏内单卡最多出现次数）；`--ingame` 量游戏内 10 条真实街，`--tiers=all --seeds=11,22,33` 量八档，`--gen=<生成器脚本>` 换一版 CityGen 对照，`--out=<json>` 落数据，`--detail` 打印分布明细；**选池/摆街改动的前后对数尺** | `godot --headless --path stick-world res://tests/dev/city_variety_audit.tscn -- --ingame` |
| `unit_one.tscn` | 单套件快速跑（批跑一轮约两分钟，迭代单个 unit 套件用它几秒出结果）；`--suite=<tests/unit 下的套件名>` | `godot --headless --path stick-world res://tests/dev/unit_one.tscn -- --suite=test_city_gen` |
| `narrative_achievement_shot.tscn` | 叙事档案面板 + 图章墙验收出图（文本全来自真实事件管线：发射 EventBus 易手/战斗结算/接管 + economy 鸭型佳报 → 服务同码落档；图三走 collection 接管工厂真路径）；出图 `temp/验收截图/narrative_achievement/` | `bash tools/dev/shot.sh res://tests/dev/narrative_achievement_shot.tscn` |
| `world_culture_shots.tscn` | 战略图风格化三视图截图（L3 全图 + 地区特写 / L2 各地区 / L1 出生包与样本包，各有地形·政治两态，1920×1080）；分组 `WC_GROUP`=map/flags/races、文件名前缀 `WC_TAG`、输出目录 `WC_OUT`、特写倍率 `WC_ZOOM`；经启动器跑（带语法门禁 + 看门狗），出图 `stick-world/temp/world-culture/<tag>_*.png` | `bash stick-world/tests/dev/run_world_culture_shots.sh map <tag>` |
| `world_culture_memprobe.tscn` | 战略图渲染器内存 / 显存探针（裸装配一个视图、定住相机逐帧采样进程常驻内存与渲染显存，末行 `PROBE_SUMMARY`）；`PROBE_VIEW`=l3/l2/l1、`PROBE_POLITICAL`、`PROBE_REGION`、`PROBE_ZOOM`、`PROBE_FRAMES` | `PROBE_VIEW=l3 PROBE_POLITICAL=1 bash tools/dev/shot.sh res://tests/dev/world_culture_memprobe.tscn` |
| `world_culture_rebake_probe.tscn` | 政权 fill 重烘幂等探针（LUT 不变重烘，逐顶点变色数应为 0） | `bash tools/dev/shot.sh res://tests/dev/world_culture_rebake_probe.tscn` |
| `world_map_drill_shots.tscn` | 战略图**下钻路径**验收出图（照生产装配常驻 L1 / L2 / L3 三视图，1920×1080）：L2 地区政治层（政权 fill 是否越出 context 窗口）、下钻到非玩家所在省的 L1（不该有「你在这里」描边与玩家标记）、切回玩家所在省的 L1（恢复），每张一行 `SHOT …` + `DRILL …` 状态行；`WC_OUT` / `WC_TAG` / `WC_REGION`（下钻起点地区，默认 region_002） | `WC_TAG=w2c bash tools/dev/shot.sh res://tests/dev/world_map_drill_shots.tscn` |
| `world_map_cycle_probe.tscn` | 世界地图反复操作显存 / 节点探针（照生产装配常驻 L1 / L2 / L3 三场景，循环一种操作——开合 L3 / 切政治层 / 两地区交替下钻 / L2→L1 下钻返回 / 最小最大缩放来回——每轮末采样常驻内存、显存、纹理显存、节点数、孤儿节点数，末行 `CYCLE_SUMMARY` 判 FLAT / GROWING 并点名超限计数器；退出码 0 = FLAT、1 = GROWING；`PROBE_CYCLE` 选场景、`PROBE_N` 轮数、`PROBE_WARMUP` 预热轮数、`PROBE_LEAK=nodes\|tree\|tex` 自检钩子——故意泄漏时判定必须翻成 GROWING、`PROBE_SHOT_DIR` 非空时首轮在各视图露面处截图）；定住相机的稳态归 `world_culture_memprobe.tscn`，**改开合 / 下钻 / 图层开关 / 底图裁切路径后跑它** | `bash tools/dev/world_map_cycle_probe.sh`（五场景连跑 + 出图 + 首轮截图 `temp/shots_w2/shots/`）；单场景 `PROBE_CYCLE=drill bash tools/dev/shot.sh --timeout 900 res://tests/dev/world_map_cycle_probe.tscn` |
| `world_culture_unit_check.sh` | 单元层整批跑 + 完整性对账：结果行数须等于登记套件数、无套件装载失败、无失败用例——批量运行器对解析失败的套件不出结果行、不计失败、汇总仍报全通过，这里补一道对账 | `bash stick-world/tests/dev/world_culture_unit_check.sh` |
| `equip_items_shot.tscn` | 背包·角色屏 / 容器窗口验收台：出三张 1920×1080 到 `temp/shots_equip/`（总览 / 悬停一件武器的详情 / 容器窗口），并用真实输入事件跑点击链自检（行左键穿上、装备格点卸下、右键指派与取消、关闭钮、容器两侧转移、容器窗口有遮罩 / 两栏栏头 / 关闭钮关窗；每项一行 `[OK]`/`[FAIL]`，有 FAIL 退出码 1）——**改背包界面或容器窗口后跑它** | `bash tools/dev/shot.sh res://tests/dev/equip_items_shot.tscn` |
| `item_quality_shot.tscn` | 物品品质三档出图（背包列表的品质纸签 + 立绘上的护甲外观 + 容器窗口品质行）；出图 `temp/item_quality_inventory.png` / `temp/item_quality_container.png` | `bash tools/dev/shot.sh res://tests/dev/item_quality_shot.tscn` |
| `settlement_view_shots.tscn` | 聚落管理面板五视图验收出图（完全体样板经济下组织 / 生产 / 城市 / 库存 / 总览各一张 1920×1080，每张打一行绝对路径）；出图 `temp/shots_org/`，`--out=<绝对目录>` 改输出目录；`--smoke` 配 headless 只建五个视图不出图（页空 / 页被锁 / 内核未初始化任一出现 = 退出码 1）——**改聚落面板后跑它** | `bash tools/dev/shot.sh res://tests/dev/settlement_view_shots.tscn` |
