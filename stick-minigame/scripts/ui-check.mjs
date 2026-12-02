#!/usr/bin/env node
/* UI 交互自检——用触控注入驱动控件族演示页（?demo=ui/kit），每一步"截图前后比对 + 测试钩子断言"，
   验的是两件事同时成立：点一下状态确实变了，画面也确实变了、而且只在该变的地方变。

   怎么做到可比对：演示页带 ?freeze=1——背景停住、手绘扰动钉住，界面时间只在
   window.__uiDemo.tick() 时前进（每帧同步重画，帧数确定）。于是前后两张截图的差异只能来自
   交互。脚本第一步先验"不操作时、推进时间后画面都不变"，这两条不成立后面的比对一概作废。

   覆盖：开关 / 单选段 / 步进器 / 禁用示因 / 列表行 / 滚动惯性 / 越界阻尼与回弹 / 拖动不算点击 /
         芯片直达 / 页签与锁定页签 / 抽屉开合与下滑关闭 / 层级遮挡 / 长按气泡 / 「i」气泡 /
         鼠标等价操作 / 模态关闭 / 摇杆与号令多点触控 / 点兵接管 /
         触控目标不小于 44（五种状态 × 三种机型）/ 安全区避让。

   用法: node scripts/ui-check.mjs [--size 390x844] [--chrome <路径>] [--quick]
         --quick 只跑当前机型的触控目标审计，跳过另两种机型
   输出: temp/shots/ui-check/ 下每步的 before / after / diff（变化处标品红）图。
   任何一项失败、或页面有未捕获异常，以非零退出码结束。 */

import { mkdirSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { crc32, deflateSync, inflateSync } from "node:zlib";
import { createServer } from "vite";
import { launch, sleep } from "./lib/cdp.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const project = resolve(here, "..");
const outDir = join(project, "temp/shots/ui-check");
mkdirSync(outDir, { recursive: true });
for (const f of readdirSync(outDir)) if (f.endsWith(".png") || f === "latest.txt") rmSync(join(outDir, f));

const arg = (name, fallback) => {
  const i = process.argv.indexOf(name);
  return i >= 0 && process.argv[i + 1] !== undefined ? process.argv[i + 1] : fallback;
};
const SIZE = arg("--size", "390x844").split("x").map(Number);
const DPR = 2;
const MIN_TARGET = 43.5; // 触控目标下限 44，留半像素给亚像素落位
// 像素比对时忽略的通道差：抗锯齿在个别边缘会有 1~2 级抖动
const TOL = 24;

// ───────────── PNG 解码 / 编码（零依赖）：Chrome 截图是 8 位 RGBA 非隔行 ─────────────

function decodePng(buf) {
  let p = 8;
  let w = 0;
  let h = 0;
  let ct = 0;
  const idat = [];
  while (p < buf.length) {
    const len = buf.readUInt32BE(p);
    const type = buf.toString("latin1", p + 4, p + 8);
    const data = buf.subarray(p + 8, p + 8 + len);
    if (type === "IHDR") {
      w = data.readUInt32BE(0);
      h = data.readUInt32BE(4);
      ct = data[9];
      if (data[8] !== 8 || data[12] !== 0) throw new Error(`不支持的 PNG 格式（位深 ${data[8]}，隔行 ${data[12]}）`);
    } else if (type === "IDAT") idat.push(data);
    else if (type === "IEND") break;
    p += 12 + len;
  }
  const bpp = ct === 6 ? 4 : ct === 2 ? 3 : 0;
  if (!bpp) throw new Error(`不支持的 PNG 颜色类型 ${ct}`);
  const raw = inflateSync(Buffer.concat(idat));
  const stride = w * bpp;
  const out = Buffer.alloc(w * h * 4);
  let prev = Buffer.alloc(stride);
  for (let y = 0; y < h; y++) {
    const f = raw[y * (stride + 1)];
    const line = raw.subarray(y * (stride + 1) + 1, (y + 1) * (stride + 1));
    const cur = Buffer.alloc(stride);
    for (let i = 0; i < stride; i++) {
      const a = i >= bpp ? cur[i - bpp] : 0;
      const b = prev[i];
      const c = i >= bpp ? prev[i - bpp] : 0;
      let v = line[i];
      if (f === 1) v += a;
      else if (f === 2) v += b;
      else if (f === 3) v += (a + b) >> 1;
      else if (f === 4) {
        const pa = Math.abs(b - c);
        const pb = Math.abs(a - c);
        const pc = Math.abs(a + b - 2 * c);
        v += pa <= pb && pa <= pc ? a : pb <= pc ? b : c;
      }
      cur[i] = v & 255;
    }
    for (let x = 0; x < w; x++) {
      const o = (y * w + x) * 4;
      out[o] = cur[x * bpp];
      out[o + 1] = cur[x * bpp + 1];
      out[o + 2] = cur[x * bpp + 2];
      out[o + 3] = bpp === 4 ? cur[x * bpp + 3] : 255;
    }
    prev = cur;
  }
  return { w, h, data: out };
}

function encodePng(w, h, rgba) {
  const raw = Buffer.alloc((w * 4 + 1) * h);
  for (let y = 0; y < h; y++) rgba.copy(raw, y * (w * 4 + 1) + 1, y * w * 4, (y + 1) * w * 4);
  const chunk = (type, data) => {
    const len = Buffer.alloc(4);
    len.writeUInt32BE(data.length);
    const td = Buffer.concat([Buffer.from(type, "latin1"), data]);
    const crc = Buffer.alloc(4);
    crc.writeUInt32BE(crc32(td) >>> 0);
    return Buffer.concat([len, td, crc]);
  };
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(w, 0);
  ihdr.writeUInt32BE(h, 4);
  ihdr[8] = 8;
  ihdr[9] = 6;
  return Buffer.concat([
    Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
    chunk("IHDR", ihdr),
    chunk("IDAT", deflateSync(raw)),
    chunk("IEND", Buffer.alloc(0)),
  ]);
}

/** 两图差异：超过容差的像素数、包围盒（设备像素）、逐像素标记 */
function diff(a, b) {
  if (a.w !== b.w || a.h !== b.h) throw new Error("两张截图尺寸不同，没法比");
  let count = 0;
  let x0 = a.w;
  let y0 = a.h;
  let x1 = -1;
  let y1 = -1;
  const mask = new Uint8Array(a.w * a.h);
  for (let i = 0, n = a.w * a.h; i < n; i++) {
    const o = i * 4;
    const d = Math.max(Math.abs(a.data[o] - b.data[o]), Math.abs(a.data[o + 1] - b.data[o + 1]), Math.abs(a.data[o + 2] - b.data[o + 2]));
    if (d <= TOL) continue;
    count++;
    mask[i] = 1;
    const x = i % a.w;
    const y = (i / a.w) | 0;
    if (x < x0) x0 = x;
    if (y < y0) y0 = y;
    if (x > x1) x1 = x;
    if (y > y1) y1 = y;
  }
  return { count, box: count ? { x: x0, y: y0, w: x1 - x0 + 1, h: y1 - y0 + 1 } : null, mask };
}

/** 差异图：后图压暗，变化处标品红 */
function diffImage(after, d) {
  const out = Buffer.from(after.data);
  for (let i = 0, n = after.w * after.h; i < n; i++) {
    const o = i * 4;
    if (d.mask[i]) {
      out[o] = 255;
      out[o + 1] = 0;
      out[o + 2] = 200;
    } else {
      out[o] = (out[o] * 35) / 100;
      out[o + 1] = (out[o + 1] * 35) / 100;
      out[o + 2] = (out[o + 2] * 35) / 100;
    }
  }
  return encodePng(after.w, after.h, out);
}

// ───────────── 断言 ─────────────

const results = [];

function check(name, ok, detail = "") {
  results.push({ name, ok });
  console.log(`${ok ? "通过" : "失败"}  ${name}${detail ? `  （${detail}）` : ""}`);
  return ok;
}

/** 页面卡死时给出"卡在哪"而不是干等 */
const guard = (p, ms, label) =>
  Promise.race([p, new Promise((_, reject) => setTimeout(() => reject(new Error(`等页面响应超时（${ms}ms）：${label}`)), ms))]);

// ───────────── 主流程 ─────────────

async function main() {
  const server = await createServer({ root: project, logLevel: "error", server: { host: "127.0.0.1", port: 0, strictPort: false } });
  await server.listen();
  const base = server.resolvedUrls.local[0];
  const page = await launch({ w: SIZE[0], h: SIZE[1], dpr: DPR, chrome: arg("--chrome", "") });
  await page.setViewport(SIZE[0], SIZE[1], DPR);
  let W = SIZE[0];
  let H = SIZE[1];

  const inPage = expr => guard(page.eval(expr), 20000, expr.slice(0, 80));
  const state = () => inPage("window.__uiDemo.getState()");
  const rectOf = id => inPage(`window.__uiDemo.rectOf(${JSON.stringify(id)})`);
  const center = async id => {
    const r = await rectOf(id);
    if (!r) throw new Error(`找不到控件 ${id}`);
    return { x: r.x + r.w / 2, y: r.y + r.h / 2, r };
  };
  /** 推进冻结的时间：分 n 帧同步重画（动效、惯性、回弹都在这里发生） */
  const advance = sec => inPage(`window.__uiDemo.tick(${sec}, ${Math.max(1, Math.round(sec / 0.06))})`);
  const settle = () => advance(0.6);
  const touch = (type, pts) => guard(page.send("Input.dispatchTouchEvent", { type, touchPoints: pts }), 15000, `触控 ${type}`);
  const sleepTouch = () => sleep(60);

  /** 打开某个演示状态（冻结时间） */
  const open = async (stateName, extra = {}) => {
    page.errors.length = 0;
    const q = new URLSearchParams({ demo: "ui/kit", w: String(W), h: String(H), state: stateName, freeze: "1", ...extra });
    await guard(page.goto(`${base}?${q}`), 30000, `打开 ${stateName}`);
    await page.waitFor("!!(window.__uiDemo && window.__uiDemo.tick)", 8000);
    await advance(0.12); // 先画一帧，图标才开始加载
    await page.waitFor("window.__uiDemo.pendingIcons() === 0", 8000);
    await settle(); // 进场动效走完、图标齐了，之后的画面才可复现
  };

  /** 轻点控件中心 */
  const tapId = async id => {
    const c = await center(id);
    await touch("touchStart", [{ x: c.x, y: c.y }]);
    await sleepTouch();
    await touch("touchEnd", []);
    await advance(0.24);
  };
  /** 按住从 (x,y0) 拖到 (x,y1) 不松手；id 是这根手指的触点编号（多点触控时各不相同） */
  const drag = async (x, y0, y1, ms = 300, id = 1) => {
    await touch("touchStart", [{ x, y: y0, id }]);
    const n = Math.max(4, Math.round(ms / 16));
    for (let i = 1; i <= n; i++) {
      await sleep(ms / n);
      await touch("touchMove", [{ x, y: y0 + ((y1 - y0) * i) / n, id }]);
    }
    await sleepTouch();
    await advance(0.24);
  };
  /** 松手。pts 是要松开的那几根手指（DevTools 的 touchEnd 里列的是"被松开的点"）；空＝全松 */
  const release = async (pts = []) => {
    await touch("touchEnd", pts);
    await sleepTouch();
  };

  let shotNo = 0;
  /** 截图落盘并解码 */
  const snap = async (name, phase) => {
    const r = await guard(page.send("Page.captureScreenshot", { format: "png", captureBeyondViewport: false }), 20000, `截图 ${name}`);
    const buf = Buffer.from(r.data, "base64");
    shotNo++;
    const file = join(outDir, `${String(shotNo).padStart(2, "0")}-${name}-${phase}.png`);
    writeFileSync(file, buf);
    return { img: decodePng(buf), file, no: shotNo };
  };
  const union = rects => {
    const rs = rects.filter(Boolean);
    const x = Math.min(...rs.map(r => r.x));
    const y = Math.min(...rs.map(r => r.y));
    return { x, y, w: Math.max(...rs.map(r => r.x + r.w)) - x, h: Math.max(...rs.map(r => r.y + r.h)) - y };
  };
  const boxIn = (box, rect, pad) => {
    const b = { x: box.x / DPR, y: box.y / DPR, w: box.w / DPR, h: box.h / DPR };
    return b.x >= rect.x - pad && b.y >= rect.y - pad && b.x + b.w <= rect.x + rect.w + pad && b.y + b.h <= rect.y + rect.h + pad;
  };
  const fmtBox = box => (box ? `x${Math.round(box.x / DPR)},y${Math.round(box.y / DPR)} ${Math.round(box.w / DPR)}×${Math.round(box.h / DPR)}` : "无");

  /**
   * 一个交互步骤的标准流程：等上一步的动效走完 → 截前图 → 做动作 → 截后图 →
   * 断言"画面变了"；给了 within 还断言"只在这一块变"。落 before / after / diff 三张图。
   */
  const step = async (name, act, within, { minChanged = 200 } = {}) => {
    await settle();
    const before = await snap(name, "before");
    await act();
    const after = await snap(name, "after");
    const d = diff(before.img, after.img);
    let diffFile = "";
    if (d.count) {
      diffFile = join(outDir, `${String(shotNo).padStart(2, "0")}-${name}-diff.png`);
      writeFileSync(diffFile, diffImage(after.img, d));
    }
    check(`${name}：画面有变化`, d.count >= minChanged, `变化像素 ${d.count}（要求 ≥${minChanged}）`);
    const region = within ? await within() : null;
    if (region) check(`${name}：变化只落在${region.label}内`, !!d.box && boxIn(d.box, region, 10), `变化框 ${fmtBox(d.box)}`);
    console.log(`      ${before.file}\n      ${after.file}${diffFile ? `\n      ${diffFile}` : ""}`);
    return d;
  };

  /** 触控目标审计：所有可操作登记项的命中区都不小于 44×44
      （穿透的说明层、整屏拦截、滚动视口不算控件） */
  const audit = async label => {
    const st = await state();
    const bad = [];
    for (const id of st.ids) {
      if (id.startsWith("#") || id.endsWith("/lp") || id === "org" || id === "army") continue;
      const r = await rectOf(id);
      if (r && (r.w < MIN_TARGET || r.h < MIN_TARGET)) bad.push(`${id} ${r.w.toFixed(0)}×${r.h.toFixed(0)}`);
    }
    return check(`${label}：触控目标都不小于 44`, bad.length === 0, bad.length ? `过小：${bad.join("，")}` : "");
  };
  const noErrors = label => check(`${label}：页面无未捕获异常`, page.errors.length === 0, page.errors.join(" | "));

  try {
    // ══════════ 一、组织页：基础控件 ══════════
    await open("main");
    await audit("组织页");

    // 冻结成立：不操作时连截两张必须逐像素相同——后面的像素比对才有意义
    const f1 = await snap("冻结", "a");
    const f2 = await snap("冻结", "b");
    await advance(1.2);
    const f3 = await snap("冻结", "c");
    const dz1 = diff(f1.img, f2.img);
    const dz2 = diff(f1.img, f3.img);
    check("冻结时间：不操作时连截两张逐像素相同", dz1.count === 0, `差异像素 ${dz1.count}`);
    check("冻结时间：推进 1.2 秒后画面不变", dz2.count === 0, `差异像素 ${dz2.count}`);

    let st = await state();
    const auto0 = st.auto;
    const ac = await center("org.auto");
    await page.click(ac.x, ac.y);
    await advance(0.24);
    st = await state();
    check("鼠标：点击与触控等价（桌面端）", st.auto === !auto0, `auto ${auto0} → ${st.auto}`);
    await page.click(ac.x, ac.y);
    await advance(0.24);
    st = await state();
    check("鼠标：再点一下翻回去", st.auto === auto0, `auto ${st.auto}`);

    const haul0 = st.haul;
    const haulR = await rectOf("org.haul");
    await step("开关", () => tapId("org.haul"), async () => ({ ...haulR, label: "开关整行" }), { minChanged: 600 });
    st = await state();
    check("开关：状态翻转", st.haul === !haul0, `haul ${haul0} → ${st.haul}`);

    const segR = union([await rectOf("org.policy.0"), await rectOf("org.policy.2")]);
    await step("单选段", () => tapId("org.policy.1"), async () => ({ ...segR, label: "单选段" }), { minChanged: 600 });
    st = await state();
    check("单选段：选中下标变化", st.policy === 1, `policy ${st.policy}`);

    const stpR = union([await rectOf("org.stock.-"), await rectOf("org.stock.+")]);
    await step("步进器", () => tapId("org.stock.+"), async () => ({ ...stpR, label: "步进器" }));
    st = await state();
    check("步进器：数值 +5", st.stock === 25, `stock ${st.stock}`);

    // 禁用按钮：点了没有动作，但要有说法
    await tapId("org.expand");
    st = await state();
    check("禁用按钮：点了不触发动作", !st.log.includes("org.expand"), `log ${JSON.stringify(st.log)}`);
    check("禁用按钮：点一下用 Toast 说原因", st.toast === "缺 4 铁钉", `toast ${JSON.stringify(st.toast)}`);
    await advance(3.24);
    st = await state();
    check("Toast：3 秒后消失", st.toast === null, `toast ${JSON.stringify(st.toast)}`);

    // 列表行：点一下算点击
    await tapId("org.0");
    st = await state();
    check("列表行：点一下进下层", st.log.includes("org.row:0"), `log ${JSON.stringify(st.log)}`);

    // ── 滚动：惯性、越界阻尼与回弹、拖动不算点击 ──
    const view = await rectOf("org");
    const vx = view.x + view.w / 2;
    const logLen0 = st.log.length;
    /** 手指从下往上划一段（列表往下卷）再等惯性停 */
    const flickUp = async (px = 500, wait = 1.56) => {
      await drag(vx, view.y + view.h - 30, view.y + view.h - 30 - px);
      await release();
      await advance(wait);
      return (await state()).scroll;
    };
    /** 手指从上往下划一段（列表往回卷）再等惯性停 */
    const flickDown = async (px = 500, wait = 1.56) => {
      await drag(vx, view.y + 30, view.y + 30 + px);
      await release();
      await advance(wait);
      return (await state()).scroll;
    };

    await step("滚动列表", () => flickUp(560, 1.44), async () => ({ ...view, label: "滚动视口" }), { minChanged: 2000 });
    st = await state();
    check("滚动列表：惯性把列表卷上去", st.scroll > 120, `scroll ${st.scroll}`);
    check("滚动列表：起手落在行上也不算点击行", !st.log.slice(logLen0).some(l => l.startsWith("org.row")), `新增 log ${JSON.stringify(st.log.slice(logLen0))}`);

    // ── 底端：再往上划，停在内容末尾；继续上滑有阻尼，松手回弹 ──
    const s1 = await flickUp();
    const atBottom = await flickUp();
    check("滚动到底：停在内容末尾不再前进", atBottom >= s1 && Math.abs(atBottom - s1) < 0.6, `第一次 ${s1.toFixed(1)}，再划一次 ${atBottom.toFixed(1)}`);
    await drag(vx, view.y + view.h - 40, view.y + view.h - 40 - 180);
    st = await state();
    const duringBottom = st.scroll;
    await snap("底端越界按住", "after");
    await release();
    await advance(0.96);
    st = await state();
    check("越界阻尼：在末端上划 180px 只多露一截", duringBottom > atBottom && duringBottom < atBottom + 80, `按住时 ${duringBottom.toFixed(1)}（末尾 ${atBottom.toFixed(1)}）`);
    check("越界回弹：松手回到末尾", Math.abs(st.scroll - atBottom) < 0.6, `松手 ${st.scroll.toFixed(1)}`);

    // ── 顶端：一路划回去，再下拉 ──
    let top = st.scroll;
    for (let k = 0; k < 8 && top > 0.5; k++) top = await flickDown(600, 1.2);
    check("滚动回顶", top <= 0.5, `scroll ${top.toFixed(1)}`);
    await drag(vx, view.y + 40, view.y + 40 + 200);
    st = await state();
    const duringTop = st.scroll;
    await snap("顶端越界按住", "after");
    await release();
    await advance(0.96);
    st = await state();
    check("越界阻尼：在顶端下拉 200px 只露出一部分", duringTop < 0 && duringTop > -80, `按住时 ${duringTop.toFixed(1)}`);
    check("越界回弹：松手回到顶端", Math.abs(st.scroll) < 0.6, `松手 ${st.scroll.toFixed(1)}`);

    // ── 芯片直达：切页签 + 滚到出问题的行 ──
    await tapId("chip.forge");
    await advance(1.44);
    st = await state();
    const forge = await rectOf("org.4");
    const inside = !!forge && forge.y >= view.y - 1 && forge.y + forge.h <= view.y + view.h + 1;
    check("芯片直达：切到组织页并点名锻造坊", st.tab === 1 && st.focus === 4, `tab ${st.tab} focus ${st.focus}`);
    check("芯片直达：被点名的行滚进可视范围", inside, `行 y ${forge ? `${forge.y.toFixed(0)}..${(forge.y + forge.h).toFixed(0)}` : "无"}，视口 ${view.y.toFixed(0)}..${(view.y + view.h).toFixed(0)}`);
    await snap("芯片直达高亮", "after");

    // ── 页签 ──
    const whole = { x: view.x, y: view.y - 60, w: view.w, h: view.h + 60 };
    const pageR = union([whole, await rectOf("tabs.0"), await rectOf("tabs.4")]);
    await step("切页签", () => tapId("tabs.3"), async () => ({ ...pageR, label: "面板与页签栏" }), { minChanged: 20000 });
    st = await state();
    check("页签：切到军备", st.tab === 3, `tab ${st.tab}`);
    await audit("军备页");

    await tapId("tabs.2");
    st = await state();
    check("锁定页签：切不过去", st.tab === 3, `tab ${st.tab}`);
    check("锁定页签：点一下说明解锁条件", !!st.toast && st.toast.includes("解锁"), `toast ${JSON.stringify(st.toast)}`);
    await tapId("tabs.1");
    st = await state();
    check("页签：切回组织", st.tab === 1, `tab ${st.tab}`);

    // ══════════ 二、抽屉 ══════════
    const speed0 = st.speed;
    await step("开抽屉", () => tapId("hud.gear"), null, { minChanged: 20000 });
    st = await state();
    check("齿轮：打开设置抽屉", st.sheet === true, `sheet ${st.sheet}`);
    await audit("设置抽屉");

    const sfx0 = st.sfx;
    await tapId("set.sfx");
    st = await state();
    check("抽屉里的开关：状态翻转", st.sfx === !sfx0, `sfx ${sfx0} → ${st.sfx}`);

    await tapId("hud.speed");
    st = await state();
    check("层级：抽屉开着时点不到底下的倍速（点在遮罩上＝请求关抽屉）", st.speed === speed0 && st.sheet === false, `speed ${st.speed}（原 ${speed0}）sheet ${st.sheet}`);
    await advance(0.6);
    await tapId("hud.gear");
    await advance(0.6);
    st = await state();
    check("抽屉：关了还能再开", st.sheet === true, `sheet ${st.sheet}`);

    // 下滑不到阈值：跟手露出又回位，不关
    const done0 = await rectOf("set.done");
    const hd = await center("settings/handle");
    await drag(hd.x, hd.y, hd.y + 40, 220);
    const dragged = (await rectOf("set.done")).y - done0.y;
    await release();
    st = await state();
    const stillOpen = st.sheet;
    await advance(0.72);
    const back = Math.abs((await rectOf("set.done")).y - done0.y);
    check("抽屉下滑：按住时跟手露出 40px", Math.abs(dragged - 40) < 3, `完成钮下移 ${dragged.toFixed(1)}`);
    check("抽屉下滑：拖 40px 松手不关", stillOpen === true, `sheet ${stillOpen}`);
    check("抽屉下滑：松手回位", back < 1, `完成钮离原位 ${back.toFixed(1)}`);

    // 下滑够多：关
    await drag(hd.x, hd.y, hd.y + Math.round(H * 0.45), 300);
    await release();
    st = await state();
    check("抽屉下滑：拖过四分之一高度松手关闭", st.sheet === false, `sheet ${st.sheet}`);
    await advance(0.6);
    check("抽屉下滑：关闭动画走完", (await rectOf("settings/handle")) === null, "抽屉已不可命中");

    // 再开一次，用叉关：请求关闭 → 动画 → 落定
    await tapId("hud.gear");
    await advance(0.6);
    await tapId("settings/close");
    st = await state();
    check("抽屉关闭叉：点一下请求关闭", st.sheet === false && st.log.includes("sheet.close"), `sheet ${st.sheet} log ${JSON.stringify(st.log.slice(-3))}`);
    await advance(0.6);

    // 点遮罩（抽屉上方露出的页面）也关
    await tapId("hud.gear");
    await advance(0.6);
    await page.tap(W / 2, view.y - 60 > 0 ? view.y - 20 : 20);
    await advance(0.24);
    st = await state();
    check("抽屉：点抽屉外的页面关闭", st.sheet === false, `sheet ${st.sheet}`);
    await advance(0.6);

    // ══════════ 三、长按气泡与「i」 ══════════
    const wood = await center("res.wood");
    await touch("touchStart", [{ x: wood.x, y: wood.y }]);
    await advance(0.72);
    st = await state();
    check("长按：按住 0.5 秒弹出说明气泡", st.bubble === "open", `bubble ${st.bubble}`);
    await snap("长按气泡", "after");
    await release();
    await advance(0.24);
    st = await state();
    check("长按：随后的抬起不再算点击", st.toast === null, `toast ${JSON.stringify(st.toast)}`);
    await tapId("res.wood");
    st = await state();
    check("气泡：点一下别处关掉", st.bubble === null, `bubble ${st.bubble}`);

    await tapId("org/hint");
    st = await state();
    check("「i」：点一下弹出说明", st.bubble === "open", `bubble ${st.bubble}`);
    await snap("i气泡", "after");
    await tapId("org/hint");
    st = await state();
    check("「i」：再点一下收起", st.bubble === null, `bubble ${st.bubble}`);

    // 触控流程走完后鼠标仍然等价（列表此时停在"直达"后的位置，所以点顶栏上的倍速）
    const spd1 = (await state()).speed;
    const sc = await center("hud.speed");
    await page.click(sc.x, sc.y);
    await advance(0.24);
    st = await state();
    check("鼠标：触控流程走完后鼠标仍然等价", st.speed !== spd1, `speed ${spd1} → ${st.speed}`);
    await noErrors("组织页流程");

    // ══════════ 四、模态 ══════════
    await open("modal");
    await audit("离线报告");
    await step("关闭模态", () => tapId("off.ok"), null, { minChanged: 20000 });
    st = await state();
    check("模态：点主行动关闭", st.modal === false, `modal ${st.modal}`);
    check("模态：关闭动画走完", (await rectOf("off.ok")) === null, "对话框已不可命中");

    await open("modal");
    await tapId("hud.speed");
    st = await state();
    check("层级：模态开着时点不到底下的倍速（点在遮罩上＝请求关闭）", st.speed === 1 && st.modal === false, `speed ${st.speed} modal ${st.modal}`);
    await advance(0.6);
    await open("modal");
    const okR = await rectOf("off.ok");
    await page.tap(okR.x + 30, okR.y - 150); // 对话框里的说明文字处：没有控件
    await advance(0.24);
    st = await state();
    check("模态：点对话框自己的空白处不关", st.modal === true, `modal ${st.modal}`);
    await page.tap(W / 2, H * 0.92); // 对话框外的遮罩
    await advance(0.24);
    st = await state();
    check("模态：点遮罩关闭（报告类允许）", st.modal === false, `modal ${st.modal}`);
    await noErrors("模态流程");

    // ══════════ 五、战斗操作层：摇杆 + 号令多点触控 ══════════
    await open("joystick");
    await audit("战斗操作层");
    const jx = 110;
    const jy = H - 80;
    await step(
      "摇杆",
      async () => {
        await drag(jx, jy, jy - 36, 300, 1);
        await advance(0.48);
      },
      null,
      { minChanged: 500 },
    );
    st = await state();
    check("摇杆：按住拖动输出归一化向量", st.joy.active && st.joy.y < -0.5 && Math.abs(st.joy.x) < 0.15, `joy ${JSON.stringify(st.joy)}`);

    // 第二根手指同时点号令：摇杆不能被打断
    const cmd = await center("cmd.2");
    const cmd0 = st.command;
    await touch("touchStart", [
      { x: jx, y: jy - 36, id: 1 },
      { x: cmd.x, y: cmd.y, id: 2 },
    ]);
    await sleepTouch();
    await release([{ x: cmd.x, y: cmd.y, id: 2 }]); // 只松第二根手指
    await advance(0.24);
    st = await state();
    check("多点触控：左拇指按着摇杆，右拇指同时下号令", st.command === 2 && st.joy.active && st.joy.y < -0.5, `command ${cmd0} → ${st.command}，joy ${JSON.stringify(st.joy)}`);
    await snap("摇杆加号令", "after");
    await release();
    await advance(0.48);
    st = await state();
    check("摇杆：抬起后归零", !st.joy.active && Math.abs(st.joy.x) < 0.05 && Math.abs(st.joy.y) < 0.05, `joy ${JSON.stringify(st.joy)}`);

    const u0 = await inPage("window.__uiDemo.ownUnit(0)");
    const u3 = await inPage("window.__uiDemo.ownUnit(3)");
    await touch("touchStart", [{ x: u0.x, y: u0.y + 16 }]);
    await sleepTouch();
    await touch("touchEnd", []);
    await advance(0.24);
    st = await state();
    check("点兵接管：点己方兵进入接管（挑离手指最近的那个）", st.possess === 0, `possess ${st.possess}`);
    await tapId("bt.release");
    await touch("touchStart", [{ x: u3.x + 4, y: u3.y + 4 }]);
    await sleepTouch();
    await touch("touchEnd", []);
    await advance(0.24);
    st = await state();
    check("点兵接管：点另一个兵接管的是那一个", st.possess === 3, `possess ${st.possess}`);
    check("点兵接管：接管中出现「交还」", !!(await rectOf("bt.release")), "");
    await snap("接管中", "after");
    await tapId("bt.release");
    st = await state();
    check("点兵接管：交还后回到指挥", st.possess === -1, `possess ${st.possess}`);
    await snap("交还后", "after");
    await tapId("bt.speed.2");
    st = await state();
    check("战斗倍速：点 ×3", st.speed === 3, `speed ${st.speed}`);
    await noErrors("战斗流程");

    // ══════════ 六、机型与安全区 ══════════
    const sizes = process.argv.includes("--quick") ? [[W, H]] : [[390, 844], [360, 780], [320, 568]];
    for (const [w, h] of sizes) {
      await page.setViewport(w, h, DPR);
      W = w;
      H = h;
      for (const name of ["main", "tabs", "sheet", "modal", "joystick"]) {
        await open(name);
        await audit(`${w}×${h} ${name}`);
        await noErrors(`${w}×${h} ${name}`);
      }
    }
    await page.setViewport(390, 844, DPR);
    W = 390;
    H = 844;
    await open("main", { safeTop: "44", safeBottom: "34" });
    await snap("刘海与底部指示条", "after");
    const gear = await rectOf("hud.gear");
    const tab = await rectOf("tabs.0");
    check("安全区：顶栏避开刘海与胶囊", gear.y >= 44 + 12 - 0.5, `齿轮 y ${gear.y.toFixed(1)}（要求 ≥56）`);
    check("安全区：页签栏避开底部指示条", tab.y + tab.h <= 844 - 34 - 12 + 0.5, `页签底 ${(tab.y + tab.h).toFixed(1)}（要求 ≤798）`);
    await noErrors("安全区");
  } finally {
    await page.close();
    await server.close();
  }

  const failed = results.filter(r => !r.ok);
  console.log(`\nUI 交互自检：${results.length - failed.length}/${results.length} 项通过`);
  for (const f of failed) console.log(`  失败项：${f.name}`);
  console.log(`截图与差异图：${outDir}`);
  process.exit(failed.length ? 1 : 0);
}

main().catch(e => {
  console.error(e.stack ?? e.message);
  process.exit(2);
});
