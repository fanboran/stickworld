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
| `character_skeleton.gd` | 骨架单一真相源：23 关节表 / 段长 / rest 姿态 / 站高 / 可达域；烘焙器与求值器共用，不再各抄一份 |
| `character_two_bone_ik.gd` | 两骨 IK：角度解（SoupIK 口径）与位置解（关节坐标用；末端钳可达域、段长恒定，烘焙风格化可传 `bend_scale`） |
| `character_pose_buffer.gd` | 唯一姿态快照（23 关节局部坐标 + 足底接触点 + 附加约束 + 事件），附旧 Skeleton2D 骨角适配器与 V2 `pose` 缓冲写入 |
| `character_pose_solver.gd` | 求值器编排：步态 → 上半身 → 上半身分层接管 → 惯性化 → 加性层，每拍输出一份 PoseBuffer |
| `character_gait.gd` | 下肢宿主：步态参数 / 相位 / 足底状态机 / 腾空落地；编排 ground / pelvis / planner 三个子域 |
| `character_ground.gd` | 地面采样与落点扫描（台阶棱整脚落点、脚跟悬空回撤、坡面法线） |
| `character_pelvis.gd` | 骨盆与垂直状态：支撑面平滑、走跑起伏、竖直与水平可达域两轮钳制、腾空/落地压膝回弹 |
| `character_step_planner.gd` | 步态时序：抬脚守卫、预测落足（Raibert + Hof 外推质心）、双支撑对称、落地重锚、纯几何收步 |
| `character_spring.gd` | 加性层基本件：SmoothDamp 临界阻尼跟随（手目标 / 注视）与角度弹簧链（躯干→头→手臂） |
| `character_upper_body.gd` | 上肢与道具：躯干链、摆臂、握持/瞄准/拉弓/举盾、手部两骨 IK、头部注视 |
| `character_inertialization.gd` | GDC 2018 惯性化过渡，五次多项式衰减取代双动画 crossfade |
| `character_action_spec.gd` / `character_action_clock.gd` | 动作契约投影与固定步时钟（命中 / 足音事件绝对时刻） |

审查台 `tests/dev/char_procedural_review.tscn` 把求解器输出写到**真实骨架**，固定机位出平地走、跑、跨台阶、急停四组 contact sheet，并在 manifest 里分开记录「支撑期相对地面滑移」与「收步位移」：

```bash
bash tools/dev/shot.sh res://tests/dev/char_procedural_review.tscn --   --out=F:/VSCode/stickworld/.temp/char-anim/stick-world/temp/anim_review/procedural
```

审查台 `tests/dev/char_kinematics_review.tscn` 走 V2 批渲染路径：求值器输出直接写进 `CharacterKernel.pose`，同机位出 15 组场景（步 / 跑 / 起步急停 / 转向 / 台阶 / 斜坡 / 路缘 / 跳跃落地 / 受击 / 瞄准持械 / 拉弓 / 举盾 / 注视 / 工具锚点 / 姿态表上半身分层），可与旧 rig 台做 before/after 对照：

```bash
bash tools/dev/shot.sh res://tests/dev/char_kinematics_review.tscn -- --out=<绝对路径>/temp/kinematics/v2
```

单测 `tests/dev/run_pose_kernel.tscn` 覆盖骨架与 IK、步态（匀速零滑移、起步/急停/变速折返、双支撑与跑步腾空、骨盆可达域、跑步机、台阶、坡面）、腾空落地压膝、上肢手部 IK/握持/拉弓/注视、上半身分层与惯性化、受击弹簧链收敛、旧 rig 骨角适配器、确定性与 NaN。

**接入边界**：V2 近景（`CharacterV2Layer`，静态开关默认关闭）已接线——LOD0 移动单位的下肢由求值器给、上半身取姿态表当前帧，站定与非移动动作仍由姿态表整份驱动。旧 `stickman_rig.gd`、`visual_controller.gd`、HD-2D billboard 与 crowd 仍走旧链路；不得把审查台帧条当作旧链已生效。第三方来源、许可证与「哪些能力已接入」见角色动作架构文档第十、十一节。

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
