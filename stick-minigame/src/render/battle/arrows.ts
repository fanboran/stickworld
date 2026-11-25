/* 箭矢——带尾迹的飞行轨迹。所有箭的同一种笔画并成一条路径：尾迹两笔、杆一笔、羽一笔、镞一笔，
   屏上有几支箭都只发五次绘制。方向取速度在屏幕上的投影：横向不随排缩放，高度随排缩放。
   端点写进模块级的定长暂存区（随模块常驻、每帧复用），不在主循环里造数组。 */

import type { BattleView } from "../battleView";
import type { Projection } from "../camera";

type Ctx = CanvasRenderingContext2D;

const SHAFT = "#3a2c20";
const FLETCH = "#efe6d2";
const HEAD = "#e6edf1";
const MAX_ARROWS = 48;
/** 每支箭 12 个数：杆尾→杆头、羽、镞，各两点 */
const PTS = new Float32Array(MAX_ARROWS * 12);
/** 每支箭 4 个数：尾迹起→止 */
const TRAIL = new Float32Array(MAX_ARROWS * 4);

export function drawArrows(ctx: Ctx, proj: Projection, arrows: BattleView["arrows"]): void {
  if (!arrows.length) return;
  const u = proj.unitPx * proj.zoom;
  let n = 0;
  ctx.lineCap = "round";
  for (let i = 0; i < arrows.length && n < MAX_ARROWS; i++) {
    const a = arrows[i];
    const sx = proj.x(a.x, a.y);
    if (sx < -60 || sx > proj.w + 60) continue;
    const sy = proj.y(a.y, a.z);
    // 屏幕速度
    const vx = a.vx * u;
    const vy = -a.vz * proj.scale(a.y);
    const len = Math.hypot(vx, vy) || 1;
    const dx = vx / len;
    const dy = vy / len;
    const sc = proj.scale(a.y);
    const half = 0.18 * sc;
    const tx = sx - dx * half;
    const ty = sy - dy * half;
    const hx = sx + dx * half;
    const hy = sy + dy * half;
    // 尾迹：沿速度反方向拖出，长短与速度成正比（封顶）
    const tl = Math.min(len * 0.055, 2.4 * sc);
    const p = n * 12;
    PTS[p] = tx;
    PTS[p + 1] = ty;
    PTS[p + 2] = hx;
    PTS[p + 3] = hy;
    PTS[p + 4] = tx + dx * 1.5;
    PTS[p + 5] = ty + dy * 1.5;
    PTS[p + 6] = tx + dx * 7;
    PTS[p + 7] = ty + dy * 7;
    PTS[p + 8] = hx - dx * 5.5;
    PTS[p + 9] = hy - dy * 5.5;
    PTS[p + 10] = hx;
    PTS[p + 11] = hy;
    TRAIL[n * 4] = tx - dx * tl * 0.5;
    TRAIL[n * 4 + 1] = ty - dy * tl * 0.5;
    TRAIL[n * 4 + 2] = tx;
    TRAIL[n * 4 + 3] = ty;
    n++;
  }
  if (!n) return;
  ctx.beginPath();
  for (let k = 0; k < n; k++) {
    const q = k * 4;
    ctx.moveTo(TRAIL[q] * 2 - TRAIL[q + 2], TRAIL[q + 1] * 2 - TRAIL[q + 3]);
    ctx.lineTo(TRAIL[q], TRAIL[q + 1]);
  }
  ctx.strokeStyle = "rgba(250,244,226,0.14)";
  ctx.lineWidth = 2;
  ctx.stroke();
  ctx.beginPath();
  for (let k = 0; k < n; k++) {
    const q = k * 4;
    ctx.moveTo(TRAIL[q], TRAIL[q + 1]);
    ctx.lineTo(TRAIL[q + 2], TRAIL[q + 3]);
  }
  ctx.strokeStyle = "rgba(250,244,226,0.3)";
  ctx.stroke();
  const seg = (off: number): void => {
    ctx.beginPath();
    for (let k = 0; k < n; k++) {
      const p = k * 12 + off;
      ctx.moveTo(PTS[p], PTS[p + 1]);
      ctx.lineTo(PTS[p + 2], PTS[p + 3]);
    }
  };
  seg(0);
  ctx.strokeStyle = SHAFT;
  ctx.lineWidth = 1.6;
  ctx.stroke();
  seg(4);
  ctx.strokeStyle = FLETCH;
  ctx.lineWidth = 2.2;
  ctx.stroke();
  seg(8);
  ctx.strokeStyle = HEAD;
  ctx.lineWidth = 1.8;
  ctx.stroke();
}
