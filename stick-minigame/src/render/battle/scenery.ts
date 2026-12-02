/* 战场的静态景——天空、远山、近丘、中景、地面，以及四种战形各自的色板。
   这里全是"画进离屏小图"的纯绘制函数，缓存与拼接由 backdrop.ts 负责。小图内按屏幕坐标作画（单位＝逻辑像素），
   画成横向可平铺的周期图：山脊用整数频率的波叠加，首尾天然接得上。
   风格：平涂色块＋轻微手绘轮廓；远大近小之外再靠"远处颜色更浅更灰"（空气透视）分层次。
   色取自 tokens 的内容色板（草绿、青碧、天蓝、琥珀棕、土石）——内容色，不参与操作引导。
   成批的小东西（卵石、草丛）按颜色归组、每组一条路径一次画出：重画地面缓存时几千笔只发几次绘制。
   不用 Path2D：小游戏平台的画布不一定有。 */

import type { BattleView } from "../battleView";
import type { Projection } from "../camera";
import { TAU, hash2, hash3, jitter } from "../sketch";

type Form = BattleView["form"];
type Ctx = CanvasRenderingContext2D;

export interface FormPaint {
  /** 纵深带远端 / 近端的地面色 */
  bandFar: string;
  bandNear: string;
  /** 前景（近端以下）的起止色 */
  fore0: string;
  fore1: string;
  ground: "grass" | "dirt" | "cobble";
  /** 被踩出来的路面两色；null＝不画路 */
  path: [string, string] | null;
  /** 草丛的几种绿 */
  tuft: string[];
  mid: "trees" | "palisade" | "roofs";
}

export const FORM: Record<Form, FormPaint> = {
  field: { bandFar: "#bcd584", bandNear: "#8fc355", fore0: "#74ad43", fore1: "#4f8a33", ground: "grass", path: ["#d3c28f", "#c7b47e"], tuft: ["#6da63f", "#5e9636", "#7fb84a", "#548a30"], mid: "trees" },
  camp: { bandFar: "#b8d280", bandNear: "#8bc052", fore0: "#70a941", fore1: "#4c8631", ground: "grass", path: ["#d0bf8c", "#c3b07a"], tuft: ["#6aa33d", "#5b9233", "#7cb548", "#52872e"], mid: "palisade" },
  fortress: { bandFar: "#cfc38e", bandNear: "#bfae78", fore0: "#a3945f", fore1: "#7d7046", ground: "dirt", path: ["#cdb995", "#bfa983"], tuft: ["#a89c5c", "#948a4e", "#b3a766"], mid: "trees" },
  town: { bandFar: "#b9b39e", bandNear: "#aba38c", fore0: "#968c72", fore1: "#6f6652", ground: "cobble", path: null, tuft: ["#7f9a58", "#6f8a4c"], mid: "roofs" },
};

const tri = (u: number): number => 1 - Math.abs((u - Math.floor(u)) * 2 - 1);
const sine = (u: number): number => (1 + Math.sin(TAU * u)) / 2;

export function paintSky(ctx: Ctx, w: number, h: number): void {
  const g = ctx.createLinearGradient(0, 0, 0, h);
  g.addColorStop(0, "#6db5e3");
  g.addColorStop(0.55, "#b5daec");
  g.addColorStop(1, "#f4eed9");
  ctx.fillStyle = g;
  ctx.fillRect(0, 0, w, h);
  // 太阳：右上角一团暖光，中心一个淡盘
  const sx = w * 0.8;
  const sy = h * 0.2;
  const halo = ctx.createRadialGradient(sx, sy, 4, sx, sy, Math.min(w, h) * 0.24);
  halo.addColorStop(0, "rgba(255,246,210,0.75)");
  halo.addColorStop(1, "rgba(255,246,210,0)");
  ctx.fillStyle = halo;
  ctx.fillRect(0, 0, w, h);
  ctx.fillStyle = "#fff8dc";
  ctx.beginPath();
  ctx.arc(sx, sy, 20, 0, TAU);
  ctx.fill();
}

/** 一道山脊：两种整数频率的波叠加（sharp＝1 全是尖三角波，0 全是圆正弦），慢包络让峰有高有低 */
function ridge(ctx: Ctx, w: number, base: number, amp: number, f1: number, f2: number, p1: number, p2: number, sharp: number): void {
  const wave = (f: number, p: number): number => sharp * tri(f + p) + (1 - sharp) * sine(f + p);
  ctx.beginPath();
  ctx.moveTo(0, base);
  const N = 120;
  for (let i = 0; i <= N; i++) {
    const u = i / N;
    const env = 0.62 + 0.38 * sine(u + p1);
    ctx.lineTo(u * w, base - amp * env * (0.6 * wave(u * f1, p1) + 0.4 * wave(u * f2, p2)));
  }
  ctx.lineTo(w, base);
  ctx.closePath();
  ctx.fill();
}

/** 远山：两层，远层更淡更高 */
export function paintFarRidge(ctx: Ctx, w: number, h: number): void {
  ctx.fillStyle = "#b7cde2";
  ridge(ctx, w, h - 1, h * 1.7, 2, 5, 0.4, 1.3, 0.85);
  ctx.fillStyle = "#9dbbd8";
  ridge(ctx, w, h - 1, h * 1.1, 3, 7, 2.1, 0.2, 0.8);
}

/** 近丘：圆缓 */
export function paintHills(ctx: Ctx, w: number, h: number): void {
  ctx.fillStyle = "#93c2a0";
  ridge(ctx, w, h - 1, h * 1.5, 2, 5, 1.9, 0.7, 0.15);
  ctx.fillStyle = "#77b18a";
  ridge(ctx, w, h - 1, h * 0.95, 3, 8, 0.3, 2.4, 0.1);
}

/** 中景：树林 / 栅栏营地 / 一排屋顶 */
export function paintMid(ctx: Ctx, w: number, h: number, kind: FormPaint["mid"]): void {
  const base = h - 1;
  if (kind === "roofs") {
    // 后排：只露出屋顶
    ctx.fillStyle = "#9a6656";
    for (let x = -40; x < w + 40; x += 118) {
      const k = hash2(x, 3);
      ctx.beginPath();
      ctx.moveTo(x, base - 34 - k * 14);
      ctx.lineTo(x + 52, base - 62 - k * 14);
      ctx.lineTo(x + 104, base - 34 - k * 14);
      ctx.closePath();
      ctx.fill();
    }
    // 前排：墙＋屋顶＋窗＋烟囱
    for (let x = -20; x < w + 20; x += 96) {
      const k = hash2(x, 9);
      const wallH = 30 + k * 12;
      ctx.fillStyle = k > 0.5 ? "#dfd2b6" : "#cdbf9f";
      ctx.fillRect(x, base - wallH, 72, wallH);
      ctx.fillStyle = k > 0.5 ? "#b0624f" : "#a2574a";
      ctx.beginPath();
      ctx.moveTo(x - 7, base - wallH);
      ctx.lineTo(x + 12, base - wallH - 22);
      ctx.lineTo(x + 62, base - wallH - 22);
      ctx.lineTo(x + 79, base - wallH);
      ctx.closePath();
      ctx.fill();
      ctx.fillStyle = "#5c4a3a";
      ctx.fillRect(x + 12, base - wallH - 34, 9, 16);
      ctx.fillRect(x + 14 + (k > 0.5 ? 0 : 34), base - wallH + 9, 12, 12);
    }
  } else {
    const blob = (step: number, off: number, r0: number, lift: number, color: string): void => {
      ctx.fillStyle = color;
      ctx.beginPath();
      for (let x = -step + off; x < w + step; x += step) {
        const k = hash2(Math.round(x * 10), 7);
        ctx.moveTo(x + off + r0 + k * 6, base - lift - k * 6);
        ctx.arc(x + off, base - lift - k * 6, r0 + k * 6, 0, TAU);
      }
      ctx.fill();
    };
    if (kind === "palisade") {
      // 营地：树线前面几顶帐篷，最前一道削尖的矮木栅
      blob(30, 0, 14, 22, "#4a8a70");
      for (let x = 14; x < w; x += 168) {
        const k = hash2(x, 4);
        const tw = 46 + k * 16;
        const th = 40 + k * 10;
        const bx = x + k * 20;
        ctx.beginPath();
        ctx.moveTo(bx - tw, base);
        ctx.lineTo(bx - tw * 0.55, base - th * 0.34);
        ctx.lineTo(bx + tw * 0.1, base - th * 1.32);
        ctx.lineTo(bx + tw * 0.55, base - th);
        ctx.closePath();
        ctx.fillStyle = "#cbbb98";
        ctx.fill();
        ctx.beginPath();
        ctx.moveTo(bx - tw * 0.1, base);
        ctx.lineTo(bx + tw * 0.9, base);
        ctx.lineTo(bx + tw * 0.4, base - th);
        ctx.closePath();
        ctx.fillStyle = "#eadfc6";
        ctx.fill();
        ctx.strokeStyle = "rgba(43,38,34,0.45)";
        ctx.lineWidth = 1;
        ctx.stroke();
        ctx.beginPath();
        ctx.moveTo(bx + tw * 0.22, base);
        ctx.lineTo(bx + tw * 0.58, base);
        ctx.lineTo(bx + tw * 0.4, base - th * 0.5);
        ctx.closePath();
        ctx.fillStyle = "#4a3a2c";
        ctx.fill();
      }
      ctx.strokeStyle = "#8a6a44";
      ctx.lineWidth = 5;
      ctx.lineCap = "butt";
      ctx.beginPath();
      for (let x = 0; x < w; x += 11) {
        const top = base - 22 - hash2(x, 5) * 6;
        ctx.moveTo(x, base);
        ctx.lineTo(x, top);
        ctx.moveTo(x, top);
        ctx.lineTo(x + 2.5, top - 7);
        ctx.lineTo(x + 5, top);
      }
      ctx.stroke();
      ctx.lineCap = "round";
    } else {
      blob(28, 0, 15, 22, "#3f8266");
      blob(36, 14, 13, 8, "#55a079");
    }
  }
  ctx.fillStyle = "rgba(43,38,34,0.16)";
  ctx.fillRect(0, base - 1, w, 2);
}

// 散点暂存：模块级、定长、随模块常驻——重画地面缓存时反复复用，不在堆上增长
const MAX_DOTS = 1024;
const DX = new Float32Array(MAX_DOTS);
const DY = new Float32Array(MAX_DOTS);
const DR = new Float32Array(MAX_DOTS);
const DG = new Uint8Array(MAX_DOTS);

/** 把暂存里属于第 g 组的散点铺成椭圆并填充 */
function fillDots(ctx: Ctx, n: number, g: number, squash: number, color: string): void {
  ctx.fillStyle = color;
  ctx.beginPath();
  for (let i = 0; i < n; i++) {
    if (DG[i] !== g) continue;
    ctx.moveTo(DX[i] + DR[i], DY[i]);
    ctx.ellipse(DX[i], DY[i], DR[i], DR[i] * squash, 0, 0, TAU);
  }
  ctx.fill();
}

/** 地面：纵深带（远浅近深）＋被踩出来的路面／卵石街＋前景，撒上草丛、石子、野花。
 *  p 是小图自己的投影（camX=0，横向以小图左上为原点），top 是小图上沿在 p 里的 y */
export function paintGround(ctx: Ctx, p: Projection, w: number, h: number, top: number, form: Form): void {
  const F = FORM[form];
  ctx.translate(0, -top);
  const g0 = p.groundY(0);
  const g6 = p.groundY(6);
  const bottom = top + h;
  const vgrad = (y0: number, y1: number, c0: string, c1: string): CanvasGradient => {
    const g = ctx.createLinearGradient(0, y0, 0, y1);
    g.addColorStop(0, c0);
    g.addColorStop(1, c1);
    return g;
  };
  ctx.fillStyle = vgrad(g0, g6, F.bandFar, F.bandNear);
  ctx.fillRect(0, g0, w, g6 - g0 + 1);
  ctx.fillStyle = vgrad(g6, bottom, F.fore0, F.fore1);
  ctx.fillRect(0, g6, w, bottom - g6 + 1);

  if (F.ground === "cobble") {
    // 城镇：整条街铺卵石，三色交替错缝；两侧留土路肩
    let n = 0;
    for (let row = 0.42; row < 5.7 && n < MAX_DOTS; row += 0.4) {
      const s = p.scale(row);
      const step = 0.4 * s;
      const off = (Math.round(row * 10) % 2) * step * 0.5;
      for (let x = -step; x < w + step && n < MAX_DOTS; x += step) {
        const k = hash2(Math.round(x * 4 + row * 100), 11);
        DX[n] = x + off + jitter(k, step * 0.08);
        DY[n] = p.groundY(row) + jitter(hash2(Math.round(x), 13 + row), s * 0.02);
        DR[n] = s * 0.165;
        DG[n] = k < 0.34 ? 0 : k < 0.67 ? 1 : 2;
        n++;
      }
    }
    fillDots(ctx, n, 0, 0.45, "#c2bbad");
    fillDots(ctx, n, 1, 0.45, "#aaa396");
    fillDots(ctx, n, 2, 0.45, "#b4ad9f");
    ctx.fillStyle = "rgba(43,38,34,0.12)";
    ctx.fillRect(0, p.groundY(0.22), w, Math.max(1.5, p.scale(0.22) * 0.09));
    ctx.fillRect(0, p.groundY(5.74), w, Math.max(1.5, p.scale(5.74) * 0.09));
  } else if (F.path) {
    // 野路：两条起伏边界的色带叠在草地／荒地上，中间再压一道浅色
    const edge = (y: number, amp: number, seed: number, x0: number, x1: number): void => {
      const dir = x1 >= x0 ? 1 : -1;
      ctx.moveTo(x0, p.groundY(y) + jitter(hash2(seed, 0), amp));
      for (let x = x0 + dir * 24; dir > 0 ? x <= x1 : x >= x1; x += dir * 24) ctx.lineTo(x, p.groundY(y) + jitter(hash2(seed, x), amp));
    };
    ctx.fillStyle = F.path[0];
    ctx.beginPath();
    edge(1.75, p.scale(2) * 0.1, 21, 0, w);
    edge(4.35, p.scale(4) * 0.1, 22, w, 0);
    ctx.closePath();
    ctx.fill();
    ctx.fillStyle = F.path[1];
    ctx.beginPath();
    edge(2.35, p.scale(2.4) * 0.12, 31, 0, w);
    edge(3.8, p.scale(3.8) * 0.12, 32, w, 0);
    ctx.closePath();
    ctx.fill();
    let n = 0;
    for (let i = 0; i < 150; i++) {
      const y = 1.95 + hash2(i, 42) * 2.2;
      DX[i] = hash2(i, 41) * w;
      DY[i] = p.groundY(y);
      DR[i] = p.scale(y) * (0.03 + hash2(i, 43) * 0.03);
      DG[i] = i & 1;
      n++;
    }
    fillDots(ctx, n, 0, 0.8, "#a8976f");
    fillDots(ctx, n, 1, 0.8, "#8f7f5c");
  }

  // 草丛：按屏幕面积均匀撒（前景的更大），落在路面上的大部分剔掉；偶尔夹一朵野花
  const groups = F.tuft.length;
  const unit = p.unitPx;
  const total = F.ground === "cobble" ? 170 : 640;
  for (let pass = 0; pass < groups + 2; pass++) {
    const isFlower = pass >= groups;
    ctx.beginPath();
    for (let i = 0; i < total; i++) {
      const x = hash2(i, 51) * w;
      const sy = g0 + 3 + (bottom - g0 - 8) * hash2(i, 52);
      const y = p.screenToWorld(x, sy).y;
      const s = p.scale(Math.min(y, 10)) / unit;
      const street = y > 0.3 && y < 5.7;
      if (F.ground === "cobble" && street) continue;
      if (F.path && y > 1.8 && y < 4.3 && hash2(i, 53) < 0.86) continue;
      if (isFlower) {
        if ((i & 31) !== (pass - groups) * 16 + 5) continue;
        ctx.moveTo(x + 1.7 * s, sy - 3.2 * s);
        ctx.arc(x, sy - 3.2 * s, 1.7 * s, 0, TAU);
        continue;
      }
      if (Math.floor(hash2(i, 54) * groups) !== pass) continue;
      const hgt = (0.055 + hash2(i, 55) * 0.05) * unit * s;
      for (let b = -1; b <= 1; b++) {
        ctx.moveTo(x + b * 1.6 * s, sy);
        ctx.quadraticCurveTo(x + b * 2.6 * s, sy - hgt * 0.6, x + b * 4.2 * s + jitter(hash3(i, b, 56), 2 * s), sy - hgt * (1 - Math.abs(b) * 0.28));
      }
    }
    if (isFlower) {
      ctx.fillStyle = pass === groups ? "#f7f0d8" : "#f2c36a";
      ctx.fill();
    } else {
      ctx.lineCap = "round";
      ctx.strokeStyle = F.tuft[pass];
      ctx.lineWidth = Math.max(1.1, unit * 0.028);
      ctx.stroke();
    }
  }
}
