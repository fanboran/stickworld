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
let sampleFps = false;
let skipReady = false;
let useGpu = false;
let autoStart = false;
let startMain = false;
let state0Clicked = null;
const actions = [];
for (let i = 0; i < args.length; i++) {
  const a = args[i];
  if (a === "--out") outDir = resolve(args[++i]);
  else if (a === "--wait") waitMs = Number(args[++i]);
  else if (a === "--timeout") timeoutMs = Number(args[++i]);
  else if (a === "--fps") sampleFps = true;
  else if (a === "--skip-ready") skipReady = true;
  else if (a === "--gpu") useGpu = true;
  else if (a === "--start") autoStart = true;
  else if (a === "--start-main") startMain = true;
  else if (a === "--click") {
    const [x, y] = args[++i].split(",").map(Number);
    actions.push({ type: "click", x, y });
  } else if (a === "--key") actions.push({ type: "key", key: args[++i] });
  else if (a === "--drag") {
    const [x1, y1, x2, y2] = args[++i].split(",").map(Number);
    actions.push({ type: "drag", x1, y1, x2, y2 });
  } else if (a === "--scroll") {
    actions.push({ type: "scroll", y: Number(args[++i]) });
  } else if (a === "--eval") {
    actions.push({ type: "eval", code: args[++i] });
  } else if (a === "--shot") actions.push({ type: "shot", name: args[++i] });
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
  ...(useGpu ? ["--enable-gpu", "--ignore-gpu-blocklist", "--use-angle=d3d11"] : []),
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
// 启动页门控验收：点击前不应有任何 pck/wasm 请求；--start 点大按钮后再等就绪
let landing = null;
// 新标签还没导航完时 document 是 about:blank，轮询等启动页落 DOM
for (let i = 0; i < 100 && landing == null; i++) {
  try {
    landing = await evaluate(`(() => {
      const l = document.getElementById('landing');
      if (!l) return null;
      return { size: document.getElementById('size-mb')?.textContent ?? '',
               button: document.getElementById('start')?.textContent ?? '' };
    })()`);
  } catch {}
  if (landing == null) await sleep(100);
}
const pckBefore = await evaluate(`performance.getEntriesByType('resource')
  .filter((e) => /index\.(pck|wasm)/.test(e.name)).map((e) => e.name)`);
let pckAfterClick = null;
if (autoStart && landing) {
  const clicked = await evaluate(`(() => {
    const b = document.getElementById('start');
    if (!b) return false;
    b.click();
    return true;
  })()`);
  await sleep(400);
  pckAfterClick = await evaluate(`performance.getEntriesByType('resource')
    .filter((e) => /index\.(pck|wasm)/.test(e.name)).map((e) => e.name)`);
  state0Clicked = clicked;
}
let mainStarted = null;
let mainLoadMs = null;
if (startMain) {
  const tMain = Date.now();
  const clicked = await evaluate(`(() => {
    const f = [...document.querySelectorAll('iframe')].find((x) => x.src.includes('main/index.html'));
    if (!f || !f.contentDocument) return false;
    const b = f.contentDocument.getElementById('download');
    if (!b) return false;
    b.click();
    return true;
  })()`);
  mainStarted = clicked;
  for (let i = 0; i < 180 && clicked; i++) {
    const ok = await evaluate(`(() => {
      const f = [...document.querySelectorAll('iframe')].find((x) => x.src.includes('main/index.html'));
      if (!f || !f.contentWindow) return false;
      return !!f.contentWindow.unityInstance;
    })()`);
    if (ok) {
      mainLoadMs = Date.now() - tMain;
      break;
    }
    await sleep(500);
  }
}
let readyMs = null;
let state = null;
while (!skipReady && Date.now() - t0 < timeoutMs) {
  try {
    state = await evaluate(`(() => ({
      ready: window.__stickMapReadyMs ?? null,
      steps: window.__stickMapSteps ?? null,
      alive: window.__stickMapAlive ?? null,
      drill: window.__stickMapDrill ?? null,
      hud: window.__stickHud ?? null,
      href: location.href,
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
const glRenderer = await evaluate(`(() => {
  const c = document.createElement('canvas');
  const gl = c.getContext('webgl2') || c.getContext('webgl');
  return gl ? gl.getParameter(gl.RENDERER) : 'none';
})()`);
// 画布在页面里的实际矩形：点击坐标要从 Godot 逻辑分辨率换算到 CSS 像素
const canvasBox = await evaluate(`(() => {
  const c = document.querySelector('canvas');
  if (!c) return null;
  const r = c.getBoundingClientRect();
  return {x: r.x, y: r.y, w: r.width, h: r.height,
          cw: c.width, ch: c.height,
          styleW: c.style.width, styleH: c.style.height,
          innerW: innerWidth, innerH: innerHeight, dpr: devicePixelRatio};
})()`);
if (url.includes("drill=")) {
  // 下钻在 __stickMapReadyMs 之后才跑（0.2s + L1 0.2s），等结果落位再截图
  for (let i = 0; i < 40 && state && state.drill == null; i++) {
    await sleep(250);
    state = await evaluate(`(() => ({
      ready: window.__stickMapReadyMs ?? null,
      steps: window.__stickMapSteps ?? null,
      drill: window.__stickMapDrill ?? null,
      hud: window.__stickHud ?? null,
      href: location.href,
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

// 帧率采样：页面 rAF 回调计数（Godot 主循环也跑在 rAF 上；rAF 停则游戏停）
let fps = null;
if (sampleFps) {
  await evaluate(`(() => {
    if (window.__fpsProbe) return;
    const p = window.__fpsProbe = {t0: 0, frames: 0, gaps: [], last: 0, active: false};
    function tick(t) {
      if (p.active) {
        if (!p.t0) { p.t0 = t; p.last = t; }
        p.frames++;
        p.gaps.push(t - p.last);
        p.last = t;
      }
      requestAnimationFrame(tick);
    }
    requestAnimationFrame(tick);
  })()`);
  await evaluate(`(() => {
    const p = window.__fpsProbe;
    p.t0 = 0; p.frames = 0; p.gaps = []; p.active = true;
  })()`);
}

const shots = [];
const clickLog = [];
let actionIndex = 0;
for (const act of actions) {
  if (act.type === "click") {
    // 先移入再按下：部分前端/引擎依赖 pointermove 建立 hover 目标
    await cdp("Input.dispatchMouseEvent", {
      type: "mouseMoved", x: act.x, y: act.y, button: "none", buttons: 0,
    });
    await sleep(40);
    const top = await evaluate(`(() => {
      const e = document.elementFromPoint(${act.x}, ${act.y});
      return e ? e.tagName + "#" + e.id + "." + (e.className || "") : null;
    })()`);
    clickLog.push({ x: act.x, y: act.y, top });
    await cdp("Input.dispatchMouseEvent", {
      type: "mousePressed", x: act.x, y: act.y, button: "left", buttons: 1, clickCount: 1,
    });
    await sleep(90);
    await cdp("Input.dispatchMouseEvent", {
      type: "mouseReleased", x: act.x, y: act.y, button: "left", buttons: 0, clickCount: 1,
    });
  } else if (act.type === "eval") {
    await evaluate(act.code);
  } else if (act.type === "scroll") {
    // 页面若开了 scroll-behavior:smooth，截图会落在滚动动画中途；测试用瞬时滚动
    await evaluate(`(() => {
      const h = document.documentElement;
      const prev = h.style.scrollBehavior;
      h.style.scrollBehavior = 'auto';
      window.scrollTo(0, ${act.y});
      h.style.scrollBehavior = prev;
    })()`);
  } else if (act.type === "key") {
    await cdp("Input.dispatchKeyEvent", { type: "keyDown", key: act.key, code: act.key });
    await cdp("Input.dispatchKeyEvent", { type: "keyUp", key: act.key, code: act.key });
  } else if (act.type === "drag") {
    await cdp("Input.dispatchMouseEvent", {
      type: "mouseMoved", x: act.x1, y: act.y1, button: "none", buttons: 0,
    });
    await sleep(40);
    await cdp("Input.dispatchMouseEvent", {
      type: "mousePressed", x: act.x1, y: act.y1, button: "left", buttons: 1, clickCount: 1,
    });
    for (let s = 1; s <= 24; s++) {
      const t = s / 24;
      await cdp("Input.dispatchMouseEvent", {
        type: "mouseMoved",
        x: act.x1 + (act.x2 - act.x1) * t,
        y: act.y1 + (act.y2 - act.y1) * t,
        button: "left", buttons: 1,
      });
      await sleep(35);
    }
    await cdp("Input.dispatchMouseEvent", {
      type: "mouseReleased", x: act.x2, y: act.y2, button: "left", buttons: 0, clickCount: 1,
    });
  } else if (act.type === "shot") {
    const name = act.name.includes(".") ? act.name : `${String(++actionIndex).padStart(2, "0")}-${act.name}.png`;
    shots.push(await shot(name));
  }
  await sleep(600);
}
if (sampleFps) {
  await sleep(1200);
  fps = await evaluate(`(() => {
    const p = window.__fpsProbe;
    p.active = false;
    const dur = (performance.now() - p.t0) / 1000;
    const gaps = p.gaps.slice().sort((a, b) => a - b);
    const at = (q) => +(gaps[Math.floor(gaps.length * q)] || 0).toFixed(1);
    return {
      frames: p.frames,
      seconds: +dur.toFixed(2),
      fps: +(p.frames / dur).toFixed(1),
      p50: at(0.5), p95: at(0.95),
      max: +(gaps[gaps.length - 1] || 0).toFixed(1),
    };
  })()`);
}
const inputLog = await evaluate(`window.__stickInput ?? null`);
const ostState = await evaluate(`(() => {
  const a = document.getElementById('ostAudio');
  if (!a) return null;
  return { src: a.currentSrc, t: +a.currentTime.toFixed(2), paused: a.paused,
           dur: +(a.duration || 0).toFixed(2),
           playing: document.querySelectorAll('.ost-card.is-playing').length,
           visible: [...document.querySelectorAll('.ost-card')].filter((c) => !c.classList.contains('is-hidden')).length,
           seekRect: (() => {
             const r = document.getElementById('ostSeek')?.getBoundingClientRect();
             return r ? [Math.round(r.x), Math.round(r.y), Math.round(r.width), Math.round(r.height)] : null;
           })(),
           seekDisabled: document.getElementById('ostSeek')?.disabled,
           hit: (() => {
             const e = document.elementFromPoint(300, 368);
             return e ? e.tagName + '#' + e.id + '.' + e.className : null;
           })() };
})()`);
const scrollInfo = await evaluate(`(() => ({
  y: Math.round(scrollY),
  stick: Math.round((document.querySelector('#stick')?.getBoundingClientRect().top ?? 0) + scrollY),
  mini: Math.round((document.querySelector('#mini')?.getBoundingClientRect().top ?? 0) + scrollY),
  pet: Math.round((document.querySelector('#pet')?.getBoundingClientRect().top ?? 0) + scrollY),
  jam: Math.round((document.querySelector('#jam')?.getBoundingClientRect().top ?? 0) + scrollY),
  ost: Math.round((document.querySelector('#ost')?.getBoundingClientRect().top ?? 0) + scrollY),
  active: [...document.querySelectorAll('.gs-item')].map((a) => a.className),
  styles: [...document.querySelectorAll('.gs-item')].map((a) => ({
    color: getComputedStyle(a.querySelector('.gs-no')).color,
    bg: getComputedStyle(a).backgroundColor,
  })),
}))()`);
if (shots.length === 0) shots.push(await shot("ready.png"));

writeFileSync(join(outDir, "probe.json"), JSON.stringify({ url, readyMs, wallMs, glRenderer, canvasBox, landing, state0Clicked, mainStarted, mainLoadMs, ostState, pckBefore, pckAfterClick, state, fps, shots, clickLog, inputLog, scrollInfo, consoleErrors }, null, 2));
console.log(JSON.stringify({ readyMs, wallMs, glRenderer, canvasBox, landing, state0Clicked, mainStarted, mainLoadMs, ostState, pckBefore, pckAfterClick, steps: state?.steps ?? null, drill: state?.drill ?? null, fps, shots, clickLog, inputLog, scrollInfo, consoleErrors }, null, 2));

ws.close();
proc.kill("SIGKILL");
