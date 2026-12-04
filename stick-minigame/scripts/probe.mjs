#!/usr/bin/env node
/* 页内探针——在页面里执行一段脚本并把结果打印出来：读测试钩子、注入触控、前后截图。
   "验证靠肉眼"的替代品：想知道界面为什么长这样，先问页面，别猜。

   用法:
     node scripts/probe.mjs --demo app/game --script "return __game.snapshot()"
     node scripts/probe.mjs --demo app/game --query "at=60" --file temp/dbg/probe.js --shot temp/dbg/a.png
     node scripts/probe.mjs --page "" --script "return document.title"          # 正式入口（不带 demo 参数）
   选项:
     --demo <名>      演示名（src/<名>.demo.ts）；--page 给的是裸查询串时可不带
     --query <串>     附加 URL 查询串
     --script <代码>  在页面里执行的函数体（可以 return；页面全局直接写）
     --file <路径>    从文件读脚本（多步触控写成文件更顺手）。文件里单独一行的 `//=> 名字` 是分步标记：
                      标记行之后的代码是这一步，各是一次独立的调用；跑完这一步就截一张图 <out>/<名字>.png——
                      一次开浏览器出一整组图。第一个标记之前的代码先跑、不截图。现成的巡检见 scripts/probes/
     --size <WxH>     视口逻辑尺寸（默认 390x844）；--dpr <n>（默认 2）
     --shot <路径>    脚本跑完后截一张图
     --out <目录>     分步截图的输出目录（默认 temp/dbg/probe）
     --port <n>       本地预览端口（默认 0＝交给 Vite；Windows 排除端口段里会 listen EACCES，可指 3000 这类空闲口）
     --wait <ms>      加载完成后先真实等待再跑脚本（默认 300）
     --ready <表达式> 等到页内表达式为真再跑脚本（默认：脚本里用到 __game 就等游戏钩子挂上，否则只等页面加载完）。
                      演示页是异步装配的（先加载字体、再动态导入），冷启动那一下尤其慢——不等就会在钩子挂上之前跑
   脚本的返回值按 JSON 打印（每行一条）；抛异常以退出码 2 结束，页面里的未捕获异常与 console.error 一并打印。
   游戏演示页（app/game）的钩子：__game.snapshot() 读现状、tap(id) 点控件、hits() 列控件、
   autoTo(时) 照着"下一步"自动点到某一刻、advance(秒) 推帧、open(名) 开面板、rectOf(id) 取矩形。 */

import { mkdirSync, readFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { createServer } from "vite";
import { launch, sleep } from "./lib/cdp.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const project = resolve(here, "..");

const arg = (name, fallback) => {
  const i = process.argv.indexOf(name);
  return i >= 0 && process.argv[i + 1] !== undefined ? process.argv[i + 1] : fallback;
};

async function main() {
  const [w, h] = arg("--size", "390x844").split("x").map(Number);
  const dpr = Number(arg("--dpr", "2"));
  const demo = arg("--demo", "");
  const pageQ = arg("--page", "");
  const q = new URLSearchParams({ w: String(w), h: String(h) });
  if (demo) q.set("demo", demo);
  for (const [k, v] of new URLSearchParams(`${pageQ}${pageQ && arg("--query", "") ? "&" : ""}${arg("--query", "")}`)) q.set(k, v);

  // 分步脚本：以单独一行的 `//=> 名字` 切开——标记行之后的代码是这一步，每步跑完截一张
  const raw = arg("--file", "") ? readFileSync(resolve(project, arg("--file", "")), "utf8") : arg("--script", "return undefined");
  const steps = [];
  for (const part of raw.split(/^\/\/=>\s*(\S+)\s*$/m)) {
    if (/^[A-Za-z0-9_\-]+$/.test(part)) steps.push({ name: part, body: "" });
    else if (steps.length) steps[steps.length - 1].body += part;
    else steps.push({ name: null, body: part });
  }
  const outDir = resolve(project, arg("--out", "temp/dbg/probe"));
  const server = await createServer({ root: project, logLevel: "error", server: { host: "127.0.0.1", port: Number(arg("--port", "0")), strictPort: false } });
  await server.listen();
  const base = server.resolvedUrls.local[0];
  const page = await launch({ dpr });
  let code = 0;
  try {
    await page.setViewport(w, h, dpr);
    page.errors.length = 0;
    await page.goto(`${base}?${q}`);
    await sleep(Number(arg("--wait", "300")));
    const ready = arg("--ready", raw.includes("__game") ? "typeof window.__game !== 'undefined'" : "document.readyState === 'complete'");
    if (!(await page.waitFor(ready, 30000))) throw new Error(`等不到就绪条件：${ready}`);
    mkdirSync(outDir, { recursive: true });
    for (const step of steps) {
      if (!step.body.trim()) continue;
      const out = await page.eval(`(async () => { ${step.body} })()`);
      if (out !== undefined) console.log(typeof out === "string" ? out : JSON.stringify(out, null, 1));
      if (step.name) {
        const file = join(outDir, `${step.name}.png`);
        await page.shot(file);
        console.log(file);
      }
    }
    const shot = arg("--shot", "");
    if (shot) {
      await page.shot(resolve(project, shot));
      console.log(resolve(project, shot));
    }
  } catch (e) {
    console.error(`[probe] ${e.message}`);
    code = 2;
  } finally {
    for (const e of page.errors) console.log(`  ${e}`);
    await page.close();
    await server.close();
  }
  if (code || page.errors.length) process.exit(2);
}

main().catch(e => {
  console.error(e.message);
  process.exit(1);
});
