/* 无头浏览器驱动（零依赖）——通过 DevTools 协议驱动本机 Chrome/Edge：
   精确视口 emulation（命令行 --window-size 有最小宽度限制，竖屏机型必须走这里）、
   真机触控/鼠标注入、页内取值、截图、页面异常收集。
   截图工位（shot.mjs）与端到端测试（scripts/e2e.mjs）共用；依赖 Node 22 自带的 WebSocket。 */

import { spawn } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";

const sleep = ms => new Promise(r => setTimeout(r, ms));

export function findChrome(explicit) {
  const candidates = [
    explicit,
    process.env.CHROME_PATH,
    "C:/Program Files/Google/Chrome/Application/chrome.exe",
    "C:/Program Files (x86)/Google/Chrome/Application/chrome.exe",
    "C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe",
    "C:/Program Files/Microsoft/Edge/Application/msedge.exe",
    "/usr/bin/google-chrome",
    "/usr/bin/chromium",
    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
  ].filter(Boolean);
  for (const c of candidates) {
    if (existsSync(c)) return c;
  }
  throw new Error("找不到 Chrome/Edge——用环境变量 CHROME_PATH 或 --chrome <路径> 指定");
}

function connect(url) {
  return new Promise((ok, fail) => {
    const ws = new WebSocket(url);
    let seq = 0;
    const pending = new Map();
    const listeners = new Map();
    ws.addEventListener("open", () => {
      ok({
        send(method, params = {}) {
          return new Promise((res, rej) => {
            const id = ++seq;
            pending.set(id, { res, rej, method });
            ws.send(JSON.stringify({ id, method, params }));
          });
        },
        on(method, fn) {
          if (!listeners.has(method)) listeners.set(method, new Set());
          listeners.get(method).add(fn);
          return () => listeners.get(method)?.delete(fn);
        },
        close() {
          try {
            ws.close();
          } catch {
            /* 已关闭 */
          }
        },
      });
    });
    ws.addEventListener("message", ev => {
      const msg = JSON.parse(ev.data);
      if (msg.id) {
        const p = pending.get(msg.id);
        pending.delete(msg.id);
        if (!p) return;
        if (msg.error) p.rej(new Error(`${p.method}: ${msg.error.message}`));
        else p.res(msg.result);
      } else {
        for (const fn of listeners.get(msg.method) ?? []) fn(msg.params);
      }
    });
    ws.addEventListener("error", () => fail(new Error(`连不上调试端点 ${url}`)));
  });
}

class Page {
  constructor(cdp, child, profile) {
    this.cdp = cdp;
    this.child = child;
    this.profile = profile;
    /** 页面未捕获异常与 console.error（每条一句） */
    this.errors = [];
    cdp.on("Runtime.exceptionThrown", p => {
      const d = p.exceptionDetails;
      this.errors.push(`[异常] ${d.exception?.description ?? d.text}`);
    });
    cdp.on("Runtime.consoleAPICalled", p => {
      if (p.type === "error") this.errors.push(`[console.error] ${p.args.map(a => a.value ?? a.description ?? "").join(" ")}`);
    });
  }

  send(method, params) {
    return this.cdp.send(method, params);
  }

  /** 等一个协议事件（超时抛错） */
  waitEvent(method, timeoutMs = 15000) {
    return new Promise((res, rej) => {
      const timer = setTimeout(() => {
        off();
        rej(new Error(`等事件超时：${method}`));
      }, timeoutMs);
      const off = this.cdp.on(method, p => {
        clearTimeout(timer);
        off();
        res(p);
      });
    });
  }

  /** 打开页面并等加载完 */
  async goto(url) {
    const loaded = this.waitEvent("Page.loadEventFired");
    await this.send("Page.navigate", { url });
    await loaded;
  }

  /** 页内求值（支持 await），返回可序列化结果；页面抛错则这里抛错 */
  async eval(expression) {
    const r = await this.send("Runtime.evaluate", { expression, awaitPromise: true, returnByValue: true });
    if (r.exceptionDetails) {
      throw new Error(`页内求值出错：${r.exceptionDetails.exception?.description ?? r.exceptionDetails.text}`);
    }
    return r.result.value;
  }

  async setViewport(w, h, dpr, mobile = true) {
    await this.send("Emulation.setDeviceMetricsOverride", { width: w, height: h, deviceScaleFactor: dpr, mobile });
    await this.send("Emulation.setTouchEmulationEnabled", { enabled: mobile, maxTouchPoints: 5 });
  }

  /** 截图落盘（PNG，尺寸 = 视口 × dpr） */
  async shot(file) {
    const r = await this.send("Page.captureScreenshot", { format: "png", captureBeyondViewport: false });
    mkdirSync(dirname(file), { recursive: true });
    writeFileSync(file, Buffer.from(r.data, "base64"));
    return file;
  }

  /** 轻点（触控） */
  async tap(x, y, holdMs = 60) {
    await this.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [{ x, y }] });
    await sleep(holdMs);
    await this.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  }

  /** 滑动（触控）：按住从起点拖到终点再松手 */
  async swipe(x0, y0, x1, y1, durationMs = 300) {
    const steps = Math.max(4, Math.round(durationMs / 16));
    await this.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [{ x: x0, y: y0 }] });
    for (let i = 1; i <= steps; i++) {
      await sleep(durationMs / steps);
      await this.send("Input.dispatchTouchEvent", {
        type: "touchMove",
        touchPoints: [{ x: x0 + ((x1 - x0) * i) / steps, y: y0 + ((y1 - y0) * i) / steps }],
      });
    }
    await this.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  }

  /** 鼠标点击（桌面等价操作） */
  async click(x, y) {
    await this.send("Input.dispatchMouseEvent", { type: "mouseMoved", x, y });
    await this.send("Input.dispatchMouseEvent", { type: "mousePressed", x, y, button: "left", clickCount: 1 });
    await sleep(40);
    await this.send("Input.dispatchMouseEvent", { type: "mouseReleased", x, y, button: "left", clickCount: 1 });
  }

  /** 等到页内条件成立（表达式返回真值），轮询 */
  async waitFor(expression, timeoutMs = 10000, stepMs = 100) {
    const end = Date.now() + timeoutMs;
    for (;;) {
      if (await this.eval(expression)) return true;
      if (Date.now() > end) return false;
      await sleep(stepMs);
    }
  }

  async close() {
    try {
      await Promise.race([this.send("Browser.close"), sleep(2000)]);
    } catch {
      /* 浏览器已自行退出 */
    }
    this.cdp.close();
    this.child.kill();
    await sleep(200);
    try {
      rmSync(this.profile, { recursive: true, force: true });
    } catch {
      /* 临时目录清理失败不影响结果 */
    }
  }
}

/** 启动无头浏览器并开一页。返回 Page。 */
export async function launch({ w = 390, h = 844, dpr = 2, chrome = "", mobile = true } = {}) {
  const exe = findChrome(chrome);
  const profile = mkdtempSync(join(tmpdir(), "stick-cdp-"));
  const child = spawn(
    exe,
    [
      "--headless=new",
      "--disable-gpu",
      "--hide-scrollbars",
      "--no-first-run",
      "--no-default-browser-check",
      "--remote-debugging-port=0",
      `--user-data-dir=${profile}`,
      "--window-size=900,1000",
      "about:blank",
    ],
    { stdio: ["ignore", "ignore", "pipe"] },
  );
  const wsBase = await new Promise((ok, fail) => {
    let buf = "";
    const timer = setTimeout(() => fail(new Error("浏览器启动超时（15 秒内没报出调试端点）")), 15000);
    child.stderr.on("data", d => {
      buf += d;
      const m = buf.match(/DevTools listening on (ws:\/\/[^\s]+)/);
      if (m) {
        clearTimeout(timer);
        ok(m[1]);
      }
    });
    child.on("error", e => {
      clearTimeout(timer);
      fail(e);
    });
    child.on("exit", code => {
      clearTimeout(timer);
      fail(new Error(`浏览器提前退出（exit ${code}）`));
    });
  });
  const port = Number(new URL(wsBase).port);
  const tab = await (await fetch(`http://127.0.0.1:${port}/json/new?about:blank`, { method: "PUT" })).json();
  const cdp = await connect(tab.webSocketDebuggerUrl);
  await cdp.send("Page.enable");
  await cdp.send("Runtime.enable");
  const page = new Page(cdp, child, profile);
  await page.setViewport(w, h, dpr, mobile);
  return page;
}

export { sleep };
