# 初始化与操作手册（一次性）

> 只在**首次拉取仓库、换设备或偶发分支 / 子模块操作**时读；日常会话约定见 [`AGENTS.md`](../AGENTS.md)，不需要读本档。

## 一、首次初始化

1. **一键自举与校验**：仓库根执行 `bash tools/bootstrap.sh`（Windows PowerShell：`.\tools\bootstrap.ps1`）；`--check` 只校验、`--dry-run` 只打印计划。脚本按 `GODOT_BIN`/`BLENDER_BIN`/`PYTHON_BIN` 与 PATH、各平台常见安装位探测，不写死单机盘符。
2. **工具链**：Godot 4.x（读 `GODOT_BIN`）；Python 3.10+（虚拟环境固定在仓库根 `.venv/`）；产 3D 构件时 Blender 4.x+（读 `BLENDER_BIN`）。
3. **克隆与子模块**：

   ```bash
   git clone <repo-url> stickworld
   cd stickworld
   git submodule update --init -- stick-world/config/strategic_map
   git submodule update --init -- stick-world/modules/hd2d/assets/tex/proto25d/composed
   ```

4. **重建类缓存**：

   ```bash
   "$GODOT_BIN" --headless --import .
   ```

5. **自检**：`bash tests/run_all.sh`（TestRunner 分层见 `stick-world/tests/README.md`）。

## 二、分支与 worktree

- 主分支 `main`；任务分支 `agent/<后缀>`，修复分支 `fix/<issue>`。
- 主工作区留 `main`，任务分支用独立 worktree（多会话并行，避免提交串线）：

  ```bash
  git worktree add .temp/<任务名> -b agent/<后缀>
  # 首跑 headless 前拷热缓存，否则全量资产导入 10 分钟起步
  cp -r stick-world/.godot .temp/<任务名>/stick-world/.godot
  cd .temp/<任务名>
  git submodule update --init -- stick-world/config/strategic_map
  git submodule update --init -- stick-world/modules/hd2d/assets/tex/proto25d/composed
  ```

- 各 worktree 的 `temp/`（gitignored）独立，渲染 / 验收产物不共享；收线后 `git worktree remove`，合并并删分支。
- 稳定节点即提交；worktree 目录不进库，未提交的工作只存在于磁盘上。

## 三、子模块改动

两个 submodule 是独立仓库，主仓只记指针：

- `stick-world/config/strategic_map` → `stickworld-mapdata`（战略图 png/json/bin 及 `.import`）。
- `stick-world/modules/hd2d/assets/tex/proto25d/composed` → `stickworld-carddata`（组合建筑卡、`.import`、`cards.json`）；重烘后经 `tools/dev/sync_baked_cards.py` 同步。

纪律：

- 改动在子模块内提交，**主仓 bump 指针**——两仓都要提交，只动一边会丢。
- 本地免网络拉取：用 `-c` 临时指向已有检出并放行 file 协议，**不写 `git config`**：

  ```bash
  git -c protocol.file.allow=always -c submodule.stick-world/config/strategic_map.url="F:/VSCode/stickworld/stick-world/config/strategic_map" submodule update --init -- stick-world/config/strategic_map
  ```

  组合卡把路径换成 `stick-world/modules/hd2d/assets/tex/proto25d/composed`。
- 子模块根带 `.gitattributes`（`.import` / `json` 按 LF 检出）；新开子模块照带，否则 Windows autocrlf 会让旁车全部假脏。
- 组合卡未初始化时卡库只有功能卡，城市与街景照常出图；读卡库的测试须在两种状态下都绿。

## 四、存档与类缓存

改存档 schema（`save_manager.gd` 的 `CURRENT_SCHEMA_VERSION` 增一）三步走全：

1. `_migration_steps` 登记升档函数（契约见 `docs/技术/架构/数据与契约/存储架构设计.md` §版本迁移链）；
2. 重跑 `godot --headless --path stick-world res://tools/save/generate_save_fixtures.tscn`，新增当前版 fixture 入 `stick-world/tests/fixtures/saves/`；
3. `tests/integration/test_save_migration.gd` 自动纳入回归。

新增 / 移动 / 删除带 `class_name` 的脚本后，headless 测试前先 `--import`（同 §一.4）。

## 五、常用命令

- 全量测试：`bash tests/run_all.sh`
- 日志 / 报错扫描：`bash stick-world/tools/check_godot_errors.sh`
- 静默出图：`bash tools/dev/shot.sh <res:// 场景>`
- 结构自检：`python tools/audit_deps.py`；行数棘轮：`python tools/file_size_ratchet.py`
- Godot 类参考（项目外）：`F:\VSCode\godot-docs\doc\classes\<类名>.xml`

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
