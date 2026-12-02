/* 组织页的编制图——整摊组织接成树：一行一株，状态点＋在岗数；点节点由页面选中那一株，下面摊开它的卡。
   只读 OrgCard（parent/hostSlot 接线），不碰游戏状态；树形与行高在页面里统一，别处不再画第二套组织图。 */

import { QUIET } from '@/core';
import type { OrgCard } from '@/view/contracts';
import { COLOR } from '@/render/tokens';
import type { Ui } from '@/ui/core/ui';
import { Rect } from '@/ui/core/types';
import { drawText } from '@/ui/draw/text';
import { KIT } from '@/ui/draw/theme';

/** 编制图一行多高：只放名字、状态点与在岗数，细节在下面的卡里 */
export const TREE_ROW = 24;

/** 编制图的一行：谁挂在哪一株下，前序排列 */
interface TreeRow {
  o: OrgCard;
  depth: number;
  y: number;
  parent: TreeRow | null;
}

/** 按 parent 接树：父组织不在名单里的（旧档/半截）当根，不丢节点 */
export function layoutTree(orgs: OrgCard[]): TreeRow[] {
  const byId = new Map(orgs.map(o => [o.id, o]));
  const kids = new Map<number, OrgCard[]>();
  const roots: OrgCard[] = [];
  for (const o of orgs) {
    if (o.parent && byId.has(o.parent)) {
      const arr = kids.get(o.parent) ?? [];
      arr.push(o);
      kids.set(o.parent, arr);
    } else roots.push(o);
  }
  const rows: TreeRow[] = [];
  const walk = (o: OrgCard, depth: number, parent: TreeRow | null): void => {
    const row: TreeRow = { o, depth, y: rows.length * TREE_ROW, parent };
    rows.push(row);
    for (const k of kids.get(o.id) ?? []) walk(k, depth + 1, row);
  };
  for (const r of roots) walk(r, 0, null);
  return rows;
}

/** 这一株在编制图上的状态：自己的班组岗在岗数、卡住、或靠下辖转 */
function treeState(o: OrgCard): { text: string; tone: string; dot: string } {
  let on = 0;
  let cap = 0;
  for (const s of o.slots) {
    if (s.inst) continue;
    on += s.on;
    cap += s.cap;
  }
  // 规则停线/库存达标是歇着：编制图上不亮红点
  if (o.stalls.some(x => !QUIET.includes(x)) || o.sub.stalled) return { text: '卡住', tone: COLOR.danger, dot: COLOR.danger };
  if (cap > 0) {
    // 中层组织自己的岗空着、但下辖在转：不是"停摆"，是上面少个人盯着——给黄不给红
    if (on === 0) {
      if (o.sub.orgs && o.sub.on > 0) return { text: `下辖 ${o.sub.on}`, tone: COLOR.warn, dot: COLOR.warn };
      return { text: `0/${cap}`, tone: COLOR.danger, dot: COLOR.danger };
    }
    if (on < cap) return { text: `${on}/${cap}`, tone: COLOR.warn, dot: COLOR.warn };
    return { text: `${on}/${cap}`, tone: COLOR.success, dot: COLOR.success };
  }
  if (o.sub.orgs) {
    return o.sub.on > 0 ? { text: `${o.sub.on} 人`, tone: COLOR.success, dot: COLOR.success } : { text: '空', tone: COLOR.danger, dot: COLOR.danger };
  }
  return { text: '—', tone: COLOR.textFaint, dot: COLOR.textFaint };
}

/** 编制图：一株一棵树，肘形接线＋状态点；点节点在下面摊开那一株的卡 */
export function drawOrgTree(ui: Ui, rows: TreeRow[], sel: number, r: Rect, pick: (id: number) => void): void {
  const ctx = ui.ctx;
  const head = 24;
  drawText(ctx, '编制', r.x, r.y + 16, { size: KIT.text.section, color: COLOR.textDim, bold: true }, ui.dpr);
  drawText(ctx, `${rows.length} 株`, r.x + r.w, r.y + 16, { size: 12, color: COLOR.textFaint, align: 'right' }, ui.dpr);
  // 先接线，再画节点：线压在行底下
  ctx.strokeStyle = 'rgba(232, 222, 200, 0.20)';
  ctx.lineWidth = 1;
  for (const row of rows) {
    if (!row.parent) continue;
    const px = r.x + 9 + row.parent.depth * 16 + 5;
    const py = r.y + head + row.parent.y + TREE_ROW / 2 + 2;
    const cx = r.x + 9 + row.depth * 16 + 5;
    const cy = r.y + head + row.y + TREE_ROW / 2 + 2;
    ctx.beginPath();
    ctx.moveTo(px, py);
    ctx.lineTo(px, cy);
    ctx.lineTo(cx - 5, cy);
    ctx.stroke();
  }
  for (const row of rows) {
    const o = row.o;
    const y = r.y + head + row.y;
    const x = r.x + 9 + row.depth * 16;
    const st = treeState(o);
    if (sel === o.id) {
      ctx.fillStyle = 'rgba(242, 173, 64, 0.10)';
      ctx.fillRect(r.x, y, r.w, TREE_ROW);
      ctx.fillStyle = COLOR.accent;
      ctx.fillRect(r.x, y, 2.5, TREE_ROW);
    }
    ctx.beginPath();
    ctx.arc(x + 5, y + TREE_ROW / 2 + 2, 3.4, 0, Math.PI * 2);
    ctx.fillStyle = st.dot;
    ctx.fill();
    drawText(ctx, o.name, x + 14, y + TREE_ROW / 2 + 6, {
      size: 13,
      color: sel === o.id ? COLOR.text : st.dot === COLOR.danger ? COLOR.warn : COLOR.textDim,
      bold: sel === o.id,
      maxWidth: r.w - (x - r.x) - 70,
    }, ui.dpr);
    drawText(ctx, st.text, r.x + r.w, y + TREE_ROW / 2 + 6, { size: 12, color: st.tone, align: 'right' }, ui.dpr);
    ui.hit(`tree.${o.id}`, { x: r.x, y, w: r.w, h: TREE_ROW }, {
      hint: `${o.name}（${o.tplName}）${o.lead ? ` · 主管 ${o.lead}` : ''}${o.stalls.length ? `　${o.stalls[0]}` : ''}。点一下在下面看它的岗位`,
    });
    if (ui.takeClick(`tree.${o.id}`)) pick(o.id);
  }
}
