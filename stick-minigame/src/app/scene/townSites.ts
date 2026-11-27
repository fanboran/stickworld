/* 三类产地——树林、耕地、矿洞，连同场地门口的料堆。
   都在街的两头：树林占最左一大片，耕地与矿洞在右边扩建位之外。平涂色块＋墨线，位置只由视图给。 */

import { hash2 } from '@/render/sketch';
import type { TownSite } from '@/view/contracts';
import { block, polygon, TAU, type Ctx } from './sceneDraw';
import type { Painter } from './townBackdrop';

/** 一棵树：树干＋三个叠起来的圆冠 */
function tree(p: Painter, sx: number, sy: number, size: number, seed: number): void {
  const ctx: Ctx = p.ctx;
  const { k } = p;
  ctx.fillStyle = '#7a5636';
  ctx.fillRect(sx - size * 0.07, sy - size * 0.5, size * 0.14, size * 0.5);
  const greens = ['#4f8a40', '#63a24c', '#79b658'];
  for (let i = 0; i < 3; i++) {
    ctx.beginPath();
    ctx.arc(sx + (hash2(seed, i) - 0.5) * size * 0.34, sy - size * (0.62 + i * 0.15), size * (0.36 - i * 0.05), 0, TAU);
    ctx.fillStyle = greens[i];
    ctx.fill();
    ctx.lineWidth = 1.6 * k;
    ctx.strokeStyle = '#2a221c';
    ctx.stroke();
  }
}

/** 场地门口的料堆：堆着几摞货，数量越多摞越高（封顶四摞） */
function pile(p: Painter, sx: number, amount: number, color: string): void {
  const { ctx, gy, k } = p;
  const n = Math.min(4, 1 + Math.floor(amount / 8));
  for (let i = 0; i < n; i++) {
    block(ctx, sx + (i % 2) * 7 * k, gy - (6 + Math.floor(i / 2) * 5) * k, 11 * k, 5 * k, color, 1.4 * k);
  }
}

export function drawSite(p: Painter, s: TownSite): void {
  const ctx: Ctx = p.ctx;
  const { x, px, gy, k } = p;
  const x0 = x(s.x);
  const w = s.w * px;
  const lw = 2 * Math.min(1.4, Math.max(0.8, k));
  if (s.kind === 'forest') {
    // 十六棵树排三行：远行高、近行矮，错着长
    const n = 16;
    for (let i = 0; i < n; i++) {
      const row = i % 3;
      const tx = x0 + ((i + 0.5) / n) * w + (hash2(i, 11) - 0.5) * (w / n) * 0.6;
      if (tx < -40 * k || tx > p.w + 40 * k) continue;
      tree(p, tx, gy - (22 + row * 11) * k, px * (3.1 + hash2(i, 7) * 1.7) * (1 - row * 0.07), i * 13 + 1);
    }
    // 林缘的树桩
    for (let i = 0; i < 3; i++) {
      block(ctx, x0 + w - (9 + i * 5) * px + hash2(i, 21) * 2 * px, gy - 5 * k, 9 * k, 5 * k, '#b08a58', 1.5 * k);
    }
  } else if (s.kind === 'field') {
    // 四垄耕地，垄上是一排排幼苗
    for (let r = 0; r < 4; r++) {
      const ry = gy - (40 - r * 9) * k;
      ctx.fillStyle = r % 2 ? '#9a7448' : '#a8804f';
      ctx.fillRect(x0 + 2 * k, ry, w - 4 * k, 7 * k);
      ctx.fillStyle = '#7fb54c';
      for (let cx = x0 + 5 * k; cx < x0 + w - 4 * k; cx += 11 * k) {
        ctx.beginPath();
        ctx.moveTo(cx, ry + 1.5 * k);
        ctx.lineTo(cx + 2.2 * k, ry - 4.5 * k);
        ctx.lineTo(cx + 4.4 * k, ry + 1.5 * k);
        ctx.closePath();
        ctx.fill();
      }
    }
    // 田头一垛收下来的草
    polygon(ctx, [x0 + w - 9 * k, gy - 3 * k, x0 + w - 8 * k, gy - 11 * k, x0 + w - 2 * k, gy - 11 * k, x0 + w - 1 * k, gy - 3 * k], '#d6ba68', 1.5 * k);
  } else {
    // 矿洞：灰石山、黑洞口、洞口的木支架，坡下散着几块矿石
    const mx = x0 + w * 0.5;
    polygon(ctx, [x0 + k, gy - 4 * k, mx - 14 * k, gy - 62 * k, mx + 2 * k, gy - 74 * k, mx + 26 * k, gy - 44 * k, x0 + w - k, gy - 4 * k], '#8d8a86', lw);
    polygon(ctx, [mx + 2 * k, gy - 74 * k, mx + 26 * k, gy - 44 * k, mx + 12 * k, gy - 30 * k], '#77746f', 1.2 * k);
    ctx.beginPath();
    ctx.moveTo(mx - 11 * k, gy - 4 * k);
    ctx.lineTo(mx - 11 * k, gy - 20 * k);
    ctx.quadraticCurveTo(mx, gy - 32 * k, mx + 11 * k, gy - 20 * k);
    ctx.lineTo(mx + 11 * k, gy - 4 * k);
    ctx.closePath();
    ctx.fillStyle = '#2b2622';
    ctx.fill();
    ctx.lineWidth = 3 * k;
    ctx.strokeStyle = '#7a5636';
    ctx.stroke();
    for (let i = 0; i < 3; i++) {
      const rx = x0 + (12 + i * 9) * k + hash2(i, 9) * 4 * k;
      polygon(ctx, [rx, gy - 3 * k, rx + 4 * k, gy - 10 * k, rx + 9 * k, gy - 3 * k], '#7c86a0', 1.4 * k);
    }
  }
  if (s.pile >= 1) {
    const color = s.kind === 'mine' ? '#7c86a0' : s.kind === 'field' ? '#7fb54c' : '#b08a58';
    pile(p, x0 + w + 3 * k, s.pile, color);
  }
}
