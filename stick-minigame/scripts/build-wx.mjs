#!/usr/bin/env node
/* 微信小游戏打包——在 dist-wx/ 出一份微信开发者工具能直接导入的小游戏项目：
     game.js               Vite 打出来的单文件（IIFE）
     game.json             竖屏、不显示状态栏
     project.config.json   AppID（从 wx.config.json 读）、小游戏编译类型
     assets/icons/*.png    小游戏用到的 64 档图标
     assets/fonts/*.ttf    子集化后的两款字体（全量中文字体 3MB，主包放不下）
   用法: npm run build:wx
   字体子集化用 fontTools（py -3.12 或环境变量 PYTHON 指定的解释器）；没有就警告并拷全量字体。 */

import { execFileSync } from "node:child_process";
import { copyFileSync, existsSync, mkdirSync, readdirSync, readFileSync, rmSync, statSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const project = resolve(here, "..");
const root = resolve(project, "..");
const out = join(project, "dist-wx");
const srcDir = join(project, "src");
const publicDir = join(project, "public", "assets");
const libIcons = join(root, "stick-world", "assets", "icons");

const arg = (name, fallback) => {
  const i = process.argv.indexOf(name);
  return i >= 0 && process.argv[i + 1] !== undefined ? process.argv[i + 1] : fallback;
};

/** AppID：wx.config.json（不入库）> 环境变量 WX_APPID > 占位 */
function appid() {
  const cfg = join(project, "wx.config.json");
  if (existsSync(cfg)) {
    try {
      const v = JSON.parse(readFileSync(cfg, "utf8")).appid;
      if (typeof v === "string" && v.trim()) return v.trim();
    } catch {
      console.warn("[build-wx] wx.config.json 读不懂，改用环境变量或占位 AppID");
    }
  }
  return process.env.WX_APPID || "wx0000000000000000";
}

/** 走一遍 Vite（lib 模式，单文件 IIFE） */
function build() {
  mkdirSync(out, { recursive: true });
  execFileSync(process.platform === "win32" ? "npx.cmd" : "npx", ["vite", "build", "-c", "vite.wx.config.ts"], {
    cwd: project,
    stdio: "inherit",
    shell: process.platform === "win32",
  });
}

/** 收集源码里出现过的所有字符：游戏里的字都在 src 的字符串与目录表里 */
function charset() {
  const chars = new Set();
  for (let c = 0x20; c <= 0x7e; c++) chars.add(String.fromCodePoint(c));
  const walk = dir => {
    for (const f of readdirSync(dir)) {
      const p = join(dir, f);
      const st = statSync(p);
      if (st.isDirectory()) walk(p);
      else if (p.endsWith(".ts")) for (const ch of readFileSync(p, "utf8")) chars.add(ch);
    }
  };
  walk(srcDir);
  // 字体子集工具要 UTF-8 文本；换行与制表不参与
  for (const ch of ["\n", "\r", "\t"]) chars.delete(ch);
  const file = join(project, "temp", "wx-charset.txt");
  mkdirSync(dirname(file), { recursive: true });
  writeFileSync(file, [...chars].join(""), "utf8");
  return { file, count: chars.size };
}

/** 字体子集化：优先 py -3.12，其次 PYTHON，其次 python（都可能没有 fontTools） */
function subsetFont(src, dest, textFile) {
  const candidates = process.env.PYTHON ? [[process.env.PYTHON, []]] : [["py", ["-3.12"]], ["python", []]];
  for (const [cmd, prefix] of candidates) {
    try {
      execFileSync(
        cmd,
        [...prefix, "-m", "fontTools.subset", src, `--text-file=${textFile}`, `--output-file=${dest}`, "--no-hinting", "--layout-features=*"],
        { stdio: "pipe" },
      );
      return true;
    } catch {
      // 换下一个解释器
    }
  }
  return false;
}

/** 与 src/ui/draw/icons.ts 的 iconKey 同算法：UTF-16 code unit 的 FNV-1a。
    微信包内不能依赖中文文件名——wx.createImage 对中文/编码路径兼容不稳，包内全用 ASCII。 */
function iconKey(name) {
  let h = 2166136261 >>> 0;
  for (let i = 0; i < name.length; i++) {
    h ^= name.charCodeAt(i);
    h = Math.imul(h, 16777619) >>> 0;
  }
  return `i${h.toString(36)}`;
}

/** 拷 64 档图标（小游戏的画布封顶 2 倍、图标最大 30 逻辑像素，64 档够用）。
    包内文件名换成 iconKey 哈希，运行时同一哈希拼路径；碰撞直接报错，不静默覆盖。 */
function copyIcons() {
  const dst = join(out, "assets", "icons");
  mkdirSync(dst, { recursive: true });
  const from = existsSync(publicDir) ? join(publicDir, "icons") : libIcons;
  if (!existsSync(from)) {
    console.warn(`[build-wx] 找不到图标目录：${from}（先跑 npm run assets）`);
    return 0;
  }
  let n = 0;
  const seen = new Map();
  for (const f of readdirSync(from)) {
    if (!f.endsWith("_64.png")) continue;
    const name = f.slice(0, -7);
    const key = iconKey(name);
    const hit = seen.get(key);
    if (hit) throw new Error(`[build-wx] 图标哈希碰撞：${hit} / ${name} → ${key}`);
    seen.set(key, name);
    copyFileSync(join(from, f), join(dst, `${key}.png`));
    n++;
  }
  return n;
}

function copyFonts(text) {
  const dst = join(out, "assets", "fonts");
  mkdirSync(dst, { recursive: true });
  const fonts = [["StickHand-Regular.ttf", "手写体"], ["ZCOOLKuaiLe-Regular.ttf", "圆体"]];
  for (const [file, name] of fonts) {
    const src = join(publicDir, "fonts", file);
    const dest = join(dst, file);
    if (!existsSync(src)) {
      console.warn(`[build-wx] 缺字体：${src}（先跑 npm run assets）`);
      continue;
    }
    const ok = subsetFont(src, dest, text.file);
    console.log(`[build-wx] ${name}：${ok ? "已子集化" : "缺 fontTools，拷全量（包体可能超限）"} ${file}`);
    if (!ok) copyFileSync(src, dest);
  }
}

/** 包内两样配置文件 */
function writeConfigs() {
  const id = appid();
  writeFileSync(
    join(out, "game.json"),
    JSON.stringify({ deviceOrientation: "portrait", showStatusBar: false, networkTimeout: { request: 10000, downloadFile: 10000 } }, null, 2) + "\n",
    "utf8",
  );
  writeFileSync(
    join(out, "project.config.json"),
    JSON.stringify(
      {
        appid: id,
        compileType: "game",
        libVersion: "3.3.4",
        projectname: "stick-minigame",
        setting: {
          es6: true,
          enhance: true,
          minified: true,
          urlCheck: false,
          postcss: false,
          ignoreDevUnusedFiles: false,
          ignoreUploadUnusedFiles: false,
        },
      },
      null,
      2,
    ) + "\n",
    "utf8",
  );
  if (id.startsWith("wx0000")) console.warn("[build-wx] 没配 AppID：复制 wx.config.example.json 为 wx.config.json 再填");
}

function sizeOf(dir) {
  let bytes = 0;
  for (const f of readdirSync(dir)) {
    const p = join(dir, f);
    const st = statSync(p);
    bytes += st.isDirectory() ? sizeOf(p) : st.size;
  }
  return bytes;
}

const text = charset();
build();
const icons = copyIcons();
copyFonts(text);
writeConfigs();
// Vite 自己会清一次 outDir；若上面某步失败留下半份，下次构建前清掉缓存目录
rmSync(join(out, "assets", ".vite"), { recursive: true, force: true });
const mb = (b) => (b / 1024 / 1024).toFixed(2);
console.log(`[build-wx] 就绪：${out}`);
console.log(`[build-wx] 图标 ${icons} 枚、字符集 ${text.count} 个；包体约 ${mb(sizeOf(out))} MB（主包上限 4MB）`);
