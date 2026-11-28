# stick-minigame

火柴人放置小城——由组织模拟台长出的独立放置小游戏。目标是能上架微信/抖音小游戏平台的完整游戏，同时充当正片的系统参考实现。

- 设计真相源：[`../docs/设计/放置小游戏设计文档.md`](../docs/设计/放置小游戏设计文档.md)
- 技术架构：[`../docs/技术/架构/放置小游戏架构.md`](../docs/技术/架构/放置小游戏架构.md)
- 进度与交接：[`../docs/项目/交接/放置小游戏.md`](../docs/项目/交接/放置小游戏.md)
- 待办与提案：[`../docs/项目/待办事项.md`](../docs/项目/待办事项.md)「放置小游戏」一节

## 当前状态

核心经营模拟层（`src/core/`）已实装并有测试守着：十个人的落脚点，只靠玩家指令，能自举到第一把铁剑，之后挂机数千时账目与结构不坏。

表现层已落位，Web 端可玩：`npm run dev` 开页面即进游戏——城镇街景、主界面、建筑/建造/组织/仓库/设置各面板；照着"下一步"点，从落脚点到第一把铁剑约七分钟（×1 速），之后"下一枚图章"接着指路。小游戏平台入口、军备与出征、地图、音频未接；图标由 3D 建模子代理用 Blender 从零整体重做（Q版、漫画感）、并线在做。进度见交接档。

## 常用命令

```bash
npm install
npm run typecheck     # tsc --noEmit（全工程）
npm test              # vitest run（核心层纯 Node 环境）
npm run test:watch
npm run test:dev      # 开发工装（tests/dev/，不进正式测试集）：战斗对照实验、节奏追踪
npm run dev           # vite 开发服务器（Web 端调试）；?demo=<名> 开演示页，不带参数进正式游戏
npm run build         # 类型检查 + vite build
node scripts/probe.mjs --demo app/game --file scripts/probes/tour.js --out temp/shots/tour   # 核心循环巡检：整组截图 + 时间线
```

## 目录

```
src/core/          核心模拟层——纯逻辑，零 DOM/平台/第三方依赖
  catalog/           纯数据目录：物品·技能·地形·建筑·组织模板
  state/             状态类型·开局·呈报·事件总线·存档
  org/               人员索引 → 查询原语 → 编制操作 → 派生查询
  sim/               一拍内的各系统 + 固定步长主循环
  api/               Command 联合类型与分发
  guide/             开局引导：顾问（下一步）、派工、里程碑图章
  battle/            无头战斗核心（冻结）
  util/              随机·数学·事件·结果
  index.ts           总出口
src/render/        Canvas 渲染底座、火柴人骨架、手绘线条
src/ui/            自绘控件库：core 内核 → draw → widgets → layout
src/view/          视图模型：由核心状态派生的只读模型（城镇视图、界面模型、各面板模型）
src/app/           游戏控制器、外壳、场景适配器（scene/）、界面适配器（ui/）、启动装配、演示页
src/platform/      平台层：存储、震动、广告、时钟（现只有 Web 实现）
tests/             测试（node 环境）
  helpers/           脚本机器人、黄金路径脚本、假画布、假平台
  dev/               开发工装：战斗对照实验、节奏追踪
scripts/          开发工装：截图工位、页内探针、控件库自检、巡检脚本（probes/）
temp/             渲染产物/实验输出（gitignored）
```

## 约定

- **改状态只走 `dispatch`**；core 内禁用 `Math.random`（随机走 `util/rng` 的派生流）；core 不 import 任何 DOM/平台符号。
- 表现层与测试只从 `@/core`（总出口）进核心层。
- **每写一份就过类型检查**；稳定节点即提交。
- 单文件 400 行硬顶（`tools/file_size_ratchet.py` 同管本工程 `.ts`）——超了拆子域文件，逻辑与文件同批提交。
- 文件头注释写"这一块是什么、口径为什么这样定"。

## 测试工位

- `tests/core.test.ts`——开局形态、确定性、账目非负、存档往返与拒读。
- `tests/bootstrap.test.ts`——**黄金路径**：自举到第一把铁剑。失败时输出场地快照与里程碑时间线。
- `tests/guide.test.ts` / `tests/construction.test.ts`——开局引导可玩性、施工优先与两条节奏下界。
- `tests/ui.test.ts` / `tests/scene.test.ts` / `tests/townCamera.test.ts`——无头界面与场景：假画布上点真实控件走通开局；点选、跟人、缩放锚点；镜头规则。
- `tests/soak.test.ts`——自举后挂机数千时，逐段验不变量。
- `tests/dev/pacingTrace.test.ts`——节奏追踪：每一时花在什么上、最长的空等（`npm run test:dev`）。
- `tests/helpers/bot.ts`——脚本机器人：只会发玩家指令。岗位表一条＝一个座位，表序即优先级。

改了核心规则先跑黄金路径：它红了大半是"游戏走不通了"而不是"测试坏了"。改了界面重跑核心循环巡检并逐张看图——布局问题肉眼一秒就能看出来，测试查不出来。
