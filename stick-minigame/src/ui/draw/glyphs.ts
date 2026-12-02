/* 矢量字形——控件级扁平图形（关闭叉、对勾、箭头、快进、暂停、锁、齿轮…）不走图标管线也不靠字体。
   为什么不用字体符号：StickHand 没有 ⏩ ⏸ 这类符号（实测会落到系统 emoji，各机器长得不一样），
   小游戏平台的回退字体更不可控。判定标准沿用设计语言：图形只服务控件、不需要材质与
   立体感，就矢量自绘。画法与手绘面板同源：顶点小幅 wobble + 马克笔圆头笔画。 */

import { SKETCH } from "@/render/tokens";
import { markerStroke, wobble } from "./sketch";

export type GlyphName =
  | "close"
  | "check"
  | "chevron"
  | "chevronLeft"
  | "chevronUp"
  | "chevronDown"
  | "plus"
  | "minus"
  | "fast"
  | "pause"
  | "play"
  | "info"
  | "lock"
  | "warn"
  | "flag"
  | "gear";

/** 全部字形名：调用处给了一个字符串时，据此判断它是字形还是图标母题名 */
export const GLYPH_NAMES: ReadonlySet<string> = new Set<GlyphName>([
  "close", "check", "chevron", "chevronLeft", "chevronUp", "chevronDown", "plus", "minus",
  "fast", "pause", "play", "info", "lock", "warn", "flag", "gear",
]);

type Ctx = CanvasRenderingContext2D;
type Pt = readonly [number, number];

/** 画笔：坐标以 (cx, cy) 为原点、r 为单位；线宽按 r 缩放（w＝r 为 10 时的像素宽） */
class Pen {
  private n = 0;
  constructor(
    private ctx: Ctx,
    private cx: number,
    private cy: number,
    private r: number,
    private seed: number,
    private color: string,
  ) {}

  /** 顶点加一点手抖（幅度的 5%）：图形小，只抖一点，多了就糊 */
  private p(x: number, y: number): [number, number] {
    const k = this.n++;
    return [this.cx + (x + wobble(k * 2, this.seed) * 0.05) * this.r, this.cy + (y + wobble(k * 2 + 1, this.seed) * 0.05) * this.r];
  }

  /** 马克笔折线 */
  stroke(pts: readonly Pt[], w: number = SKETCH.markerWidth): void {
    markerStroke(this.ctx, pts.map(q => this.p(q[0], q[1])), (w * this.r) / 10, this.color);
  }

  /** 实心多边形 */
  fill(pts: readonly Pt[]): void {
    const c = this.ctx;
    c.beginPath();
    pts.forEach((q, i) => {
      const [x, y] = this.p(q[0], q[1]);
      if (i === 0) c.moveTo(x, y);
      else c.lineTo(x, y);
    });
    c.closePath();
    c.fillStyle = this.color;
    c.fill();
  }

  /** 实心圆点 */
  dot(x: number, y: number, rr: number): void {
    const c = this.ctx;
    c.beginPath();
    c.arc(this.cx + x * this.r, this.cy + y * this.r, rr * this.r, 0, Math.PI * 2);
    c.fillStyle = this.color;
    c.fill();
  }

  /** 圆环 */
  ring(rr: number, w: number): void {
    const c = this.ctx;
    c.beginPath();
    c.arc(this.cx, this.cy, rr * this.r, 0, Math.PI * 2);
    c.strokeStyle = this.color;
    c.lineWidth = (w * this.r) / 10;
    c.stroke();
  }
}

/** 画一个字形：(cx, cy)＝中心，r＝外接半径（约控件短边的一半 × 0.5） */
export function drawGlyph(ctx: Ctx, g: GlyphName, cx: number, cy: number, r: number, color: string, seed: number): void {
  const p = new Pen(ctx, cx, cy, r, seed, color);
  switch (g) {
    case "close":
      p.stroke([[-0.5, -0.5], [0.5, 0.5]]);
      p.stroke([[0.5, -0.5], [-0.5, 0.5]]);
      break;
    case "check":
      p.stroke([[-0.6, 0], [-0.18, 0.45], [0.65, -0.45]], 2.6);
      break;
    case "chevron":
      p.stroke([[-0.25, -0.55], [0.3, 0], [-0.25, 0.55]], 2.4);
      break;
    case "chevronLeft":
      p.stroke([[0.25, -0.55], [-0.3, 0], [0.25, 0.55]], 2.4);
      break;
    case "chevronUp":
      p.stroke([[-0.55, 0.25], [0, -0.3], [0.55, 0.25]], 2.4);
      break;
    case "chevronDown":
      p.stroke([[-0.55, -0.25], [0, 0.3], [0.55, -0.25]], 2.4);
      break;
    case "plus":
      p.stroke([[-0.55, 0], [0.55, 0]]);
      p.stroke([[0, -0.55], [0, 0.55]]);
      break;
    case "minus":
      p.stroke([[-0.55, 0], [0.55, 0]]);
      break;
    case "fast":
      p.fill([[-0.85, -0.55], [-0.1, 0], [-0.85, 0.55]]);
      p.fill([[0.05, -0.55], [0.8, 0], [0.05, 0.55]]);
      break;
    case "pause":
      p.stroke([[-0.28, -0.5], [-0.28, 0.5]], 3.2);
      p.stroke([[0.28, -0.5], [0.28, 0.5]], 3.2);
      break;
    case "play":
      p.fill([[-0.5, -0.65], [0.72, 0], [-0.5, 0.65]]);
      break;
    case "info":
      p.ring(0.88, 1.8);
      p.stroke([[0, -0.12], [0, 0.52]], 2.4);
      p.dot(0, -0.48, 0.14);
      break;
    case "lock":
      p.fill([[-0.58, -0.02], [0.58, -0.02], [0.58, 0.68], [-0.58, 0.68]]);
      p.stroke([[-0.33, -0.02], [-0.33, -0.42], [0, -0.64], [0.33, -0.42], [0.33, -0.02]], 2.2);
      break;
    case "warn":
      p.stroke([[0, -0.72], [0.72, 0.55], [-0.72, 0.55], [0, -0.72]], 2);
      p.stroke([[0, -0.22], [0, 0.16]], 2.4);
      p.dot(0, 0.4, 0.11);
      break;
    case "flag":
      p.stroke([[-0.38, -0.72], [-0.38, 0.72]], 2);
      p.fill([[-0.38, -0.7], [0.68, -0.36], [-0.38, -0.04]]);
      break;
    case "gear": {
      // 与正片 SketchDraw.draw_gear 同构：8 齿楔形 + 轮体，中心孔靠奇偶填充挖出（不依赖底色）
      const c = ctx;
      c.beginPath();
      for (let i = 0; i < 8; i++) {
        const a = (Math.PI * 2 * i) / 8 + 0.15;
        const dx = Math.cos(a);
        const dy = Math.sin(a);
        const nx = -dy;
        const ny = dx;
        const hw = 0.17;
        const q = (k: number, l: number): void => c.lineTo(cx + (dx * k + nx * l) * r, cy + (dy * k + ny * l) * r);
        if (i === 0) c.moveTo(cx + (dx * 0.5 + nx * hw) * r, cy + (dy * 0.5 + ny * hw) * r);
        q(0.5, hw);
        q(1, hw * 0.55);
        q(1, -hw * 0.55);
        q(0.5, -hw);
      }
      c.closePath();
      c.moveTo(cx + 0.72 * r, cy);
      c.arc(cx, cy, 0.72 * r, 0, Math.PI * 2);
      c.moveTo(cx + 0.27 * r, cy);
      c.arc(cx, cy, 0.27 * r, 0, Math.PI * 2);
      c.fillStyle = color;
      c.fill("evenodd");
      break;
    }
  }
}
