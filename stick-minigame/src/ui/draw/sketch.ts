/* 手绘涂鸦绘图库——正片血条 / SketchDraw 同源的 boiling line 画法搬到 Canvas 2D：
   实心扰动多边形 + 马克笔描边（圆头圆角），种子每 0.12 秒重掷一次即"沸腾"。

   与正片的差别只有一处：扰动不是逐顶点独立乱跳，而是同一套 wobble 哈希做格点、
   格间三次插值的平滑噪声。正片靠烘焙贴图的分辨率糊掉折线感；Canvas 直接画矢量，
   逐点独立噪声在 18px 一段的密度下会读成"锯齿/撕纸"，插值后才是稳手画歪的缓波。
   噪声格沿周长首尾相接（格数取整），闭合曲线没有接缝。

   纪律沿用设计语言：边框永远画在标准圆角矩形的位置上，扰动是纯小幅双向摆动，
   不做系统性内缩；幅度分两档——小件（按钮/页签/芯片）1.1，面板 1.8。 */

import { SKETCH } from "@/render/tokens";
import { Rect } from "../core/types";
import type { UiFrame } from "../core/frame";

const TAU = Math.PI * 2;
/** 直边采样步长（逻辑像素）：平滑曲线下足够密 */
const STEP = 5;
/** 每个角的弧采样数 */
const ARC_STEPS = 6;
/** 噪声格距：格距越小线越"碎"，16~20 是手绘缓波的甜点 */
const WAVE = 17;

/** 确定性伪噪声（-0.5~0.5）：与正片血条、SketchDraw.wobble 同公式 */
export function wobble(i: number, seed: number): number {
  const v = Math.sin(i * 127.1 + seed * 0.3117) * 43758.5453;
  return v - Math.floor(v) - 0.5;
}

/** 平滑一维值噪声（开曲线用）：格点取 wobble，格间三次插值 */
export function smoothNoise(t: number, seed: number): number {
  const i = Math.floor(t);
  const f = t - i;
  const u = f * f * (3 - 2 * f);
  return wobble(i, seed) * (1 - u) + wobble(i + 1, seed) * u;
}

export interface SketchStyle {
  fill?: string;
  outline?: string;
  lineWidth?: number;
  /** 圆角半径；缺省取 SHAPE.radius 一档的小圆角 */
  radius?: number;
  /** 扰动幅度：小件 SKETCH.wobble，面板 SKETCH.wobblePanel */
  amp?: number;
  /** 底上叠纸感噪点（面板用） */
  grain?: boolean;
}

/** 纸感噪点贴图（懒建、按 Ui 实例缓存）：黑场是"材料"不是"没画" */
function grainPattern(ui: UiFrame): CanvasPattern | null {
  if (ui.grain !== null || !ui.makeCanvas) return ui.grain;
  const c = ui.makeCanvas(96, 96);
  if (!c) return null;
  const img = c.createImageData(96, 96);
  for (let i = 0, k = 0; i < img.data.length; i += 4, k++) {
    const v = wobble(k, 4242) + 0.5;
    const white = v >= 0.5;
    img.data[i] = img.data[i + 1] = img.data[i + 2] = white ? 255 : 0;
    img.data[i + 3] = Math.round(Math.abs(v - 0.5) * 2 * 9);
  }
  c.putImageData(img, 0, 0);
  ui.grain = ui.ctx.createPattern(c.canvas, "repeat");
  return ui.grain;
}

/** 手绘圆角矩形路径（当前路径被替换）。过小矩形退化为普通矩形（同正片的退化保护） */
export function sketchPath(ctx: CanvasRenderingContext2D, r: Rect, seed: number, radius: number, amp: number): void {
  if (r.w < 8 || r.h < 8) {
    ctx.beginPath();
    ctx.rect(r.x, r.y, r.w, r.h);
    return;
  }
  const rad = Math.max(2, Math.min(radius, r.w / 2 - 1.5, r.h / 2 - 1.5));
  const x0 = r.x;
  const y0 = r.y;
  const x1 = r.x + r.w;
  const y1 = r.y + r.h;
  const px: number[] = [];
  const py: number[] = [];
  const nx: number[] = [];
  const ny: number[] = [];
  const line = (ax: number, ay: number, bx: number, by: number, vx: number, vy: number): void => {
    const n = Math.max(1, Math.ceil(Math.hypot(bx - ax, by - ay) / STEP));
    for (let i = 0; i < n; i++) {
      px.push(ax + ((bx - ax) * i) / n);
      py.push(ay + ((by - ay) * i) / n);
      nx.push(vx);
      ny.push(vy);
    }
  };
  const arc = (cx: number, cy: number, a0: number, a1: number): void => {
    for (let i = 0; i < ARC_STEPS; i++) {
      const a = a0 + ((a1 - a0) * i) / ARC_STEPS;
      px.push(cx + Math.cos(a) * rad);
      py.push(cy + Math.sin(a) * rad);
      nx.push(Math.cos(a));
      ny.push(Math.sin(a));
    }
  };
  // 顺时针：顶边 → 右上角 → 右边 → 右下角 → 底边 → 左下角 → 左边 → 左上角
  line(x0 + rad, y0, x1 - rad, y0, 0, -1);
  arc(x1 - rad, y0 + rad, -Math.PI / 2, 0);
  line(x1, y0 + rad, x1, y1 - rad, 1, 0);
  arc(x1 - rad, y1 - rad, 0, Math.PI / 2);
  line(x1 - rad, y1, x0 + rad, y1, 0, 1);
  arc(x0 + rad, y1 - rad, Math.PI / 2, Math.PI);
  line(x0, y1 - rad, x0, y0 + rad, -1, 0);
  arc(x0 + rad, y0 + rad, Math.PI, Math.PI * 1.5);

  const n = px.length;
  const ss: number[] = [0];
  let perim = 0;
  for (let i = 0; i < n; i++) {
    const j = (i + 1) % n;
    perim += Math.hypot(px[j] - px[i], py[j] - py[i]);
    ss.push(perim);
  }
  const cells = Math.max(4, Math.round(perim / WAVE));
  ctx.beginPath();
  for (let i = 0; i < n; i++) {
    const t = (ss[i] / perim) * cells;
    const c = Math.floor(t);
    const f = t - c;
    const u = f * f * (3 - 2 * f);
    const a = wobble(c % cells, seed);
    const b = wobble((c + 1) % cells, seed);
    // 插值会把幅度压小一半左右，乘 2 补回：峰值仍是 ±amp
    const off = amp * 2 * (a + (b - a) * u);
    const x = px[i] + nx[i] * off;
    const y = py[i] + ny[i] * off;
    if (i === 0) ctx.moveTo(x, y);
    else ctx.lineTo(x, y);
  }
  ctx.closePath();
}

/** 画一块手绘面板：填充（可选噪点）+ 描边。fill/outline 任一缺省即跳过该层 */
export function sketchBox(ui: UiFrame, r: Rect, seed: number, o: SketchStyle): void {
  const ctx = ui.ctx;
  const path = (): void => sketchPath(ctx, r, seed, o.radius ?? 6, o.amp ?? SKETCH.wobble);
  if (o.fill) {
    path();
    ctx.fillStyle = o.fill;
    ctx.fill();
    if (o.grain) {
      const g = grainPattern(ui);
      if (g) {
        ctx.fillStyle = g;
        ctx.fill();
      }
    }
  }
  if (o.outline && (o.lineWidth ?? 1) > 0) {
    path();
    ctx.strokeStyle = o.outline;
    ctx.lineWidth = o.lineWidth ?? SKETCH.lineWidth;
    ctx.stroke();
  }
}

/** 手绘波浪线（分隔线、页签下划线）：沿线平滑噪声，法向摆动 */
export function wavyLine(
  ctx: CanvasRenderingContext2D,
  ax: number,
  ay: number,
  bx: number,
  by: number,
  seed: number,
  color: string,
  width: number = 1.4,
  amp: number = SKETCH.wobble,
): void {
  const len = Math.hypot(bx - ax, by - ay);
  if (len < 4) {
    ctx.beginPath();
    ctx.moveTo(ax, ay);
    ctx.lineTo(bx, by);
    ctx.strokeStyle = color;
    ctx.lineWidth = width;
    ctx.stroke();
    return;
  }
  const n = Math.max(2, Math.ceil(len / 4));
  const ux = (bx - ax) / len;
  const uy = (by - ay) / len;
  const k = len / WAVE;
  ctx.beginPath();
  for (let i = 0; i <= n; i++) {
    const t = i / n;
    const off = amp * 2 * smoothNoise(t * k, seed);
    const x = ax + (bx - ax) * t - uy * off;
    const y = ay + (by - ay) * t + ux * off;
    if (i === 0) ctx.moveTo(x, y);
    else ctx.lineTo(x, y);
  }
  ctx.strokeStyle = color;
  ctx.lineWidth = width;
  ctx.stroke();
}

/** 手绘圆（摇杆底环、开关圆钮、徽标底）：半径逐点小幅扰动 */
export function sketchCircle(
  ctx: CanvasRenderingContext2D,
  cx: number,
  cy: number,
  radius: number,
  seed: number,
  fill?: string,
  outline?: string,
  lineWidth: number = SKETCH.lineWidth,
): void {
  const seg = Math.max(12, Math.min(28, Math.round(radius)));
  ctx.beginPath();
  for (let i = 0; i < seg; i++) {
    const a = (TAU * i) / seg;
    const rr = Math.max(radius * 0.6, radius + wobble(i * 3, seed) * SKETCH.wobble * 0.8);
    const x = cx + Math.cos(a) * rr;
    const y = cy + Math.sin(a) * rr;
    if (i === 0) ctx.moveTo(x, y);
    else ctx.lineTo(x, y);
  }
  ctx.closePath();
  if (fill) {
    ctx.fillStyle = fill;
    ctx.fill();
  }
  if (outline) {
    ctx.strokeStyle = outline;
    ctx.lineWidth = lineWidth;
    ctx.stroke();
  }
}

/** 马克笔折线：圆头圆角一笔画 */
export function markerStroke(
  ctx: CanvasRenderingContext2D,
  pts: ReadonlyArray<readonly [number, number]>,
  width: number,
  color: string,
): void {
  if (pts.length < 2) return;
  ctx.beginPath();
  ctx.moveTo(pts[0][0], pts[0][1]);
  for (let i = 1; i < pts.length; i++) ctx.lineTo(pts[i][0], pts[i][1]);
  ctx.strokeStyle = color;
  ctx.lineWidth = width;
  ctx.stroke();
}

export { TAU };
