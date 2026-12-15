# 贡献指南

> 项目纪律与文档写作规范见仓库根 [`AGENTS.md`](../AGENTS.md)；本档只讲开发环境、分支 / 子模块操作、代码规范与目录结构。

## 开发环境

- **Godot 4.x**：路径统一读环境变量 `GODOT_BIN`（未设时探测 `PATH`，Windows 回退 `F:\SteamLibrary\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe`）。
- **Python 3.10+**：工具脚本与资产管线（依赖清单随 `tools/assets_pipeline/` 在 M0 落地）。
- **Blender 4.x+（按需）**：产 3D 构件时读 `BLENDER_BIN`。
- **Godot 类参考（项目外）**：`F:\VSCode\godot-docs\doc\classes\<类名>.xml`（`--doctool` 生成，查属性/方法/信号）。
- **测试**：自研 TestRunner（`stick-world/tests/`，unit / integration / smoke / dev 分层，见 `stick-world/tests/README.md`）；默认终端 bash，全量跑 `bash tests/run_all.sh`。
- **启动纪律**：一律静音、不上屏、不抢焦点。能 `--headless` 就 `--headless`；必须出图走 `bash tools/dev/shot.sh <res:// 场景>`（机制见 `docs/技术/教程/带窗出图.md`）。

## 分支与 worktree

- 主分支 `main`；任务分支 `agent/<后缀>`，修复分支 `fix/<issue>`。
- 主工作区（仓库根）留给 `main`。任务分支用独立 worktree，**禁止在主工作区 checkout 任务分支**（多会话并行共用仓库，会把其他会话的提交混进自己的分支）。
- 开局：

  ```bash
  git worktree add .temp/<任务名> -b agent/<后缀>
  # 新 worktree 首跑 headless 前先拷热缓存，否则全量资产导入 10 分钟起步
  cp -r stick-world/.godot .temp/<任务名>/stick-world/.godot
  cd .temp/<任务名>
  git submodule update --init -- stick-world/config/strategic_map
  git submodule update --init -- stick-world/modules/hd2d/assets/tex/proto25d/composed
  ```

- 各 worktree 的 `temp/`（gitignored）互相独立，渲染 / 验收产物不共享。收线后 `git worktree remove`，合并并删除分支。
- **稳定节点即提交**：类型检查与测试全绿就提交，不攒批。worktree 目录不进库，未提交的工作只存在于磁盘上。

## 子模块

两个 submodule 都是独立仓库，主仓只记录指针 commit：

1. `stick-world/config/strategic_map` → `stickworld-mapdata`：战略图 png/json/bin 及其 `.import`（约 541M）。
2. `stick-world/modules/hd2d/assets/tex/proto25d/composed` → `stickworld-carddata`：块组合建筑卡、`.import` 与 `cards.json`；重烘后经 `tools/dev/sync_baked_cards.py` 同步进 `composed/`（按卡名含 `_c_` 分流）。功能卡仍在主仓 `proto25d/cards/`。

纪律：

- 改动在子模块内提交，**主仓收线时同步 bump 指针**——两仓都要提交，只动一边会丢改动。
- 本地免网络拉取：用 `-c` 临时覆盖 url 指向已有检出并放行 file 协议；**不要写 `git config`**（子模块 url 配置所有 worktree 共用，写进去会把远端地址改成本地路径）：

  ```bash
  git -c protocol.file.allow=always -c submodule.stick-world/config/strategic_map.url="F:/VSCode/stickworld/stick-world/config/strategic_map" submodule update --init -- stick-world/config/strategic_map
  ```

  组合卡把路径换成 `stick-world/modules/hd2d/assets/tex/proto25d/composed`。
- 跟进指针时去掉 `--init`。新提交只在另一个本地检出里时：`git -C <目标子模块> fetch <另一个检出路径> <分支>` 再 `git checkout --detach <提交>`。
- 子模块根带 `.gitattributes`（`.import` / `json` 按 LF 检出）；新开子模块照带，否则 Windows autocrlf 会让旁车全部假脏。
- 组合卡未初始化时卡库只有功能卡，城市与街景照常出图——读卡库的测试须在两种状态下都绿。

## 目录结构

> 实际 Godot 工程在 `stick-world/` 子目录（res:// 根 = `stick-world/`）。

```text
/ (仓库根)
├── stick-world/           # Godot 4 工程
│   ├── core/              # 核心系统与基础设施
│   ├── modules/           # 游戏功能模块（开发最频繁）
│   ├── assets/            # 全局共享资源
│   ├── config/            # 数据表（.tres / .json）
│   ├── addons/            # 编辑器插件（自带 + 第三方）
│   ├── tests/             # 自动化测试（unit/integration/smoke/dev）
│   ├── tools/             # @tool 编辑器工具与 CLI
│   └── docs/              # 指向仓库根 docs/ 的符号链接
├── tools/                 # 仓库级工装：blender_buildings/、assets_pipeline/、dev/
├── external/              # 参考源码与外部依赖
├── stick-minigame/        # 放置小游戏独立线
└── docs/                  # 设计 / 技术 / 项目文档
```

### 核心模块（`core/`）结构

```text
core/
├── autoload/              # 全局单例
│   ├── event_bus.gd       # 全局事件总线
│   ├── world_state.gd     # 全局状态容器
│   ├── save_manager.gd    # 存档/读档（SQLite + schema 迁移链）
│   ├── config_manager.gd  # 游戏配置管理
│   ├── time_manager.gd    # 时间/速度管理（固定 30Hz 物理 tick、sim_delta）
│   ├── balance_config.gd  # 平衡变量加载（热重载预留）
│   └── input_bindings.gd  # 输入绑定单一真相源（input_actions.json → InputMap）
├── constants/             # L0 共享常量/词汇（world_z.gd、placement_metrics.gd）
├── entities/              # 核心实体状态快照（RefCounted）
├── ui_framework/          # L0 UI 公共层（零资产零模块依赖，见 core/ui_framework/README.md）
│   ├── ui_kit.gd          # full_rect() / widget() 代码建 UI 合规出口
│   └── components/        # progress_painter.gd 世界空间进度条基类
└── services/              # 抽象服务
    ├── audio_manager.gd   # 音频（SFX_EVENTS / SFX_POLICY / BGM 侧链）
    ├── music_director.gd  # 音乐导演（BGM 情境与战斗声场）
    ├── scene_router.gd    # 场景路由
    └── stick_prof.gd      # StickProf 性能采样
```

### 功能模块（`modules/`）标准结构

每个模块是垂直切片，自包含。以 `player_control` 为例：

```text
modules/player_control/
├── scenes/                # 模块场景（子目录按需组织）
├── scripts/               # 模块脚本（可按子域分组，如 ai/、map/）
├── assets/                # 模块专属资源（按需）
├── ui/                    # 模块专属 UI（按需）
├── data/                  # 纯数据定义类（按需）
└── api.gd                 # 公共接口契约（关键）
```

二级类型目录可按需扩展：`animations/`、`buildings/`（建筑实例 = 场景 + 专属脚本），已有先例。配置尽量放 `.tres` / `.json`，不要全堆进 `project.godot`。

## 模块化架构原则

1. **功能定边界、类型定导航**：一级目录按功能划分（`modules/`、`core/`），新功能 = 新模块；模块内二级目录按类型（scenes/、scripts/、assets/ 等）。
2. **耦合**：模块间通信走 `core/autoload/event_bus.gd` 或模块 `api.gd` 信号；不跨模块 `get_node`、不引用非 API 内部方法。
3. **接口契约**：模块对外交互只经根目录 `api.gd`。
4. **依赖分层**（只允许高层依赖低层）：
   - L0 `core/`
   - L1 基础设施：items、ui_global、fx、texture_gen、building_gen、environment、hd2d、stick_rig
   - L2 玩法：combat、formation、tactics、units、construction、organization、economy、resources、inventory、player_control、world_map、debug_gui、town_life、logistics、skill、achievement、blueprint
   - L3 组装：world（唯一 composition root）
   关键约束：stick_rig 是火柴人唯一视觉骨架；items 为物品域 L1（零出向）；tactics 为目标选择/号令共享词汇（零出向）；logistics/blueprint 为骨架占位（零出向、零装配）。
5. **审计**：改跨模块结构后跑 `python tools/audit_deps.py`（零依赖环；跨模块 preload 仅限 `api.gd` 或行内 `audit-exempt` 标记 + 理由）。
6. **新代码落点**：模块内单文件分四角色——编排根/宿主、子域助手（`scripts/<域>/` 或 `<host>_<域>.gd`）、纯算法 static 库、开发工装（只准 `tools/dev/`、`tests/dev/`）。单次新增逻辑预计超过约 100 行且功能域可命名，当场落子域助手；跑 `python tools/file_size_ratchet.py`（≥400 行拆子域或入册说明）。

## 代码规范

- 语言：GDScript
- 命名：snake_case（变量/函数），PascalCase（类）
- 信号命名：`something_happened`
- 所有公开函数须有 docstring
- 新增功能必须有对应自动化测试（TestRunner，见 `stick-world/tests/README.md`）
- 与 AI 协作时使用中文交流

## 提交信息格式

```
<type>(<scope>): <description>
```

类型：`feat` / `fix` / `refactor` / `test` / `docs` / `chore`；描述使用中文。示例：

```
feat(combat): 实现基础自动战斗单位AI
fix(org): 修复组织架构树节点层级溢出
```

## 测试要求

- 新功能要有单元测试。

### 存档格式变更必须新增 fixture

改存档 schema（`save_manager.gd` 的 `CURRENT_SCHEMA_VERSION` 增一）时，三步走全：

1. `_migration_steps` 登记升档函数（迁移链口径见 `docs/技术/架构/数据与契约/存储架构设计.md` §版本迁移链）；
2. 重跑 `godot --headless --path stick-world res://tools/save/generate_save_fixtures.tscn`，新增一份当前版 fixture 入 `tests/fixtures/saves/`；
3. `tests/integration/test_save_migration.gd` 会自动把全部 fixture 纳入回归，无需改测试。

### 改脚本后必须 `--import` 重建类缓存

新增 / 移动 / 删除带 `class_name` 的脚本后，headless 跑测试前先执行：

```bash
"$GODOT_BIN" --headless --import .
```

Godot 把全局类清单缓存在 `.godot/global_script_class_cache.cfg`，改脚本不会自动刷新，headless 下表现为 `class_name` 解析失败。`tests/run_all.sh` 与 `tools/check_godot_errors.sh` 均依赖缓存新鲜。

## 文档入口

- 文档地图：`docs/README.md`；技术地图：`docs/技术/架构/README.md`
- 文档写作规范：`AGENTS.md`「文档写作规范」
- 待办唯一入口：`docs/项目/待办事项.md`

---

# GitHub 代码检索工具（opencode MCP）

opencode 通过本地 MCP server 接入 GitHub API，弥补模型静态知识过时（新开源库、最新 API 变更、冷门库、工业级实现参考）。模型会在需要时自动调用，无需手动干预。

**位置与注册**（全局配置，非项目内）：

- MCP server 脚本：`C:\Users\fanbo\.config\opencode\github-search.mjs`
- 注册于 `~/.config/opencode/opencode.jsonc` 的 `mcp.github-search`
- 依赖 `@modelcontextprotocol/sdk`（安装于 `~/.config/opencode/node_modules`）

**工具一览**：

| 工具 | 用途 | 底层 API |
| --- | --- | --- |
| `github_code_search` | 搜源码片段（新库用法/示例/API 报错迁移） | `/search/code` |
| `github_repo_search` | 仓库元数据（选型、活跃度判断） | `/search/repositories` |
| `github_issue_search` | 报错解决方案、已知 bug 与 workaround | `/search/issues` |
| `github_readme` | 官方安装/用法（裁剪约 220 行） | `/repos/{repo}/readme` |
| `github_clone` | 下载整仓到本地（长期/系统级参考，不限制大小） | codeload tarball（可直连，不依赖代理） |

**Token 配置**：

1. GitHub → Settings → Developer settings → Personal access tokens → **Fine-grained tokens**
2. Repository access 选 **"Public repositories (read-only)"**
3. 权限仅保留：**Contents: Read** + **Metadata: Read**（只读，不泄露写权限）
4. `setx GITHUB_TOKEN "你的token"`，重启 opencode 生效

- 带 token：5000 次/小时（代码搜索必须认证）；无 token：60 次/小时（仓库/issue/README 可用，代码搜索不可用）

**克隆仓库落盘目录**：`<项目根>/external/<owner>--<repo>/`（已被 `.gitignore` 忽略，不入库；在项目内可直接 Read/Grep 深入参考）

**防上下文溢出**：所有搜索结果按 token 上限裁剪（单次 ≤8k tokens）；限流耗尽（`X-RateLimit-Remaining`）时自动降级为友好提示，不疯狂重试。
