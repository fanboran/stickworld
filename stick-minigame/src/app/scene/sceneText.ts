/* 场景里的字——带墨晕的字（亮地暗地都读得出），以及街上每块地方的名字牌。
   字体走控件库的排版层（StickHand 打头、站酷快乐体兜底）；粗体用"同色细描边"伪粗，不让浏览器把字抹糊。 */

import { clamp } from '@/render/sketch';
import { clipText, setFont } from '@/ui/draw/text';
import type { TownBuilding } from '@/view/contracts';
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

/** 街面上的状态用短语：整句放不下，还会压到隔壁的牌子。组织卡上才写整句 */
const SHORT: [RegExp, string][] = [
  [/^缺原料/, '缺原料'],
  [/^缺设备/, '缺设备'],
  [/^缺手艺/, '缺手艺'],
  [/^料先让给施工/, '让料给施工'],
  [/^库存达标/, '歇线'],
  [/^卫星堆满/, '场地堆满'],
  [/^未驻建筑/, '没进驻'],
  [/^空着/, '空着'],
];
const short = (note: string): string => SHORT.find(([re]) => re.test(note))?.[1] ?? note;

/** 名字牌的第二行：一句话说清这格现在怎么样 */
function statusOf(b: TownBuilding): string {
  if (b.build) return `${Math.round(b.build.progress * 100)}%`;
  if (b.status === 'stalled') return short(b.note);
  if (b.orgName) return b.staffed >= b.staffNeed ? `${b.staffed} 人在岗` : `${b.staffed}/${b.staffNeed} 人`;
  return b.kind === 'plot' ? '' : short(b.note);
}

/** 街上每格一块名字牌：名字＋一句话状态（在岗几人、卡在哪、盖到几成）；产地报名字与人数。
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
    inkText(ctx, b.orgName || b.name, cx, y, Math.max(11, 12.5 * k), plot ? '#f2ad40' : warn ? '#ffd24d' : '#fbf4e4', true, maxW);
    inkText(ctx, statusOf(b), cx, y + 14 * k, Math.max(10, 11 * k), warn ? '#ffd24d' : 'rgba(240, 236, 226, 0.84)', false, maxW);
  }
  for (const st of v.sites) {
    const cx = p.x(st.x + st.w / 2);
    // 产地牌子不往屏边夹：两块牌子夹到同一边会叠在一起
    if (cx < edge || cx > p.w - edge) continue;
    inkText(ctx, st.workers > 0 ? `${st.name} · ${st.workers} 人` : st.name, cx, p.gy + 46 * k, Math.max(11, 12 * k), '#fbf4e4', true, st.w * p.px);
  }
}
