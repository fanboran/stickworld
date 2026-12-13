# 角色 3D 方案 A 重建（交接档）

> 恢复指令：新会话用户说「继续 角色3D方案A重建」时读本档，无需重新摸底。

---

## 一、核心技术口径（不可违背的不变量）

1. **渲染路线＝纯程序化解析 SDF MultiMesh 实例化**：
   - 在现有 3D 舞台（`hd2d_world`）中以单 MultiMesh 桶 + 解析 SDF 胶囊/圆形着色器（`char3d_proc_capsule.gdshader`）渲染全部角色，零隐藏 2D Skeleton、零贴图烘焙、零 SubViewport 回读。
   - **相机口径**：正交 / 等距投影（`PROJECTION_ORTHOGONAL`），零透视畸变。
2. **1:1 轮廓基准（唯一外形真相源）**：
   - 基础待机轮廓 1:1 对齐 `stickman_skeleton.gd` 的 `SKELETON_DATA` + `idle.tres`：
     - 全身肢体与躯干等粗 `thickness = 23px`（半径 `11.5px`）；
     - **头半径 = `max(38, 23*2)/2 = 23.0px`（肢体半径的 2.0 倍）**；
     - 保留微前倾站姿、11px 短圆脚尖、本体色 `#28282e`、内侧肢体色 `#222228` 与左上冷灰蓝受光高光带。
3. **描边与分层不变量（全关节零接缝 + 自由段清晰分离）**：
   - 统一外轮廓（全段 15 行，`z_off = -0.060`）保证肩/胯/头颈/肘/膝 100% 零接缝。
   - 固定图层序：`armI -> legI -> torso(+clavicle) -> legO -> armO -> head`（头部永置顶）。
   - 裁根内白边：`torso` 中段底裁 `1.45*r` / 顶裁 `2.8*r`、`legO` 根裁 `2.8*r`、`armO` 根裁 `2.5*r`，保持肩根与胯根融接同时分离交叉前景肢体。
4. **动作驱动＝纯程序化 2-Bone IK + 临界阻尼弹簧**：
   - 全部使用 `PackedVector3Array(20)` 存关节，支持待机/步行/奔跑/滑铲/打铁/摇药瓶/前台办事以及游戏内近战挥砍、长矛突刺、拉弓瞄准、法杖施法、举盾格挡、搬运、受击与死亡倒地。

---

## 二、已落地产物清单

### 1. 主线 HD-2D 角色渲染架构（`stick-world/modules/hd2d/`）
- `shaders/char3d_proc_capsule.gdshader` —— 解析 SDF 胶囊/圆形着色器（`fwidth` 抗锯齿 + 左上受光高光带 + 关节端柔化）
- `scripts/char_stage/proc_stick_buckets.gd` —— 全局 MultiMesh 槽位桶管理（单身体桶 + 武器分纹理桶 + 血条图集）
- `scripts/char_stage/proc_stick_pose.gd` —— 1:1 复刻网页骨架比例、2-Bone IK、临界阻尼弹簧与基础/工作动作库
- `scripts/char_stage/proc_stick_combat_poses.gd` —— 战斗/弓箭/格挡/搬运/受击/死亡扩展程序化姿态
- `scripts/char_stage/proc_stick_writer.gd` —— 36 行固定槽位 MultiMesh 行组装器（严格复刻外轮廓 + 裁根内白边 + 图层序）
- `scripts/char_stage/proc_stick_host.gd` —— 主线角色视觉宿主（完整承接 `hd2d_map_base._sync_character_render` 全部 feed API、渲染帧插值、LOD 频率节流、武器/盾、阴影、血条、劳作进度条与接管四角框）
- `scripts/char_stage/hd2d_char_stage.gd` —— 已切换为唯一生成 `ProcStickHost` + `ProcStickBuckets` 的生产装配口

### 2. 独立检视与压测工装（`stick-world/tests/dev/char3d_proto/`）
- `stickman_3d_proto.html` —— 纯程序化离线交互预览页
- `char3d_proto_showcase.tscn` / `char3d_proto_showcase.gd` —— 主线程序化火柴人演示与 200 人同屏压测台

---

## 三、下一步任务分解

1. **实机观感与性能验收**：
   - 在 Godot 打开 `char3d_proto_showcase.tscn` 及主城/战场场景验收：核对 26° 俯角下的白边粗细、左上高光观感、武器/盾握持对齐及 200+ 人同屏帧率。
2. **物理清空旧角色渲染代码**：
   - 实机确认无回退需求后，删除旧 `modules/hd2d/scripts/char_rig_3d.gd`、`char_direct_buckets.gd`、`char_joint_atlas.gd`、`char_rig_3d_batch.gd`、`char_rig_3d_skin.gd`、`modules/character/` 及旧 `modules/stick_rig/` 冗余骨架链路。
3. **外围耦合整顿**：
   - 统一坐标系统、碰撞箱系统、角色寻路与战斗寻路接口。
