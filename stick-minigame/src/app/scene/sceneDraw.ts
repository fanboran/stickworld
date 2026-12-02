/* 场景共用的画图小件：墨线色与两个最基本的"贴纸"图元——带墨线的矩形、带墨线的多边形。 */

export type Ctx = CanvasRenderingContext2D;
export const INK = '#2a221c';
export const TAU = Math.PI * 2;

/** 带墨线的矩形色块；lw＝0 只填不描 */
export function block(ctx: Ctx, x: number, y: number, w: number, h: number, fill: string, lw: number): void {
  ctx.fillStyle = fill;
  ctx.fillRect(x, y, w, h);
  if (lw <= 0) return;
  ctx.lineWidth = lw;
  ctx.strokeStyle = INK;
  ctx.strokeRect(x, y, w, h);
}

/** 带墨线的多边形。pts＝[x0, y0, x1, y1, …] */
export function polygon(ctx: Ctx, pts: number[], fill: string, lw: number): void {
  ctx.beginPath();
  for (let i = 0; i < pts.length; i += 2) {
    if (i === 0) ctx.moveTo(pts[0], pts[1]);
    else ctx.lineTo(pts[i], pts[i + 1]);
  }
  ctx.closePath();
  ctx.fillStyle = fill;
  ctx.fill();
  ctx.lineWidth = lw;
  ctx.strokeStyle = INK;
  ctx.stroke();
}
