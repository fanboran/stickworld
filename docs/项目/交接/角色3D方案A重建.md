# 角色 3D 方案 A 重建（交接档）

> 恢复指令：新会话用户说「继续 角色3D方案A重建」时读本档，无需重新摸底。
> 当前基准提交：`main`（原型与 Colab 管线已落库，最新见 `git log -n 5`）。

---

## 一、创始人拍板的关键决策（不可违背的不变量）

1. **技术栈拍板＝方案 A（真 3D 极简酷黑/炭灰派）**：
   - 在现有 3D 舞台（`hd2d_world`）中直接使用极简 3D 火柴人几何体，彻底退役旧 `stick_rig`（23 关节多写入者旧链）、`modules/character`（默认关闭的 V2 2D 批渲染）、`hd2d/char_rig_3d` 镜像与 `crowd_renderer`。
   - **相机口径**：正交 / 等距投影（`PROJECTION_ORTHOGONAL`），零透视畸变。
2. **1:1 轮廓翻译基准（唯一外形真相源）**：
   - 基础待机轮廓必须 1:1 对齐原版 `stickman_skeleton.gd` 的 `SKELETON_DATA` + `idle.tres`：
     - 全身肢体与躯干等粗 `thickness = 23px`（半径 `11.5px`）；
     - **头半径 = `max(38, 23*2)/2 = 23.0px`（肢体半径的 2.0 倍）**——注意旧 `character_skeleton.gd` 误抄为 `19.0px`，不得沿用；
     - 保留原版微前倾战斗站姿、11px 短圆脚尖与本体色 `DEFAULT_BODY = Color(0.156, 0.156, 0.182)`（`#28282e`）。
3. **描边不变量（全关节零接缝 + 前后肢交叉清晰分离）**：
   - 禁止逐段胶囊或逐部件各自挂反面膨胀描边（会在肩、胯、头颈、肘、膝处切出白缝）。
   - 采用 **连续平滑管状肢体网格 + 屏幕空间深度跳变轮廓（`stick_depth_outline.gdshader`）**：肩/胯/颈/头/肘/膝连续表面 `Δz ≈ 0` 绝不出缝；角色外剪影与前景肢体交叉遮挡（`|Δz| > threshold`）自动出恒定像素白边。
4. **动作自然度口径（真人光学动捕级，非手写三角函数）**：
   - 目标质感对标真人/战地级自然连贯（奔跑、滑铲、急停、上下楼梯、打铁、摇药瓶、前台办事等动作自然衔接）。
   - 动作数据来源改用 **腾讯开源 HY-Motion 1.0（`HY-Motion-1.0-Lite`）**：3,000+ 小时动捕预训练 + RLHF 对齐，文本编码器为完全公开免审核的 `Qwen3-8B + CLIP`（原生支持中英文 Prompt，零 Meta Gated Repo 限制），配合 `bitsandbytes` 4-bit 量化可在 Colab 免费 **T4（15GB）** 稳跑（总显存 ~8.5GB）。
   - 注：NVIDIA Kimodo 因依赖 `meta-llama/Meta-Llama-3-8B-Instruct` 触发 Meta 账号 403 拒审，相关笔记本保留为备选，主线切至 `HY-Motion 1.0`。

---

## 二、已落地产物清单

### 1. Godot 4 方案 A 原型（隔离在 `stick-world/tests/dev/char3d_proto/`，已过 `audit_deps.py` 与 `file_size_ratchet.py`）
- `stick_toon_body.gdshader` —— 极简酷黑/炭灰 2 阶卡通受光材质（对齐 `DEFAULT_BODY`）
- `stick_depth_outline.gdshader` —— 屏幕空间正交线性深度跳变轮廓后处理（零关节缝、前后肢交叉出白边）
- `stick_rig_3d.gd` —— 1:1 换算自 `SKELETON_DATA` 的 6 组连续平滑管状 3D 火柴人宿主 + 临界阻尼弹簧惯性混合
- `kimodo_motion_player.gd` —— 通用 30Hz 3D 关节 JSON 动作播放器（HY-Motion 与 Kimodo 导出格式完全通用）
- `char3d_proto_showcase.tscn` / `char3d_proto_showcase.gd` —— 正交/等距独立演示舞台，放进 `kimodo_clips/*.json` 按 F6 自动加载播放按钮
- `stickman_3d_proto.html` —— 可直接在浏览器双击打开的交互式 3D 正交等距无缝轮廓预览页（含 1:1 原版轮廓叠影校验）

### 2. Colab 批量动捕生成管线（`stick-world/tools/animation/`）
- `hy_motion_colab_batch.ipynb`（**主用，免登录免审核**）—— 自动适配 T4 15GB（4-bit NF4 量化 Qwen3-8B）/ A100，内置 6 条真人动捕 Prompt，直接从 `keypoints3d` 按标准 SMPL-H 22 关节重定向导出 `hy_motion_clips.zip`
- `kimodo_colab_batch.ipynb`（备选，需通过 Meta Llama-3 HF 许可审核）

---

## 三、下一步任务分解（新会话接手顺序）

1. **实机验收第一批 HY-Motion 真人动捕动作**：
   - 在 Colab 运行 `hy_motion_colab_batch.ipynb` 下载 `hy_motion_clips.zip`，解压至 `stick-world/tests/dev/char3d_proto/kimodo_clips/`；
   - 在 Godot 打开 `char3d_proto_showcase.tscn` 按 F6 验证：① `stick_depth_outline.gdshader` 的深度阈值调优（确保只描角色不误描地面/道具，可加角色专用 `SubViewport` 或色彩/深度双掩码）；② 动作重定向脚底贴地与滑铲/奔跑/打铁惯性衔接手感。
2. **确立单一极简契约 & 接入主线 `hd2d_world`**：
   - 玩法层只发纯数据意图 `{pos, vel, facing, verb, target_anchor, weapon_id}`，严禁玩法层读取骨骼/动画帧；
   - 将 `StickRig3DProto` 升级为正式模块（支持近景连续管状/蒙皮网格 + 远景千人同屏 `MultiMeshInstance3D` 实例化）。
3. **物理清空旧角色屎山（不留开关并存）**：
   - 删除旧 `modules/stick_rig/`、`modules/character/`、`modules/hd2d/scripts/char_rig_3d.gd` 与 `crowd_renderer*` 及兼容胶层。
4. **顺带整顿外围耦合屎山（创始人已点名）**：
   - 统一坐标系统、碰撞箱系统、角色寻路与战斗寻路接口，彻底消除多套坐标换算与寻路打架。

---

## 四、新会话恢复指引

1. 先读本交接档 + `stick-world/tests/dev/char3d_proto/stick_rig_3d.gd` + `stick_depth_outline.gdshader`；
2. 询问创始人是否已跑完 `hy_motion_colab_batch.ipynb` 拿到 `hy_motion_clips.zip`，或直接从实机深度描边调优 / 主线接入规划开始推进。
