/* UI 框架公共类型与几何小函数——矩形、点、缓动。
   约定：所有坐标都是逻辑像素（CSS 像素口径），原点在画布左上，y 向下为正。
   设备像素比只在建帧时设置变换用一次，控件层不认识物理像素——同一套布局代码
   在 dpr 1 的开发机与 dpr 3 的手机上落位完全一致，只是线更细。 */

export interface Rect {
  x: number;
  y: number;
  w: number;
  h: number;
}

export interface Pt {
  x: number;
  y: number;
}

export const rect = (x: number, y: number, w: number, h: number): Rect => ({ x, y, w, h });

/** 内缩：dx 同时作用左右，dy（缺省同 dx）作用上下 */
export function inset(r: Rect, dx: number, dy = dx): Rect {
  return { x: r.x + dx, y: r.y + dy, w: r.w - dx * 2, h: r.h - dy * 2 };
}

/** 平移 */
export function offsetRect(r: Rect, dx: number, dy: number): Rect {
  return { x: r.x + dx, y: r.y + dy, w: r.w, h: r.h };
}

/** 取两条边向中间收到给定高度（垂直居中） */
export function shrinkY(r: Rect, h: number): Rect {
  return { x: r.x, y: r.y + (r.h - h) * 0.5, w: r.w, h };
}

export function contains(r: Rect, x: number, y: number): boolean {
  return x >= r.x && y >= r.y && x < r.x + r.w && y < r.y + r.h;
}

/** 交集；不相交返回 null */
export function intersect(a: Rect, b: Rect): Rect | null {
  const x = Math.max(a.x, b.x);
  const y = Math.max(a.y, b.y);
  const w = Math.min(a.x + a.w, b.x + b.w) - x;
  const h = Math.min(a.y + a.h, b.y + b.h) - y;
  return w > 0 && h > 0 ? { x, y, w, h } : null;
}

export const clamp = (v: number, lo: number, hi: number): number => (v < lo ? lo : v > hi ? hi : v);

export const lerp = (a: number, b: number, t: number): number => a + (b - a) * t;

/** 三次缓出：开合动效的默认曲线（快出慢收，不做弹跳） */
export const easeOut = (t: number): number => 1 - Math.pow(1 - t, 3);

/** 指数趋近：每秒把差距缩小到 e^(-rate) 倍。帧率无关的"平滑跟随" */
export function approach(cur: number, target: number, rate: number, dt: number): number {
  return cur + (target - cur) * (1 - Math.exp(-rate * dt));
}

export const centerX = (r: Rect): number => r.x + r.w * 0.5;
export const centerY = (r: Rect): number => r.y + r.h * 0.5;

/** 文字水平对齐 */
export type Align = "left" | "center" | "right";
