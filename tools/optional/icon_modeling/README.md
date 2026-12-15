# icon_modeling — 可选图标 Blender 建模工作流（低频）

> **是什么**：可选的 Q 版三渲二图标生产模块——Blender 建模 → 渲染 → cel 合成 → 验收入库，产出 64/128/256 三档 PNG。能力完整保留，按需使用。
> **定位**：可选、低频工作流；图标主线是 AI 生图（外部模型产出原始图 → 原始版归档 → 派生入库），主线流程见 [概念设计工作流](../../../docs/技术/教程/概念设计工作流.md) 与 [assets_pipeline](../../assets_pipeline/README.md)。

## 什么时候用

- 需要**精确 3D 物件**：AI 生图难以稳定控制的形状、比例、透视或部件结构（机械件、特定器形、多视图一致的三档图标）。
- **AI 生图不可用或不可控**：无法调用外部生图模型，或反复出图达不到 64px 剪影可读性要求。
- **补旧母题 / 同语言扩图**：给现有三渲二图标库补枚、改单枚，或需要与库内既有图标保持同一建模语言与色带。
- 其余批量新图标优先走 AI 生图主线。

## 文档与入口

- 设计语言、色带、管线纪律与批量流程：[图标建模设计语言](../../../docs/技术/教程/图标建模设计语言.md)
- 图标库现状与接线点：[图标清单与缺口](../../../docs/技术/UI/图标清单与缺口.md)
- 入口 Skill：[`.claude/skills/icon-modeling/SKILL.md`](../../../.claude/skills/icon-modeling/SKILL.md)

## 目录内容

| 路径 | 用途 |
|---|---|
| `motifs.py` | 主库母题注册表（`@motif(tag, 中文名)` + build 函数）与建模 helpers |
| `gen_motifs.py` | Blender 批量渲染（`-b` 后台）：注册表 × 64/128/256 × ID/shade/ink pass → `temp/` |
| `compose_icon_small_ui.py` | cel 合成三档成品与网格验收图 → `temp/icons/`、`temp/icon_grid_p*.png` |
| `fresh/` | 从零重做工位管线：`motifs_fresh.py`（仅 helper 与新母题）→ `gen_fresh.py` → `compose_fresh.py`，产物落 `temp/fresh/` |
| `accept_sheet.py` | 64px 原生尺寸验收页（无缩放拼页）→ `temp/accept_p*.png` |
| `minigame_sheet.py` | 放置小游戏手机尺寸对照表（18~30 逻辑像素可读性自检）→ `temp/minigame_sheet/` |
| `review_server.py` | 建模验收网页（会开浏览器，创始人用） |
| `icon_pick_page.py` / `icon_pick_server.py` | 新旧取舍页及本地服务；批注保存到 `temp/icon_pick.json` |
| `gen_icon_v9.py`、`gen_icon_v9_primitives.py`、`gen_palette_review_v2.py` | 早期基本体回归与色板贴图工具 |
| `samples/` | 早期样片与批次参考图 |

## 命令

均在仓库根执行；脚本内部按自身位置定位仓库根与 `temp/`，与当前工作目录无关。渲染只用 Blender 后台模式 `-b --factory-startup`，不弹窗；Blender 路径优先读环境变量 `BLENDER_BIN`，未设时按 [AGENTS.md](../../../AGENTS.md) 约定探测（Windows 回退 `F:/SteamLibrary/steamapps/common/Blender/blender.exe`）。合成与验收需要 numpy、Pillow。

### 主库管线（补库 / 改单枚）

```bash
# 1. 在 motifs.py 注册或修改母题后再渲染（tag 或英文名；不传参渲染全量）
"${BLENDER_BIN:-F:/SteamLibrary/steamapps/common/Blender/blender.exe}" -b --factory-startup \
  -P tools/optional/icon_modeling/gen_motifs.py -- mot_barrel mot_helmet

# 2. 合成三档成品与网格验收图（英文名或中文名）
python tools/optional/icon_modeling/compose_icon_small_ui.py -- mot_barrel mot_helmet

# 3. 验收与对照（可选）
python tools/optional/icon_modeling/accept_sheet.py
python tools/optional/icon_modeling/minigame_sheet.py 原木 铁锭
```

产物：渲染中间件 `temp/mot_<tag>_<64|128|256>_{id,shade,ink}.png`；成品 `temp/icons/<中文名>_<64|128|256>.png`；网格图 `temp/icon_grid_p*.png`。

入库：把 `temp/icons/` 的成品复制到 `stick-world/assets/icons/`（正片库只收 64 与 256 两档，同名覆盖，不动 `.import`）。

### 从零工位管线（重做 / 不要旧锚点）

```bash
"${BLENDER_BIN:-F:/SteamLibrary/steamapps/common/Blender/blender.exe}" -b --factory-startup \
  -P tools/optional/icon_modeling/fresh/gen_fresh.py -- mot_barrel mot_helmet

python tools/optional/icon_modeling/fresh/compose_fresh.py -- mot_barrel mot_helmet
```

产物：渲染中间件 `temp/fresh/mot_<tag>_<64|128|256>_{shade,ink,id}.png`；成品 `temp/fresh/icons/<中文名>_<64|128|256>.png`；网格图 `temp/fresh/icon_grid_p*.png`。工位纪律（独立 worktree、refs 白名单、BRIEF、自检）见设计语言文档。

### 验收页与取舍页

```bash
# 建模验收（浏览器逐枚标记满意/不满意+备注 → temp/review_result.json）
python tools/optional/icon_modeling/review_server.py 8765

# 新旧取舍页本地服务（只绑本机，不开浏览器 → 批注存 temp/icon_pick.json）
python tools/optional/icon_modeling/icon_pick_server.py

# 离线取舍网页（输出到 temp/icon_pick.html）
python tools/optional/icon_modeling/icon_pick_page.py
```

## 边界

- 成品只写入 `temp/`（gitignored）与显式复制到 `stick-world/assets/icons/`；不自动改 Godot 导入缓存。
- 线外不依赖 Godot 运行；所有脚本可独立运行，无跨模块导入。
