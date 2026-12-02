/* 街具——沿街撒一些与其说是装饰、不如说是"这儿住着人"的小件：木桶、货箱、柴堆、水洼、路灯。
   位置由世界 x 的整数格确定性派生，镜头来回扫也长在原地；只画在街面前沿，小人从它们前面走过。
   路灯天黑才亮，给夜色一个落点。 */

import { TAU, type Ctx } from './sceneDraw';
import type { Painter } from './townBackdrop';

/** 整数格的伪随机：同一格永远长同一样东西 */
const at = (n: number, salt: number): number => {
  const x = Math.sin(n * 127.1 + salt * 311.7) * 43758.5453;
  return x - Math.floor(x);
};

function barrel(ctx: Ctx, x: number, y: number, s: number, ink: string): void {
  ctx.fillStyle = 'rgba(92, 66, 40, 0.9)';
  ctx.strokeStyle = ink;
  ctx.lineWidth = Math.max(0.8, s * 0.12);
  ctx.beginPath();
  ctx.moveTo(x - s * 0.45, y);
  ctx.quadraticCurveTo(x - s * 0.62, y - s, x - s * 0.4, y - s * 1.8);
  ctx.lineTo(x + s * 0.4, y - s * 1.8);
  ctx.quadraticCurveTo(x + s * 0.62, y - s, x + s * 0.45, y);
  ctx.closePath();
  ctx.fill();
  ctx.stroke();
  ctx.beginPath();
  ctx.moveTo(x - s * 0.52, y - s * 0.62);
  ctx.lineTo(x + s * 0.52, y - s * 0.62);
  ctx.moveTo(x - s * 0.48, y - s * 1.24);
  ctx.lineTo(x + s * 0.48, y - s * 1.24);
  ctx.stroke();
}

function crate(ctx: Ctx, x: number, y: number, s: number, ink: string): void {
  ctx.fillStyle = 'rgba(96, 72, 44, 0.9)';
  ctx.strokeStyle = ink;
  ctx.lineWidth = Math.max(0.8, s * 0.12);
  const w = s * 1.5;
  ctx.beginPath();
  ctx.rect(x - w / 2, y - s * 1.4, w, s * 1.4);
  ctx.fill();
  ctx.stroke();
  ctx.beginPath();
  ctx.moveTo(x - w / 2, y - s * 1.4);
  ctx.lineTo(x + w / 2, y);
  ctx.moveTo(x + w / 2, y - s * 1.4);
  ctx.lineTo(x - w / 2, y);
  ctx.stroke();
}

function bush(ctx: Ctx, x: number, y: number, s: number, ink: string): void {
  ctx.fillStyle = 'rgba(72, 118, 62, 0.9)';
  ctx.strokeStyle = ink;
  ctx.lineWidth = Math.max(0.7, s * 0.1);
  ctx.beginPath();
  ctx.arc(x - s * 0.7, y - s * 0.4, s * 0.7, 0, TAU);
  ctx.arc(x, y - s * 0.8, s * 0.9, 0, TAU);
  ctx.arc(x + s * 0.75, y - s * 0.35, s * 0.65, 0, TAU);
  ctx.fill();
  ctx.stroke();
}

function puddle(ctx: Ctx, x: number, y: number, s: number, ink: string): void {
  ctx.fillStyle = 'rgba(120, 160, 170, 0.30)';
  ctx.strokeStyle = ink;
  ctx.lineWidth = 0.8;
  ctx.beginPath();
  ctx.ellipse(x, y - s * 0.2, s * 1.2, s * 0.32, 0, 0, TAU);
  ctx.fill();
  ctx.stroke();
}

function lamp(ctx: Ctx, x: number, y: number, s: number, ink: string, night: number): void {
  ctx.strokeStyle = ink;
  ctx.lineWidth = Math.max(1, s * 0.18);
  ctx.beginPath();
  ctx.moveTo(x, y);
  ctx.lineTo(x, y - s * 4.2);
  ctx.lineTo(x + s * 0.7, y - s * 4.2);
  ctx.stroke();
  ctx.fillStyle = night > 0.35 ? 'rgba(250, 209, 77, 0.95)' : 'rgba(70, 62, 48, 0.9)';
  ctx.beginPath();
  ctx.arc(x + s * 0.7, y - s * 3.9, s * 0.32, 0, TAU);
  ctx.fill();
  if (night > 0.35) {
    const g = ctx.createRadialGradient(x + s * 0.7, y - s * 3.9, 0, x + s * 0.7, y - s * 3.9, s * 2.6);
    g.addColorStop(0, 'rgba(250, 209, 77, 0.22)');
    g.addColorStop(1, 'rgba(250, 209, 77, 0)');
    ctx.fillStyle = g;
    ctx.beginPath();
    ctx.arc(x + s * 0.7, y - s * 3.9, s * 2.6, 0, TAU);
    ctx.fill();
  }
}

/** 沿街撒街具：世界 x 每 3.5 格看一次，伪随机决定有没有、是什么、偏多少 */
export function drawProps(p: Painter): void {
  const ctx = p.ctx;
  const k = p.k;
  const span = Math.ceil(p.w / (p.px * 3.5)) + 3;
  const start = Math.floor(p.camX) - span;
  const ink = p.night > 0.5 ? 'rgba(16, 15, 14, 0.6)' : 'rgba(52, 40, 24, 0.55)';
  for (let i = start; i < start + span * 2; i++) {
    const r = at(i, 1);
    if (r < 0.48) continue;
    const wx = i * 3.5 + at(i, 2) * 2.4;
    const sx = p.x(wx);
    if (sx < -24 || sx > p.w + 24) continue;
    const kind = Math.floor(at(i, 5) * 5);
    // 路灯站在路远沿（小人后面），桶/箱/丛/水洼在近沿（小人前面）
    const y = kind === 0 ? p.gy + 7 * k : p.gy + (50 + at(i, 3) * 14) * k;
    const s = (4.2 + at(i, 4) * 2.6) * k;
    if (kind === 0) lamp(ctx, sx, y, s, ink, p.night);
    else if (kind === 1) barrel(ctx, sx, y, s, ink);
    else if (kind === 2) crate(ctx, sx, y, s, ink);
    else if (kind === 3) bush(ctx, sx, y, s, ink);
    else puddle(ctx, sx, y, s, ink);
  }
}
