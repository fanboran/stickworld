# 建筑管线

> 本文件夹汇集建筑管线的全部架构文档。烘卡路径为**Python 代码建模（Blender）→ PBR 材质 → 装配器/道具/内景 → 八档城市布局 → 分层渲染出图 → 烘卡入库 → Godot HD-2D 场景消费；引擎侧 `texture_gen` 程序化材质与 `building_gen` 建筑实体宿主承当叠画视觉与建筑机制**。工具侧代码在仓库根 `tools/blender_buildings/`（模块地图见主规范 §十），引擎侧模块见 `modules/texture_gen`、`modules/building_gen` 各自 README。

## 实时建筑网格验收

[米制 GLB 导出](../../../../tools/blender_buildings/export_glb.py)调用装配库的 `ASSEMBLERS`。一栋建筑一个文件，沿用 `PX_PER_M` 将长度换成米并写入顶点。导出时原坐标转换为 (X, Z, −Y)，Godot 中 +Y 朝上、+Z 为临街面。预览取库内基础色、金属度和粗糙度。五通道贴图、角色上下台阶、活动门扇与室内交互需在场景装配时单独验收。

在仓库根运行，环境变量未设时用 PATH 中的同名程序。下例为 PowerShell。将建筑参数换成 `--catalog` 可遍历 `PROBE_LIST`，批量回归建议另给输出目录，并用 `--models=绝对目录` 传给 Godot。

```powershell
& $env:BLENDER_BIN --background --factory-startup --python-exit-code 1 --python tools/blender_buildings/export_glb.py -- --out temp/m0_mesh house:8 townhouse:12 smithy1:8
& $env:GODOT_BIN --headless --audio-driver Dummy --path stick-world res://tests/dev/m0_glb.tscn
bash tools/shot_3d.sh --scene res://tests/dev/m0_glb.tscn --size 1440x810 --out temp/m0_gallery
```

[验收场景](../../../../stick-world/tests/dev/m0_glb.gd)读同目录 `buildings.json`，逐栋经 GLTFDocument 导入，检查单一网格、单位变换、包围盒各轴误差不超过一毫米、三角面数和材质槽。出图时按实际宽度排列，临街边界对齐，前沿台阶与屋檐均计入包围盒。无头回归以退出码 0 和 `[glb] verified=` 为通过依据。

### 民居通行检查

米制导出对 `house` 启用 `walkable`。前后墙中心距按[聚落与建筑](../../../设计/系统/03-聚落与建筑.md)取 7 米。墙厚 0.26 米，外墙外沿距离 7.26 米，内墙净距 6.74 米。屋檐、门阶和烟囱不参与进深计算。装配器按新墙线生成台基、地板、两侧窗、木骨和屋面，门洞处断开底梁，入口留空。

[通行探针](../../../../stick-world/tests/dev/m0_house_probe.gd)用导入网格生成三角面碰撞。射线核对前后墙内外两面并沿入口采样地板，按街屋试块的胶囊尺寸在室内地板标高双向扫过门洞，再偏离门洞验证实体墙阻挡。出图时在命令末尾加 `-- --cutaway` 查看静态剖视，碰撞保持完整。按 `house:8 house:12 house:16` 导出可同屏比较不同面宽。

### 单层民居实机试走

`--furnish` 为 `house:12` 另导出地板中心对齐的家具和绕左侧门轴旋转的木门。两户沿街实例各自持有剖视进度与门扇碰撞。墙体和家具使用三角面碰撞，门阶叠加短斜坡，门板使用随轴旋转的盒体。

试走时朝门洞移动触发开门，室内侧预留门板向内旋转的距离。角色留在门扇扫过的区域时保持开启，离开后延迟关门。剖视按本户局部坐标更新，前墙与门扇使用同一世界高度裁切，剖开期间门板碰撞仍然有效。回归检查关门拦人、进出门槛时的角度、两户内外切换、家具阻挡和离开后复原。

在仓库根运行，出图目录每次独立指定。无头检查以 `[living] roundtrip` 和 `ok=true` 为准。实机出图将阶段截图放在输出目录，逐帧录制在 `take/frames`。GIF 编码需 Pillow。

```powershell
& $env:BLENDER_BIN --background --factory-startup --python-exit-code 1 --python tools/blender_buildings/export_glb.py -- --out temp/m0_living --furnish house:12
& $env:GODOT_BIN --headless --audio-driver Dummy --fixed-fps 30 --path stick-world res://tests/dev/m0_living.tscn -- --check-living
bash tools/shot_3d.sh --scene res://tests/dev/m0_living.tscn --size 960x540 --out temp/living_walk
python stick-world/tools/dev/m0_living_gif.py temp/living_walk
```

### 窄门让行

[同门试走](../../../../stick-world/tests/dev/m0_passage.gd)复用单层民居的导出目录。每户有独立的[通行队列](../../../../stick-world/tests/dev/m0_door_queue.gd)。初次双向相遇先出后进，每批只收放行时已在等候的同向角色。跟随者按纵向间距停步，后到者留给下一批。反向有人等候时优先交接给对面。通行者离开门口或放弃排队时由路线控制器撤销登记。

每个物理步先汇总各人的接近和占位，再更新一次门轴。队列交接时保持开启，剖视只响应镜头跟随的访客。自动检查穿门顺序、停步、碰撞间距、门扇保持、邻户遮挡及最终关门。屋外拐点由试走路线指定。

[门侧选位](../../../../stick-world/tests/dev/m0_waiting_space.gd)在访客到达时，从门宽、坡道外沿和角色半径推导左右站位。用同一角色的胶囊扫掠检查靠近站位和从站位横移至门前的路径。直线被挡时尝试先沿街横移，比较可达路径的长度。两边都不可用时访客留在来路，获准通行后再对准门洞。靠近途中每步复查剩余路线，受阻即停，持续受阻每 0.15 秒尝试重选。无路时留在脚下等待，原路恢复后继续。换位保留队次，新路线畅通时不因旧位腾空而折返。试块使用平地和朝 +Z 的入口，放行后按固定路线进门。

[多人到访试走](../../../../stick-world/tests/dev/m0_visitors.gd)让住户出门与三名访客到达发生在同一次调度中。每户按入队次序预留门侧位置，选路与换位时同时过滤同伴的预约和实际障碍。访客横移到门轴后释放站位，走出门区后释放通行权。折返同时撤销两者。未分到位置的人留在街面重试。用 `visitors` 和 `visitors-cancel` 检查正常交接、首人折返、后人提前请求、补位、间距和关门。

导出带家具的民居后运行 `python stick-world/tools/dev/m0_check.py housing`。出图时在命令末尾加 `-- --block-right` 可检查右侧货箱遮挡，另可选 `--block-left`、`--block-both` 或 `--block-approach`。用 `--moving` 检查行人占位后换边，`--passing` 检查短暂擦过，`--moving-blocked` 检查对侧有货箱时停步等行人离开。

```powershell
& $env:GODOT_BIN --headless --audio-driver Dummy --fixed-fps 30 --path stick-world res://tests/dev/m0_passage.tscn
bash tools/shot_3d.sh --scene res://tests/dev/m0_passage.tscn --size 960x540 --out temp/passage
python stick-world/tools/dev/m0_living_gif.py temp/passage
```

## 阅读顺序

| 序 | 文档 | 是什么 |
|---|---|---|
| 0 | [概念设计工作流](../../教程/概念设计工作流.md) | **上游入口**：视觉批次先出概念设计（构图/光色/建筑语言/材质基调），锁定目标后再进 Blender 资产与 HD-2D 场景 |
| 1 | [写实PBR规范.md](写实PBR规范.md) | **主规范**：设计原则、比例/视角硬约束、材质/装配纪律；§十=现行流程总览与模块地图（逐文件） |
| 2 | [建筑资产清单.md](建筑资产清单.md) | **资产台账（Blender 管线侧）**：40 装配器/65 材质 key/115 道具/34 内景/自然物卡全部待重建/地面体系/八档布局 44 def，全部自代码提取 |
| 2b | [运行时建筑资产清单.md](运行时建筑资产清单.md) | **资产台账（Godot 实装侧）**：def 数据流四层/场景注册表 12 def/脚本调色板台账/def 差集 8 条/README 不符点 |
| 2c | [烘焙资产总账.md](烘焙资产总账.md) | **资产台账（烘焙域四态总账）**：在役已烘（proto25d 卡集/地面产物）/已烘失联（bake 四件套）/备妥未烘（宽度档缺口 30 档·过渡件·内景 12 def）/明确不烘 |
| 4 | [地面体系.md](地面体系.md) | 地面分带（路肩/路缘/道路）+ 可平铺贴图 + 变体/decal/macro mottle + 光照中性纪律 |
| 5 | [烘焙导出与游戏接入.md](烘焙导出与游戏接入.md) | 烘卡导出契约（albedo+glow 双层卡、cards.json 锚点）与 Godot 侧接入 |
| 5b | `modules/texture_gen` · `modules/building_gen`（引擎侧模块） | 程序化叠画材质生成（石砖/石墙/石檐/石窗/茅草，GPU Shader 与 CPU 合成）与建筑实体宿主（Building 机制：WorkSlots/存档/PassageBarrier；内景规格 building_exterior/interior_props），各自 README 自述 |
| 6 | [建筑室内结构.md](建筑室内结构.md) | 两类室内（剖视/可进入）的 z 序与坐标契约、全 def 内景需求矩阵 |
| 7 | [美术品控-硬边与材质边缘.md](美术品控-硬边与材质边缘.md) | 硬边三源与倒角/边缘磨损/trim 交接规则，棱线高光门禁 |
| 8 | [HD-2D街景系统.md](HD-2D街景系统.md) | **旧街景框架实现记录（占位）**：M0 街景重启前仅作坐标投影/分层/踩坑备查，不作新街景设计基线；重启后整份重写 |
| 8a | [HD-2D纵深分层.md](HD-2D纵深分层.md) | **纵深分层契约**：Stage 定义与单调性校验、LOD 资产档（L0~L3）、大气单一真相源、BackdropSolver 与玩家建造事件契约、horizon 微雾边界、验收与回归门槛 |
| 8b | [块组合装配器.md](块组合装配器.md) | **拼接的落地设计**：块 / 关系 / 部件 / 配方的数据模型、组合算法（纯逻辑可单测）、七条合法性判据、命名与分批——宽与高来自块数、开间数与层数，不把单块拉长 |
| 8c | [建筑格子零件与室内外系统.md](建筑格子零件与室内外系统.md) | **零件化架构提案（待确认）**：小棋盘格 + 带 footprint 的零件 + 局部声明式 `.bld` + 影子分层 + 碰撞/室内/阳台/进出屋透明度同源 |
| 8d | [建筑生成语法与多样性清单.md](建筑生成语法与多样性清单.md) | **多样性活文档**：地块/体量/入口/开间/开口/屋顶/**屋面**/檐口/转角/附属物/街道边缘/类型剪影/地区构造 + 同城不重样规则 |
| 8e | [建筑室内布局与交互.md](建筑室内布局与交互.md) | **室内布局 / 交互 / UI 与排期**：内外同源契约（楼梯核 / 层高 / 烟道 / 设施锚点）、房间模板、家具目录、交互与摆放 UI、I0~I6 路线 |
| 9 | [功能差距与在库原型.md](功能差距与在库原型.md) | HD-2D 尚未覆盖/未接回的功能点（接回时照规格实现，规格出处走 Git 历史）与在库原型/探针资产台账（防误删） |
| 10 | [2.5D与HD-2D可行性.md](../../参考/2.5D与HD-2D可行性.md) | 2.5D/HD-2D 路线论证与原型实测（性能/改造盘点），图库在 [images/2.5d-proto/](images/2.5d-proto/) |
