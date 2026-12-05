# stick_rig —— 火柴人视觉骨架（L1 渲染基础设施）

火柴人**唯一视觉骨架**：骨骼、动画、描边宽度、头顶血条、crowd 批量渲染、武器挂接表现，全部归本模块。实体侧（units）持有数据与状态机，渲染走本模块；2D 画布链路不得再加角色视觉。

## 目录结构

```
modules/stick_rig/
├── api.gd                         # 对外契约：脚本/场景/资源常量出口
├── README.md
├── scripts/
│   ├── stickman_skeleton.gd       # 骨骼拓扑、rest 偏移、矢量肢体构建
│   ├── stickman_rig.gd            # Skeleton2D 宿主、动画推进、批渲染 pose 快照
│   ├── stickman_anims.gd          # 动画名/状态机/武器映射/无 rig 数据访问
│   ├── stick_outline_profile.gd   # 2D 与 HD-2D 共用的描边宽度口径
│   ├── stickman_weapon.gd         # 武器握点与视觉规格的唯一真相源
│   ├── procedural_overlay.gd      # 呼吸/惯性/回弹等程序化叠加
│   ├── stickman_batch_rig.gd      # 近景 MultiMesh 批渲染
│   ├── crowd_renderer*.gd         # 远景合批渲染器与预烘姿态表
│   ├── health_bar_*.gd            # 头顶血条
│   ├── stickman_armor*.gd         # 护甲皮肤
│   └── stickman_test.gd           # 骨架演示控制器
├── animations/                    # 生成产物 .tres：禁止手改
├── scenes/
│   ├── stickman_test.tscn         # 实体与 HD-2D 共用的骨架实例源
│   └── components/                # 武器组件场景
└── assets/textures/weapons/       # 武器贴图
```

## 机制要点

- **动画状态**：`stickman_anims.gd` 持有动画名、状态机布局与 `WEAPON_ATTACK_ANIM` 真相源；命中、敲击、拉满等事件保存在动画资源 `anim_events` 元数据里，消费方按绝对时刻订阅。
- **武器挂接**：`stickman_weapon.gd` 统一解析 `GripPoint` 经 `Sprite` 缩放与旋转后的握点。2D 实体、动作审查台和 HD-2D 镜像一律调用 `visual_spec` / `mount_to_bone`，不再各自复制公式。
- **描边宽度**：`stick_outline_profile.gd` 发布屏宽下限、世界宽锚、量化滞回与最小换档间隔。2D 矢量肢体与 HD-2D 桶共同读取；HD-2D 白描边使用连续覆盖率着色，缩小时不靠 mip alpha 二值裁切。
- **渲染路径**：近景 2D 矢量/批渲染、HD-2D 3D 实例桶、远景 crowd GPU 桶都消费骨骼姿态。HD-2D 宿主用逐实例 `force_vector_limbs` 选择搬运源，不改全局环境变量。
- **crowd 合批**：远景单位按预烘姿态表进 MultiMesh 桶；血条摆动与武器图集走 GPU shader。L1 通过 `has_method` / `get` / 节点名鸭子协议访问实体，不反向依赖 units。

## 动画管线

`animations/*.tres` 是产物，不是编辑源。链路分两类：

1. **动作母姿势**：`tools/baking/spine_import.gd` 把外部 Spine 数据转成 Godot Animation；发布前用 `dump_rig_pose.gd` / `compare_pose.py` 做 L1 姿态验收，再写入 `animations/`。
2. **程序化工作动作**：`tools/animation/work_action_specs.json` 声明工位标签、工具、动作基元、节拍和事件；`tools/animation/generate_work_actions.gd` 按骨架拓扑展开全骨轨道并生成 `.tres`。新增设施只补规格标签，AI 不必逐帧 K 动画。

```bash
# 重生成工作动作
godot --headless --path stick-world --script \
  res://tools/animation/generate_work_actions.gd

# 只校验发布产物与规格签名一致
godot --headless --path stick-world --script \
  res://tools/animation/generate_work_actions.gd -- --check
```

完整目标架构见 `docs/技术/架构/场景与战斗/角色动作架构.md`。

## 动作审查台

`tests/dev/char_anim_review.tscn` 用真实骨架、真实武器挂点和确定性 `AnimationPlayer.seek`，逐帧出图并生成横向 contact sheet、`manifest.json`（时长、事件、轨道有效性、循环闭合误差）。必须经不可见桌面入口启动：

```bash
bash tools/dev/shot.sh res://tests/dev/char_anim_review.tscn -- \
  --out=F:/VSCode/stickworld/.temp/char-anim/stick-world/temp/anim_review/clips \
  --fps=15 --columns=8
```

帧条顶部色条标出 Hit / Sound / Mine 事件。审查台只审「剪辑 → 骨架 → 当前渲染器」；行为过渡、LOD 与 HD-2D 缩放另用 `tests/dev/char_outline_zoom_shot.tscn` 等实机场景验收。改动作前后以相同参数输出两个目录做 before/after 对照。

## 程序化动作内核

`scripts/character/` 是与旧 rig 并行的纯数值内核，不依赖场景树，可在固定步逻辑里单测、按 LOD 降频、写进 `PoseBuffer` 供合批消费：

| 文件 | 职责 |
|---|---|
| `character_action_spec.gd` | 从 `Animation` 资源只读投影出时长、循环、事件绝对时刻；命中帧保持原值 |
| `character_action_clock.gd` | 一个角色一个固定步时钟；事件按全局绝对时刻越过发出，循环回绕不漏、打断不补发 |
| `character_two_bone_ik.gd` | 两骨 IK，移植自 SoupIK（MIT）与 Godot `SkeletonModification2DTwoBoneIK` 口径 |
| `character_inertialization.gd` | GDC 2018 惯性化过渡，五次多项式衰减取代双动画 crossfade |
| `character_pose_solver.gd` | 由累计位移积分步态相位、支撑期锁定足底、解析 IK、台阶骨盆限速、加性层 |
| `character_pose_buffer.gd` | 唯一姿态快照（骨骼角、足底接触点、骨盆、相位、事件） |

审查台 `tests/dev/char_procedural_review.tscn` 把求解器输出写到**真实骨架**，固定机位出平地走、跑、跨台阶、急停四组 contact sheet，并在 manifest 里分开记录「支撑期相对地面滑移」与「收步位移」：

```bash
bash tools/dev/shot.sh res://tests/dev/char_procedural_review.tscn -- \
  --out=F:/VSCode/stickworld/.temp/char-anim/stick-world/temp/anim_review/procedural
```

单测 `tests/dev/run_pose_kernel.tscn` 锁死命中时刻、事件不重不漏、渲染降频不变、IK 经正运动学闭合、镜像缩放/软度/强度/距离钳制、惯性化端点与无 overshoot、足底零滑移、台阶落点、确定性。

**接入边界**：内核目前只在审查台与单测里消费。`stickman_rig.gd`、`visual_controller.gd`、HD-2D 与 crowd 仍走旧链路，游戏运行时尚未切换；不得把审查台帧条当作游戏内已生效。第三方来源、许可证与「哪些能力已接入」见角色动作架构文档第十、十一节。

## 装配与消费

- 跨模块取脚本/场景一律走 `api.gd` 常量。
- `modules/units/scenes/stickman_entity.tscn` 实例化 `scenes/stickman_test.tscn` 作骨架子树。
- HD-2D 宿主加载骨架场景后摘演示脚本，逐实例强制矢量部件，再把部件折算进 3D 桶；不修改进程级批渲染开关。

## 相关文档

- 角色动作架构：`docs/技术/架构/场景与战斗/角色动作架构.md`
- 重做立项（千单位性能预算、旧链退役）：`docs/技术/架构/场景与战斗/角色系统重做立项.md`
- K 帧母姿势：`tools/animation/key_pose_specs.json` → `generate_key_poses.gd` → `key_pose_table.json`
- 分层与依赖：`docs/技术/架构/数据与契约/模块依赖关系.md`
- 模块 API 契约：`docs/技术/架构/数据与契约/模块API契约.md`
- HD-2D 观感：`docs/技术/架构/场景与战斗/HD2D角色渲染与抗锯齿.md`
- 工具索引：`docs/技术/编辑器工具索引.md`
