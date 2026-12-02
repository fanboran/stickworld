/* 建筑头顶的记号——工地上方的进度条与环节名、卡住时跳的"！"、刚落成时转的星、庆祝时炸开的光环。
   都是"远处一眼就看见哪里有事"的信号：黄＝要注意，琥珀＝可点／值得看。 */

import type { TownBuilding } from '@/view/contracts';
import { inkText } from './sceneText';
import { TAU, type Ctx } from './sceneDraw';
import type { Painter } from './townBackdrop';

/** 光环持续几秒 */
const BURST_LIFE = 0.9;
/** 落成的星转几秒 */
const FRESH_LIFE = 1.4;

export interface Burst {
  /** 世界 x */
  x: number;
  /** 离街面的高度（H） */
  y: number;
  /** 炸开的时刻（实时间） */
  at: number;
}

/** 搭把手扬起的一小把土 */
export interface Dust {
  /** 世界 x */
  x: number;
  /** 扬起的时刻（实时间） */
  at: number;
}

/** 这一刻还能不能被看见：离屏的不画也不算事 */
function onScreen(p: Painter, wx: number, pad: number): boolean {
  const sx = p.x(wx);
  return sx >= -pad * p.k && sx <= p.w + pad * p.k;
}

/** 工地上方的进度条与环节名；等料时整条变黄 */
export function constructionBar(p: Painter, b: TownBuilding): void {
  const ctx: Ctx = p.ctx;
  const k = p.k;
  if (!onScreen(p, b.x + b.w / 2, 60 + (b.w * p.px) / 2)) return;
  const x0 = p.x(b.x + 0.3);
  const w = (b.w - 0.6) * p.px;
  const y = p.gy - 14 * k - 3.6 * p.px;
  const waiting = !!b.build?.waiting;
  ctx.fillStyle = 'rgba(20, 16, 12, 0.72)';
  ctx.fillRect(x0, y, w, 7 * k);
  ctx.fillStyle = waiting ? '#fad14d' : '#f2ad40';
  ctx.fillRect(x0 + k, y + k, Math.max(0, (w - 2 * k) * (b.build?.progress ?? 0)), 5 * k);
  const phase = b.build?.phase ?? '';
  inkText(ctx, waiting ? `${phase} · 等料` : phase, x0 + w / 2, y - 10 * k, Math.max(11, 12 * k), '#fbf4e4', false, w + 60 * k);
}

/** 卡住的"！"与落成的星。base＝墙脚线的屏幕 y；freshAt＝每格最近一次"刚落成"的时刻 */
export function markers(p: Painter, b: TownBuilding, base: number, freshAt: Map<string, number>): void {
  const ctx: Ctx = p.ctx;
  const k = p.k;
  const cx = p.x(b.x + b.w / 2);
  if (!onScreen(p, b.x + b.w / 2, 60)) return;
  const y = base - 3.2 * p.px;
  if (b.status === 'stalled') {
    const by = y - 10 * k + Math.sin(p.time * 5 + b.x) * 2.5 * k;
    ctx.beginPath();
    ctx.arc(cx, by, 8.5 * k, 0, TAU);
    ctx.fillStyle = '#e6564d';
    ctx.fill();
    ctx.lineWidth = 1.6 * k;
    ctx.strokeStyle = '#2a221c';
    ctx.stroke();
    inkText(ctx, '!', cx, by + 0.5, 13 * k, '#fffaf0', true);
  }
  const since = p.time - (freshAt.get(b.key) ?? -9);
  if (since >= 0 && since < FRESH_LIFE) {
    ctx.save();
    ctx.translate(cx + 10 * k, y - 6 * k);
    ctx.rotate(since * 5);
    ctx.beginPath();
    for (let i = 0; i < 8; i++) {
      const rr = i % 2 ? 4 * k : 11 * k;
      ctx.lineTo(Math.cos((i / 8) * TAU) * rr, Math.sin((i / 8) * TAU) * rr);
    }
    ctx.closePath();
    ctx.fillStyle = '#ffe08a';
    ctx.fill();
    ctx.lineWidth = 1.2 * k;
    ctx.strokeStyle = '#2a221c';
    ctx.stroke();
    ctx.restore();
  }
}

/** 庆祝：某一格上方撑开一圈琥珀光环，外加八粒飞出去的火星。走完的从表里剔掉 */
export function burstFx(p: Painter, bursts: Burst[]): void {
  const ctx: Ctx = p.ctx;
  const k = p.k;
  for (let i = bursts.length - 1; i >= 0; i--) {
    const u = (p.time - bursts[i].at) / BURST_LIFE;
    if (u >= 1) {
      bursts.splice(i, 1);
      continue;
    }
    if (!onScreen(p, bursts[i].x, 80)) continue;
    const sx = p.x(bursts[i].x);
    const sy = p.gy - bursts[i].y * p.px;
    ctx.beginPath();
    ctx.arc(sx, sy, (8 + u * 46) * k, 0, TAU);
    ctx.lineWidth = 4 * k * (1 - u) + 0.5;
    ctx.strokeStyle = `rgba(242, 173, 64, ${1 - u})`;
    ctx.stroke();
    ctx.fillStyle = `rgba(255, 224, 138, ${1 - u})`;
    for (let n = 0; n < 8; n++) {
      const a = (n / 8) * TAU;
      ctx.fillRect(sx + Math.cos(a) * u * 54 * k - 2 * k, sy + Math.sin(a) * u * 40 * k + u * u * 16 * k, 4 * k, 4 * k);
    }
  }
}

/** 搭把手的尘土：一脚踩下去似的，五团土从墙脚扬起来、边升边散 */
export function dustFx(p: Painter, dusts: Dust[]): void {
  const ctx: Ctx = p.ctx;
  const k = p.k;
  for (let i = dusts.length - 1; i >= 0; i--) {
    const u = (p.time - dusts[i].at) / 0.55;
    if (u >= 1) {
      dusts.splice(i, 1);
      continue;
    }
    if (!onScreen(p, dusts[i].x, 80)) continue;
    const sx = p.x(dusts[i].x);
    const sy = p.gy - 1.6 * p.px;
    ctx.fillStyle = `rgba(198, 170, 124, ${0.5 * (1 - u)})`;
    for (let n = 0; n < 5; n++) {
      const a = -Math.PI / 2 + ((n - 2) / 2) * 0.55;
      const d = (3 + u * 18) * k * (1 + (n % 2) * 0.5);
      ctx.beginPath();
      ctx.arc(sx + Math.cos(a) * d, sy + Math.sin(a) * d * 0.7, (2.2 + u * 3.2) * k, 0, TAU);
      ctx.fill();
    }
  }
}
