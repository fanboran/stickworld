#!/usr/bin/env node
// 无头 Chrome 验收探测：打开本地 WebGL 构建，量首屏真实就绪耗时（window.__stickMapReadyMs）、
// 收集控制台错误并截图。浏览器不可见、不抢焦点，适合 AI 自检（IAB 面板被系统判定遮挡时
// requestAnimationFrame 会被节流，游戏主循环停摆，不能用来量 Web 性能）。
//
// 用法：
//   node tools/dev/probe_web_map.mjs [url]
//   选项：--out <dir>      截图目录（默认 temp/webprobe）
//         --wait <ms>      就绪后额外等待（默认 800）
//         --timeout <ms>   总超时（默认 120000）
//         --click x,y      就绪后点击一次（可多次，用于下钻/返回验收）
//         --key <code>     就绪后发送一次按键（如 Escape；可多次，按参数顺序执行）
//         --shot <name>    紧随其前一次操作截图（可多次；文件名按顺序编号）
import { spawn } from "node:child_process";
import { existsSync, mkdirSync, rmSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
const args = process.argv.slice(2);
let url = "http://127.0.0.1:8770/";
let outDir = join(ROOT, "temp/webprobe");
let waitMs = 800;
let timeoutMs = 120000;
const actions = [];
for (let i = 0; i < args.length; i++) {
  const a = args[i];
  if (a === "--out") outDir = resolve(args[++i]);
  else if (a === "--wait") waitMs = Number(args[++i]);
  else if (a === "--timeout") timeoutMs = Number(args[++i]);
  else if (a === "--click") {
    const [x, y] = args[++i].split(",").map(Number);
    actions.push({ type: "click", x, y });
  } else if (a === "--key") actions.push({ type: "key", key: args[++i] });
  else if (a === "--shot") actions.push({ type: "shot", name: args[++i] });
  else if (!a.startsWith("--")) url = a;
}
mkdirSync(outDir, { recursive: true });

const CHROME_CANDIDATES = [
  process.env.CHROME_BIN,
  "C:/Program Files/Google/Chrome/Application/chrome.exe",
  "C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe",
].filter(Boolean);
const chrome = CHROME_CANDIDATES.find((p) => existsSync(p));
if (!chrome) {
  console.error("找不到 Chrome/Edge，可用 CHROME_BIN 指定");
  process.exit(2);
}

const PORT = 9333;
const profile = join(ROOT, "temp/webprobe/profile");
rmSync(profile, { recursive: true, force: true });
mkdirSync(profile, { recursive: true });
const proc = spawn(chrome, [
  "--headless=new",
  `--remote-debugging-port=${PORT}`,
  `--user-data-dir=${profile}`,
  "--no-first-run",
  "--no-default-browser-check",
  "--disable-extensions",
  "--disable-background-timer-throttling",
  "--disable-renderer-backgrounding",
  "--disable-backgrounding-occluded-windows",
  "--hide-scrollbars",
  "--force-device-scale-factor=1",
  "--window-size=1440,900",
  "about:blank",
], { stdio: "ignore" });

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function fetchJson(path, init) {
  const res = await fetch(`http://127.0.0.1:${PORT}${path}`, init);
  return res.json();
}

let target = null;
for (let i = 0; i < 100; i++) {
  try {
    const created = await fetchJson(`/json/new?${encodeURIComponent(url)}`, { method: "PUT" });
    if (created && created.webSocketDebuggerUrl) {
      target = created;
      break;
    }
  } catch {
    // Chrome 还没起来
  }
  await sleep(200);
}
if (!target) {
  proc.kill("SIGKILL");
  console.error("无法连接 headless Chrome");
  process.exit(2);
}

const ws = new WebSocket(target.webSocketDebuggerUrl);
const pending = new Map();
let nextId = 1;
const consoleErrors = [];
ws.addEventListener("message", (ev) => {
  const msg = JSON.parse(typeof ev.data === "string" ? ev.data : ev.data.toString());
  if (msg.id && pending.has(msg.id)) {
    const { resolve: res, reject } = pending.get(msg.id);
    pending.delete(msg.id);
    if (msg.error) reject(new Error(msg.error.message));
    else res(msg.result);
    return;
  }
  if (msg.method === "Runtime.consoleAPICalled" && msg.params.type === "error") {
    consoleErrors.push(msg.params.args.map((a) => a.value ?? a.description ?? "").join(" "));
  }
  if (msg.method === "Log.entryAdded" && msg.params.entry.level === "error") {
    consoleErrors.push(msg.params.entry.text);
  }
});
await new Promise((res, rej) => {
  ws.addEventListener("open", res, { once: true });
  ws.addEventListener("error", rej, { once: true });
});

function cdp(method, params = {}) {
  const id = nextId++;
  ws.send(JSON.stringify({ id, method, params }));
  return new Promise((res, rej) => pending.set(id, { resolve: res, reject: rej }));
}

const evaluate = async (expression) => {
  const r = await cdp("Runtime.evaluate", { expression, returnByValue: true, awaitPromise: true });
  return r.result ? r.result.value : undefined;
};

await cdp("Page.enable");
await cdp("Runtime.enable");
await cdp("Log.enable");

const t0 = Date.now();
let readyMs = null;
let state = null;
while (Date.now() - t0 < timeoutMs) {
  try {
    state = await evaluate(`(() => ({
      ready: window.__stickMapReadyMs ?? null,
      steps: window.__stickMapSteps ?? null,
      alive: window.__stickMapAlive ?? null,
      drill: window.__stickMapDrill ?? null,
      now: Math.round(performance.now())
    }))()`);
    if (state && state.ready != null) {
      readyMs = state.ready;
      break;
    }
  } catch {
    // 同步装配期间 evaluate 会排队，继续等
  }
  await sleep(250);
}
const wallMs = Date.now() - t0;
await sleep(waitMs);
if (url.includes("drill=")) {
  // 下钻在 __stickMapReadyMs 之后才跑（0.2s + L1 0.2s），等结果落位再截图
  for (let i = 0; i < 40 && state && state.drill == null; i++) {
    await sleep(250);
    state = await evaluate(`(() => ({
      ready: window.__stickMapReadyMs ?? null,
      steps: window.__stickMapSteps ?? null,
      drill: window.__stickMapDrill ?? null,
      now: Math.round(performance.now())
    }))()`);
  }
}

async function shot(name) {
  const r = await cdp("Page.captureScreenshot", { format: "png" });
  const path = join(outDir, name);
  writeFileSync(path, Buffer.from(r.data, "base64"));
  return path;
}

const shots = [];
let actionIndex = 0;
for (const act of actions) {
  if (act.type === "click") {
    for (const type of ["mousePressed", "mouseReleased"]) {
      await cdp("Input.dispatchMouseEvent", {
        type, x: act.x, y: act.y, button: "left", clickCount: 1,
      });
    }
  } else if (act.type === "key") {
    await cdp("Input.dispatchKeyEvent", { type: "keyDown", key: act.key, code: act.key });
    await cdp("Input.dispatchKeyEvent", { type: "keyUp", key: act.key, code: act.key });
  } else if (act.type === "shot") {
    const name = act.name.includes(".") ? act.name : `${String(++actionIndex).padStart(2, "0")}-${act.name}.png`;
    shots.push(await shot(name));
  }
  await sleep(600);
}
if (shots.length === 0) shots.push(await shot("ready.png"));

writeFileSync(join(outDir, "probe.json"), JSON.stringify({ url, readyMs, wallMs, state, shots, consoleErrors }, null, 2));
console.log(JSON.stringify({ readyMs, wallMs, steps: state?.steps ?? null, drill: state?.drill ?? null, shots, consoleErrors }, null, 2));

ws.close();
proc.kill("SIGKILL");
