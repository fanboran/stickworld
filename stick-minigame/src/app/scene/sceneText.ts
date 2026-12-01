/* 场景里的字——带墨晕的字（亮地暗地都读得出），以及街上每块地方的名字牌。
   字体走控件库的排版层（StickHand 打头、站酷快乐体兜底）；粗体用"同色细描边"伪粗，不让浏览器把字抹糊。 */

import { clamp } from '@/render/sketch';
import { clipText, measure, setFont } from '@/ui/draw/text';
import type { TownView } from '@/view/contracts';
import type { Ctx } from './sceneDraw';
import type { Painter } from './townBackdrop';

/** 一行带墨晕的字：先描一圈深色，再填；bold 时多描一道同色细边。超宽截成省略号 */
export function inkText(ctx: Ctx, str: string, cx: number, y: number, size: number, color: string, bold: boolean, maxW = Infinity): void {
  if (!str) return;
  const s = maxW < Infinity ? clipText(ctx, str, size, maxW) : str;
  setFont(ctx, size);
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  ctx.lineJoin = 'round';
  ctx.lineWidth = Math.max(2.5, size * 0.26);
  ctx.strokeStyle = 'rgba(28, 22, 14, 0.8)';
  ctx.strokeText(s, cx, y);
  if (bold) {
    ctx.lineWidth = 0.9;
    ctx.strokeStyle = color;
    ctx.strokeText(s, cx, y);
  }
  ctx.fillStyle = color;
  ctx.fillText(s, cx, y);
}

/** 街面上的状态只留一个记号：卡住＝琥珀三角，空着＝一个加号；不再写第二行字。
    在岗人数与卡点写在建筑面板与组织页里，街面只负责"这是哪儿、要不要点" */
function mark(ctx: Ctx, x: number, y: number, k: number, kind: 'warn' | 'empty'): void {
  const r = 7 * k;
  ctx.beginPath();
  ctx.arc(x, y - 4 * k, r, 0, Math.PI * 2);
  ctx.fillStyle = kind === 'warn' ? 'rgba(250, 209, 77, 0.92)' : 'rgba(251, 244, 228, 0.20)';
  ctx.fill();
  ctx.strokeStyle = 'rgba(28, 22, 14, 0.55)';
  ctx.lineWidth = 1;
  ctx.stroke();
  ctx.save();
  ctx.translate(x, y - 4 * k);
  if (kind === 'warn') {
    // 三角里的感叹号
    ctx.fillStyle = '#1a140a';
    ctx.fillRect(-0.9 * k, -3.4 * k, 1.8 * k, 4 * k);
    ctx.fillRect(-0.9 * k, 1.6 * k, 1.8 * k, 1.8 * k);
  } else {
    ctx.strokeStyle = 'rgba(237, 240, 245, 0.85)';
    ctx.lineWidth = 1.6 * k;
    ctx.beginPath();
    ctx.moveTo(-3 * k, 0);
    ctx.lineTo(3 * k, 0);
    ctx.moveTo(0, -3 * k);
    ctx.lineTo(0, 3 * k);
    ctx.stroke();
  }
  ctx.restore();
}

/** 街上每格一块名字牌：只写名字；状态用一个记号（卡住/空着）或工地进度条表示。
    写在街面上（小人的脚线以下），不被走过的人盖住；贴着屏幕边的格子，牌子整个挪进屏幕里 */
export function labels(p: Painter, v: TownView): void {
  const ctx = p.ctx;
  const k = p.k;
  const edge = 12 * k + 30;
  for (const b of v.buildings) {
    const raw = p.x(b.x + b.w / 2);
    // 中心出了屏幕的不画：夹回屏幕边会跟隔壁的牌子叠成一团
    if (raw < 0 || raw > p.w) continue;
    // 牌子不超出这一格的宽，隔壁的牌子才挤不进来
    const maxW = Math.max(40, b.w * p.px - 8);
    const cx = clamp(raw, edge, p.w - edge);
    const y = p.gy + 39 * k;
    const plot = b.kind === 'plot';
    const warn = b.status === 'stalled' || !!b.build?.waiting;
    const name = b.orgName || b.name;
    inkText(ctx, name, cx, y, Math.max(11, 12.5 * k), plot ? '#f2ad40' : warn ? '#ffd24d' : '#fbf4e4', true, maxW);
    // 名字右侧一个小记号：卡住或空着；其余状态交给画面（烟、灯、人、脚手架）
    if (!b.build && (warn || (b.status === 'empty' && !plot && !b.orgName))) {
      mark(ctx, cx + Math.min(maxW, measure(ctx, name, Math.max(11, 12.5 * k), true)) / 2 + 13 * k, y, k, warn ? 'warn' : 'empty');
    }
  }
  for (const st of v.sites) {
    const cx = p.x(st.x + st.w / 2);
    // 产地牌子不往屏边夹：两块牌子夹到同一边会叠在一起
    if (cx < edge || cx > p.w - edge) continue;
    inkText(ctx, st.workers > 0 ? `${st.name} · ${st.workers} 人` : st.name, cx, p.gy + 46 * k, Math.max(11, 12 * k), '#fbf4e4', true, st.w * p.px);
  }
}
