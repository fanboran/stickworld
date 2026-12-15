# HD-2D 街景系统

> **状态：旧街景框架实现记录（占位）。** 按 M0 街景重启口径，本档描述的运行时与旧角色宿主（`char_rig_3d`）均不作新街景的设计基线，仅留踩坑备查；重启后整份重写。
>
> **定位**：旧 HD-2D 场景图的运行时技术记录。八方旅人式呈现：3D 场景 + Blender 烘焙卡 + 2D 逻辑角色经关节烘焙（`char_rig_3d` 预烘关节贴图→全局 MultiMesh）站进场景。
> 原型可行性论证与烘焙管线见 [`2.5D与HD-2D可行性.md`](../../参考/2.5D与HD-2D可行性.md)；本文写**运行时系统**怎么设计、为什么。
> 背景分层、LOD、大气单一真相源与 BackdropSolver 的契约见 [`HD-2D纵深分层.md`](HD-2D纵深分层.md)。
> 场景图（卷轴地图）整体架构见 [`场景与战斗架构.md`](../场景与战斗/场景与战斗架构.md)。

---

## 一、是什么

当前**全部游戏内地图的呈现形态**：主街（hd2d_street）、算法村（village_b）、L1 城邦聚落（l1_settlement_00~07，与主街/村B 共用参数壳 `hd2d_layout_map.tscn`）、城郊战场（hd2d_battlefield，特化脚本专属 tscn）与城外资源图（hd2d_resource_w/e，共用 `hd2d_resource.tscn` 壳）为 HD-2D 图；道路/守城/森林/室内/L1 聚落与 battlefield_2d（dev 空旷演练场，不进旅行链）仍是 2D 旧图（旧图清单与规格出处见 [`功能差距与在库原型.md`](功能差距与在库原型.md)）。

三个组成部分：

```
Blender 离线端（tools/blender_buildings/）        Godot 运行时端
├─ buildings.py 27 装配器 → 烘建筑卡              ├─ modules/hd2d/scenes/hd2d_world.tscn  3D 世界（卡+地面+光照）
├─ props.py 94 件 → 烘道具卡          ──卡库──→  ├─ modules/hd2d/scripts/（hd2d_world 门面 + 职责组件 + char_rig_3d）
│                                              ├─ Hd2dMapBase 系宿主（world 侧，MapBase 子类）
└─ city_layout.py 规模档布局算法                  └─ 布局 JSON ←── export_city_layout.py

> **正式化**：3D 世界场景与卡资产已从 `tests/dev/proto_hd2d/` 迁入正式模块
> `modules/hd2d/`（api.gd 契约 + scenes/scripts/shaders/assets 四类目录）；以随包镜像 `modules/hd2d/assets/tex/`
> 为准（预览模式 `STICK_BAKE_PREVIEW=1` 才让烘卡机产物 temp/ 优先），新机器 clone 后不跑 Blender 也能玩。
> **职责拆分已落地**：`hd2d_world.gd` = 编排门面（`_build_world` 世界装配/solids 数据/相机
> 数学/组件接线），职责组件在 `scripts/`——子目录 `cards/`（卡呈现）、`placer/`（摆街）、
> `ground/`（地面）、`walls/`（城墙）、`char_stage/`（角色舞台）、`clouds/`（画布云牌）、
> `depth/`（纵深：层序 Stage 模型 / 大气单一真相源 / 野外 matte 背景 / 远场剖面）、
> `sky/`（天幕天体）、`diagnostics/`（CLI 出图 harness 与调试辅助线，工装只在此、不进生产路径），
> 平级组件 `hd2d_minimap_baker.gd`（小地图烘焙）与 `hd2d_light_rig.gd`（光照档/后处理）；
> 组件经门面回引 `w` 互访（模块内部自由域）；运行期诊断 print 一律 `STICK_HD2D_VERBOSE`
> 环境门控；分工与出入清单见 git 历史（HD-2D 架构正式化）。
```

主街这张图的完整结构解剖（分层坐标 / 构图三钉 / 摆街数据流 / 光照档）见 **§六**——改布局、构图、背景前先读。

## 二、关键设计

### 2.1 卡与落位（hd2d 卡域：门面 `_cards/_props` + cards/placer 组件）

- 建筑卡 = Blender 正交相机（yaw 0°/tilt 26°，与游戏 3D 相机同角度）烘的透明底 PNG + glow 层。卡是 QuadMesh 贴图，**写深度**参与遮挡，吃伪法线光照。
- **台基不烘**（创始人）：地面灰白台基在烘端不生成（`buildings.py PLINTH_ENABLED=False`），接触阴影踏面同步剥除、整楼按实测最低点下沉贴地。引擎 `base_cut` 改口径：**alpha 扫描卡底透明留白**（同 `_prop_bottom_pad`，PAD≈10px 不沉墙脚会浮空），下沉后墙脚回到与台基时代同一条基线，接地影 blob（固定 `BSHADOW_Z`）不用动。
- **地面占地随卡导出**：`cards.json` / `props.json` 每条带 `footprint: [宽格, 深格]`（贴地顶点实测，排除出檐悬挑）。宽度档规则（创始人拍板）：**新增档位一律 2 格整数倍**，存量 4/6/8/12/16 档保留不动。
- **卡库 meta 字段契约**（cards.json / props.json 同构；烘焙端产出，`hd2d_world.gd` 装进 `_cards/_props` 字典；自然物卡全部待重建，`nature.json` 暂为空数组）：

| 字段 | 含义 |
|---|---|
| `card` | 卡名（建筑 `def_w<格数>`，道具为件名） |
| `def` | 装配器/件名 |
| `cells` | 宽度档格数（仅建筑；新档一律 2 格整数倍） |
| `px` | 卡像素尺寸 |
| `zoom` | 烘焙像素/世界单位（2x） |
| `units` | 卡画面投影宽高（世界单位，**含出檐**——落位/剪影排布用，不是占地） |
| `anchor` | 画面中心对应世界点（卡底贴地落位用） |
| `footprint` | **地面占地 [宽格, 深格]**：贴地顶点（z≤8px）实测、排除出檐；1 格=32（cards.json 烘焙记账口径，格数与引擎一致）。引擎 `_building_solid_rect` 已消费（占地带/碰撞墙） |
| `footprint_off` | **占地原点 [dx格, dz格]**：dx 相对卡面（剪影）中心、dz 相对墙脚基线（引擎钉在落位 z 的卡底内容行），正 dz 朝相机；引擎已消费，旧 JSON 缺字段回退=居中+从墙脚向后（口径详见 §4.4） |
| `footprint_full` | **全模型占地 [宽格, 深格]**（不过滤高度，含屋顶出檐）：碰撞/紫带**深度**口径——墙脚贴地实测对大屋顶建筑只是 1~3 格窄条；引擎深度取 max(全深, 2格)，带后沿不越过深端行走界（§4.4） |
| `glow_mats` | 参与自发光层的材质名清单 |

- 卡落位按 `cards.json` 的 anchor（画面中心对应世界点）；道具按**卡底贴地**公式（否则卡底入地）。
- 组合卡（卡名 `shell_<材质>_c_<配方>_v<变体>_w<格>_<开口>`，块组合装配器产物）条目在上述公共字段外另带
  `recipe`（配方名）/ `variant`（变体号）/ `blocks`（逐块摆放事实）/ `parts`（部件实做表）。
- **卡库目录按卡名分流**（随包镜像）：功能卡（卡名不含 `_c_`）住 `proto25d/cards/`，组合卡住 `proto25d/composed/`（独立 submodule，带自己的 `cards.json`）；烘焙工作区不分流（`temp/proto25d/cards/` 混放全量）。分流判据只在 `Hd2dAPI.card_rel_dir()` 判一次，贴图与清单都走它。
- 元数据 JSON（cards.json / props.json）**随包入库 tex/**，加载以 `res://…/tex/` 为准（预览模式才先找烘焙工作区 `temp/`）——新机器 clone 后不跑 Blender 也能玩。建筑卡清单读两份合并（`cards.json` + `composed/cards.json`，卡名去重先到先留，`Hd2dAPI.load_card_meta()`）；组合卡子模块没检出时只出功能卡，不报错、不出空楼。

### 2.2 摆街数据的三种来源（优先级从高到低）

- **宿主运行时生成（游戏内一律此路）**：布局图共用一张参数壳（`layout_name` = map_id），宿主进图时把 CityGen plan 注入 `layout_data`——确定性种子多局一致，无中间文件。布局来源两种：
  - **玩家主街（hd2d_street）读聚落经济清单**：单一真相源＝`EconomyAPI.get_city_layout()`（只经 economy 的 api.gd 读）。`CityGen.generate_from_city(左翼, 右翼, 种子, 街具集, 厅, 档)`——街心＝行政厅，两翼按清单序由内向外贴着排（间隙恒为保底间隙，不留随机空档），**每栋真实建筑都上街**：不做同卡去重、不舍弃。选卡（`city_gen_cards.card_for_runtime`，经济类型→场景家族→已烘卡，逐行带「缺哪张卡」注释的显式兜底表接住没有专属卡的类型）**限该档选池**：候选只取 `ZONE_POOLS[档]` 六区合并名单里的卡（组合卡只从选池上街；池内该族一张不留时退回全库功能卡与单块壳体卡）；外观层数＝经济层数 + `hash(座号)%2` 的起伏（同座楼稳定，行政族不抖，加层只会换更高的卡）；邻楼按相似度分级回避（同卡 ＜ 同材质同层 ＜ 同材质或同层 ＜ 都不同，取最高非空档）。街宽＝自然跨度＋墙留边，且不低于 townlet 名义街宽（**为什么街宽要有下限**：开局只有两三栋时街道仍是街道，不是两栋楼夹一段野地）。**楼是建出来的**——开局街上只有经济预置的楼，清单变了（楼落成 / 加层 / 读档）就重新生成并做**运行期重建**（§2.3）。生成器增量稳定：清单往外多一栋，已有各栋的卡与位置不变。
  - **村B / L1 聚落按档位表铺**：`CityGen.generate(tier, hash("city:"+map_id))`，档位查宿主 `SETTLEMENT_TIERS`（村B 默认 townlet）。行政槽/推挤/墙线推导等算法口径见 §三点五。
- **布局 JSON（proto 开发链路）**：`export_city_layout.py` 导出 `hd2d_layouts/<名>.json`（def→卡映射、x 中心化、同排推挤），proto 直跑 `--layout=` 读取；游戏内不走 JSON。
- **手摆常量（原型兜底，游戏内不触发）**：FRONT_ROW/PROPS/NATURE_SPOTS（出生村语义翻译），仅无布局时生效。
- 消费映射：前排=plan row0；**背景三层**：bg1=plan row1（布局后排第一排，整排上台面同高基线）、bg2=plan row2（**纵深错层到第二层基线**——两排压同一层会让卡面在同深度互相穿插，错层后读作远近两层天际线）+ 其余缝补件、bg3 吸缝补洞把地平线遮死；末层（第三层）楼根=地平线基线，地面远端 far_z 取同一常量（同源对齐）；手摆主街无 plan 背景时 bg1 走主题段自由铺兜底。
- **卡库资源检索链**：`Hd2dAPI.asset_paths(工作区相对路径, 镜像相对路径)`（元数据的两份同名文件用 `meta_json_paths(rel)`，即 `asset_paths(rel, rel)`）——**默认随包镜像 `modules/hd2d/assets/tex/` 优先 → 烘焙工作区 `temp/`**；设环境变量 `STICK_BAKE_PREVIEW=1` 进入预览模式，两条反过来（烘完还没入库，先看效果）。贴图两候选的镜像子目录按卡名分流（`card_rel_dir()`：组合卡 `proto25d/composed/`、功能卡 `proto25d/cards/`），工作区候选恒在 `temp/proto25d/cards/`（工作区不分流）。元数据（3D 世界加载卡/道具、CityGen 布局生成的卡宽/道具占地）与贴图（`hd2d_world._tex_abs`、`hd2d_cards._card_image`）共用这一个开关、同一检索序（「谁优先」只在 `Hd2dAPI` 判，两条链都走它的 `load_card_meta` / 检索链）。各检出里 gitignored 的 `temp/` 常是旧的，所以不让它默认遮住镜像；默认模式下两份清单都在而内容不同会 `push_warning` 一次。断链（两份都缺）会让 CityGen 退回硬编码近似宽表并静默过滤掉未列名的卡（整族消失），改动时两侧必须同时校验。

### 2.3 宿主（MapBase → Hd2dMapBase → Hd2dStreetMap）

继承链三层：`Hd2dMapBase` 承载全部 HD-2D 图共享的宿主机制（本节所列相机镜像/昼夜/角色进 3D/碰撞映射/出口等），`Hd2dStreetMap` 只做城邦布局图特化（map_id → layout_name/city_tier 解析、CityGen plan 注入、按布局收界；玩家主街另订阅经济清单并做运行期重建），资源图/战场图（Hd2dResourceMap/Hd2dBattlefieldMap）直接以 Hd2dMapBase 公共机制运行。

- **相机镜像**：3D 正交相机每帧镜像 2D CameraRig 的 x 与 zoom——1/4 区域跟随、顶栏居中、边缘滚动、中键拖拽、滚轮缩放全部在 CameraRig 上驱动。**为什么**：CameraRig 是全部相机操作的单一入口，3D 侧只做镜像；自己钉死玩家 x 会让手动操作全部失效（踩过）。
- **昼夜**：读 `WorldState.game_time`（单位=小时 0~24，EnvironmentSystem 写入），6:00/19:00 切 `_apply_light("day"/"night")`。2D 的 CanvasModulate 够不到 3D 场景，必须自己挂。
- **月夜档（创始人定稿：月光在 Blender 里烘亮）**：夜观感主体是**夜版卡**——烘卡端每卡多烘一张 `<卡>_night.png`（亮冷蓝月亮方向光 + 低夜环境，窗/火/水晶自发光直接烘进 albedo，建筑/道具两库全量；月亮必须从**正面高角度**斜打，背面打光会把正立面全留在阴影里）；运行时 `card.gdshader` 的 `night_mix` 整卡切换（夜版缺失回退日版），`night_comp` 用 EMISSION 把烘卡亮度补回 ≈1.0（夜间场景光按地面/角色需要给暗档冷光，不许再压卡）。三条配套口径：① **夜雾删掉**（后景/远处"纯黑"的元凶是近黑雾色+后景吃满雾程；层次交给后景分层染色 + 远焦 DOF）；② 场景月亮方向光只给 0.15 能量、盘面张角缩到 2°（`sun_angle_max`，默认 30° 的巨大盘会被远焦 DOF 糊成斜光带）；③ **窗光去黄 + 半透明发光**——glow 染色暖白 `CARD_GLOW_TINT`、能量降档；夜版发光**不是整块换发光片**，而是 copy 原材质后在 Material Output 前插一枚 **Mix Shader**（原表面占 1-FAC、Emission 占 FAC，字面半透明——Add 加法会把暗原材质淹没成平光块），玻璃的月光反光/框格透出来（窗 FAC 0.65/火 0.85/水晶 0.7）；**道具库裸 `glass` 是井口/水面占位材质**（well 井口、trough 水面），不进发光名单（否则井口烘成白圈），街具灯头走 `glazing_win`/`clear_glass`；后景窗光按 `BG_GLOW_RATIO` 低档点缀（后景卡登记进 `_bg_card_mats`），街灯降饱和降能。
- **边界自适应**：布局驱动模式按布局街宽收 map_left/right（±(半宽+30) 格，墙外留半屏野地）。
- **运行期重建（玩家主街；入口 `hd2d_world.relayout(plan)`）**：主街订阅 `EconomyAPI.building_completed` 与 `settlement_changed`，每次只比清单指纹（各翼 类型:座号:层数 + 厅层数），没变不动；变了 → `generate_from_city` 重算 → 3D 街景 `relayout` → 宿主侧收口（`map/hd2d_relayout.gd`）→ 发 `city_relayouted` 交 GameRoot。**为什么双路订阅**：`building_completed` 是差分信号，游戏时钟路径的 tick 不冲刷差分，只订它正式对局里不实时。**relayout 清场的范围怎么划**：只清上一次按布局搭出来的东西、逐项记账（布局场景域 `placer/hd2d_layout_scene.gd`）——楼卡/背景排/布局道具/地面件/城墙/内景层整组清掉重搭；卡材质账本与门前径/道具实心/杂物占地/地面条带四本账只摘掉上次追加的尾段；角色、相机、天幕、云、环境灯光不归布局管，原样不动。街心恒在原点、已有楼不挪位，站在街上的角色看不出脚下的街变过，只是外圈多出新楼。宿主侧收口：重收地图边界、换新碰撞墙/城门传送带/出口触发器、已在场实体的行走约束、占地网格按新布局封锁、并进城内的野地清场、站进新楼楼基带的人挪到带外。GameRoot 收到信号后收相机与小地图边界、小地图底图重烘、plan 物化补增量（`ConstructionManager.sync_plan_buildings`：新楼补物化、已在场的实体不重建，见 [建筑与聚落.md](../场景与战斗/建筑与聚落.md) §4.3.5）。存档不新增字段——清单本身在存档里，进图现算。
- **出口**：东西村口 ChunkTrigger（纯代码创建），旅行链注册在 game_root。
- **设施门控**：`supports_village_facilities()`=false 跳过 2D 建筑设施（仓库；旧程序化资源点已撤除）；`wants_villager_npcs()`=true 照常生成村民——两个门控分开，因为村民不需要 2D 建筑也能活动（见 2.6）。
- **建筑宿主**：`_setup_building_hosting()`（_ready 尾部）装配 `PlacementGrid`（duck 属性 + WorldAPI 子节点名双契约，覆盖整图含负 cell）、把 3D 前排建筑/杂物/城墙带登记为 blocked（玩家建筑不叠街景）、推导 `building_baseline_offset`（楼排墙脚线中位）与逐格 `get_building_baseline_at`（建造范围压到哪栋楼卡就站那栋的 foot 线——预览/工地/成品与 3D 邻居同线；foot = 516 + z×24，实测 530~574）、补 `BuildMaskLayer`（工地占位/进度条挂载）——建造菜单→选址→占用→落位链在本图全通。建筑视觉为过渡态：2D 程序化外观叠画在画布层（画布在 3D 之上），3D 卡视觉随 plan 物化（10.2）替换。

### 2.4 角色渲染：2D 逻辑 + 3D 视觉（char_rig_3d.gd 关节烘焙）

**为什么**：角色浮在 2D canvas 上永远盖住 3D（无遮挡/无接地/无纵深），且 2D 画布坐标与 3D 投影速度不一致（跟手框错位的根因）。定稿：**逻辑留 2D（物理/输入/AI 不动），视觉进 3D**。

**机制（char_rig_3d，2026-10-10 创始人观感验收通过；前身整卡烘焙——每角色 SubViewport+回读成卡——已整体退役）**：每实体一个宿主持真 StickmanRig（Skeleton2D + AnimationTree + 程序化叠加），藏在隐藏 CanvasLayer 里只解算不绘制；晚优先级 `_process`（1100 = rig 推进(0) 与俯仰叠加(1000) 之后，写序铁律）读 rig 实建矢量部件节点（`sprite_*` 容器），每部件**一对行（描边+填充）**逐行写进 `char_direct_buckets` 的全局 MultiMesh（几何两遍，见 §2.5），填充遍内按画布树序（腿→躯干→颈/头→臂）。**写段官方 setter 全程**（set_instance_transform/color/custom_data 紧凑行制：帧戳游标追加+尾部退化清隐——裸 buffer 手打包布局无引擎保证，是历史事故源，禁用）。

- **贴图由引擎画布光栅化器预烘**（char_joint_atlas）：rig 同款 Line2D 圆头线段/40 边圆画进一次性 SubViewport 回读成白色胶囊/圆图集（RGB 恒白、形状在 alpha，实例色染描边白/填充身体色）——观感与画布渲染同源；格位 4px 量化（宽度变化只换贴图像素不换 UV），宿主按宽度指纹懒触发重烘；格位表与贴图**原子发布**（重烘期间宿主用旧套零错配帧）。
- **血条 = char_bar_atlas 原版驱动镜像图集**：你逐值微调的 HealthBarIndicator 以驱动镜像画进共享视口（同一 apply_bar_state 协议，30Hz 回读），3D 面片贴头顶锚点。
- 武器/盾：读武器场景 Sprite 贴图 + GripPoint 补偿挂手骨，贴图分桶 quad（ZB_WEAPON 恒在身体之上——原版树序「武器盾盖头」）。
- 尸体：死亡动画播完停尾帧 + 插箭，实体淡出期 `set_master_alpha` 压实例色 alpha（透明混合单桶，不换桶）。
- 接地影/劳作条/接管四角框为独立 3D quad，随宿主走；渲染帧插值（#9）：位置物理刻双缓冲 + 渲染帧分数插值。
- feed API（set_world_pos/set_anim/set_weapon_type/set_stance_anims/apply_health_state…）由 `hd2d_map_base._sync_character_render` 逐帧驱动。
- **装备皮肤**：实体 `get_equip_skin()` 的护甲档 spec 经 `char_rig_3d.set_equip_skin` 落到隐藏 rig 的 `sprite_armor_*` 部件（`stick_rig/scripts/stickman_armor.gd`），换装后重收集可见件并强制全写。关节图集**恒含全量护甲格位**（全场景共享指纹，档位间不重烘）；护甲行排在身体行之后（覆盖序），behind 件（头盔壳）排在身体之前只露外圈。
- **引擎级约束（沿自整卡烘焙时代的实测，仍然有效）**：spatial 管线采样画布 RT 会在细亮线两侧逐通道色散（引擎/驱动层缺陷，不可修）——一切画布→3D 的纹路必须走「视口渲染→get_image 回读→ImageTexture」绕行（关节图集与血条图集同此口径）；画布视口 msaa_2d 必须关（同源色散，见下 msaa_2d 段）。

### 2.5 剪影描边口径（几何两遍）

创始人定稿口径：**白描边只包整体剪影外轮廓，内部零描边**（肘/膝/臂身交界都不出线，肢体靠剪影读形）——与 2D 画布路径（矢量/批渲染/crowd）同一语义。**武器全场景无描边（创始人全游戏口径）**：武器桶只写武器贴图行，无 stroke 格位。

**实现 = 几何两遍（裁决#24）**，照抄画布 `stickman_skeleton` 的「全局两遍」语义（所有描边层压底、所有填充层置顶）：

1. **每部件一对行**：描边行（同容器变换 × 加宽胶囊格位——线宽 +2×eff / 圆半径 +eff，格位居中契约保证环与填充同心；白色实例色；`ZB_STROKE=-0.06` 沿 26° 法线垫后）+ 填充行（真色，zb=0）。`depth_draw_always` 下正交沿法线视角**视深 = 屏高线性函数**（同卡面部件屏内重叠必等深）⇒ 同角色填充恒比描边近 0.06 → 深度缓冲天然实现「填充盖描边、只在剪影外轮廓出线」＝画布 z=-1/z=0 层序的 3D 等价物。zb 沿法线无屏内位移（纯深度语义）；跨角色间距（~0.3+）远大于 0.06 ⇒ 前角色连描边整体压后角色（画布 y-sort 等价）；被建筑遮挡照旧走真深度，无需任何遮挡块。
2. **两桶双刀抗锯齿**（同款 shader、不同 `edge_cutoff`）：描边桶 0.004 保留外缘 ~1px 软过渡（白对场景 AA）；填充桶 0.5 **硬切边**——填充边缘即描边内边界，图集对屏幕 ~5× 过采样（minification 恒吃 2~3 级 mip）下直通 alpha 的软坡叠在白描边上会显 2~3px 灰白镶边（关节白线/「mip 泛白」的机制），切在 0.5 等覆盖率线上后内边界 crisp、残余坡宽 ~1 屏幕像素＝恰到好处的 AA。cutoff 只作用于贴图 ramp（`t.a`），尸体淡出压实例色 alpha 时形状不提前蒸发。
3. **描边宽补偿**（画布 `outline_world_width` 同款口径）：eff = max(2.0 rig px 设计世界宽, 1.0 屏幕像素下限 /(0.35625×zoom))——屏上 1 rig px = 0.35625×zoom 屏幕像素。`hd2d_world.set_cam_zoom` 推给桶 `update_outline_eff`，宿主按 0.5 rig px 量化档监视，跨档才重报图集规格（格位 4px 量化下多数缩放不换格位尺寸，零 UV 闪变）。

**HD-2D post 通道运行期关所在视口的 msaa_2d（hd2d_world 进树时改、_exit_tree 恢复）**：
post（post_hd2d.gdshader）经 hint_screen_texture 整屏拷贝背缓冲，工程级 msaa_2d
开着时逐通道错采样——全屏 RGB 色散，草地噪点/血条镶边即此（细白线处才肉眼
可见）。HD-2D 场景内 3D 抗锯齿走 msaa_3d 不受影响；纯 2D 场景不经 hd2d_world，
工程级 msaa_2d=2（2D 路径抗锯齿生命线，测试金丝雀锚定）保持不动。关节图集/
血条图集的烘焙视口同理必须 MSAA_DISABLED（画布组缓冲直读出彩散）。

**火柴人渲染踩坑备查**：
- 骨架渲染是**全局两遍**（stickman_skeleton.gd，画布语义——3D 关节烘焙路线经 §2.5 几何两遍直译）；武器/盾相对 z=+7 盖全身肢体（weapon_mount）。
- 渲染双路径：MultiMesh 批渲染（`render/batch_rig` 工程设置，默认开；环境变量 `STICK_BATCH_RIG` 强制覆盖）vs 矢量 Line2D 路径——3D 宿主读实建矢量节点，强制 `STICK_BATCH_RIG=0`。crowd 桶（`render/crowd_renderer` / `STICK_CROWD`）同款"描边先画、填充后画"语义（y 分带内）。
- 描边宽 zoom 补偿（屏幕像素恒定，`Skeleton.outline_world_width`）三路并存：矢量 `stickman_rig._update_outline_zoom`（改 stroke 几何）、批渲染 `StickmanBatchRig.set_outline_width`（重烘预烘局部变换）、crowd `CrowdRenderer._refresh_outline_zoom`（重烘静态共享表）；3D 关节路线 = 桶 `update_outline_eff` → 图集加宽格位重烘（§2.5 第 3 条）。
- 体色常量 `Skeleton.DEFAULT_BODY` = 深灰紫 (0.156,0.156,0.182)——经直方图核实与旧版逐像素一致，别再怀疑它。

### 2.6 碰撞模型（get_solid_rects → HD2DSolids）

- **建筑=地基带**：x=建筑格宽，y=行走带后段到建筑基线外扩 1.4 格。不是贯穿全街的竖墙——街上可从建筑前景自由通行。
- **道具/岩石/矿=点障碍**：碰撞只在自身纵深带附近（z→y 窄带），可绕行。整带竖墙会把出生在障碍旁的 NPC 永久卡死（踩过）。
- F3 调试：HD2DSolids 并入 `get_walk_barriers()` 由 debug_drawers 画蓝框。

### 2.7 村民劳作（无 2D 建筑也能运转）

- 落脚点：地图 `get_npc_spawn_points()` 按语义预排（铁砧旁/街市）；没有则退回 2D 村图的两簇硬编码。
- **露天工位** duck：TownLife 找不到建筑工位时，向上找地图 `get_open_work_sites()`——铁匠铺卡前的露天铁砧就是铁匠工位（`work_site_def="smithy_lv1"`）。回退链：建筑 WorkSlots > 露天工位 > 占位表。
- 旧伐木/矿工资源点已整体撤除（`ResourceNode`/`resource_gen`/落卡/采集演示一并删除）；村民当前只保留铁匠等工位活动，采集职业等新资源系统落地后再接。
- **劳作可见（3D 角色通道）**：镜像层动画**全放行**——attack 是 oneshot，播完实体侧自动回切 idle/walk，逐拍重触发靠 `set_anim` 变更检测天然完成；此前 attack 被强制降级 walk/idle，挥镐/挥锤在街上不可见，干活与罚站无法区分。头顶进度条走双通道：2D 条挂 **RigHost**（街上随 RigHost 整体隐藏，不再重复渲染），角色宿主自带 3D 条（`char_rig_3d.set_work_progress`，bg+fill 双 quad 左锚定、随 depth 缩放）；数据源统一为 `entity.get_action_progress()`（VisualController 进度值缓存，采集/派工/搬运同源）。
- **读档劳作恢复**：职业 id 与 `is_villager` 随 entities.extra_data 落档（`SaveHandler._save_entities`），读档回填并经 `TownLifeAPI.apply_profession_appearance` 重挂装具（工具不入档，按 id 重应用）——此前存档从不带这两字段，读档村民是"无职业、非村民"实体，AI 决策双拒（不采集也不闲逛），主街读档即全员罚站。老档（extra 无字段）安全回退保持默认；配置已删改的职业 id 回待业池。锁：`tests/unit/test_townlife_save_persistence.gd`。

## 三、跑法与资产再生产

```
# 烘卡（改了建筑/道具库后；两套脚本每卡出 日版/glow/夜版 三张）
blender -b --factory-startup -P stick-world/tests/dev/proto_25d/blender_proto.py    # 建筑卡→temp/proto25d/
#   组合卡先选后烘（入库口径）：择优器挑每配方 4 个面宽铺开的变体，约六十张——
#   BAKE_COMPOSED=1 SPREAD=4 blender -b --factory-startup -P stick-world/tests/dev/proto_25d/blender_proto.py
#   （不带 SPREAD 时按 VARIANTS/PER_RECIPE 烘全矩阵，只在排查单变体时用）
#   只重烘几张时（材质 / 配方改了，几个变体受影响）：壳体卡 BAKE_SHELLS=1 SHELL_ONLY=<卡名,…>；
#   组合卡 BAKE_COMPOSED=1 RECIPE=<配方> VARIANTS=<变体号,…>（各配方变体不同就分几次跑）——只动点名的卡
blender -b --factory-startup -P stick-world/tests/dev/proto_hd2d/bake_props.py      # 道具卡
# 野外树线/林地/花坡改为程序化绘制的整幅 matte，不再烘自然物卡；
# 重绘走 python tools/dev/wild_paint.py，装配见 HD-2D纵深分层.md §七。
# 算法村布局
python tools/blender_buildings/export_city_layout.py --tier village --seed 611036 --name village_b
# 烘完把 temp/{proto25d,proto_hd2d} 的 png+json 同步进 stick-world/modules/hd2d/assets/tex/（随包入库）；
#   贴图入库前先套导入参数模板（§3.1）：--headless --import 生成默认 .import →
#   python tools/dev/apply_card_import.py --template stick-world/tools/dev/card_import_template.txt [--contains _c_]
#   → 删 .godot/imported/ 里对应 ctex → 再 --headless --import 重建
# 只补夜版时同步 *_night.png 即可（月夜档，见 §2.3）
# 出图/调试
godot --path stick-world res://modules/hd2d/scenes/hd2d_world.tscn -- --shots=c --layout=village_b
# 实机链路验证
godot --path stick-world res://tests/dev/verify_hd2d_map.tscn
```

### 3.1 卡图导入参数（纹理显存与包体）

**为什么压**：卡按 2 px/建模像素烘（`cards.json` 的 `zoom`=2，实测 71~78 px/格），进图默认倍率 0.75、常看 1 倍（24 px/格）——平时是 2~3 倍过采样。RGBA8 常驻 = 像素数 × 4 B：单张 40 格三层组合卡三通道 71 MB；既有 122 张功能卡（193.7 MP）合计 **2.32 GB** 纹理显存，组合卡全面入库再翻一倍以上。

**参数**：`tools/dev/card_import_template.txt`（`compress/mode=2` 显存压缩 + `high_quality=true`（桌面 = BPTC/BC7）+ `mipmaps/generate=true`，`detect_3d/compress_to=0` 钉死不被编辑器改写）。12 张样卡（小宅 / 店面 / 仓库 / 行会堂，albedo+glow+night）实测：纹理显存 **175.8 → 68.2 MB**，1 倍图上只表现为 mip 带来的柔和（梯度能量约 74%），砖缝/窗棂无块状噪。**mip 必须开**——`card.gdshader` 的三个贴图采样器本来就写着 `filter_linear_mipmap`，此前 `.import` 从不生成 mip，0.75~1 倍下一直是不带 mip 的欠采样（相机平移起摩尔纹）。

**代价与替代**：显存压缩后的 `.ctex` 是不可再压的块数据，**包体会涨**（12 张样卡 23.7 → 57.3 MB；122 张功能卡若同批套模板，投影 261 → 777 MB，换回显存 2.32 → 0.77 GB）。包体优先的替代档是 Basis（`compress/mode=4`）+ mip：包体只有上面一半、显存同档，但 1 倍图上砖缝/抹灰肉眼可见发糊，不作默认。`process/size_limit` 还能再砍包体（样卡 12 张 2048 上限时 ctex 35.9 MB、显存 47.6 MB，≤40 格的卡 1×/2× 观感不变）——按「每格约 52 px」逐卡设上限最合算（只缩不放大）；直接全局 2048 会让 >42 格的卡在 zoom 2 掉清晰度。

**判读口径**：① 样图必须落在 res:// 内才会被 Godot 导入；② 生产卡解析对「只在烘焙工作区」的卡走 `Hd2dAPI.tex_from_file` 直读 PNG，**绕过 `.import`**——只有随包镜像（`modules/hd2d/assets/tex/`）那份才吃导入参数，验收必须看入库后的卡；③ 改过压缩参数必须删 `.godot/imported/` 里对应 ctex 再 `--headless --import`，否则陈旧 ctex 会原样进包。量测与出图入口：`tests/dev/card_import_probe.tscn`（显存差值 / `.ctex` 大小 / 真加载格式，逐卡 1×/2× 出图）。

## 三点五、地面口径与城市布局生成（地面创始人定稿；布局定稿）

**地面两态（城内一个材质、城外全草地）**（沿 z 从远到近，横向随城市宽度延展；地面贴图在 tex/ground_tiles/，城市场景的草地用 `tex/proto_hd2d/wild/meadow_alb.png` 花海草甸，战场/资源图用 `grass_wild_alb.png` 秋草）：

| 带 | 范围 | 城内（墙线以内） | 城外（墙外） |
|---|---|---|---|
| **建筑带**（台面，z 0.42~1.95，高 PLAT_H=0.65） | 建筑基座 + 街具 | 石板台面（flagstone，**拉通到墙线**） | —— |
| **道路带**（z 1.9~210，行走面 y=0；行走带仍 1.9~46） | 玩家/村民行走 | 石板路（band_road_stone，**拉通到墙线**） | 草地（草底层露出） |
| **背景地面带**（城内，远端→0.42，**y=PLAT_H 与建筑带同高**） | 城内地面延续到后墙脚下 | 石板（flagstone，与台面同材质）铺到**后巷尽头**（`BACK_LANE_Z`=−17.2，bg3 楼根后 3.5 格，压一条路缘石带收边）；再往后到墙脚是**后田**草甸（meadow_alb，与城外同一张）——后墙脚与楼群之间露出成片空地 | 草甸条（meadow_alb，铺到地图边缘 ±(墙线+30)——与城外野地同色） |

- **草底层**：整幅草面从后墙之后的山脊脚下（`GROUND_FAR_Z`=−48）贯通铺到近缘 210 格（y=0，不分段；低缩放档屏底不再露地面断口），城内石板分段压其上；城市场景铺花海草甸（`meadow_alb`，64 格周期，自带宏观色团与草丛笔触，不拼宏图不叠脏旧层），战场/资源图铺秋草（`grass_wild_alb`，tint 1.0/0.96/0.88，与野外花坡 matte 同一套口径）；兜底大地皮同步用草（防视野越出分段露底时窜出异质色）。（创始人：城外全是草地，稀疏草土退役；城内全部中心城区石板，城乡过渡材质——边缘区草地分幅/夯土带/gtx 交接贴花/土坎镶边——整体退役，暂缓再作。）
- **平铺地皮不用条带图**：band_shoulder_stone 是贴墙根条带图，顶缘墙根暗带在世界锚定平铺下每 tile 复现成横贯的"污渍带"（创始人指认），平铺地皮一律用 flagstone 干净方板；条带图只留给真正贴墙根/立边的场合（如墙体三平面投射）。
- **地皮只受影不投影**：台面/路面/草地都是水平大面，默认投影会在自身下方压出沿台沿的硬黑带（"地板转折生硬"的根因）；所有地皮 MeshInstance 一律 `cast_shadow = OFF`，接地感交给贴地接触影层。

**天空与天体**：天空 = **贴图天幕**（`_build_sky` 的相机子 quad，纯蓝临时口径
`SKY_BLUE`，换手绘贴图只动该处材质）；不用 ProceduralSkyMaterial——26° 俯角
正交相机下其天空/地面半球分界压在屏幕中线，蓝天画不进"地面远端→中线"带，
读作天空只盖上半屏。天幕深度 120 在地面远端/楼群之后，地平线分界由深度测试
天然压出；背景模式退 `BG_COLOR` 作天幕外兜底。

**日/月天体**：**太阳 = 屏幕后处理炫光**（创始人：就是
PostProcessLayer 的屏幕太阳 glow+streak+ghost，要它沿弧线到处移动）——场景
里不摆任何太阳贴片，`_update_celestial` 每帧把弧线屏幕位经
`PostProcessLayer.set_sun_uv()` 写进 shader（独立渲染无 SystemSetup 时自建该
层）。弧线公式直译 2D SkyStars（Terraria DrawSunAndMoon）：5..21 时线性横穿
0.65 视宽、抛物线高度（正午最高 0.685 半视高、晨昏下沉 0.463）；炫光明暗由
后处理层昼夜联动负责（夜晚 0.22 残辉、暂停淡出）。月亮 19..29 时（跨午夜）
同弧线，**月亮 = 天幕上的实心小白盘**（2D SkyStars 同款语义），夜间炫光跟随
月位。太阳/月亮切换按天空底色亮度门控。时刻源 `WorldState.game_time`，缺失
按正午。**主光 `_sun` 方向仍按档位固定不随天体走**（渲染确定性）；昼档光强
1.10（创始人拍板的高调口径，覆盖旧"环境光+太阳≈1.0"配平基线）。

草地规则：城内街面全是石板铺装（不长草），城外与墙内后田全是花海草甸（`meadow_alb` 单档，城墙内外是同一张草）；从后巷一直铺到山脊脚下（z=−58），城墙内外是同一张草。墙根**不摆任何 3D 草簇**——全图只有这一处有 3D 草会读成违和（创始人 2026-12-02 指正）。

**城市布局生成**（CityGen，首次进入按城名哈希种子生成，多局尽量一致）：

- 长度不写死 = 建筑排完的自然跨度 + 墙留边；**建筑变多 → 城市扩展 → 墙自动前移**，野地资源窗随之露出。
- 行政槽居中（= 出生点/广场），市场/工匠/居住/生产四带随机分配到某侧（轻量配平，非镜像）；特殊建筑（教堂/法师塔/城防塔）浮动插位。
- 排布从中心向两侧逐栋推挤（画面宽保底间隙 0.6 格），产物级修复兜底——零重叠；**位置吸附整格**（中心取整+整格步进推开——创始人：建筑位置必须整格摆放，宽度本就是格整数倍）。
- 建筑池按聚落等级窗口表取（铁匠 3 级封顶、草棚/干草棚/村舍进城消亡、仓库 city 起）；未烘卡自动过滤，资产补烘即生效。池是**带权名单**（`city_gen_seq.gd` ZONE_POOLS：同名卡重复书写即加权）——池长于配额时先洗牌再取前 n 张（同档不同 seed 楼群配比各异）；同名卡每区只取一张、2 层卡至多 2 张，去重落选的名额不补不顺延——街不用重复的楼凑长，楼不够多样时宁可街短。店种立面变体卡（`shop_*_w8`：载体 shop[8] + `props.DRESS` 的 `shop_*` 配方，道具烘进同一张卡——游戏内道具是独立卡，配方只有烘成立面卡才可见）按窗口入池：肉铺 village 起、裁缝铺/木匠铺 townlet 起、书店/珠宝行 town 起、兵器铺/药剂店 burgh 起；店种卡**只进市场带**——店面不物化，而工匠带配额是铁匠/药剂坊的功能实体位，被店面卡占掉对应工人就没有岗位落点。池里新增映射表外的 def（纯视觉卡）须同步登记 `test_city_gen_tiers` 的 `VISUAL_ONLY_DEFS`。宽度档：街屋/连排街屋/行会厅的 16 格档（`rowhouse/townhouse[16]`、`guildhall[16]`）city 起入池（burgh 过渡提前解锁 rowhouse[16]，首府/首都以 16 格档为主）；村舍 6/8 格档并用至 town。
- 游戏内只走三档：主街/村B = townlet，`l1_settlement_00/06` = town，其余 L1 聚落 = city（`hd2d_street_map.gd` 的 `SETTLEMENT_TIERS` 是唯一入口）；hamlet/village/burgh/capital/metropolis 只有出图工位（`tests/dev/city_tier_shots.tscn`）可达。街的规模不由档位表铺出来——按档位表铺楼是过渡期的视觉兜底，城市规模须由聚落真实拥有的建筑决定；量现状/回归用 `tests/dev/city_variety_audit.tscn`（栋数、平均宽、层数/间距分布、单卡重复、同宽同层连续段）。
- 行政位按档升级（`TIERS.admin` 取第一张已烘卡）：hamlet~townlet 议事小屋 council_hall[8] → town 镇政厅 town_hall[12] → burgh/city 城市政厅 town_hall[16]（脊上钟楼）→ capital 总督府 → metropolis 帝国宫殿；行会厅 town 起进市场带。五级行政卡在物化层同归 `grand_hall`（`building_gen/api.gd` 的 `_PIPELINE_DEF_MAP`）——行政厅是 hall 家族的场景宿主，换行政卡必须同步该映射，否则该档行政厅只剩 3D 卡、没有实体。公共建筑按窗口浮动插位（`FLOAT_DEFS`）：兵营/图书馆 town 起、钟楼 city 起、学院/铸币厂/观星台 capital 起。
- 城外资源图（西郊/东郊，Hd2dResourceMap）保留为城门传送目的地，但旧采集点已整体撤除；野外当前只做场景，不生成资源点。
- 旧野外资源点已整体撤除：不再生成 `ResourceNode`、不再落自然物卡；新资源系统与树线/林层一起按参考图重做，落地前野外保持无采集点。
- 地面贴图（定稿）：**全部世界坐标锚定 UV**（同材质跨带无缝续接、缩放全局一致）；背景地面带与建筑带**同高**——建筑带身后的城内地面保持台面标高到地平线，无"踩空"落差（创始人），同材质（flagstone）拉通到墙线，只铺到**第二排后景根部**（地平线=第二排楼脚）；墙外=草底层整幅贯通。
- 档位：tiny（无分区随机）/ hamlet / village / townlet（=主街初始档）/ town / burgh / city / capital / metropolis。
- **街面脏旧叠加层**（单材质质感层次）：城内石板地面与石板路面上各盖一层不受光的黑色 alpha 混合面（`hd2d_ground.gd` `_add_street_wear`），alpha = 脏旧遮罩 `ground_tiles/wear_mask.png`（与斑驳乘图同源，导出见 `ground_tiles.export_wear_mask`；世界锚定三平面 UV，16 格周期）。地面仍是"城内一个材质"——叠加层只做**同材质内**的大尺度明暗与脏旧变化、打断小贴图周期平铺的均匀感，不引入第二种铺装材质；遮罩各向同性，不会叠出横贯条带。遮罩未入库则整层不建。
- **地块参数（plot，前排每栋楼的地块）**：`city_gen_plot.gd`（纯函数只读域）给每栋前排楼一块地——
  **前宽**沿用卡画面宽，**进深** `depth_m` 按建筑族给区间（酒馆 / 仓库 / 谷仓深 9~15 米，作坊 4.5~7 米，
  民居 5~9 米，锻炉按作坊浅档），**退线** `setback`（z 方向 0~3 格，有的贴路缘有的退进台面），
  **退线** `setback`（z 方向 0~3 格，有的贴路缘有的退进台面），**门口路缘开口** `curb_cut`
  （开口宽 1.3~2.6 格 + 浅支路 0.35~0.95 米，最浅 0.3 米级）。参数只由「卡名 + 内到外座号 +
  街道侧」哈希推出：同座楼每次重建同一块地，加楼只动外侧 → 已有地块不挪（与主街增量稳定契约同源）。
  - **退线按左右两条 8 座循环取档**：任一侧相邻楼 z 必不同、同街前排 z 至少 3 个不同值——整条街面
    不再一条线；z = `CURB_Z(1.35) − setback − 0~0.08 抖动`。中心广场段再退 `PLAZA_SETBACK`
    （2.25 格，非整档，避免与退线循环整档相消）。
  - **进深按座号在族区间取 lo / 偏高 / 中三档**、两侧错开一档（同族相邻楼进深不同）；相邻楼与内侧邻楼
    族区间相交且哈希命中时结「同 plot 组」共享进深（`plot_group`）。
  - **地块参数不参与 x 间距**：前排首尾相接（间距恒 MIN_GAP），进深 / 退线 / 路缘开口在组装域
    （`city_gen_dress._apply_plots`）写进 `layout_data` 前排条目（`depth_m` / `depth` / `setback` /
    `curb_cut` / `curb_w` / `spur` / `plot_group` / `plot_rank` / `plot_side`），由渲染端消费。
  - **渲染消费**：楼卡按退线落 z；接地影跟楼脚（退到台面深处的楼影落在台面带，不留在路面上脱开）；
    台肩石坎在路缘开口处断开、换落坡石（`_kerb_ramp`）；门前径从楼脚铺到路面，路缘开口的路面段只有
    0.3 米级浅支路。路面楼（`GROUND_DEFS` 的 barn / cottage）留在路面带 z=2.4，不参与退线、不设路缘
    开口；城门不参与。
  - **测试**：`test_city_gen` / `test_city_live` 的「地块」用例断同街前排 z ≥3 个不同值、同侧相邻 z
    不同、进深 ≥2 档、路缘开口与浅支路 ≥0.3 米、同 plot 组共享进深、加楼已有地块逐项不变。

## 四、屏幕映射（2D↔3D 逐像素契约）

> 本节是 F3 调试覆盖层、FX 飘字粒子等**一切 2D 画布元素**与 3D 街景对齐的真相源。
> 游戏逻辑全在 2D 世界（行走带 y 688~1294），视觉渲染在 3D 正交相机——两边逐像素
> 重合不是天然的，靠本节三条同步契约 + 地面 y 压缩公式维持。改相机/构图/行走带
> 前先读这节，否则每项 2D 画布改动都要重新逆向一遍投影链。

### 4.0 线名对照与默认缩放档（术语校准，创始人）

旧文档多把"地平线"用在 1/3 那条线上——术语自本节起校准，读旧文档时按下表对号。
**默认缩放倍率 = 1.0**（CameraRig.user_zoom 默认值）：1 格 = 24 世界单位 = 24 设计像素，脚本所写即屏幕所见；卡 meta 烘焙数据保持 32px/格 记账、引擎按格数消费
把分界线从 1/3 压到 **1/4**（创始人）；开场推镜动态读此默认值。下表
"屏幕位置"以默认档为准，zoom=1 的旧口径在括号里：

| 线 | 世界线 | 屏幕位置（默认 zoom 1.0） | 旧称/易混名 |
|---|---|---|---|
| **前后景分界线** | SKYLINE_Z=-6.73 格 ↔ 2D y≈472.6 | 屏幕下 **1/4** 线（270px）（zoom=1 时 1/3 线/720） | 旧文档"地平线"、天际线基线 |
| **新地平线**（真实地平线） | 末排背景基线（底衬远端收于此，见 §三点五） | 高于分界线（更远） | —— |
| **屏幕底沿锚线** | z_near≈18.93 格 ↔ 2D y=1294（WALK_FRONT_Y） | 屏幕底沿（不随缩放变） | —— |
| **F3 黄线** | HD-2D 图 = 前后景分界线；2D 图 = ground_y | 同分界线（世界线随缩放走） | ground_y 线 |

### 4.1 三同步契约（每帧由 Hd2dStreetMap._process 驱动）

| 轴 | 契约 | 实现点 |
|---|---|---|
| **横移 x** | 3D 相机 x（格）= CameraRig.x / 24 | `set_cam_x` |
| **缩放** | 3D 只认 user_zoom（`_cam.size = 1080·宽高比/(24·user_zoom)`，KEEP_WIDTH）；base_zoom 两侧同源（vp_h/1080） | `set_cam_zoom` |
| **垂直锚线** | CameraRig 视野下边界 = 3D 屏幕底沿地面锚线 z_near，都对应 2D 行走带 y=**1294（WALK_FRONT_Y）** | 见 4.3 |

横移+缩放两条合起来：**屏幕上 1 格 = 24·effective_zoom px，x 方向 2D/3D 仿射恒等**
（`world_to_screen` 的 x 分量不需要任何修正）。z_near = SKYLINE_Z + 33.75/(3·sinθ)
≈18.93 格由构图契约（地面占屏幕下 1/3、SKYLINE_Z 压 1/3 线=前后景分界线，见 4.0）反推，
缩放时钉死屏幕底沿。

**战场分支契约（`set_cam_zoom` battlefield 分支）**：战场无背景楼群，纵向取景改钉
**地平线 = 绿草地皮远端 `BF_HORIZON_Z`（z=0，即行走带后界 516px）**——地平线压
**屏幕上 1/3 线**，地面占下 **2/3**、天空占上 1/3，任意缩放档成立
（`P.z = BF_HORIZON_Z + h_v/(6·sinθ) + P.y/tanθ`）。实测锚：ground z=0 unproject =
screen y 360（1080p）。街景分支（下 1/3 契约）只服务有楼群填充中上段的城内图。

### 4.2 压缩模型（俯角前缩）

正交相机俯角 θ=26°（TILT_DEG），yaw=0。地面纵深被压缩 **k = sinθ ≈ 0.438**
（`get_ground_squash`）；水平 x 不压缩。对行走带地面点 (x, y)：

```
正变换（世界→屏幕）：  screen_x = (x − cam2d.x)·ez + vp_w/2
                      screen_y = vp_h − (1294 − y)·k·ez        （ez = effective_zoom）
画布等价式：          地面点 (x,y) ≡ 2D 世界点 (x, remap(y)) 按 2D 相机直绘
                      remap_fx_pos(y) = 1294 − (1294 − y)·k − lift_px(x, y)
                      lift_px = 台面/台后地面抬升（z<路肩前缘 1.95 且墙内时
                      = PLAT_H·24·cosθ ≈ 14.0px，否则 0；战场/资源图恒 0）。
                      与角色 billboard 脚底抬升同源同值（proto
                      get_ground_lift_px）——角色走上台面后，青箱/FX/选中框
                      等 2D 画布元素跟着贴到抬升后的地面，不悬空不陷地
逆变换（屏幕→世界）：  x 按仿射逆；y = 1294 − (vp_h − screen_y)/(k·ez)
                     （map.screen_y_to_ground_y，F3 鼠标世界坐标用；台面区
                     未含抬升逆解，鼠标读数为路面口径近似）
```

锚点 y=1294 压缩不变（remap 恒等），所以"屏幕底沿"上的元素直绘/remap 两可；
越深的点偏得越多（2D 直绘会比 3D 实际位置低 (1−k)≈56% 纵深距离）。

#### 4.2.1 视觉域坐标协议（唯一出口，收编）

正逆两式的**数学核**收编在 `Hd2dProjection`（world 模块静态类，正逆互为精确逆，
round-trip 由 `tests/unit/test_hd2d_projection.gd` 锁死）；运行时出口是地图上的
三个方法（`MapBase` 默认恒等=2D 图，`Hd2dStreetMap` 覆写）：

| 方法 | 方向 | 用途 |
|---|---|---|
| `remap_fx_pos(pos)` | 画布域→视觉域 | 一切"画"：飘字粒子/悬浮框/选中框/提示面板的地面锚 |
| `unmap_fx_pos(pos)` | 视觉域→画布域 | 一切"判定"：屏幕点落世界坐标（先 canvas 逆变换落视觉域，再经此逆回画布域） |
| `entity_hover_rect(center, size, entity)` | Range 框→视觉域矩形 | 悬浮框/点选框选锚点（画与判定共用同一矩形=所见即所判） |

**协议铁律**：
1. 消费方一律走地图协议，**禁止手搓相机/压缩公式**（相机半程交给 viewport
   `canvas_transform` 引擎真值；曾因手搓 `(mouse−vp/2)/zoom+cam` + 直绘 origin
   导致悬浮方框悬空在角色上方 100px+、鼠标须悬到角色上方才触发——创始人
报告，即本协议收编的直接动因）。
2. 只有**地面锚点**参与压缩；**身体纵向尺寸/偏移不压缩**（billboard 直立绘制，
   俯角只压地面纵深）——悬浮框高、血条偏移、面板上提量（如城门提示 −130px）
   一律原值。
3. HD-2D 图 origin=**视觉脚线**（billboard 脚锚），悬浮框 billboard 几何 =
   底边贴视觉脚线、**高=billboard 视觉身高 `BILLBOARD_BODY_H_PX` 156**
   （130 SV px×SIZE_K 1.2；⚠ 非 Range 的 2D 全身高 277——那是髋部原点语义，
   直接搬用会高出约半个身子），宽随深度缩放（`depth_scale_at`，与
   billboard/2D rig 同源）；Range 框的 2D 局部语义（origin=髋部、框心居
   Range 节点）仅 2D 图适用。
   **白色选中框=全身包裹**（框=悬浮框同一矩形 `entity_hover_rect`，角臂画
   四角，创始人"框住整个火柴人"）——选中/悬浮/点选/框选判定
   四者共用同一矩形；蓝 F3 碰撞框画在物理碰撞位（物理脚印已贴脚线，两口径
   合一，见 4.4/4.5）。
4. 调用链上已有 remap 的出口（如 `FxPool.spawn_burst` 内部 remap 地面锚），
   上游传视觉域坐标前须先 `unmap_fx_pos` 逆回，防二次压缩。
5. **缩放算进初始值**：矩形/尺寸统一在产出端过一次变换或由矩形自导出
   （如选中框角臂=屏幕矩形短边×0.15 钳制），**禁止画布像素直当屏幕像素**
   （曾致选中框比悬浮框大 1.33×）——zoom 补偿不在消费点各自附加。
   origin 空间图实体 Collider 居 origin（物理脚印=视觉脚线，物理/显示/视觉
   三者重合；2D 图维持 origin+foot_offset 旧口径，旗帜门控）。

### 4.3 锚线契约（最易踩的坑）

**CameraRig 不垂直滚动**：`_compute_camera_y` 永远把视野下边界钉在
`ground_y + 1080×ground_ratio`——它**不读** MapBase.ground_bottom 变量。
因此 HD-2D 图必须满足：

```
ground_y + 1080 × ground_ratio == WALK_FRONT_Y (1294)
```

`Hd2dStreetMap._ready` 强制 `ground_ratio = (WALK_FRONT_Y − ground_y)/1080`（tscn
里的静态值不作数）。这条差多少，**一切经 2D 相机投影的画布元素（F3 覆盖层、
FxLibrary 飘字粒子）就整体偏移多少×缩放**；而 3D 世界本身（角色 billboard/楼卡）
不受影响——错位只体现在"2D 画的东西 vs 3D 世界"之间，非常隐蔽。

### 4.4 F3 抽屉口径（debug_drawers.gd）

- **地面锚定物一律经 `_ground_y(map, y)`**（map 声明 remap_fx_pos 时压缩，2D 图
  原样）：地面黄/青线、资源点标记、实体状态文字、水平标尺、建筑宽度线。
- **黄线（ground_line_drawer）**：HD-2D 图画**前后景分界线**世界线（4.0 表，
  zoom=1 压屏幕下 1/3 线——创始人），不再用 ground_y（2D 村图语义，
  落到街面中间）；青线 = ground_bottom = 屏幕底沿锚线不变。数据口
  `proto.get_fg_bg_boundary_y() → Hd2dStreetMap.get_fg_bg_boundary_y()`。
- **地形分行线（terrain_grid）**：HD-2D 图**不画**——32px 分行语义属于 2D 图
  底部地面条带，HD-2D 的 ground_y~ground_bottom 覆盖整个可见街面，会铺满全屏
  （创始人）。
- **实体碰撞箱（entity_collider_drawer）**：HD-2D 图画在**物理碰撞位**（箱心
  经 remap_fx_pos 含台面抬升，宽高不压、x 用物理箱真实横向范围；F3=碰撞真相）。
  **物理脚印已贴视觉脚线**——origin 空间图实体 Collider 居 origin（视觉脚线，
定案，此前挂在 2D 髋部语义的 origin+130 上，物理脚印悬在视觉
  脚线"前方" ~130·k·ez，停位与视觉脱节）——物理位=脚下线框位，两口径合一，
  蓝紫相撞即停且视觉吻合。2D 图箱仍在 origin+foot_offset，维持原中心直绘。
- **障碍箱（蓝/紫 `_draw_area_rect`）**：y0/y1 各自 remap（地面占地投影）。
  HD2DSolids 里前排建筑的形状带 `hd2d_building` meta，此抽屉**跳过**——建筑的
  占地显示改由下条**紫占地带**承担、垂直范围由白包楼框表达，防双重绘制。
- **建筑紫占地带（building_drawer HD-2D 分支，恢复）**：PassageBarrier
  紫口径（填充 0.3+描边 0.8）。范围口径（创始人两轮定案）：
  **宽度=占位槽宽（=白包楼框宽，"起码与白框同宽"）**；**深度=全模型占地深**
  （`footprint_full`[1]，含屋顶出檐——墙脚贴地实测对大屋顶建筑只是 1~3 格窄条
  "扁片"，故深度口径换全深），下限 2 格、后沿不越过深端行走界（黄线）。
  旧口径 [688, 基线+44] 前端比楼脚多伸 1.4 格、后端退到街心 z=0（"碰撞箱比楼
  低很多"），已废。碰撞墙同源消费。
- **建筑直立包楼框（building_drawer HD-2D 分支）**：底=**卡底基线**（卡底贴地
  落位线，元组 [4]）、宽=**占位格宽**（[6][7]×24，4 格整倍数槽位——创始人
  已认可口径；真实墙脚宽=[0][1] 归紫占地带）、高=**卡可见高**（[5]，picture
  高扣 base_cut 地下裁切）——框住楼的视觉范围；白 0.6 描边不填充。
- **鼠标世界坐标**：y 走 4.2 逆变换；标签钉鼠标屏幕位（世界 y 已是地面带坐标，
  不能再经 2D 投影回屏幕）。
- **选中/悬浮四角框（SelectionSystem）**：**全身包裹**——选中框与悬浮框共用
  `entity_hover_rect` 矩形（HD-2D=billboard 视觉身高 156 框，脚线~头顶；2D=
  Range 原框），角臂画四角（创始人"框住整个火柴人"；§4.2.1 协议）。
  点选/框选判定锚同一矩形中心。user_controlled 主控框走 3D 脚下框
  （wants_3d_bracket 门控），位置天然正确。
- **建筑宽度辅助线**（2D 图 F3 版式样原样搬入，白色口径，创始人）：
  - grid_drawer → HD-2D 分支 `_draw_hd2d_cell_lines`：32px 一条竖线，横纵裁在
    **建筑占地包络**内（"地面的建筑段内"，不铺到街面前段/天上），白 0.08；
  - building_drawer → HD-2D 分支：每栋建筑**左右边界竖线**（跨该栋真实墙脚
    footprint 纵深带），白 0.6；数据口
    `proto.get_building_rects() → Hd2dStreetMap.get_building_rects()`，
    宽度口径=**真实墙脚宽**（footprint[0]，烘焙导出；画面宽含出檐、占位槽
    4 格整倍数，都不用于此线）。
  - **占地格子宽度显示**：footprint 内部每 1 格一条浅分隔线（白 0.35），加
    左右边界竖线成 N 格分档——一格一档数宽，不标数字（创始人）。
  - ⚠ 占地带元组是**混合口径：x=格（×24 转 px）、y=px**——与 get_solid_rects
    碰撞墙消费端同源同口径，画前先换算 x。完整元组 8 元：
    `[墙脚x0格, 墙脚x1格, 带y0px, 带y1px, 卡基线y px, 卡可见高 px, 占位x0格, 占位x1格]`。
    深度由 cards.json **`footprint_full`[1]**（全模型含屋顶占地，下限 2 格）给出、
    后沿封顶在深端行走界；`footprint_off` 仍导出备用但当前带位不消费（宽度=槽位、
    前沿=墙脚基线已定案），
    引擎 `_building_solid_rect` 已消费：dx 相对**卡面（剪影）中心**（引擎把图片
    中心钉在槽位 x，带中心 x=槽位中心+dx）、dz 相对**墙脚基线**（引擎把该线钉
    在落位 z），正 dz 朝相机，带=[基线+(dz−fd/2)×24, 基线+(dz+fd/2)×24]；旧
    JSON 无此字段回退=横向居中+从墙脚基线向后量深格（不重烘行为不变）。

### 4.5 火柴人锚点与缩放链（防逆向重点）

**2D 实体几何（stickman_entity.tscn，历史口径，全逻辑一致使用）**：

- 实体 **origin = 髋部**（不是脚）：Collider（脚部物理框 83×24）中心在
  origin+(8.5, 130)、**物理脚底 = origin+142**；Hitbox（38×262.5，全身判定）
  中心 ≈ origin+(10, 5.75)；Rig 骨架原生 262px 高、脚底在 rig 空间 +131。
- 行走带钳制、AI 站位、交互判定、存档坐标全部用 origin——物理上"角色站在 P"
  指的是髋部在 P，脚在 P+142。

**HD-2D 视觉链（char_rig_3d.gd）**：

- RigHost（2D 骨架）与 2D 接触影隐藏；每实体一个宿主：真 rig 解算后部件折
  26° 取景平面写全局 MultiMesh（机制见 §2.4），rig px→世界 S=0.35625/24，
  脚底锚 FOOT_ANCHOR(3,141)（含 ~10px 圆头线墨迹修正）钉在角色世界脚点
  （"**脚底落世界 y=0**"贴地落位）。
- **视觉脚线 = origin 的地面线**（z=(origin.y−516)/24）——接地影、脚下四角框、
  FX 飘字粒子（remap_fx_pos）全部锚同一条线，互相严格对齐。
- 纵深缩放：`depth = lerp(0.92, 1.10, 行走带 t)` 由宿主逐帧传给
  `set_world_pos`，乘进 billboard 与接地影（Hd2dStreetMap._apply_depth_visual
  是同口径的 2D 侧实现，**当前无人调用**，属死代码——读缩放链别把它算进去）。
- 屏幕上角色高 ≈ 131 × SubViewport 像素倍率 × depth × effective_zoom
  （ez = vp_h/1080 × user_zoom(默认 1.0)）。
- **行走带钳制按 origin 空间（起）**：HD-2D 图实体 Y 钳制直用
  `[深端行走界, WALK_FRONT_Y]=[黄线+2px≈474.6, 1294]`——`MapBase._origin_space_walk_band()`
  虚方法（基类 false=2D 图脚部口径、内收 foot_offset），`Hd2dStreetMap` 覆写
  true；深端取值走 `_walk_deep_y()`（黄线以下就是可行走地面范围——创始人
：两楼之间应能一路走到黄线，碰撞箱顶到黄线才停；+2px 仅防与
  bg1 卡共面闪烁，非玩法余量）。战场图覆写 `_walk_deep_y` 维持旧带 516（战斗
  阵型按旧域调的）。城墙碰撞带随 `DEEP_WALK_Y` 拉通全深（防台后区穿墙），
  出口触发器纵深跨整个可行走域。建筑 footprint 是真正的深端障碍。

**已知口径（统一，勿回退）**：origin 空间图（HD-2D 系）实体
**Collider 居 origin=视觉脚线**——物理脚印与视觉脚线重合，蓝紫相撞即停且
视觉吻合（此前 Collider 挂 2D 髋部语义的 origin+130，物理脚印悬在视觉脚线
"前方" ~130·k·ez，创始人指认"显示偏上、逻辑位置也偏很多"后统一）。2D 图
维持 origin=髋、Collider 在 origin+foot_offset 的旧口径（`_origin_space_
walk_band` 旗帜门控，实体 set_ground_constraints 注入）。视觉系（接地影/FX/
选中框/悬浮框）与物理系共用脚线锚。物理脚底 origin+142 的 2D 语义只在 2D 图
存在；HD-2D 若再观察到"停位与视觉脱节"先查实体口径旗帜。

### 4.6 坐标投影协议（消费方速查）

> 本节是 4.2/4.2.1 的出口索引：一切"画"与"判定"从哪个函数进视觉域、谁在链上
> 已经 remap 过。铁律本体（只有地面锚点参与压缩、禁止手搓公式、缩放算进初始值）
> 见 4.2.1，不在此重复。

**数学核 → 运行时出口 → 消费方** 三层：

| 层 | 位置 | 职责 |
|---|---|---|
| 数学核 | `Hd2dProjection`（`modules/world/scripts/map/hd2d_projection.gd`，静态类） | `squash_k()`=sin(俯角)（`TILT_DEG` 26°）、`ground_to_visual_y`/`visual_to_ground_y` 正逆变换、`billboard_hover_rect` 悬浮框矩形；纯仿射、正逆互为精确逆，round-trip 由 `tests/unit/test_hd2d_projection.gd` 锁死。消费方**不直接调本类**，一律走地图协议 |
| 运行时出口 | `MapBase` 四方法（2D 图恒等）→ `Hd2dStreetMap` 覆写 | `remap_fx_pos`（画布域→视觉域，含台面 lift）、`unmap_fx_pos`（视觉域→画布域）、`entity_hover_rect`（悬浮/选中/点选/框选共用矩形）、`fx_anchor_lift`（实体随身特效的锚点抬升＝billboard 髋高，铁律 2 的落地点）；屏幕域逆变换另有 `screen_y_to_ground_y`（F3 鼠标读数） |
| 消费方 | fx / debug_gui / ui_global / combat | 见下两条链 |

**画（飘字/粒子）链**：地图宿主 `_ready` 时 `add_to_group("fx_pos_remapper")`；
`FxLibrary.remap_pos(tree, pos)` 静态查该组并转发到地图的 `remap_fx_pos`
（组外/2D 图原样返回零扰动）。**两档锚点**分开走：

- **地面锚点**（建造尘土/采集飘屑/特效放置点）——`remap_pos`，只压 y。
- **实体随身锚点**（命中飘字、挥砍弧光）——`FxLibrary.remap_body_pos` =
  `remap_pos(地面锚)` **减** `fx_anchor_lift()`：HD-2D 图实体原点=视觉脚线，
  而随身元素按 2D 口径挂髋，抬升量即 billboard 髋高（`Hd2dMapBase.BILLBOARD_HIP_H_PX`）。
  不抬则飘字/弧光被当成地面纵深压到目标脚面上（铁律 2：只有地面锚点压缩、
  身体纵向尺寸不压缩）。箭矢自己带一层 `VisualRoot` 容器逐帧补同源偏移
  （地面分量压、弹道高度不压，见 `arrow_projectile._apply_visual_offset`）。

**调用链上已有 remap 的出口（如 `FxPool.spawn_burst` 内部先
`FxLibrary.remap_pos` 再发射），上游传视觉域坐标前须先 `unmap_fx_pos` 逆回，
防二次压缩**（4.2.1 铁律 4）。

**判定（屏幕点→世界）链**：屏幕点先经 `viewport canvas_transform.affine_inverse()`
落进视觉域，再经 `unmap_fx_pos` 逆回画布域比较——两段缺一不可，消费方：
`SelectionSystem._screen_to_world`+`_unit_anchor`（点选/框选锚=悬浮框矩形中心）、
`HoverIndicator._update_hovered`（悬停命中）、`debug_tools_panel.gd` 的特效放置点
拾取。F3 鼠标世界坐标读数（`DebugDrawers.draw_entity_info`）走另一出口：
y 经 `screen_y_to_ground_y`（屏幕域压缩逆），x 维持仿射逆。

**canvas 变换收编**：相机半程（zoom/视口/相机位移）一律交给
`viewport canvas_transform` 引擎真值——"世界→屏幕"用正变换、"屏幕→世界"用逆
变换。现行收编点：`DebugDrawers.world_to_screen`（F3 全部抽屉的投影口；仅
headless 无 control 时退回手搓兜底）、`HoverIndicator`（画框与命中同走变换）、
`SelectionSystem`（拖拽矩形/选中框整体过变换，角臂长从**屏幕矩形**短边自导出）。
禁止手搓 `(mouse−vp/2)/zoom+cam` 或 `(pos−cam)·zoom+vp/2` 直绘（相机
offset/limits 变化时手搓漂、变换不会）。

### 4.7 缩放链路（缩放条整 10 档 ↔ CameraRig ↔ 3D 镜像）

- **CameraRig（`modules/world/scripts/camera/camera_rig.gd`）**：`user_zoom`
  默认 **1.0**（HD-2D 构图基准档：1 格=24 设计像素），夹制 `[ZOOM_MIN 0.6667, ZOOM_MAX 2.6667]`；
  滚轮步进 `ZOOM_STEP 0.1 × zoom_speed_mult`（设置面板 control/zoom_speed）；
  `base_zoom = vp_h/1080`（分辨率适配），`effective_zoom = base_zoom × user_zoom`
  才是 Camera2D 真值。缩放水平以鼠标为锚点、垂直钉视野下边界（4.3 锚线契约）。
- **缩放条（`ZoomBar`，`modules/ui_global/scripts/hud/zoom_bar.gd`，SystemSetup
  装配进 UIRoot top_center 槽）**：滑块量程=**显示百分比域，整 10 档**——
  70%~260%、步进 10%（20 档刻度，SketchHSlider 自绘）；显示基准 `ZOOM_BASE
  = 1.0` → **100%**（默认档恰在刻度上）。拖动 = `set_user_zoom(显示% ×
  ZOOM_BASE / 100)`（70%→0.7、260%→2.6，均落在 CameraRig 夹制区间内）；
  滚轮缩放后 `_process` 每帧 `sync_from_camera` 把句柄吸附最近整 10 刻度、
  标签读相机真实值。ui_global 不反向依赖 world——`CameraRig.ZOOM_*` 不取，
  夹制由 CameraRig 自身保证。
- **3D 镜像（`Hd2dStreetMap._process` → `hd2d_world.set_cam_zoom`）**：传给
  3D 的是 `cam2d.zoom.x / base_zoom`（剥掉分辨率适配，**只认 user_zoom**）；
  3D 侧 `_cam.size = 1080·宽高比/(24·user_zoom)`（`KEEP_WIDTH`，与 2D 逐像素
  1:1，4.1 三同步）并按锚线公式重钉 `position.z`；DOF far 距离是相机本地量，
  同步按世界线换算（4.8 已知边界）。两套相机脱钩的症结在"多除/少除一次
  base_zoom"，改任何一侧前先核对这条换算链。

### 4.8 已知边界

- 资源/村B 图继承 Hd2dStreetMap，契约自动生效；**战场图纵向取景走 `set_cam_zoom`
  战场分支**（地平线钉屏幕上 1/3 线、地面占下 2/3，见 4.1 末）；2D 旧图
  （village_map 系）走 MapBase 恒等协议（视觉域=画布域，见 4.2.1），行为不变。
- 3D 相机不镜像 cam2d.y（垂直取景固定）——任何"2D 相机 y 与 3D 同步"的假设
  都不成立，垂直对齐只经 4.2/4.3 的锚线+压缩，别无他路。
- DOF far 距离是相机本地量，缩放时须同步换算（set_cam_zoom 已处理，改相机勿删）。

## 五、待迁移与已知边界

- 道路/守城/森林/室内/L1 聚落图仍是 2D 旧图；战斗类测试以 battlefield_2d（2D 空旷演练场，`boot_map_id_override` 开机）为底。
- 设施类测试 7 套登记 SUSPENDED（.tscn.suspended 摘出矩阵；盘上 5 套，以 `tests/` 下实际 `.suspended` 为准）：待 `4.1` 翻 `supports_village_facilities()` + `4.3` 在生产图重建。设施宿主本体已就位——宿主装配已落 PlacementGrid/BuildingHost，plan 物化把 CityGen 前排做视觉壳 Building 实体（3D 烘卡继续只做视觉；映射表 `building_gen/api.gd`；`ConstructionManager.set_map` 自动物化，存档不落档）。
- 角色 3D 视觉已镜像主手武器：`weapon_mount.weapon_type` → `char_rig_3d.set_weapon_type`，武器场景读 Sprite 贴图 + GripPoint 补偿挂手骨（贴图分桶 quad，口径同 WeaponMount._mount_one）——武器随 2D RigHost 隐藏导致的"村民空手=没有职业"观感由此闭合；副手/盾不在 WeaponMount 类型表内，未镜像。
- 村民待业/工作行为依赖 WorldState.game_time 节律，与昼夜挂钩同源。

## 六、主街结构解剖（现状基线）

> 本节把"主街这张图由什么组成、每层摆在哪、为什么"一次讲全，是改布局/构图/背景前的必读底账。
> 依据 = `modules/hd2d/scripts/hd2d_world.gd`（门面：世界编排/solids/相机）+ 其职责组件（`scripts/cards|placer|ground|walls|char_stage|clouds|sky|diagnostics/` + `hd2d_minimap_baker.gd` + `hd2d_light_rig.gd`）+ `modules/world/scripts/map/hd2d_street_map.gd`（宿主）+ `modules/world/scripts/map/city_gen.gd`（摆街数据）。
> 战场/资源图 = 同一场景的 `battlefield`/`resource_field` 开关（无墙无街的开阔野地，铺装与摆位走分支），本节只解剖主街形态。

### 6.1 坐标与相机

- 1 格 = 1 Godot 单位 = 32px。x 横向（东正），y 高度，z 纵深（朝相机为正）。
- 2D 行走带 y_px 516~970.5（WALK_BACK_Y/WALK_FRONT_Y）↔ z 0~18.94，`z=(y−516)/24`；y=516 是建筑墙脚线，y=970.5 同时是屏幕底沿锚线（换算契约见 §四）。
- 相机：正交、yaw 0、俯角 26°、KEEP_WIDTH，视高 = 1080/(24·user_zoom) 格（构图锚线恒 33.75 格口径，动它 = 动默认构图），位置 (跟随 x, 11, 锚线公式反推)；远焦 DOF 挂 CameraAttributesPractical（不在 Environment）。

### 6.2 构图三钉（垂直取景的骨架）

| 钉 | 值 | 含义 |
|---|---|---|
| 屏幕底沿 | z_near = 18.93 格 | 地面占屏幕下 1/3；`set_cam_zoom` 每次缩放按此重钉，缩放不漂 |
| bg1 基线 | SKYLINE_Z = −6.73 | 第一排背景压屏幕下 1/3 线——下 1/3 归前排与街面，中 1/3 起归背景楼群 |
| bg2 基线 = 真实地平线 | far_z = −10.23（= SKYLINE_Z − 层距 3.5；创始人：第三排**紧贴**第二排） | 末排楼脚；后景排在此之后只做露空补件，石板后巷 / 后田 / 城郊远景层从这条线往后铺到后墙脚下 |

### 6.3 分层解剖（z 从远到近；遮挡由深度测试天然排序）

| # | 层 | z | 要点 |
|---|---|---|---|
| 1 | 贴图天幕 | — | **相机子天幕 quad**（纯蓝 `SKY_BLUE` 临时口径，换手绘贴图只动 `_build_sky`）+ **屏幕后处理太阳（PostProcessLayer sun_uv）沿弧线驱动**/月亮盘（5..21 时太阳/19..29 时月亮，公式直译 2D SkyStars，见 §日/月天体）+ **漂移云牌** = 2D 手绘云（SketchCloud）烘贴图的**画布件**（Sprite2D 挂门面下的默认画布、逐帧投世界锚点；14 朵池、风驱漂移+出带回绕、昼白/夜暗蓝；云带跟着屏幕顶沿与正下方天际线走，云底不压远景，不吃远焦 DOF——见本节末「远场剖面 / 云牌」）；昼/夜色值都在 `_apply_light` |
| 2 | 远景地面带（城内） | far_z→0.42 | **与建筑带（台面）同高 y=PLAT_H**——建筑带身后的城内地面保持台面标高一直到地平线，无"踩空"落差（创始人）；城内段石板（flagstone）铺到后巷尽头（`BACK_LANE_Z`=−17.2），后巷到后墙脚（z=−40）是后田草甸（：城内一个铺装材质，墙脚与楼群之间留出空地），墙外段草甸条到地图边缘（：与野地同色）；资源图维持旧分幅 y=0 平铺；**战场 = 全幅秋草单一材质 z 0→115，无分幅无铺装带**（创始人：整个大地一个材质） |
| 3 | 草底层（城外野地） | −58.5→210 | 整幅草面**全宽贯通**（后墙之后的山脊脚下→近缘 210 格不分段，y=0）——城市铺花海草甸（`meadow_alb`）、战场铺秋草（`grass_wild_alb`）；墙外露出即野地，城内段被石板分段覆盖（：城外全是草地，稀疏草土退役；210 格防低缩放档屏底露断口） |
| 4 | 兜底大地皮 | far_z→40 | 1200 格宽草皮（同草底层材质），y=−0.05 压在所有分段之下，防任意缩放露底；**远端收在末层（第三层）楼根**（=真实地平线，`far_z=_bg_base_z[2]`，§4.0 新地平线）；战场远端与主地皮对齐（z=0 即地平线——多铺会越过地平线顶掉 2/3 构图） |
| 5 | 背景第二/三排 bg2/bg3 | ≈−10.2 / ≈−13.7 | bg2 布局模式 = plan row2 **纵深错层**（两排压同一层会互相穿插）+ 露空补件；bg3 露空补件 + 补洞（口径见 §6.4「后层露空补位」）。补件只插在前层露出的地平线缝隙里（一缝一栋、整格），紧贴前层，楼身站台面标高、穿缝可见、楼顶可越前排露出；卡来自后景专用池的 bg2/horizon 普通高度带（低层剪影）；bg2 另有 1~2 个地标槽（curated 高剪影、可高出本层带、全后景唯一），bg3 不设地标槽；同屏不与前排同卡；tint 逐层更淡更冷（空气透视）；满档远焦模糊；剪影档渲染（不投影、不进夜景窗火） |
| 6 | 背景第一排 bg1（主天际线） | −6.73 | 布局图 = plan row1 整排槽位（卡从后景专用池按槽宽换选）；手摆主街 = 专用池自由铺。整排钉 1/3 分界线（整格摆位、楼间缝 1.2~2.6 格，站台面标高）；普通卡只出 bg1 高度带内的中低层街屋；另有 1~2 个地标槽（curated 高剪影、低频、全后景唯一）；同屏不与前排同卡；tint 浓一档；自远焦起点之后吃模糊（起点口径见 §6.5） |
| 7 | 城墙 | 后墙中线 −40 / 侧墙 −40→7.3 | **半包围**（参考 `docs/images/gallery/03_city_town_top.png`）：后墙在城市最远端、bg3 之后另退 26 格空地（墙中线 z=−40，走道面高 12 格、厚 2.8 格，立在台面标高的远地面上——远场段，地面按远场剖面下倾），横贯两侧墙内缘之间，是整座城市的大背景——所有前排与 bg 楼都在墙前；到左右城边拐 90°，侧墙（x=±墙线）从后墙沿纵深跑到城门为止（门塔前脸 z=7.3），等于视角沿主街把城切开一半。**为什么后墙这么远**：正交相机里"远"靠三件事——墙脚与楼群之间露出成片的后田、细节尺度变细、按深度递增的空气透视；贴着 bg3 时墙脚只比 bg3 基线高 1 格，读成"楼后横了一道墙"。**墙是卡，不是引擎里的几何**（创始人 2026-12-05：城墙的建模水平不能低于城里普通建筑）：墙段在 Blender 里用建筑管线建（`tools/blender_buildings/city_wall.py`——同一套 Builder 零件、材质库、日光：砌石墙身 + 腰线 + 白石压顶 + 石板走道 + 临城矮护墙 + 外侧垛口；后墙段 8 格一段、扶壁段与盲拱段交替，侧墙段 4 格一段），经 `tests/dev/proto_hd2d/bake_outdoor.py` 烘成卡；墙上的塔与门楼取卡库现成的 `tower_w6`（角塔 / 沿线塔）/ `belfry_w6`（后墙中央地标）/ `gatehouse_w8`（门塔）。正交无偏航的相机下，沿纵深跑的侧墙只露顶面（走道 + 两条护墙顶）与外缘垛口朝镜头的正面，内立面永远看不到；平地段（z ≥ 远场起点 −24）的侧墙落在街面标高（卡底落在哪个标高墙顶就在哪个高度，平地段半路换标高会错一截）；沿线塔所占的纵深段不铺墙段；远场段（−40→−24）是一张按远场剖面剪切的**坡道卡**（`wall_ramp_l / r`，墙顶随地面下倾，见本节末「远场剖面」）。**城门为什么在墙尾**：朝镜头方向跑的墙，墙顶走道在屏幕上会盖住它身后的一切——门洞开在墙里、近端再立塔，角色一进城门就消失在墙后；所以侧墙到行走带远端（GATE_Z0）为止，出城土路（z 7.6~14.4）从门塔前面走，角色沿街出城全程不被遮挡；城门 = 墙尾门塔。落卡与空气透视统一走 `cards/hd2d_far_cards.gd`（卡底贴地 + 按深度的材质级大气，与城郊的树同一条曲线）；卡底边是烘进卡的接触影外沿，落位时按元数据 `reach` 折算回墙线。墙脚另铺石板镶边/夯土沿 + 接触影（`hd2d_walls_dressing.gd`），**不摆草/旗/灯/远郊剪影**；任何建筑卡完整画面与墙体内侧面至少留 2.2 格（排布域夹紧 + debug 断言）。子域：`hd2d_walls_towers.gd`（塔 / 门塔布点）、`hd2d_siege_walls.gd`（攻城墙段，Hd2dAPI `spawn_wall_run`） |
| 7b | 城郊原野 | −58→18 | **城外的树是 3D 建模的程序化树烘的卡**，不是纸片（创始人 2026-12-05）。建模 `tools/blender_buildings/trees.py`：Sapling Tree Gen（`external/sapling-tree-gen/`，GPL，建模期工具）按树种表长出真 3D 枝干骨架与叶簇卡位，枝干挂管线树皮 `bark`、叶挂树冠叶卡 `leaf_card` 的调色实例——红枫 / 绿阔叶橡 / 蓝紫垂枝 / 金叶白杨 / 针杉五种，每种两个种子共 10 张卡，经 `bake_outdoor.py` 按功能卡线烘（与城里楼同一台相机、同一组日光、同一套材质）。运行时（`placer/hd2d_outskirts.gd`）：出城土路两旁的孤树（每侧 7 棵，不成墙不贴墙）→ 墙线外的中景树（每侧 9 棵）→ **墙后远林带**（四排横贯全宽，z −44~−54.5，绿阔叶/针叶打底、彩树点缀，城里从后墙墙头顶上露出林梢）→ 山脊（`wild_ridge.png`，z=−58）。每棵树是一张独立卡，按自己的深度排序与退远（`cards/hd2d_far_cards.gd`：卡底贴地 + 按深度的材质级大气），远林是真树一棵棵叠出来的层次。地面：城外与墙内后田是同一张花海草甸（`meadow_alb`，`outdoor_ground_paint.py`），从后巷一直铺到山脊脚下；出城土路（`road_dirt.png`）沿行走带向外铺；石灯笼/木路标沿路点过去。野外（战场/资源图）仍是整幅 matte 的五层，不走卡 |
| 8 | 前排建筑 row0 | 0.45~2.4 | **中心 x 吸附整格**（宽度=格整数倍，间隙承诺由整格步距兑现）；台面带 z 0.42~1.95 垫高 PLAT_H=0.65（收窄为建筑脚下一条，不再向后延伸）；卡底贴地落位（可视墙脚=z_off）；z 错落 0.45~1.3=台面 / 2.4=落地面（barn/cottage 类）；烘焙台基带 base_cut 整段裁掉；贴地程序化接地影（z 3.3~5.9——卡内烘焙接触影在卡深度面上会被路肩盖掉，必须补才能"钉"在路肩上）；door 建筑加门前短径（楼脚→台肩→路面） |
| 9 | 街具道具 | 4.2~7.2（台面带只留杂物占格件+贴楼功能件，街具铺路面带 5.4~7.2） | 卡底留白 alpha 扫描下沉（防浮空）；点障碍碰撞（卡宽×0.85，灯笼不挡；纵深带=基线向街心延伸 52px、不前伸——前伸会让角色在基线前 ~38px 被挡，观感"碰撞箱下偏 ~32px"，创始人）；铁砧=露天铁匠工位（§2.7）；高件避让门脸/杂物（CityGen §6.5） |
| 10 | 道路带 | 1.9~46 | 行走面 y=0：石板路（band_road_stone）**拉通到墙线**；墙外=草底层露出；角色 z 同 6.1 映射 |
| 11 | 街灯 | 4.2 | 13 盏 OmniLight 暖光（x=−48 起每 8 格，铺城心 ±48，越近城墙越暗）；夜档点亮、隔盏投影 |
| 12 | 角色 billboard | 0~18.93 | 每实体一个 SubViewport billboard，写深度可被前景遮挡（§2.4） |
| 13 | 传送带/出口 | — | 宿主侧：城门内外 ±40px Area2D 竖带（全行走带，只对"朝墙走"触发，玩家走近改弹窗）；东西村口 ChunkTrigger 压地图边界内侧 96px |

所有地面贴图走**世界坐标锚定三平面 UV**（创始人：前后景地面必须连续对齐）——全部地皮采样同一张全球网格，同材质跨带无缝续接、缩放全局一致；各带 tile 常量 = 该材质每张贴图跨的格数。

> 上表是现行运行时构图层。纵深分层的 Stage 定义（foreground/walk/transition/front_row/back_row_1/back_row_2/horizon）、逐层缩放、LOD 资产档、大气单一真相源与 BackdropSolver 契约见 [`HD-2D纵深分层.md`](HD-2D纵深分层.md)；分层落地时，本表的背景层距/距离染色/选池由契约参数接管。

**远场剖面（远景的高度透视）**：正交俯角 26° 下平地每远 1 格，地面线就在屏幕上抬 sin26° ≈ 0.44 格——后墙在 40 格外，墙根被抬高 17.5 格，读成"城坐在坑里、墙立在坡上"（创始人 2026-12-05：远处的模糊物体的高度透视不用那么准，可以走国画式的透视——越远的景物竖着叠、间距压扁）。口径落在 `depth/hd2d_far_field.gd`（单一真相源）：后田以远的地面**真几何下倾**——起点 `START_Z`（z=−24，沿线塔占地之后），坡度在 `EASE_CELLS` 内平滑升到满坡（地皮受光不出折线），之后每远 1 格屏幕只抬 `RISE`。墙、塔、林、山脊都立在这片下倾的地面上：地皮（`ground._add_ground_plane_at`）、墙脚收边（`walls/hd2d_walls_dressing.gd`）、落卡（`cards/hd2d_far_cards.spawn`）、行走抬升（`ground.get_ground_lift_world`）、山脊基线全读本域，深度与遮挡关系照常成立，不靠关深度测试硬压。侧墙的远场段是一张按同一剖面剪切的坡道卡（`city_wall.py assemble_wall_ramp`；Blender 侧常数与运行时同源，`test_wild_backdrop` 对表）。数值以 `hd2d_far_field.gd` 常量为准；机位 `--shots=wallline`（配 `--flat=1`）看坡道卡与平地段 / 角塔的接缝。

**云牌**（`clouds/hd2d_clouds.gd`）：手绘云是**画布件**——Sprite2D 挂在门面下的默认画布上（不是 CanvasLayer），逐帧把世界锚点投到屏幕：画在整幅 3D 场景之上、所有 CanvasLayer（后处理 / HUD）之下，不吃远焦 DOF（原因见 §6.5），不进小地图烘焙视口。**云带跟着取景走**（`screen_slot`）：每朵云落在「云底净空线 → 屏幕顶沿」这段天空里，小云（远档）高、大云低。净空线 = 云正下方的天际线（`cards/hd2d_far_cards.skyline_top_at`：落卡与远景层按可视顶记账，离件沿每格降 `SKYLINE_FALL`——塔尖只顶高自己周围的一片天，不把全线云都顶到塔尖之上）加净空 `CLEAR`。天空够高时净空留满、云按档位散开；天空窄（正式默认缩放 1.0 下林梢离顶沿只有两三格）时净空收到下限 `CLEAR_MIN`、云贴着净空线、云顶自己从顶沿出屏；塔尖顶到顶沿处云整朵飘到屏外——任何缩放档下云底都不压林梢 / 山脊 / 塔尖（创始人 2026-12-05：树和云朵撞上了）。带位不写死成绝对屏幕高：出图场景停在 0.75 档，正式链路由 `hd2d_map_base._process` 每帧同步 CameraRig 的缩放（默认 1.0），写死必有一档出屏。

### 6.4 摆街数据流

- 三种来源与优先级见 §2.2。**plan 契约**：`{cell_w:32, width_cells, tier, seed, buildings[card/def/x/cells/row(0|1|2)/door/z], props[card/x/z/plat/slot], trees, plaza{x0,x1,front_z}}`；玩家主街的前排条目另带经济身份 `instance_id/econ_type/storeys`（物化与对账按座号认楼）。前排 row0 **首尾相接**：相邻楼间距恒为保底间隙 `MIN_GAP`（=成街规则 `ABUT_GAP` 0.6 格），没有装饰性开间 / 占格空档；合法空隙只有城门与中心广场（广场不是 x 空档，见下条）。
- **需求 → 前排（`CityGen.generate` 的 `front_demand`）**：`front_demand` = 街序（左→右）的卡名列表，传什么铺什么、一栋不多一栋不少；空 = `demand_for_tier` 从档位池取功能建筑（区队列 + 浮动地标 + 行政厅），不补装饰 / 空档，`INGAME_FRONT_CAP` 只是需求上限。经济 / 人口需求表接同一个接口。
- **墙线=布局半宽**（width_cells/2）、地图边界=±(半宽+30) 格——width_cells=前排跨度+两端墙留边 3 格（含两端城门；玩家主街按最长一翼 + 墙留边，**不设街宽下限**），所以建筑变多 → 城市扩展 → 墙自动前移，野地资源窗随之露出；建筑少街就短。
- **中心广场（plan.plaza）**：街心 ±26 格内的楼 setback 加深 2.25 格（后退一档），广场铺装从路肩（z≈1.95）铺到 `front_z` 7.6（盖住市集摊 / 井 / 喷泉位）；**前排 x 不变**，广场是楼前大铺装而不是楼间空档。地面域 `hd2d_ground._add_plaza` 在路面带上铺 flagstone 亮色方块，不抬升行走面。
- **玩家主街按清单生成（`city_gen_live.gd`，`CityGen.generate_from_city`）**：复用同一套管线段——背景排 `_step_background_rows`（跨度跟前排真实楼走：剪影不物化、不上小地图）、街具 `_step_street_props`、组装 `_step_assemble`；不走档位表的分区配额/浮动建筑/前排 2 层补额。卡按经济类型反查（`city_gen_cards.card_for_runtime`）：候选限该档选池（`ZONE_POOLS` 六区合并；组合卡只从选池上街），按外观层数（经济层数＋座号 hash 起伏）取「层数相当」的卡，邻楼按 同卡／同材质同层／同材质或同层 分级回避；家族里没有已烘卡的类型走显式兜底表 `RUNTIME_FALLBACK`（兜底条目的 def 记经济类型本身，不冒借来的家族——防物化时被当成那个家族的楼配错对）。
- **街具插槽制（`city_gen_slots.gd` / `city_gen_props.gd`）**：街具不按固定 z 带全局互斥，而是挂在地块插槽上——每栋前排楼按地块给门口两侧（工位 / 长椅）、墙钩（旗帜）、楼脚（仓储 / 生产杂物）、楼前路缘（灯 / 街口件）；市集楼额外出市集面 / 广场 / 喷泉位；街口另出路缘槽（路标 / 里程碑）。每槽有类型、容量 1 与允许类别。落位顺序：楼脚杂物 → 工坊工位 → 旗帜 → 街口件 → 市集件 → 灯；先占槽、再 AABB 兜底（实际地面 footprint 与建筑体 / 门格走廊 / 已放道具不重叠，最小间距 0.15 格），插槽被占或放不下就跳过该件，不强行摆满。主街楼脚杂物（`clutter_at`）按仓储 / 生产带每栋一件：选卡与左右方向吃座号 hash，台面楼踩 z=1.55 / `plat=true`，路面楼落 z=楼 z+0.35 / `plat=false`；同一座楼加楼前后不挪。
- 消费映射：row0=前排（z 按地块退线：台面楼在贴路缘 1.35 与退到 −1.7 之间按座号错开，中心广场段再退 2.25 格，落地面楼 2.4）；props 直用；trees 恒空——旧野外资源点已整体撤除，新资源系统未接；**row1=bg1 整排槽位、row2=bg2 纵深错层**（两排不压同一层；三层背景口径见 §2.2/§6.7）。布局后景保留 plan 的 x 槽位，但卡从后景专用池（`placer/hd2d_backdrop_pool.gd`）按槽宽换选。
- **背景排适配装填（CityGen `_step_background_rows`）**：每排先做预算收敛——Σ宽+间隙超目标跨度时**预丢弃最宽的非浮动卡**（浮动卡=教堂/法师塔等天际线地标受保护）→ 按中点缩放到 [前线跨度+3, 前线跨度−3] → 保距链式装填并把剩余空间按期望分布摊开（整排铺满目标跨度、整排零重叠、**全程不出墙线**）。产物级修复 `_repair_rows` 只修真重叠（容差 0.02，恰等于 MIN_GAP 的标称间隙经取整不会被误判级联）。CityGen 的 `FLOAT_DEFS` 浮动地标落在**前排 row0**；后景地标由 `hd2d_backdrop_pool` 在 row1/row2 槽位另行注入，两者不混。
- **props 功能与落位契约（创始人定案：小件全撤、常识重摆）**：**每件道具必须有功能理由**——铁砧 / 磨刀石=铁匠工位（门侧插槽）、井=市集聚点（广场槽）、摊 / 桌 / 果篮=市集面（市集楼前插槽，多楼展开）、旗帜=行政楼墙钩、长椅=井旁对置（village 起）、喷泉=镇起广场侧翼（小村落没有）、路标 / 里程碑=左右街口、灯=沿街照明（每 8~12 格一槽，落楼前路缘，远 / 近两档交替，石 / 铁柱逐盏轮换，卡全缺回退灯笼）、杂物堆=仓储 / 生产楼脚。**随机街具组轮转（长椅 / 花坛 / 水龙头等乱点配方）整体删除**。**道具不填楼间空白**：前排首尾相接、楼间只有 MIN_GAP，插槽只服务门脸 / 市集 / 街面的功能位。**门格 → 路缘通行走廊**：按每栋地块算一条走廊——宽取门口路缘开口（`curb_cut`）或门前短径 1.6 格，纵深从楼脚到路缘开口外沿（含 0.3 米级浅支路）或门前短径尽头；走廊内不放任何道具（断言为空）。**插槽容量**：一槽一件。**兜底 AABB**：道具按实际地面 footprint（不是含透视外扩的画面宽）与建筑体、走廊、已放道具互不重叠并留 0.15 格最小间距；放不下跳过，不强行摆满（灯柱尤其）。路肩台面带=建筑脚下 z 0.42~1.95，`plat=true` 只在台面带内成立（渲染端 z≥2 强制回路面守卫）；台面带只留按建筑算的东西（建筑 + 楼脚件 + 贴楼功能件），街具铺路面带（远缘 5.8 / 近缘 7.0）。
- **街具节奏（CityGen §6）**：街灯按翼从街心向外每 8~12 格占一对路缘槽之一（远缘 / 近缘两档交替，石 / 铁灯柱逐盏轮换；灯卡按道具卡名单 `props.json` 过滤，缺卡回退灯笼）；路标 / 里程碑先占左右街口槽，灯再填空；井 / 长椅 / 摊 / 桌 / 果篮 / 喷泉按市集楼插槽展开，多楼分散。灯距随机走共享 rng，其余按地块 / 座号确定——同 seed 同 plan。
- **bg1 主天际线（手摆主街模式）**：从前排跨度两端各收 3 格起，从后景专用池逐张顺铺，卡间 1.2~2.6 格缝；普通卡只出 bg1 高度带内的中低层街屋，另在街心注入 1 个地标峰值；同屏不与前排同卡。布局模式的 bg1/bg2 复用 plan row1/row2 的 x 槽位，卡仍从专用池按槽宽换选，并按排注入 1~2 个地标槽；补缝层同样只从对应 Stage 的普通带取卡。
- **后层露空补位（bg2/bg3；创始人定案：后两排的职责=遮挡地平线）**：两本区间账各管一件事——**目标看墙体**（前面各层**墙体**没盖住的露空处；卡的画面宽含出檐、檐下透空，遮挡只认墙体）、**落位看画面**（补件画面必须整段落进本层**画面**空槽，同 z 卡面不得重叠——共面的两张卡在深度预通道里互相挤掉，读作一列透天的空洞）。规划是纯函数 `placer/hd2d_gap_fill.gd`（`wall_gaps` 求露空处并带两侧邻楼高，`plan_gap_fill` 逐槽补位）：每条露空选一张画面放得进槽、墙体盖住露空的卡（可行域内夹到露空中心），并先在**檐口不低于两侧邻楼**的候选里选——前层两栋楼的画面缝上方，补件屋脊比邻楼矮会剩一条竖直天缝；本层檐下剩的空当由再后一层按累计墙体账接着补。布局图模式下 bg2 另先落 plan row2 整排（错层），补件避开 row2 的画面占用。候选只来自对应 Stage 的后景专用池普通带（bg2/horizon 分高度带），同屏不与前排同卡；只认"居中放得下"的旧口径会跳过窄缝（卡库最窄的卡画面宽就有 9.1 格），大档前排缝与后层缝一但对齐就透出蓝天。地标槽不参与补缝（数量与唯一性由排级规划控制）。

### 6.5 光照 / 昼夜 / 后处理 / 景深

- 档位：宿主按 WorldState.game_time（小时）在 6:00/19:00 切 day/night（`HOUR_DAY_BREAK`/`HOUR_NIGHT_FALL`，`_apply_time_of_day` 逐帧比对、只在档位变化时调 `set_light_mode`）；`_apply_light` 幂等（先复位再覆盖）。
- **day = 阳光明媚高调照明**：纯蓝天幕 + 主光暖白 **1.10**（创始人恢复提亮档原值；屏幕炫光太阳沿弧线驱动，主光方向固定不随天体走）+ 冷天空环境 0.58 + 冷补光 0.12 抬暗部（卡是烘焙图，场景光只做保底/氛围）；雾关；tonemap LINEAR（filmic/aces 会把烘焙卡压灰）。
- **night（月夜档）**：天幕近黑蓝 + 环境 0.42 + 月亮方向光 0.15（月光主要烘在卡里，能量一高画面整体推蓝）+ 雾关 + 窗火 glow 0.7 + 街灯 1.3 + 角色冷蓝 tint/暖 add（灯池感）；卡侧 `night_mix=1`（整卡切夜版贴图）+ `night_comp=0.6`（EMISSION 补回烘卡亮度，见 §6.6）；后景窗火按 `BG_GLOW_RATIO` 0.45 折扣；夜雾删掉（层次交后景分层染色 + 远焦 DOF，§2.3）；夜空月盘 = 天幕弧线月盘（§太阳）。
- 后处理 post_hd2d（layer 100）：移轴 0（**主场景零模糊=全局口径**，层次全交远焦 DOF）、暗角 0.28、曝光 1.14、饱和 1.18、lift/gain 微暖。
- **大气单一真相源**：天空/环境光/雾/主光补光/街灯/卡窗光/后处理/DOF 常量的时段数值集中在 `scripts/depth/hd2d_atmosphere.gd` 的 day/night 剖面，光照域只负责应用；门面的 `SKY_BLUE/SKY_NIGHT` 与背景距离染色是它的兼容别名。现行昼/夜两档都关全局深雾；horizon 微雾只允许作用于 horizon 档（[`HD-2D纵深分层.md`](HD-2D纵深分层.md) §六），不重开 `Environment.fog_enabled`。
- DOF 只开远焦：远焦起点钉在**世界线**上——＝天际线基线点沿视轴的真实视深 + `DOF_FAR_SLACK`（门面 `dof_far_start`，单一出口：缩放 `_apply_cam_framing` 与光照域 `_apply_stage` 都调它）。景深不随镜头缩放变：任意倍率下临街一排、火柴人与街面零模糊，第二排起吃模糊、逐层加重（amount 0.12、过渡 20——后墙在 z=−40 落在满档模糊带：读得出模糊，砌石与垛口还认得出来；amount 调到 0.20 则糊成雾带，0.08 则远景几乎实焦）。**模糊量取自深度缓冲**：不写深度的透明件（Sprite3D billboard 一类）吃的是身后那层的模糊档——天幕无穷远，这类件挂多近都会被满档糊掉，所以云不走 3D 场景件（见 §6.3 云牌）。远焦起点是相机本地距离，按深度定义点乘算——视深含相机高度项，只看相机 z 坐标的近似式会随倍率漂移。数值核对走 `tests/dev/hd2d_dof_probe.tscn`（改相机取景或景深后的回归口）；`--flat=1` 出辅助线核对图时关。

### 6.6 卡渲染要点（card.gdshader）

- albedo 亮度差分伪法线（relief 4.5）→ 平面卡吃真 3D 光照；depth_prepass_alpha 消矩形影；alpha_cut 0.4；窗火 glow 按昼夜档 0/0.7（后景卡再乘 `BG_GLOW_RATIO` 0.45）；夜档 `night_mix=1` 日/夜贴图按同一份混色采样（亮度差分法线吃同一份混色，烘进夜版的月光方向感才不丢）、`night_comp` 把烘卡亮度经 EMISSION 补回；夜版缺失时 `_card_material` 以日版垫底（`_tex_abs_soft` 回退），夜间安全退化为"日版卡+场景光压暗"。
- base_cut = anchor 纵深分量/卡高（0.13~0.24）：整段裁掉烘焙台基带，墙脚线=可视底=落地线（"地基上一圈浅灰方形"的处置）。
- 背景剪影档：独立材质不注册窗火表 + 关阴影投射（免得卡影投在无物可接的空地）+ 按层 tint 距离染色。纵深分层契约落地后，距离染色改为 `atmos_color/atmos_mix/desat/contrast_compress` 四参数材质空气透视，只对 skyline 卡生效、前排卡默认值不变；horizon 档另加有界微雾（见 [`HD-2D纵深分层.md`](HD-2D纵深分层.md) §四、§六）。

### 6.7 已知偏差与待收线（改这块之前先看）

- ~~CityGen plan.row≥1 运行时不消费~~ **已恢复（创始人指认回归）**：中途一次背景改写把「三层背景+吃 plan.row≥1+地面跟第三层」丢成了「两层扫铺+地面跟第二层」——第三层整层消失、地面后退 3.5 格（=「后景缩水/没到最后一排根部」）。现恢复三层：bg1=plan.row≥1、bg2/bg3 吸附前层缝+补洞，末层楼根=地平线基线，far_z=get(2) 与它同源。

### 6.8 内景接线（`_back` 常驻层 + 前墙化开）

34 套管线内景（`assets/tex/proto25d/interiors/pbr_int_<def>_{back,front}.png`）已接进 HD-2D 卡组合，域组件 `scripts/interiors/`（catalog 映射 / state 状态机 / layout 落位 / interiors 编排，规格出处《建筑室内结构》§2）：

- **分层**：卡 = 前墙层（实体态 card.gdshader，alpha 预通道写深度）；`_back` 内景层 = 常驻 quad（同 cam basis、写深度、不写影），置于卡后 `SEP_CELLS`（0.12 格视轴退避防共面）。进交互区（Area2D，mask=实体层、`is_user_controlled` 鸭子判定，只认玩家——村民路过不化墙）→ 卡换装 `card_fade.gdshader`（零深度 + `fade` 0.3 幽灵混合；按 `eave_v` 檐口线只淡出前墙、屋顶/山墙保持不透明，近似“屋顶留着、前墙化开”的娃娃屋剖视；`hd2d_interior_state` 0.2s 线性推帧），内景经深度测试露出；出区回装。换装制而非只调 alpha：card.gdshader 的 scissor discard 吃最终 alpha，0.3 < alpha_cut 0.4 会整卡 discard 而非幽灵。交互区**只驱动视觉**，不发 `interior_entered/exited`、不改 InputDispatcher 模式（HD-2D 剖视不需要 INDOOR 场景态；否则站门口会抢掉战斗/接管模式）。`_front` PNG（前墙外皮）留管线侧对位用——HD-2D 组合里前墙由卡承担。
- **落位公式**（零 per-def 魔法数字，资产无 pivot 元数据，由烘端帧式反推；细节在 `hd2d_interior_layout.gd` 文件头）：1 内景 px = 1/32 格（烘端 zoom=1）；画幅中心≈建筑中心（对齐台账 back_c_err ≤1.5px）；内容 bbox 底缘（=地板前沿）钉卡底贴地基线；`scale = min(1, 卡格宽×32÷内容宽, 卡可见高÷内容高)` 只缩不放。
- **窗玻璃透明/发光（运行时掩码，不重烘卡）**：卡 PNG 的窗玻璃材质（`glass_win`）烘焙时 alpha=255，前墙整片挡住内景。运行时从**glow 卡**（自发光层留白/其余压黑，`GLOW_MATS` 含窗玻璃）派生白=玻璃的掩码（`scripts/cards/hd2d_window_mask.gd`：1/4 分辨率 + 3×3 腐蚀/膨胀去噪，glow 层是语义级的，不会把冷灰石材判成窗）。`card.gdshader` 的 `window_reveal` 在**日档**把掩码内**下段窗格** discard（UV.y > `window_reveal_v`，只透一层高——上段透出去是天空/背景穿帮），卡后内景经深度测试露出；夜档关 discard 改由 `window_lit` 给掩码内玻璃加暖白自发光（"屋里点着灯"）。掩码只对有内景的前排卡生成并绑定（无内景卡/背景卡/道具卡绑 1×1 黑图，`window_lit` 乘 0——未绑采样器在部分驱动返回白，绝不能全域写 `window_lit`）。幽灵材质（card_fade）抄掩码与夜光、不做窗格 discard（前墙整体在化开）。
- **夜间内景光照（无烘夜版贴图）**：`_back` 材质走 `interior_night` 就地分色——冷色环境压暗、只保留亮暖像素（炉火/灯池）并加自发光、暗部再压一档读家具剪影；日档 `interior_comp` 补一点 EMISSION（内景在卡后吃不到直射光）。`_interior_mats` 单独登记（不吃卡的 `night_mix/night_comp` 整片压暗补亮），补缝衬底材质进 `_interior_fill_mats` 只吃 `interior_night`。
- **宽檐窄墙补缝**：内景按格宽缩入后，两侧/顶部会露出卡口缝隙。运行时补一块**室内暗墙渐变**衬底（`shaders/interior_fill.gdshader`，上暗→中段暖→下暗 + 左右收边压暗），宽=占位格宽、高=可见高 62%（不铺屋顶），沿视轴在内景之后再退一层；**与化开同开关**——卡实体态的檐口/山墙外透明区若透出衬底会在楼体四周读成一圈暗框（衬底只在 ghost 期间 `visible=true`）。
- **已知误差与管线修正点**：① 内景烘于 tilt 20°、卡 26°，竖向比例差 ~4.4% 含在近似里（正修 = 内景改 26° 重烘）；② 内景基准档（多数 12 格）≠ 卡实际格宽时按格宽缩入——宽檐窄墙卡（house 族/谷仓）缩后家具仍偏小（衬底补墙缝，不解决内容尺寸）；基准档宽卡内景居中、两侧由衬底补成室内暗墙；③ 卡窗真透明只对**有内景的前排卡**生效（无内景卡保持玻璃，避免透出天空）；彩窗不在 glow 名单，保持玻璃 + 夜光；④ 夜档窗/火仍以烘焙夜版卡与 glow 表为主，内景夜光是运行时近似（暖亮像素分色），非 Blender 夜版内景。
- **消费口**（api.gd）：`interiors.has_interior_for_card(card)` / `interiors.get_states()` 快照 / `interiors.set_inside_at(x_px, on)` 工装直驱；验收出图 `--shots=i`（street / smithy 化开 / guildhall 室外·化开·夜档·雨夜 / house_w8 窄墙补缝，1920×1080 → `user://shots/`），角色装备对照 `--shots=k`（裸/布/皮/锁子四档，日/夜两张）。
