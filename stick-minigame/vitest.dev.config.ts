import { defineConfig } from "vitest/config";
import { fileURLToPath } from "node:url";

// 开发工装（tests/dev/）单独跑：对照实验、批量对局、诊断追踪——不进 npm test 的正式集。
//   npm run test:dev                         跑全部
//   npx vitest run --config vitest.dev.config.ts tests/dev/battleLab.test.ts -t "弓"    只跑名字匹配的
export default defineConfig({
  resolve: { alias: { "@": fileURLToPath(new URL("./src", import.meta.url)) } },
  test: {
    include: ["tests/dev/**/*.test.ts"],
    environment: "node",
    testTimeout: 120000,
  },
});
