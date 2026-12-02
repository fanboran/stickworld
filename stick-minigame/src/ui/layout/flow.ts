/* 布局辅助——纵向流式、多栏、按权重分宽、撑满。
   间距只取五档（4/6/8/12/16，见 draw/theme 的 GAP）：排布时从这里取值，界面不会出现
   "差一两像素对不齐"的随手间距。布局助手只做算术，不碰画布、不登记命中；
   算出来的矩形交给控件去画。 */

import { Rect } from "../core/types";

/** 纵向流：从上往下一行行发矩形，行间留 gap */
export class VFlow {
  private y: number;

  constructor(
    /** 可用区域（内容区，已去内边距） */
    readonly r: Rect,
    /** 行间距，只该是 GAP 五档之一 */
    readonly gap: number = 8,
  ) {
    this.y = r.y;
  }

  /** 下一个矩形从哪一行开始（内容总高就以它为准） */
  get cursor(): number {
    return this.y;
  }

  /** 还剩多少高度 */
  get left(): number {
    return this.r.y + this.r.h - this.y;
  }

  /** 剩余不足以再放 1 像素 */
  get done(): boolean {
    return this.left <= 0.5;
  }

  /** 占一行：宽撑满、高 h */
  row(h: number): Rect {
    const out = { x: this.r.x, y: this.y, w: this.r.w, h };
    this.y += h + this.gap;
    return out;
  }

  /** 占一行并横切成 n 等栏 */
  cols(n: number, h: number, gap = this.gap): Rect[] {
    return columns(this.row(h), n, gap);
  }

  /** 占一行并切成左右两栏（按权重） */
  pair(h: number, left = 1, right = 1, gap = this.gap): [Rect, Rect] {
    const [a, b] = splitRow(this.row(h), [left, right], gap);
    return [a, b];
  }

  /** 额外空一行（只加间距，不返回矩形） */
  space(g: number): void {
    this.y += g;
  }

  /** 吃掉剩余全部高度（列表、滚动视图用）；padBottom 是底部留白 */
  rest(padBottom = 0): Rect {
    const out = { x: this.r.x, y: this.y, w: this.r.w, h: Math.max(0, this.r.y + this.r.h - padBottom - this.y) };
    this.y = this.r.y + this.r.h;
    return out;
  }
}

export const vflow = (r: Rect, gap = 8): VFlow => new VFlow(r, gap);

/** 把一块区域横切成 n 等栏 */
export function columns(r: Rect, n: number, gap = 8): Rect[] {
  return splitRow(r, new Array(Math.max(1, n)).fill(1), gap);
}

/** 按权重横向分栏：weights 之和不必为 1 */
export function splitRow(r: Rect, weights: readonly number[], gap = 8): Rect[] {
  const n = Math.max(1, weights.length);
  const sum = weights.reduce((a, b) => a + Math.max(0, b), 0) || n;
  const cw = (r.w - gap * (n - 1)) / sum;
  const out: Rect[] = [];
  let x = r.x;
  for (let i = 0; i < n; i++) {
    const w = cw * (weights[i] ?? 1);
    out.push({ x, y: r.y, w, h: r.h });
    x += w + gap;
  }
  return out;
}

/** 把一块区域竖切成 n 段 */
export function splitCol(r: Rect, n: number, gap = 8): Rect[] {
  const h = (r.h - gap * (n - 1)) / Math.max(1, n);
  return Array.from({ length: n }, (_, i) => ({ x: r.x, y: r.y + (h + gap) * i, w: r.w, h }));
}

/** 一列高度 h1..hn 的东西加上间距后的总高 */
export function stackHeight(heights: readonly number[], gap: number): number {
  return heights.reduce((a, b) => a + b, 0) + gap * Math.max(0, heights.length - 1);
}
