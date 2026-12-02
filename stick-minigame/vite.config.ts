import { defineConfig } from "vite";
import { fileURLToPath } from "node:url";

// Web 端开发/调试用配置。小游戏包不走这里——由 scripts/ 下的打包脚本把产物包成平台入口（CommonJS game.js）。
export default defineConfig({
  base: "./",
  resolve: {
    alias: { "@": fileURLToPath(new URL("./src", import.meta.url)) },
  },
  server: {
    host: "127.0.0.1",
    strictPort: false,
  },
  build: {
    // 小游戏主包有硬上限：默认不内联大资源，也不生成体积不可控的 sourcemap
    assetsInlineLimit: 0,
    sourcemap: false,
    target: "es2020",
  },
});
