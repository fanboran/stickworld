# 架构收敛 AR 系列（2026-09-11 立项）
> AR = Architecture Refactoring（架构收敛）缩写，2026-09-11 立项时的条目前缀，无其他含义。AR-1 装配下沉 = 启动装配从中央 system_setup 下放各模块；AR-4 信号卫生 = 死信号清理与新信号登记纪律；AR-6 装配守护 = audit_deps 棘轮（依赖债务只减不增）。

> 实测数据与证据：[`架构审计_2026-09-11.md`](../审计/架构审计_2026-09-11.md)（临时审计快照，AR 全部完成后删除）。方案标注【提案/待定】；架构深化单开分支专项讨论（见末条），届时定文档形态与排期。

- [ ] **AR-1 装配下沉（大，长期增量）**：装配器已拆分至 `modules/world/scripts/setup/`（`system_setup.gd` + system_setup_core_systems.gd 等域助手），装配器跨模块 preload（到内部文件，非 api.gd）按 composition root 豁免——豁免口径 = `system_setup.gd` 单文件（audit_deps 的 ASSEMBLER 白名单），实测数以 `tools/audit_deps.py` 输出为准。**首批已落地**：inventory / construction / resources 三模块自建 `setup.gd::assemble()` 自持实例化（模块 setup.gd 只 preload 本模块文件、经 `root: Node` 动态回引宿主防环；SystemSetup 保留步骤表编排、call_deferred 时序与跨模块接线——建造注入/初始资源/HUD 资源条等），装配器跨模块 preload 42→37；**4 处未豁免越界已清偿归零**（hd2d_world.tscn → `Hd2dAPI.WORLD_SCENE`、sketch_cloud → `UIAPI.SKETCH_CLOUD`、dev_scene_escape 主菜单/模板目录路径 → UIAPI 常量——其在役 autoload 非演示残骸，走契约边界化非整删）。余项：其余模块随改随迁、world 持 ConstructionManager/ResourceManager/OrganizationManager 强引用等装配根余项随本项收敛；越界总数（preload+裸字符串）只降不升已由 AR-6 棘轮守护
- [ ] **架构深化单开分支讨论**（创始人指示：AR 执行排期届时定；文档形态讨论时以下为既定事实——架构目录已有 README 地图页、总纲形态文档已试写并撤销（与既有文档定位重复），增量已并入 AGENTS 原则第 4 条/本文件/模块依赖关系.md）

## 关联债务（随本行走查）

- 架构位置审计·余项：`behavior_harvest` NPC 采集仍保留 `ResourcesApi` 查找兜底；低危重复/孤儿清扫（`_balance_config` ×3、world_map l2/l3 平行重复、孤儿 .uid / 装饰资源场景 / 幽灵 group）；debug 面板路径查找按审计口径容忍登记（明细见 git 历史）
- headless 导入段崩（全仓）：非确定性段崩 139；现行配方 = `--import` 循环至 EXIT=0；根因低优先续查（处置与画像见下文并入节）
- 工位临时目录隔离：烘焙工作区挪专用目录 + `temp/` 加 `.gdignore`（做法见下文并入节）

## 工位临时目录隔离（并入本档）

- 症状：worktree 的 `stick-world/temp/` 下留正式脚本副本 → Godot 把两份同名 `class_name` 都登记进全局类表，正式脚本反而解析失败；目录 gitignored，`--import` 还会给副本生成 `.uid`/`.import` 并把截图导成 ctex。
- 不能直接给 temp 加 `.gdignore`：烘焙工作区 `temp/proto25d/cards/` 依赖 Godot 扫描生成 `.import` 旁车（`apply_card_import` / `sync_baked_cards` / `card_import_probe` 三处会断）。
- 做法：① 烘焙工作区挪专用导入目录（如 `tests/dev/_bake_work/`，`.gitignore` 加行；一并改 `blender_proto` / `bake_export` / `probe_interiors` 输出路径、sync/apply 缺省目录、`card_import_probe` 缺省参数与文档示例）；② `temp/` 加 `.gdignore` 入库（`.gitignore` 的 `temp/` 改 `temp/*` 加 `!.gdignore`）；③ 各 worktree 跑一次 `--headless --import` 重建类表。
- 已验证：`.gdignore` 下类表不收录 temp 脚本（带对照）；`--script`/`--scene` 按路径仍可加载；正式代码对 `res://temp/` 的引用全是落盘产物。

## 主仓 headless 导入段崩（并入本档）

- 症状：`--headless --import` 段错误 exit 139，主仓与 fresh worktree 均复现；死点在重导入队列漂移，全程零 ERROR/WARNING；缓存跨次累积——循环重跑至 EXIT=0 可收敛（当前配方）。
- 已排除：9 张 `.import` 参数变更、GDExtension 双禁用、`rl_core` 缺 DLL、字体/资产本体；画像 = 非确定性段崩，疑环境层（AV 实时扫描/内存）或引擎导入器并发缺陷。
- 段崩副作用处置：删截断的 ctex 与 `valid=false` 的 `.import` 残迹；孤儿 `.md5` 会让 Godot 误判已导入——配方 = 删孤儿 `.md5` → 删损伤 `.import` 触发重导 → 恢复 HEAD 的 `.import`（保住压缩参数）→ 重导落位。
- 根因续查（低优先，不阻塞）：可试排 AV 实时扫描排除目录、换引擎版本对照；每轮结论回写本处。
