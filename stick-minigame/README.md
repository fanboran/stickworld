# stick-minigame

火柴人放置小城——由组织模拟台长出的独立放置小游戏。目标是能上架微信/抖音小游戏平台的完整游戏，同时充当正片的系统参考实现。

- 设计真相源：[`../docs/设计/放置小游戏设计文档.md`](../docs/设计/放置小游戏设计文档.md)
- 技术架构：[`../docs/技术/架构/放置小游戏架构.md`](../docs/技术/架构/放置小游戏架构.md)
- 进度与交接：[`../docs/项目/交接/放置小游戏.md`](../docs/项目/交接/放置小游戏.md)

## 当前状态

核心经营模拟层（`src/core/`）已实装并有测试守着：十个人的落脚点，只靠玩家指令，能自举到第一把铁剑，之后挂机数千时账目与结构不坏。表现层、平台层尚未落位——`dev`/`build` 脚本已接好，但要等入口页面进来才有东西可看。

## 常用命令

```bash
npm install
npm run typecheck     # tsc --noEmit（全工程）
npm test              # vitest run（核心层纯 Node 环境）
npm run test:watch
npm run dev           # vite 开发服务器（Web 端调试）
npm run build         # 类型检查 + vite build
```

## 目录

```
src/core/          核心模拟层——纯逻辑，零 DOM/平台/第三方依赖
  catalog/           纯数据目录：物品·技能·地形·建筑·组织模板
  state/             状态类型·开局·呈报·事件总线·存档
  org/               人员索引 → 查询原语 → 编制操作 → 派生查询
  sim/               一拍内的各系统 + 固定步长主循环
  api/               Command 联合类型与分发
  util/              随机·数学·事件·结果
  index.ts           总出口
tests/             核心层测试（node 环境）
  helpers/           脚本机器人与黄金路径脚本
scripts/          开发工装（截图/打包等，隔离在这里）
temp/             渲染产物/实验输出（gitignored）
```

表现层规划落位：`src/render`（Canvas 2D 渲染底座）、`src/ui`（Canvas UI 框架与各页面）、`src/audio`、`src/platform`（平台适配：存储/广告/分享/排行榜）、`src/app`（组装根）。

## 约定

- **改状态只走 `dispatch`**；core 内禁用 `Math.random`（随机走 `util/rng` 的派生流）；core 不 import 任何 DOM/平台符号。
- 表现层与测试只从 `@/core`（总出口）进核心层。
- **每写一份就过类型检查**；稳定节点即提交。
- 单文件 400 行硬顶（`tools/file_size_ratchet.py` 同管本工程 `.ts`）——超了拆子域文件，逻辑与文件同批提交。
- 文件头注释写"这一块是什么、口径为什么这样定"。

## 测试工位

- `tests/core.test.ts`——开局形态、确定性、账目非负、存档往返与拒读。
- `tests/bootstrap.test.ts`——**黄金路径**：自举到第一把铁剑。失败时输出场地快照与里程碑时间线。
- `tests/soak.test.ts`——自举后挂机数千时，逐段验不变量。
- `tests/helpers/bot.ts`——脚本机器人：只会发玩家指令。岗位表一条＝一个座位，表序即优先级。

改了核心规则先跑黄金路径：它红了大半是"游戏走不通了"而不是"测试坏了"。
