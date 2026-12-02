#!/usr/bin/env node
/* 素材拉取——把正片仓库里现成的字体与图标拷进 public/assets/（该目录 gitignored）。
   用法: node scripts/fetch-assets.mjs [--icons all | --icons 矿石,麦穗,木门 | --no-icons]
   正片素材真相源: stick-world/assets/{fonts,icons}/。新 clone / 新 worktree 先跑一次。
   上包前另做子集化与按需挑选（见打包脚本），这里只管开发期有图可用。 */

import { copyFileSync, existsSync, mkdirSync, readdirSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const project = resolve(here, "..");
const mainAssets = resolve(project, "..", "stick-world", "assets");
const out = join(project, "public", "assets");

const args = process.argv.slice(2);
const argOf = (name, fallback) => {
  const i = args.indexOf(name);
  return i >= 0 && args[i + 1] !== undefined ? args[i + 1] : fallback;
};

function copy(src, dest) {
  if (!existsSync(src)) {
    console.warn(`[fetch-assets] 缺文件：${src}`);
    return false;
  }
  mkdirSync(dirname(dest), { recursive: true });
  copyFileSync(src, dest);
  return true;
}

let n = 0;
for (const f of ["StickHand-Regular.ttf", "ZCOOLKuaiLe-Regular.ttf"]) {
  if (copy(join(mainAssets, "fonts", f), join(out, "fonts", f))) n++;
}

const icons = argOf("--icons", "all");
if (icons !== "none" && !args.includes("--no-icons")) {
  const dir = join(mainAssets, "icons");
  const wanted = icons === "all" ? null : new Set(icons.split(",").map(s => s.trim()));
  if (existsSync(dir)) {
    for (const f of readdirSync(dir)) {
      if (!f.endsWith("_64.png")) continue;
      const key = f.replace(/_64\.png$/, "");
      if (wanted && !wanted.has(key)) continue;
      if (copy(join(dir, f), join(out, "icons", f))) n++;
    }
  } else {
    console.warn(`[fetch-assets] 找不到图标目录：${dir}`);
  }
}
console.log(`[fetch-assets] 拷贝 ${n} 个文件 → ${out}`);
