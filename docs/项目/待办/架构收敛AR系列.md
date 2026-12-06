# 架构收敛 AR 系列（2026-09-11 立项）
> AR = Architecture Refactoring（架构收敛）缩写，2026-09-11 立项时的条目前缀，无其他含义。AR-1 装配下沉 = 启动装配从中央 system_setup 下放各模块；AR-4 信号卫生 = 死信号清理与新信号登记纪律；AR-6 装配守护 = audit_deps 棘轮（依赖债务只减不增）。

> 实测数据与证据：[`架构审计_2026-09-11.md`](../审计/架构审计_2026-09-11.md)（临时审计快照，AR 全部完成后删除）。方案标注【提案/待定】；架构深化单开分支专项讨论（见末条），届时定文档形态与排期。

- [ ] **AR-1 装配下沉（大，长期增量）**：装配器已拆分至 `modules/world/scripts/setup/`（`system_setup.gd` + system_setup_core_systems.gd 等域助手），装配器跨模块 preload（到内部文件，非 api.gd）按 composition root 豁免——豁免口径 = `system_setup.gd` 单文件（audit_deps 的 ASSEMBLER 白名单），实测数以 `tools/audit_deps.py` 输出为准。**首批已落地**：inventory / construction / resources 三模块自建 `setup.gd::assemble()` 自持实例化（模块 setup.gd 只 preload 本模块文件、经 `root: Node` 动态回引宿主防环；SystemSetup 保留步骤表编排、call_deferred 时序与跨模块接线——建造注入/初始资源/HUD 资源条等），装配器跨模块 preload 42→37；**4 处未豁免越界已清偿归零**（hd2d_world.tscn → `Hd2dAPI.WORLD_SCENE`、sketch_cloud → `UIAPI.SKETCH_CLOUD`、dev_scene_escape 主菜单/模板目录路径 → UIAPI 常量——其在役 autoload 非演示残骸，走契约边界化非整删）。余项：其余模块随改随迁、world 持 ConstructionManager/ResourceManager/OrganizationManager 强引用等装配根余项（原 C2 剩余）随本项收敛；越界总数（preload+裸字符串）只降不升已由 AR-6 棘轮守护
- [ ] **架构深化单开分支讨论**（创始人指示：AR 执行排期届时定；文档形态讨论时以下为既定事实——架构目录已有 README 地图页、总纲形态文档已试写并撤销（与既有文档定位重复），增量已并入 AGENTS 原则第 4 条/本文件/模块依赖关系.md）
