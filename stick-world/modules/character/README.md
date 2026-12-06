# 角色运行时（V2）

> 适用范围：2D 战场、HD-2D 主街景、远景 crowd 的全部角色表现。
> 与旧 `stick_rig` 的关系见 `docs/技术/架构/场景与战斗/角色系统重做立项.md`。

## 设计约束

| 真相源 | 唯一所有者 |
|---|---|
| 单位状态 | `CharacterSoA`（纯 `Packed*Array`，无节点） |
| 动作时钟与事件 | `CharacterKernel`（固定步 60Hz） |
| 姿态 | `pose` 缓冲，固定步内核唯一写入 |
| 渲染 | `CharacterBatchRender`，全场**一个** CanvasItem、两次 `draw_multiline` |
| 可见性 / LOD / 描边宽度 | 各自单一发布，无第二写入者 |

单位不是场景树节点。旧链的五个姿态写入者（`AnimationTree` / `procedural_overlay` /
batch flush / HD-2D 镜像 / crowd hook）在本运行时不存在，闪烁与状态分叉不靠局部补丁消除。

## 数据管线：旧 K 帧只作契约

```
modules/stick_rig/animations/*.tres
  └─ 只读取：动画名 / 时长 / loop / 事件时刻（Hit、Mine、Drawn …）
        ↓
tools/animation/key_pose_specs.json           AI 手 K 的关键姿势
tools/animation/work_action_specs.json        工位语义标签
        ↓
tools/animation/bake_character_pose_table.gd  语义基元 + 两骨 IK 离线求解
        ↓
data/character_pose_table.json                64 个动作 × 23 关节 × (x,y)
        ↓
CharacterPoseTable（只读、按 action_id 直接索引）
        ↓
CharacterKernel → pose → CharacterBatchRender
```

**旧 `.tres` 的姿态一帧都没有被搬运。** 它们是 SWL 旋转曲线直译到另一套 rest 骨架的
产物，丢 translate、丢握点、丢接地与重心；忠实 FK 采样只会把问题搬进新系统。

姿态由行为族语义基元生成，每族只给 IK 目标轨迹，统一经 `_solve()` 解膝/肘：

| 族 | 运动学约束 |
|---|---|
| locomotion | 足底锁定、脚掌按踏面法线水平贴地、骨盆双峰起伏、反相摆臂、步频 = 速度 / 名义速度 |
| idle | 呼吸、重心微摆、持械差异 |
| attack | 预备 → 蓄力 → 挥击（峰值对齐 `Hit` 事件时刻）→ 跟随 → 收招，首尾闭合 |
| hit / dead | 方向性冲击 + 惯性化回弹 / 倒地旋转 + 四肢跟随 |
| block / work | 举盾 IK / 工具锚点 IK（打铁、摇晃、搅拌、建造、搬运、到达） |

贴地是**运动学状态**（脚踝高度），不是动画标记：脚踝仍在踏面上时脚掌面必须水平，
避免离地首帧出现「脚掌突然折断」。两腿/两臂弯曲方向统一，避免交叉成 X 形。
躯干严格竖直，不继承旧骨架 rest 的 x 偏移（那个偏移会让角色像图标整体旋转约 16°）。

## API

跨模块只准引用 `modules/character/api.gd`（`audit_deps` 口径）：

- `is_enabled()` / `set_enabled(bool)` —— 显式总开关，默认关闭。关闭时旧 billboard
  链路行为逐字不变。开关是静态配置，**不写进程级环境变量**。
- `bridge_sync(map)` —— 主地图每帧调用；返回 `true` 表示已接管，调用方跳过旧同步。
  状态存 map 的 meta，主地图不新增成员变量或行数。
- `POSE_TABLE_SCRIPT` / `SOA_SCRIPT` / `KERNEL_SCRIPT` / `RENDER_SCRIPT` /
  `V2_LAYER_SCRIPT` —— 内部实现出口。

游戏内接入层 `CharacterV2Layer` 直接消费 `get_entities()` 的真实 `StickmanEntity`
（坐标 / 速度 / `_current_anim` / 朝向），经 `Hd2dPlacement.to_3d` +
`Camera3D.unproject_position` 落到屏幕，按 `depth_scale_at` 缩放。动作只在语义变化时
切换，不会每帧把相位归零。变体名按最长前缀回落到已注册动作。

近景移动单位（LOD0 且动作为 walk / run 系）接完整运动学：`CharacterKernel`
的 `locomotion_hook` 先采样表帧，再由 `CharacterV2Layer` 用每单位一个
`CharacterPoseSolver` 整份覆盖 pose——上半身取表当前帧（按髋重锚 + 躯干加性偏移），
下肢由步态求值器给。求值器在 rig 空间独立积分（屏幕位移 ÷ `RIG_TO_SCREEN`），
脚底地面高度取 hd2d 的 `get_ground_lift_px` 换回 rig px，足音事件并入
`kernel.events_fired`。站定与非移动动作仍由姿态表整份驱动；`procedural_locomotion`
开关置 false 可退回纯表驱动。

## 用法

```bash
# 重生成姿态表（改规格 / 改基元后必跑）
godot --headless --path stick-world \
  --script res://tools/animation/bake_character_pose_table.gd
godot --headless --path stick-world \
  --script res://tools/animation/bake_character_pose_table.gd -- --check

# 单套单测
godot --headless --path stick-world res://tests/dev/run_character_v2.tscn

# 全行为逐帧图 + 196/1024 单位性能实测
bash tools/dev/shot.sh res://tests/dev/character_v2_showcase.tscn -- \
  --out=<绝对路径>/temp/anim_review/v2

# 拼成创始人验收用 GIF 与同屏画廊（需系统 Python 3.12 + Pillow）
<python3.12> stick-world/tools/animation/make_action_gifs.py \
  --root <绝对路径>/temp/anim_review/v2

# 真实 HD-2D 街景、V2 接管后出图
bash tools/dev/shot.sh res://tests/dev/character_v2_ingame.tscn -- \
  --out=<绝对路径>/temp/anim_review/v2_ingame
```

## 画风契约（不可随意改）

V2 必须画成和旧 `stick_rig` 同一个火柴人，不是细线骨架图。常量同源：

- 肢体 23px 圆头胶囊、外描边 2px/侧（`stickman_skeleton.SKELETON_DATA.thickness` / `OUTLINE_WIDTH`）→ `character_batch_render.FILL_W/STROKE_W`；
- 头半径 19px（`SKELETON_DATA[10].length/2`）→ `HEAD_R`；
- 身体 / 武器 / 护手色取 `DEFAULT_BODY / DEFAULT_WEAPON / DEFAULT_GUARD`；
- 小腿末端即圆头，**不画独立脚掌横线**；toe 通道只做脚掌贴平自检；
- 膝弯方向必须是绝对世界方向（朝行进侧，+X），不能用相对髋→踝的 bend——脚一前一后会把两腿绞成菱形；肘弯方向与之相反（朝身后，-X），照旧 rig 的手臂 `flip_bend_direction=true`，否则胳膊反曲；
- 支撑腿近直、摆动腿按离地高度收膝，否则步态只是两根棍子开合；
- 街景 rig px → 屏幕 px 统一乘 `character_v2_layer.RIG_TO_SCREEN`（`char_rig_3d.RIG_SCALE` 同源），线宽同比缩放，不能把 rig px 直接当屏幕 px。

对照基线：`temp/anim_review/after/clips`（旧）与 `temp/anim_review/v2/gif_out`（新）。

## 验收口径

`tests/unit/test_character_v2_runtime.gd`（12 用例 / 1567 断言）锁定：姿态表全部来自
程序化基元、无 NaN、循环动作首尾闭合、支撑脚掌水平、膝正曲/肘后弯、SoA 容量与 intent、
固定步确定性、命中事件绝对时刻不漂移且不重不漏、步频与速度匹配、
单次动作回落基础态、全单位共用单一 CanvasItem。

`character_v2_showcase` 的 `manifest.json` 记录每动作帧数 / 时长 / 事件 / 数据来源，
以及 196 单位内核耗时、绘制命令数、1920×1080 帧时间、1024 单位纯内核压测。

## 相关文档

- 立项与性能预算：`docs/技术/架构/场景与战斗/角色系统重做立项.md`
- 第三方 IK / 惯性化口径：`docs/技术/架构/场景与战斗/角色动作架构.md`
- 工具登记：`docs/技术/编辑器工具索引.md`
- 遗留工作：`docs/项目/交接/角色子系统重建-剩余修复方案.md`
