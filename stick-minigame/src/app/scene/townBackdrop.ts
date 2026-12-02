/* 城镇布景的天与地——天空、日月、云、三层远山、草地与街。
   坐标一律经画手参数（Painter）从世界（H）换到屏幕；只认视图里的昼夜相位，不碰游戏状态。
   夜里整幅压一层蓝（见 townScene），这里只管把天色走到该有的样子。 */

import { hash2, mix } from '@/render/sketch';
import type { Rect } from '@/ui/core/types';
import { TAU, type Ctx } from './sceneDraw';

/** 画手参数：把世界坐标换到屏幕所需的全部量，外加时间与夜色。布景各件只认它 */
export interface Painter {
  ctx: Ctx;
  w: number;
  h: number;
  /** 街景从屏幕哪个 y 开始露出来（常驻界面到此为止）：云只画在这以下 */
  top: number;
  /** 世界 x → 屏幕 x */
  x: (wx: number) => number;
  /** 镜头对准的世界 x（远山与云的视差用） */
  camX: number;
  /** 每 H 的像素 */
  px: number;
  /** 屏幕比例：默认缩放、屏宽 390 时为 1。线宽、字号跟着它走 */
  k: number;
  /** 街面（墙脚线前一步）的屏幕 y */
  gy: number;
  /** 实时间（秒） */
  time: number;
  /** 0~1，夜有多深 */
  night: number;
  /** 有人上工的窗：天黑后单独点亮 */
  lights: Rect[];
}

/** 天色关键帧：[昼夜相位, 天顶, 地平线]。0＝清晨七点 */
const SKY: [number, string, string][] = [
  [0, '#7db4dc', '#f6dcae'],
  [0.2, '#6fa9da', '#d6ebef'],
  [0.42, '#6f9fd0', '#f0d9a8'],
  [0.5, '#d9885c', '#f8c784'],
  [0.58, '#4a4470', '#c9795f'],
  [0.66, '#1c2440', '#34405f'],
  [0.9, '#242c4a', '#4a4a6a'],
  [1, '#7db4dc', '#f6dcae'],
];
/** 夜有多深：[相位, 深度]。傍晚起压、半夜最重、天亮前褪掉 */
const NIGHT: [number, number][] = [[0, 0], [0.45, 0], [0.56, 0.3], [0.63, 0.6], [0.72, 0.68], [0.92, 0.62], [0.985, 0.15], [1, 0]];

/** 一层远山的参数：离街面多高（k）、峰有多高（k）、视差系数、起伏的空间频率与相位 */
interface HillLayer {
  base: number;
  amp: number;
  par: number;
  freq: number;
  phase: number;
  top: string;
  bottom: string;
}

/** 三层远山：越远越淡越高、走得越慢 */
const HILLS: HillLayer[] = [
  { base: 26, amp: 150, par: 0.05, freq: 0.8, phase: 0, top: '#a3c6d6', bottom: '#82abc0' },
  { base: 22, amp: 86, par: 0.13, freq: 1.1, phase: 2.4, top: '#90bba2', bottom: '#6f9f80' },
  { base: 18, amp: 38, par: 0.28, freq: 1.6, phase: 5, top: '#86b07a', bottom: '#6c9c63' },
];

function sample(table: [number, number][], p: number): number {
  for (let i = 0; i < table.length - 1; i++) {
    const [a, va] = table[i];
    const [b, vb] = table[i + 1];
    if (p >= a && p <= b) return va + ((vb - va) * (p - a)) / Math.max(1e-6, b - a);
  }
  return table[table.length - 1][1];
}

export const nightOf = (dayPhase: number): number => sample(NIGHT, dayPhase);

/** 天空、太阳或月亮、云、远山 */
export function drawSky(p: Painter, dayPhase: number): void {
  const { ctx, w, gy, k } = p;
  let i = 0;
  while (i < SKY.length - 2 && dayPhase > SKY[i + 1][0]) i++;
  const [a, ta, ba] = SKY[i];
  const [b, tb, bb] = SKY[i + 1];
  const t = (dayPhase - a) / Math.max(1e-6, b - a);
  const horizon = gy - 16 * k;
  const g = ctx.createLinearGradient(0, 0, 0, horizon);
  g.addColorStop(0, mix(ta, tb, t));
  g.addColorStop(1, mix(ba, bb, t));
  ctx.fillStyle = g;
  ctx.fillRect(0, 0, w, Math.ceil(horizon) + 2);
  // 太阳（前半天）与月亮（后半天）沿一道弧走
  const sunUp = dayPhase < 0.56;
  const u = sunUp ? dayPhase / 0.56 : (dayPhase - 0.56) / 0.44;
  const bx = w * (0.08 + 0.84 * u);
  // 弧顶停在街景区上沿之下：升到顶栏后面的话，会从半透明的顶栏里透出来，成了顶栏上一团黑斑
  const apex = p.top + 26 * k;
  const by = horizon - 20 * k - Math.sin(u * Math.PI) * (horizon - 20 * k - apex);
  ctx.beginPath();
  ctx.arc(bx, by, 13 * k, 0, TAU);
  ctx.fillStyle = sunUp ? '#ffe9a0' : '#f1ecd8';
  ctx.fill();
  if (!sunUp) {
    // 月牙：再压一个偏移的天空色圆
    ctx.beginPath();
    ctx.arc(bx + 6 * k, by - 3 * k, 11 * k, 0, TAU);
    ctx.fillStyle = mix(ta, tb, t);
    ctx.fill();
  }
  clouds(p);
  for (const layer of HILLS) hills(p, layer);
}

/** 云：五朵，各有各的高度与快慢，缓缓往左飘，随镜头带一点视差 */
function clouds(p: Painter): void {
  const ctx: Ctx = p.ctx;
  const { w, k, time } = p;
  const low = p.top + 26 * k;
  const high = Math.max(low, p.gy - 210 * k);
  const travel = w + 260 * k;
  const scroll = p.camX * p.px * 0.05;
  ctx.fillStyle = 'rgba(255, 253, 246, 0.84)';
  for (let i = 0; i < 5; i++) {
    const travel0 = (i * 0.97 + hash2(i, 17)) * travel;
    const raw = (travel0 - time * (5 + hash2(i, 31) * 4) * k - scroll) % travel;
    const sx = (raw < 0 ? raw + travel : raw) - 130 * k;
    const sy = low + hash2(i, 23) * (high - low);
    const s = (0.75 + hash2(i, 41) * 0.6) * k;
    ctx.beginPath();
    ctx.ellipse(sx, sy, 34 * s, 12 * s, 0, 0, TAU);
    ctx.ellipse(sx - 22 * s, sy + 3 * s, 20 * s, 9 * s, 0, 0, TAU);
    ctx.ellipse(sx + 24 * s, sy + 2 * s, 22 * s, 10 * s, 0, 0, TAU);
    ctx.ellipse(sx + 4 * s, sy - 9 * s, 21 * s, 12 * s, 0, 0, TAU);
    ctx.fill();
  }
}

/** 一层远山：两个不同频率的正弦叠出来的起伏 */
function hills(p: Painter, layer: HillLayer): void {
  const { ctx, w, gy, k } = p;
  const base = gy - layer.base * k;
  const off = p.camX * p.px * layer.par;
  const g = ctx.createLinearGradient(0, base - layer.amp * k, 0, base + 6 * k);
  g.addColorStop(0, layer.top);
  g.addColorStop(1, layer.bottom);
  ctx.beginPath();
  ctx.moveTo(0, base + 6 * k);
  for (let sx = 0; sx <= w + 8; sx += 8) {
    const u = ((sx + off) / (90 * k)) * layer.freq + layer.phase;
    const n = 0.6 * Math.sin(u) + 0.4 * Math.sin(u * 2.6 + 1.1);
    ctx.lineTo(sx, base - layer.amp * k * (0.5 + 0.5 * n));
  }
  ctx.lineTo(w, base + 6 * k);
  ctx.closePath();
  ctx.fillStyle = g;
  ctx.fill();
}

/** 从 from 到 to 之间、步长 step 的那一串整数序号：给"位置由世界序号定"的点缀用 */
function series(from: number, to: number, step: number): number[] {
  const out: number[] = [];
  for (let n = Math.floor(from / step); n * step < to; n++) out.push(n);
  return out;
}

/** 地面与街：草地从地平线铺到底，街面横贯一条土路；远处一撮撮草，街这边的草地上有色斑与小花 */
export function drawGround(p: Painter): void {
  const { ctx, w, h, gy, k } = p;
  const top = gy - 16 * k;
  const g = ctx.createLinearGradient(0, top, 0, h);
  g.addColorStop(0, '#b3cc66');
  g.addColorStop(0.25, '#9cc258');
  g.addColorStop(1, '#78a94c');
  ctx.fillStyle = g;
  ctx.fillRect(0, top, w, h - top);
  // 土路：中间浅、两边深，边线随手绘的起伏
  const r0 = gy + 2 * k;
  const r1 = gy + 30 * k;
  const road = ctx.createLinearGradient(0, r0, 0, r1);
  road.addColorStop(0, '#c9a974');
  road.addColorStop(0.5, '#dcc08c');
  road.addColorStop(1, '#c9a974');
  ctx.fillStyle = road;
  ctx.fillRect(0, r0, w, r1 - r0);
  ctx.strokeStyle = 'rgba(90, 66, 38, 0.35)';
  ctx.lineWidth = 1.5 * k;
  const scroll = p.camX * p.px;
  for (const y of [r0, r1]) {
    ctx.beginPath();
    for (let sx = 0; sx <= w + 6; sx += 6) ctx.lineTo(sx, y + Math.sin((sx + scroll) / 23) * 1.2 * k);
    ctx.stroke();
  }
  // 远处草地上的草丛
  ctx.fillStyle = 'rgba(70, 120, 48, 0.55)';
  const tstep = 38 * k;
  for (const n of series(scroll - tstep, scroll + w + tstep, tstep)) {
    const x = n * tstep - scroll + (hash2(n, 3) - 0.5) * 20 * k;
    const y = top + 6 * k + hash2(n, 5) * 10 * k;
    ctx.beginPath();
    ctx.moveTo(x, y);
    ctx.lineTo(x + 3 * k, y - 6 * k);
    ctx.lineTo(x + 6 * k, y);
    ctx.closePath();
    ctx.fill();
  }
  // 街这边的大草地：每第五个位置压一块深色斑，每个位置撒一朵小花（白、黄、粉轮着来）
  const flowers = ['rgba(255, 247, 214, 0.95)', 'rgba(255, 214, 84, 0.95)', 'rgba(255, 158, 176, 0.95)', 'rgba(255, 247, 214, 0.95)'];
  const fstep = 26 * k;
  const low = r1 + 14 * k;
  const high = Math.max(low + 8 * k, h - 84 * k);
  for (const n of series(scroll - fstep, scroll + w + fstep, fstep)) {
    const x = n * fstep - scroll;
    if (n % 5 === 0) {
      ctx.fillStyle = 'rgba(66, 116, 46, 0.10)';
      ctx.beginPath();
      ctx.ellipse(x + (hash2(n, 43) - 0.5) * 30 * k, low + 20 * k + hash2(n, 47) * Math.max(4 * k, high - low - 30 * k), 46 * k, 13 * k, 0, 0, TAU);
      ctx.fill();
    }
    ctx.fillStyle = flowers[((n % 4) + 4) % 4];
    ctx.beginPath();
    ctx.arc(x + (hash2(n, 51) - 0.5) * 18 * k, low + hash2(n, 53) * (high - low), 2.1 * k, 0, TAU);
    ctx.fill();
  }
}
