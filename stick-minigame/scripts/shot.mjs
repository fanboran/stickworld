#!/usr/bin/env node
/* 截图工位——一条命令出图：自启 Vite 开发服务器 → 无头 Chrome（DevTools 协议，精确视口）打开演示页 → PNG 落盘。
   AI 验收视觉产物的主力工具：改完代码不必手开浏览器，跑一条命令就拿到图。
   页面有未捕获异常或 console.error 时打印出来并以退出码 2 结束（图照出）。

   用法:
     node scripts/shot.mjs --demo smoke
     node scripts/shot.mjs --demo render/battle --size 390x844 --size 360x780 --dpr 2 --wait 2000
     node scripts/shot.mjs --demo ui/kit --query "tab=org&debug=1" --out-dir temp/shots/kit
   选项:
     --demo <名>     演示名（src/<名>.demo.ts；末段同名唯一时可只写末段），可重复
     --size <WxH>    视口逻辑尺寸，可重复（默认 390x844）
     --dpr <n>       设备像素比（默认 2）
     --wait <ms>     加载完成后真实等待再截（默认 1200）
     --query <串>    附加 URL 查询串
     --ready <表达式> 等到页内表达式为真再截（可选；与 --wait 取晚）
     --out-dir <目录> 输出目录（默认 temp/shots）
     --chrome <路径> 浏览器可执行文件（默认自动找 Chrome / Edge）
   输出名: <demo 把 / 换成 ->@<W>x<H>.png，路径逐行打印（绝对路径，可直接贴给创始人）。 */

import { writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { createServer } from "vite";
import { launch, sleep } from "./lib/cdp.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const project = resolve(here, "..");

function parse(argv) {
  const opt = { demo: [], size: [], dpr: 2, wait: 1200, query: "", ready: "", outDir: "temp/shots", chrome: "" };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === "--demo") opt.demo.push(argv[++i]);
    else if (a === "--size") opt.size.push(argv[++i]);
    else if (a === "--dpr") opt.dpr = Number(argv[++i]);
    else if (a === "--wait") opt.wait = Number(argv[++i]);
    else if (a === "--query") opt.query = argv[++i];
    else if (a === "--ready") opt.ready = argv[++i];
    else if (a === "--out-dir") opt.outDir = argv[++i];
    else if (a === "--chrome") opt.chrome = argv[++i];
  }
  if (!opt.demo.length) opt.demo.push("smoke");
  if (!opt.size.length) opt.size.push("390x844");
  return opt;
}

async function main() {
  const opt = parse(process.argv.slice(2));
  const outDir = resolve(project, opt.outDir);
  const server = await createServer({
    root: project,
    logLevel: "error",
    server: { host: "127.0.0.1", port: 0, strictPort: false },
  });
  await server.listen();
  const base = server.resolvedUrls.local[0];
  const done = [];
  const page = await launch({ dpr: opt.dpr, chrome: opt.chrome });
  try {
    for (const size of opt.size) {
      const [w, h] = size.split("x").map(Number);
      await page.setViewport(w, h, opt.dpr);
      for (const demo of opt.demo) {
        const q = new URLSearchParams({ demo, w: String(w), h: String(h) });
        if (opt.query) for (const [k, v] of new URLSearchParams(opt.query)) q.set(k, v);
        page.errors.length = 0;
        await page.goto(`${base}?${q}`);
        await sleep(opt.wait);
        if (opt.ready && !(await page.waitFor(opt.ready, 8000))) console.warn(`[shot] 等不到就绪条件：${opt.ready}`);
        const out = join(outDir, `${demo.replace("/", "-")}@${w}x${h}.png`);
        await page.shot(out);
        done.push(out);
        console.log(out);
        for (const e of page.errors) console.log(`  ${e}`);
      }
    }
  } finally {
    await page.close();
    await server.close();
  }
  // 清单文件：给后续比对/汇报用
  writeFileSync(join(outDir, "latest.txt"), done.join("\n") + "\n");
  if (page.errors.length) process.exit(2);
}

main().catch(e => {
  console.error(e.message);
  process.exit(1);
});
