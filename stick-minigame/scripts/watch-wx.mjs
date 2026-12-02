#!/usr/bin/env node
/* 微信小游戏热打包——源码一存就重打 dist-wx，微信开发者工具里点“编译”即可看到最新版。
   解决的是“改完代码还要叫人重打包”的来回：监听 src/、图标/字体与打包脚本，文件系统级触发，
   AI 改或人改都会重打。首跑先做一次全量（类型检查 + Vite 单文件 + 图标/字体/配置）。

   用法:
     npm run watch:wx
   停止：Ctrl+C。构建失败不会退出监听，修好再保存会再试。 */

import { spawn } from 'node:child_process';
import { createHash } from 'node:crypto';
import { existsSync, readdirSync, statSync, watch } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const project = resolve(here, '..');
const npm = process.platform === 'win32' ? 'npm.cmd' : 'npm';

let child = null;
let pending = false;
let timer = null;
let ran = 0;
let lastHash = '';

/** 内容指纹：同一次保存常触发好几条 fs 事件，指纹没变就不重复打包 */
function treeHash() {
  const h = createHash('sha1');
  const roots = [
    join(project, 'src'),
    join(project, 'public', 'assets', 'icons'),
    join(project, 'public', 'assets', 'fonts'),
    join(project, 'vite.wx.config.ts'),
    join(project, 'scripts', 'build-wx.mjs'),
  ];
  for (const root of roots) {
    if (!existsSync(root)) continue;
    const st = statSync(root);
    if (st.isFile()) {
      h.update(`${root}:${st.mtimeMs}:${st.size}`);
      continue;
    }
    for (const rel of readdirSync(root, { recursive: true })) {
      const p = join(root, rel);
      const s = statSync(p);
      if (s.isFile()) h.update(`${p}:${s.mtimeMs}:${s.size}`);
    }
  }
  return h.digest('hex');
}

function build() {
  if (child) {
    // 上一轮还没打完：记一笔，打完再走一次防抖
    pending = true;
    return;
  }
  const hash = treeHash();
  if (hash === lastHash) {
    pending = false;
    return;
  }
  lastHash = hash;
  ran += 1;
  if (ran > 1) console.log(`[watch-wx] 改动 → 重打（第 ${ran - 1} 次）…`);
  child = spawn(npm, ['run', 'build:wx'], {
    cwd: project,
    stdio: 'inherit',
    shell: process.platform === 'win32',
  });
  child.on('exit', code => {
    child = null;
    if (code !== 0) console.error(`[watch-wx] 构建失败（退出码 ${code}）；修好后保存会再试`);
    if (pending) {
      pending = false;
      schedule();
    }
  });
}

function schedule() {
  clearTimeout(timer);
  timer = setTimeout(build, 500);
}

const watched = [
  join(project, 'src'),
  join(project, 'public', 'assets', 'icons'),
  join(project, 'public', 'assets', 'fonts'),
  join(project, 'vite.wx.config.ts'),
  join(project, 'scripts', 'build-wx.mjs'),
];
for (const p of watched) {
  if (!existsSync(p)) continue;
  try {
    watch(p, { recursive: true }, schedule);
  } catch (e) {
    console.error(`[watch-wx] 监听失败：${p}（${e.message}）`);
  }
}

console.log('[watch-wx] 已监听 src/、图标/字体与打包脚本');
console.log('[watch-wx] 保存后自动重打 dist-wx；微信开发者工具里点「编译」即可看到最新版');
build();

process.on('SIGINT', () => {
  if (child) child.kill();
  process.exit(0);
});
process.on('SIGTERM', () => {
  if (child) child.kill();
  process.exit(0);
});
