/* 街上的建筑与工地——按形制分三种画法：圆木围合的屋、梁柱构的房、只有立柱撑顶的棚；
   再按种类加点记号（市政厅的旗、冶炼坊/锻造坊/炭窑的烟囱、炭窑的窑膛）。
   剪影层让工坊一眼可辨：檐下压一道深影、木构转角立深色立柱与斜撑、有炉火的立烟囱冒淡烟、空铺的窗更暗。
   工地是"随进度长高的脚手架＋按进度淡入的墙与顶"。夜里要点亮的窗只登记进画手参数，由场景统一画。 */

import type { Rect } from '@/ui/core/types';
import type { TownBuilding } from '@/view/contracts';
import { block, polygon, TAU, type Ctx } from './sceneDraw';
import type { Painter } from './townBackdrop';

/** 建筑的体量（H）：墙高与顶高。楼层越多墙越高 */
function mass(b: TownBuilding): { body: number; roof: number } {
  const extra = Math.max(0, b.storeys - 1);
  if (b.kind === 'hall') return { body: 2.7, roof: 2.2 };
  if (b.kind === 'warehouse') return { body: 2.3, roof: 1.5 };
  if (b.form === 'shed') return { body: 1.5, roof: 0.8 };
  if (b.form === 'framed') return { body: 2.3 + extra * 0.9, roof: 1.4 };
  return { body: 1.7 + extra * 0.8, roof: 1.05 };
}

/** 墙色：正面、背光的一侧、木构件 */
const WALL = {
  hut: { wall: '#c48d55', shade: '#a06f3e', timber: '#7a5232' },
  framed: { wall: '#eadcb8', shade: '#cdbc96', timber: '#7a5232' },
  shed: { wall: '#8a6a45', shade: '#6e5236', timber: '#6a4828' },
} as const;
/** 几种要一眼认出来的建筑用自己的顶色；其余按形制取 */
const ROOF: Partial<Record<string, string>> = { hall: '#b9503e', office: '#6f7f8f', academy: '#5b7fa3', barracks: '#7c5a4a', smelter: '#6b6b72', forge: '#6b6b72' };

/** 世界 x → 0~1 的稳定相位：并排的烟囱各冒各的拍，不齐刷刷一起冒 */
const phaseOf = (x: number): number => (((x * 0.137) % 1) + 1) % 1;

/** 一缕烟：几个越升越淡、越飘越歪的圆。相位由 seed 定，只用 p.time 取值，确定性、不闪 */
function smoke(p: Painter, sx: number, sy: number, rate: number, seed: number): void {
  const ctx: Ctx = p.ctx;
  const { k, time } = p;
  for (let i = 0; i < 4; i++) {
    const u = (time * rate + i * 0.25 + seed) % 1;
    ctx.beginPath();
    ctx.arc(sx + Math.sin(u * 6 + i) * 4 * k + u * 6 * k, sy - u * 26 * k, (3 + u * 6) * k, 0, TAU);
    ctx.fillStyle = `rgba(240, 236, 228, ${0.45 * (1 - u)})`;
    ctx.fill();
  }
}

/** 檐影：贴着檐口最深、往下两档转淡；只填几块矩形，不建渐变 */
function eaveShade(ctx: Ctx, x0: number, w: number, top: number, px: number): void {
  ctx.fillStyle = 'rgba(40, 26, 14, 0.26)';
  ctx.fillRect(x0, top + 0.06 * px, w, 0.06 * px);
  ctx.fillStyle = 'rgba(40, 26, 14, 0.16)';
  ctx.fillRect(x0, top + 0.12 * px, w, 0.09 * px);
  ctx.fillStyle = 'rgba(40, 26, 14, 0.08)';
  ctx.fillRect(x0, top + 0.21 * px, w, 0.12 * px);
}

/** 木构转角：两根深色立柱＋一对贴墙斜撑，让屋角从墙面上立出来（柱内侧留一道窄高光） */
function cornerTimbers(ctx: Ctx, x0: number, w: number, top: number, bodyH: number, px: number, timber: string, lw: number): void {
  const postW = Math.min(0.22 * px, w * 0.12);
  const inset = Math.max(1, 0.03 * px);
  const hiW = Math.max(1, 0.035 * px);
  const postX = [x0 + inset, x0 + w - inset - postW];
  for (let i = 0; i < 2; i++) {
    block(ctx, postX[i], top, postW, bodyH, '#4a3020', lw * 0.7);
    ctx.fillStyle = timber;
    ctx.fillRect(postX[i] + (i === 0 ? postW - hiW : 0), top + 0.04 * px, hiW, bodyH - 0.08 * px);
  }
  // 斜撑：贴着柱头往墙里落，左右对称
  const reach = Math.min(0.5 * px, w * 0.22);
  ctx.strokeStyle = '#4a3020';
  ctx.lineWidth = Math.max(1.2, 0.075 * px);
  ctx.beginPath();
  ctx.moveTo(postX[0] + postW, top + 0.14 * px);
  ctx.lineTo(postX[0] + postW + reach, top + 0.6 * px);
  ctx.moveTo(postX[1], top + 0.14 * px);
  ctx.lineTo(postX[1] - reach, top + 0.6 * px);
  ctx.stroke();
}

/** 烟囱：筒身＋压顶＋两道砌缝，返回烟口（冒烟起点）的屏幕 y */
function chimneyStack(p: Painter, cx: number, top: number, h: number, w: number, color: string, lw: number): number {
  const ctx: Ctx = p.ctx;
  const { px } = p;
  block(ctx, cx - w / 2, top, w, h, color, lw);
  block(ctx, cx - w * 0.66, top - 0.18 * px, w * 1.32, 0.18 * px, '#474449', lw * 0.7);
  ctx.fillStyle = 'rgba(32, 30, 32, 0.32)';
  const band = Math.max(1, 0.035 * px);
  ctx.fillRect(cx - w / 2 + 1, top + h * 0.34, w - 2, band);
  ctx.fillRect(cx - w / 2 + 1, top + h * 0.7, w - 2, band);
  return top - 0.18 * px;
}

/** 扩建位：四根木桩拉一圈绳，中间一块写着"＋"的琥珀牌子 */
function drawPlot(p: Painter, x0: number, base: number, w: number): number {
  const ctx: Ctx = p.ctx;
  const { px, k } = p;
  const ph = 0.8 * px;
  ctx.fillStyle = 'rgba(120, 90, 50, 0.22)';
  ctx.fillRect(x0, base - ph * 0.35, w, ph * 0.35);
  ctx.lineWidth = 1.4 * k;
  ctx.strokeStyle = '#8a6a45';
  ctx.beginPath();
  for (let i = 0; i < 4; i++) {
    const sx = x0 + (w * i) / 3;
    ctx.moveTo(sx, base);
    ctx.lineTo(sx, base - ph);
  }
  ctx.moveTo(x0, base - ph * 0.8);
  ctx.lineTo(x0 + w, base - ph * 0.8);
  ctx.stroke();
  const sw = Math.min(w * 0.6, 52 * k);
  const sx = x0 + (w - sw) / 2;
  block(ctx, sx + sw / 2 - 1.2 * k, base - 1.9 * px, 2.4 * k, px, '#8a6a45', 0);
  block(ctx, sx, base - 2.7 * px, sw, 0.95 * px, '#f2ad40', 2 * k);
  ctx.fillStyle = '#2a221c';
  ctx.font = `${Math.round(17 * k)}px sans-serif`;
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  ctx.fillText('＋', sx + sw / 2, base - 2.23 * px);
  ctx.textAlign = 'left';
  return base - 2.7 * px;
}

/** 画一座建筑。x0/base/w 是它正面的屏幕位置（不含两侧留白）；返回屋脊的屏幕 y */
export function drawBuilding(p: Painter, b: TownBuilding, x0: number, base: number, w: number): number {
  const ctx: Ctx = p.ctx;
  const { px, k } = p;
  const lw = 2 * Math.min(1.4, Math.max(0.8, k));
  if (b.kind === 'plot') return drawPlot(p, x0, base, w);
  const m = mass(b);
  const bodyH = m.body * px;
  const top = base - bodyH;
  const c = WALL[b.form];
  const roof = ROOF[b.kind] ?? (b.form === 'framed' ? '#8c6a48' : b.form === 'shed' ? '#a5804f' : '#caa45a');

  if (b.form === 'shed') {
    // 棚：一面矮后墙，东西摆在里头，立柱撑顶
    block(ctx, x0, base - bodyH * 0.82, w, bodyH * 0.82, c.shade, lw);
    if (b.kind === 'charcoal_kiln') {
      ctx.beginPath();
      ctx.arc(x0 + w * 0.36, base - 2 * k, 0.95 * px, Math.PI, 0);
      ctx.closePath();
      ctx.fillStyle = '#4a4644';
      ctx.fill();
      ctx.lineWidth = lw;
      ctx.strokeStyle = '#2a221c';
      ctx.stroke();
      // 窑口：烧着的时候透出火光
      ctx.fillStyle = b.lit ? '#ff9a3c' : '#2b2622';
      ctx.fillRect(x0 + w * 0.36 - 5 * k, base - 9 * k, 10 * k, 7 * k);
      block(ctx, x0 + w * 0.66, base - px, w * 0.26, px, c.wall, lw * 0.8);
    } else {
      // 锯木坊：原木垛与锯台
      for (let i = 0; i < 3; i++) block(ctx, x0 + w * 0.1, base - (0.3 + i * 0.3) * px, Math.min(w * 0.34, 1.3 * px), 0.3 * px, '#b08a58', 1.4 * k);
      block(ctx, x0 + w * 0.56, base - 0.8 * px, w * 0.3, 0.8 * px, '#9a7448', lw * 0.8);
    }
    ctx.fillStyle = c.timber;
    for (let i = 0; i < 4; i++) ctx.fillRect(x0 + (w * i) / 3 - (i === 3 ? 0.14 * px : 0), top, 0.14 * px, bodyH);
    // 转角斜撑：外侧两根立柱各往檐下撑一根，棚架的受力看得见
    ctx.strokeStyle = '#5b3d24';
    ctx.lineWidth = Math.max(1.2, 0.07 * px);
    ctx.beginPath();
    ctx.moveTo(x0 + 0.14 * px, top + 0.62 * px);
    ctx.lineTo(x0 + 0.55 * px, top + 0.1 * px);
    ctx.moveTo(x0 + w - 0.14 * px, top + 0.62 * px);
    ctx.lineTo(x0 + w - 0.55 * px, top + 0.1 * px);
    ctx.stroke();
  } else {
    block(ctx, x0, top, w, bodyH, c.wall, lw);
    ctx.fillStyle = c.shade;
    ctx.fillRect(x0 + w - 0.4 * px, top + lw, 0.4 * px - lw, bodyH - lw * 2);
    if (b.form === 'framed') {
      // 梁柱构：立柱、圈梁、斜撑
      ctx.strokeStyle = c.timber;
      ctx.lineWidth = 0.1 * px;
      ctx.beginPath();
      const bays = Math.max(2, Math.round(w / (1.4 * px)));
      for (let i = 0; i <= bays; i++) {
        const bx = x0 + (w * i) / bays;
        ctx.moveTo(bx, base);
        ctx.lineTo(bx, top);
      }
      ctx.moveTo(x0, top + 0.12 * px);
      ctx.lineTo(x0 + w, top + 0.12 * px);
      ctx.moveTo(x0, top + bodyH * 0.5);
      ctx.lineTo(x0 + w, top + bodyH * 0.5);
      for (let i = 0; i < bays; i++) {
        ctx.moveTo(x0 + (w * i) / bays, top + bodyH * 0.5);
        ctx.lineTo(x0 + (w * (i + 1)) / bays, top + 0.12 * px);
      }
      ctx.stroke();
    } else {
      // 圆木围合：一道道横木
      ctx.strokeStyle = 'rgba(60, 40, 22, 0.28)';
      ctx.lineWidth = 1.2 * k;
      ctx.beginPath();
      for (let y = top + 0.3 * px; y < base - 4 * k; y += 0.3 * px) {
        ctx.moveTo(x0 + 2 * k, y);
        ctx.lineTo(x0 + w - 2 * k, y);
      }
      ctx.stroke();
    }
    // 转角：两根深色立柱＋一对斜撑，木构的屋角从墙面上立出来
    cornerTimbers(ctx, x0, w, top, bodyH, px, c.timber, lw);
    // 门在正中；窗分在门两侧，楼上再来一排。只有底层的窗会上工时点亮
    const floors = Math.max(1, b.storeys);
    const doorW = 0.62 * px;
    block(ctx, x0 + w / 2 - doorW / 2, base - px, doorW, px, '#5a3d24', 1.5 * k);
    const n = Math.max(1, Math.min(5, Math.floor(w / (1.25 * px)) - 1));
    const lit = b.lit;
    for (let f = 0; f < floors; f++) {
      const wy = base - (f + 1) * (bodyH / floors) + (bodyH / floors) * 0.22;
      // 开工的铺面：底层的窗透暖光、楼上照天光；空铺的窗整片压暗，一眼看出没开工
      const pane = lit ? (f === 0 ? '#f6c453' : '#d7e8ee') : '#a3b8c2';
      for (let i = 0; i < n; i++) {
        const wr: Rect = { x: x0 + (w * (i + 0.5)) / n - 0.22 * px, y: wy, w: 0.44 * px, h: 0.46 * px };
        if (lit && f === 0) p.lights.push(wr);
        block(ctx, wr.x, wr.y, wr.w, wr.h, pane, 1.4 * k);
        ctx.strokeStyle = '#2a221c';
        ctx.lineWidth = 1;
        ctx.beginPath();
        ctx.moveTo(wr.x + wr.w / 2, wr.y);
        ctx.lineTo(wr.x + wr.w / 2, wr.y + wr.h);
        ctx.stroke();
      }
    }
    // 顶：窄的是尖顶，宽的是庑殿（屋脊收短）。檐下压一道阴影
    const ov = 0.28 * px;
    const ridge = w > 3.6 * px ? w * 0.3 : 0;
    polygon(ctx, [x0 - ov, top + 0.06 * px, x0 + (w - ridge) / 2, top - m.roof * px, x0 + (w + ridge) / 2, top - m.roof * px, x0 + w + ov, top + 0.06 * px], roof, lw);
    eaveShade(ctx, x0, w, top, px);
  }
  const ridgeY = top - m.roof * px;
  // 有炉火的建筑立烟囱：冶炼坊的最粗，锻造坊细一档，炭窑是一根矮胖的土烟囱；上工时冒淡烟
  if (b.kind === 'smelter' || b.kind === 'forge' || b.kind === 'charcoal_kiln') {
    const thick = b.kind === 'smelter';
    const cx = x0 + w * (b.kind === 'charcoal_kiln' ? 0.68 : thick ? 0.76 : 0.74);
    const stackW = (b.kind === 'charcoal_kiln' ? 0.3 : thick ? 0.46 : 0.36) * px;
    const mouth = chimneyStack(p, cx, ridgeY - 0.5 * px, m.roof * px + 0.6 * px, stackW, b.kind === 'charcoal_kiln' ? '#6b5747' : '#5d5a5e', lw * 0.8);
    if (b.lit) smoke(p, cx, mouth, 0.22, phaseOf(b.x));
  }
  // 市政厅顶上一面琥珀旗，随风抖
  if (b.kind === 'hall') {
    const fx = x0 + w / 2;
    ctx.strokeStyle = '#2a221c';
    ctx.lineWidth = 2 * k;
    ctx.beginPath();
    ctx.moveTo(fx, ridgeY);
    ctx.lineTo(fx, ridgeY - 1.2 * px);
    ctx.stroke();
    const wave = Math.sin(p.time * 4) * 3 * k;
    polygon(ctx, [fx, ridgeY - 1.2 * px, fx + 0.9 * px, ridgeY - 1.1 * px + wave, fx, ridgeY - 0.82 * px], '#f2ad40', 1.5 * k);
  }
  // 门口货堆：运输队还没收走的成品堆在墙脚，越堆越多——一眼看出哪座坊堵了
  const out = b.out ?? 0;
  if (out > 0.5) {
    const n = Math.min(4, Math.max(1, Math.ceil(out / 12)));
    const bw = 0.4 * px;
    const bh = 0.34 * px;
    const bx0 = x0 + w - 0.62 * px;
    for (let i = 0; i < n; i++) {
      const cx = bx0 - (i % 2) * 0.46 * px;
      // 往前压一点、用比墙更亮的木色：和棚架的原木垛分开，堆货是"成品在门口等车"
      const cy = base - Math.floor(i / 2) * 0.31 * px - bh + 0.05 * px;
      block(ctx, cx, cy, bw, bh, i % 2 ? '#dcb274' : '#cfa264', 1.3 * k);
      ctx.strokeStyle = 'rgba(70, 46, 24, 0.7)';
      ctx.lineWidth = 1.2;
      ctx.beginPath();
      ctx.moveTo(cx + 2, cy + 2);
      ctx.lineTo(cx + bw - 2, cy + bh - 2);
      ctx.moveTo(cx + bw - 2, cy + 2);
      ctx.lineTo(cx + 2, cy + bh - 2);
      ctx.stroke();
    }
  }
  return ridgeY;
}

/** 工地：随进度长高的脚手架、地上散着的料、按进度淡入的墙与顶。返回脚手架顶的屏幕 y */
export function drawConstruction(p: Painter, b: TownBuilding, x0: number, base: number, w: number): number {
  const ctx: Ctx = p.ctx;
  const { px, k } = p;
  const prog = b.build?.progress ?? 0;
  const m = mass({ ...b, storeys: 1 });
  const full = (m.body + m.roof) * px;
  const h = (0.9 + prog * 0.9) * full;
  // 墙先起（进度过半就到顶），顶在最后三成里合上
  const wallH = Math.min(1, prog * 1.5) * m.body * px;
  if (wallH > 2 * k) block(ctx, x0, base - wallH, w, wallH, '#c9a26c', 2 * k);
  if (prog > 0.7) {
    ctx.globalAlpha = (prog - 0.7) / 0.3;
    polygon(ctx, [x0 - 6 * k, base - wallH, x0 + w / 2, base - wallH - m.roof * px, x0 + w + 6 * k, base - wallH], '#caa45a', 2 * k);
    ctx.globalAlpha = 1;
  }
  // 脚手架：三根立杆、两道横杆、两道斜撑
  ctx.strokeStyle = '#7a5232';
  ctx.lineWidth = Math.max(2, 0.12 * px);
  ctx.beginPath();
  for (let i = 0; i < 3; i++) {
    const sx = x0 + (w * i) / 2 - (i === 2 ? 0.12 * px : 0);
    ctx.moveTo(sx, base + 2 * k);
    ctx.lineTo(sx, base - h);
  }
  for (const f of [0.45, 1]) {
    ctx.moveTo(x0 - 4 * k, base - h * f);
    ctx.lineTo(x0 + w + 4 * k, base - h * f);
  }
  ctx.stroke();
  ctx.beginPath();
  ctx.moveTo(x0, base - h * 0.45);
  ctx.lineTo(x0 + w / 2, base);
  ctx.moveTo(x0 + w / 2, base - h);
  ctx.lineTo(x0 + w, base - h * 0.45);
  ctx.lineWidth = Math.max(1.5, 0.07 * px);
  ctx.stroke();
  // 料堆：两摞短原木
  ctx.fillStyle = '#b08a58';
  ctx.fillRect(x0 - 1.2 * px, base - 0.22 * px, 0.9 * px, 0.22 * px);
  ctx.fillRect(x0 - 1.05 * px, base - 0.42 * px, 0.6 * px, 0.2 * px);
  return base - h;
}
