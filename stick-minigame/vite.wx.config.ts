import { defineConfig } from "vite";
import { fileURLToPath } from "node:url";

// 微信小游戏包：入口是 src/wx/main.ts，产出单文件 dist-wx/game.js（IIFE，不走 HTML）。
// 字体子集、图标拷贝、game.json / project.config.json 由 scripts/build-wx.mjs 补齐。
export default defineConfig({
  base: "./",
  resolve: {
    alias: { "@": fileURLToPath(new URL("./src", import.meta.url)) },
  },
  build: {
    outDir: "dist-wx",
    emptyOutDir: true,
    // 素材由打包脚本按需要拷（字体要子集化，不能整份塞进包）
    copyPublicDir: false,
    assetsInlineLimit: 0,
    sourcemap: false,
    // 小游戏基础库的内核跟着 iOS/Android 微信走；ES2017 足够，且不必为老设备背 ES5 体积
    target: "es2017",
    lib: {
      entry: fileURLToPath(new URL("./src/wx/main.ts", import.meta.url)),
      formats: ["iife"],
      name: "StickTown",
      fileName: () => "game.js",
    },
    rollupOptions: {
      output: {
        // 小游戏只认一个入口文件：动态 import 一律并进来
        inlineDynamicImports: true,
      },
    },
  },
});
