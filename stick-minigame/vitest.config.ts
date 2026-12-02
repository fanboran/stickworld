import { defineConfig } from "vitest/config";
import { fileURLToPath } from "node:url";

// 核心模拟层的测试在纯 Node 环境跑（无 DOM）——这是"逻辑不依赖渲染/平台"的硬门禁：
// 任何 core/ 下的文件一旦引用 window/document，测试环境会直接报未定义。
export default defineConfig({
  resolve: { alias: { "@": fileURLToPath(new URL("./src", import.meta.url)) } },
  test: {
    include: ["tests/**/*.test.ts"],
    // 开发工装（对照实验、参数扫掠、逐拍追踪）走 npm run test:dev，不进正式集
    exclude: ["**/node_modules/**", "tests/dev/**"],
    environment: "node",
    testTimeout: 20000,
  },
});
