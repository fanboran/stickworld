# hd2d：HD-2D 渲染栈（3D 世界 + 烘焙卡 + 程序化 SDF 角色）

> 八方旅人式渲染：3D 场景承载 Blender 烘焙的建筑/道具/自然物卡与地面分带，
> 火柴人走**纯程序化解析 SDF** 路线——20 关节姿态解析求值，MultiMesh 紧凑行制
> 批量绘制进 3D 场景（零贴图烘焙、零隐藏 2D 骨架）。本模块定位 L1 基础设施——
> 只管"怎么把世界画出来"，物理/输入/AI/地图规则都在消费方的 2D 宿主里
> （modules/world 的 Hd2dMapBase 系地图）。
>
> 渲染协议（坐标投影 / remap_fx_pos / 屏幕映射 / 地面分带）统一见
> [HD-2D 街景系统](../../docs/技术/架构/建筑管线/HD-2D街景系统.md)，本文件不重复展开。

---

## 目录结构

```
modules/hd2d/
├── api.gd                          # Hd2dAPI：世界场景路径常量 + 宿主消费的 duck 方法清单
├── scenes/
│   └── hd2d_world.tscn             # 3D 世界根场景（Hd2dWorld，挂 hd2d_world.gd）
├── scripts/
│   ├── hd2d_world.gd               # Hd2dWorld：世界构建（卡摆放/墙/地面/天空云/光照/相机镜像）+ duck API + 布局/战场/资源图模式 + 原型截图跑法（--shots）
│   ├── interiors/                  # 内景域：def→内景资产映射（catalog）/前墙 alpha 状态机（state）/
│   │                               #   `_back` 层落位数学（layout）/域组件（域名 = 组件文件）
│   ├── char_stage/                 # 角色舞台：proc_stick_host 程序化 3D 宿主 + proc_stick_pose/
│   │                               #   writer/extras/combat_poses + proc_stick_buckets + hd2d_char_stage
│   ├── char_row_bucket.gd          # RowBucket 官方 setter 紧凑行制：MultiMesh 批渲染容器
│   ├── char_quad_mesh.gd           # 角色 3D 面片共用 1x1 QuadMesh 静态库
│   ├── char_bar_atlas.gd           # 原版血条驱动镜像图集
│   ├── hd2d_minimap_style.gd       # 小地图照片式烘焙样式
│   └── ...
├── shaders/
│   ├── card.gdshader               # 建筑卡：亮度差分伪法线吃真 3D 光照 + 日/夜版混切 + 台基裁剪
│   ├── char3d_proc_capsule.gdshader # 角色身体：解析 SDF 胶囊/圆形（fwidth 连续覆盖率描边）
│   ├── char3d_weapon_atlas.gdshader # 武器贴图采样
│   ├── char3d_bar_atlas.gdshader   # 血条图集
│   ├── char_shadow.gdshader        # 角色接地影：贴地径向软影
│   ├── building_shadow.gdshader    # 建筑接地影：贴地椭圆软影（把建筑钉在路肩带上）
│   └── post_hd2d.gdshader          # 屏幕空间后处理：暗角/移轴/色彩分级（DOF/Glow 走 Environment）
└── assets/tex/
    ├── proto25d/                   # 建筑卡：cards.json 元数据 + cards/*.png（日/夜/发光版）
    ├── proto_hd2d/                 # 道具卡 props/、自然物卡 nature/、布局 JSON（hd2d_layouts/*.json）
    └── ground_tiles/               # 地面分带贴图（路肩/路面/草地/夯土；src/ 源图、transitions/ 过渡）
```

---

## 对外契约

- 场景：宿主 instantiate `Hd2dAPI.WORLD_SCENE` 后 add_child；add_child 前注入模式——
  `layout_name` / `layout_data`（布局驱动，读 assets/tex/proto_hd2d/hd2d_layouts/*.json）、
  `battlefield`（战场野地）、`resource_field`（城外资源图）；全空 = 手摆主街
- duck API（宿主消费，全表见 api.gd）：`enable_play_characters` / `spawn_character` /
  `set_cam_x` / `set_cam_zoom`（与 2D CameraRig 逐像素 1:1）/ `set_light_mode("day"/"night")` /
  `get_solid_rects` / `get_gates` / `get_wall_x` / `get_building_rects` /
  `spawn_nature_card_at` / `get_open_work_sites` / `get_layout_width` /
  `get_ground_squash` / `get_ground_lift_world` / `get_ground_lift_px`
- 内景域查询（`interiors` 成员，卡组合剖视接线）：`has_interior_for_card(card)` /
  `get_states()` 快照 / `entry_count()` / `set_inside_at(x_px, on)`（工装直驱；
  生产触发走交互区 Area2D，口径见 HD-2D街景系统 §6.8）

---

## 依赖

- `modules/stick_rig/`（骨架场景/动画管线唯一上游，RIG_SCENE 经其 api 出口取用）；
  被 `modules/world/` 的地图宿主消费

---

## 开发注意事项

- 角色 = 程序化解析 SDF MultiMesh（`proc_stick_host` + `proc_stick_buckets`），
  武器/盾组件场景经 `stick_rig` 契约取用（Sprite/GripPoint 硬契约，禁跨模块裸
  路径字面量）；实体统一挂 `CharEntities` 容器（小地图烘焙按容器整体排除）
- 光照纪律：环境光 + 太阳能量总和 ≈ 1.0（防双计）；色调映射用 LINEAR
  （卡是已带光照的烘焙图，filmic/aces 会压灰）
