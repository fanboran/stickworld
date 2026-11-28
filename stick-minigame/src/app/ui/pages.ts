/* 管理页——组织页与仓库页：压在街景上的一块黑玻璃面板，标题行固定、正文整块是滚动视图（小屏放不下就滚，不删内容）。
   组织页是"谁在干什么、卡在哪"的总账：一个组织一张卡，卡里是槽位列表——点空槽补人，点卡头跳到它驻的建筑。
   与抽屉共用的小件（槽位行、料单文字）也从这里出口。 */

import type { BuildingId } from '@/core';
import { ITEMS } from '@/core';
import { COLOR } from '@/render/tokens';
import type { Ui } from '@/ui/core/ui';
import { Rect } from '@/ui/core/types';
import { drawIcon } from '@/ui/draw/icons';
import { drawText } from '@/ui/draw/text';
import { KIT, hitRect } from '@/ui/draw/theme';
import { vflow } from '@/ui/layout/flow';
import type { HudModel, OrgCard, SlotRow, WarehouseRow } from '@/view/contracts';
import type { Bridge } from '../shell';
import { itemIcon, orgIcon } from './icons';

const ORG_HINT = '组织树就是构筑树：每个组织靠岗位运转——必须岗没人就停工。点空着的岗位自动放最合适的人；点卡头跳到它驻的建筑，那里能装设备、加层。';

/** 整页面板底下先压一层深色：黑玻璃只挡住八成多，白天的屋顶会从字后面透出来 */
function dimmed(ui: Ui, area: Rect): void {
  ui.ctx.fillStyle = 'rgba(3, 4, 5, 0.86)';
  ui.ctx.fillRect(area.x, area.y, area.w, area.h);
}

/** 一张卡里在岗／应有的人数 */
export const headcount = (o: OrgCard): { on: number; need: number } => {
  let on = 0;
  let need = 0;
  for (const s of o.slots) {
    on += s.on;
    need += s.cap;
  }
  return { on, need };
};

/** 料单文字："原木×8 · 铁钉×2"；任何一项不够时整句走警告色 */
export function billText(cost: { id: string; name: string; need: number; have: number }[]): { text: string; lacking: boolean } {
  if (!cost.length) return { text: '不用料', lacking: false };
  return {
    text: cost.map(c => `${c.name}×${c.need}`).join(' · '),
    lacking: cost.some(c => c.have < c.need),
  };
}

/** 一个岗位槽：在岗几个人、是谁；有空位点了补人，满了点了一下报在岗名单 */
export function slotRow(ui: Ui, o: OrgCard, s: SlotRow, r: Rect, br: Bridge, indent: boolean): void {
  const names = s.persons.map(p => p.name).join('、');
  const full = s.on >= s.cap;
  const empty = s.cap > 0 && s.on === 0;
  const sub = s.cap === 0 ? '暂时不需要人' : s.on ? names || '在岗' : '空着——点一下补人';
  if (
    ui.row(`slot.${o.id}.${s.id}`, r, {
      title: `${indent ? '　' : ''}${s.name}`,
      sub,
      value: `${s.on}/${s.cap}`,
      tone: s.cap === 0 ? 'dim' : empty ? (s.kind === 'must' ? 'danger' : 'warn') : full ? 'success' : 'warn',
      hint: `${s.desc}。${s.kind === 'must' ? '必须岗：没人就停工。' : s.kind === 'semi' ? '半必须岗：没人降效。' : '增益岗：有人更快。'}${
        s.inst ? `　入驻机构：${s.inst.name}` : ''
      }`,
    })
  ) {
    if (full) ui.toast(`${s.name}在岗：${names}`, 'info');
    else if (s.cap > 0) br.command({ type: 'slot.putBest', org: o.id, slot: s.id });
  }
}

/** 组织卡头：名字、在岗人数、有没有卡住；点了把镜头带到它驻的建筑 */
export function orgHead(ui: Ui, o: OrgCard, r: Rect, br: Bridge): void {
  const { on, need } = headcount(o);
  const stalled = o.stalls.length > 0;
  if (
    ui.row(`org.${o.id}`, r, {
      title: o.name,
      sub: o.homeless ? `${o.tplName} · 未驻建筑` : o.tplName,
      icon: orgIcon(o.tpl),
      value: stalled ? '卡住了' : on === 0 ? '没人上工' : `${on}/${need} 人在岗`,
      tone: stalled || on === 0 ? 'danger' : on < need ? 'warn' : 'success',
      chevron: true,
      badge: stalled ? true : undefined,
      hint: o.desc,
    })
  ) {
    const at = o.home.indexOf('#');
    if (at > 0) br.focus({ kind: 'building', b: o.home.slice(0, at) as BuildingId, idx: Number(o.home.slice(at + 1)) });
    else br.focus({ kind: 'org', id: o.id });
  }
}

/** 一张组织卡：卡头＋全部槽位＋卡住的原因。返回这一张卡画完后写到哪 */
export function orgCard(ui: Ui, o: OrgCard, br: Bridge, y: number, w: number, gap: number): number {
  let cy = y;
  orgHead(ui, o, { x: 0, y: cy, w, h: 54 }, br);
  cy += 54 + 2;
  for (const s of o.slots) {
    slotRow(ui, o, s, { x: 0, y: cy, w, h: 46 }, br, false);
    cy += 46 + 2;
  }
  for (const text of o.stalls) {
    ui.label({ x: 14, y: cy, w: w - 14, h: 22 }, text, { size: 13, color: COLOR.warn, maxLines: 1 });
    cy += 22;
  }
  // 产线一句话：这条线产什么，看一眼就知道通向哪
  if (o.outputs.length) {
    const r: Rect = { x: 0, y: cy, w, h: 24 };
    drawText(ui.ctx, '产', r.x, r.y + 12, { size: 12, color: COLOR.textDim, bold: true }, ui.dpr);
    let x = r.x + 18;
    for (const id of o.outputs.slice(0, 8)) {
      drawIcon(ui.ctx, itemIcon(id), { x, y: r.y + 3, w: 18, h: 18 }, ui.seedOf(`oc.${o.id}.${id}`));
      x += 22;
    }
    ui.hit(`org.${o.id}.out`, hitRect(r), { hint: `产：${o.outputs.map(id => ITEMS[id].name).join('、')}` });
    cy += 28;
  }
  if (!o.slots.length && !o.stalls.length) {
    ui.label({ x: 0, y: cy, w, h: 24 }, '这个组织没有设岗位', { size: 13, color: COLOR.textDim });
    cy += 24;
  }
  return cy + gap;
}

/** 组织页 */
export function drawOrgPage(ui: Ui, m: HudModel, orgs: OrgCard[], br: Bridge, area: Rect): void {
  const idle = m.pop.idle;
  const meta = `${orgs.length} 个 · ${idle ? `${idle} 人待业` : '人手都在岗'}`;
  dimmed(ui, area);
  const body = ui.panel(area, { id: 'org', title: '组织', icon: '人口', meta, hint: ORG_HINT });
  ui.beginScroll('page.org', body);
  const f = vflow({ x: 0, y: 6, w: body.w, h: 1e5 }, 2);
  // 派得动才给按钮：没有空着的座位时，"一键派工"点了只会弹一句"派好了"却什么都没变
  if (m.canStaff) {
    if (ui.button('page.staff', f.row(46), idle > 0 ? `一键派工 · ${idle} 人待业` : '一键派工 · 调整人手', { kind: 'accent', icon: '人口', hint: '把待业的人按推荐岗位派下去：先补必须岗，再补增益岗' })) {
      br.act({ kind: 'staff' });
    }
    f.space(6);
  } else if (orgs.length && idle > 0) {
    ui.label(f.row(22), '没有待业的人。要让某条线更快，去别的组织撤一个人下来', { size: 13, color: COLOR.textDim, maxLines: 1 });
    f.space(4);
  }
  let y = f.cursor;
  for (const o of orgs) y = orgCard(ui, o, br, y, body.w, 8);
  f.space(y - f.cursor + 6);
  ui.endScroll(f.cursor);
}

/** 仓库页：按类别列出库存，每类报一句余量 */
export function drawWarehousePage(ui: Ui, rows: WarehouseRow[], area: Rect): void {
  let total = 0;
  for (const g of rows) for (const it of g.items) total += it.amount;
  // 先压底再画面板：底色要垫在面板下面，压在标题上会把标题压暗
  dimmed(ui, area);
  const body = ui.panel(area, {
    id: 'page.wh',
    title: '仓库',
    icon: '木桶',
    meta: `共存 ${Math.floor(total)}`,
    hint: '产出默认堆在产地，收货政策开着才回运入库。每类库存有上限，堆满了对应的产线会停——那就再盖一座仓库。',
  });
  const ctx = ui.ctx;
  ui.beginScroll('page.wh', body);
  const f = vflow({ x: 0, y: 6, w: body.w, h: 1e5 }, 2);
  for (const g of rows) {
    const items = g.items.filter(it => it.amount >= 0.5);
    const room = Math.floor(g.items[0]?.room ?? 0);
    const head = f.row(28);
    ui.label(head, g.cat, { size: KIT.text.section, color: COLOR.textDim, bold: true });
    drawText(ctx, `余量 ${room}`, head.x + head.w, head.y + head.h / 2, { size: KIT.text.section, color: room < 60 ? COLOR.warn : COLOR.textDim, align: 'right' }, ui.dpr);
    for (const it of items) {
      const r = f.row(46);
      ui.row(`wh.${it.id}`, r, { title: it.name, icon: itemIcon(it.id), value: String(Math.floor(it.amount)), static: true });
      // 纯展示行不登记命中：这里单独登记一项穿透的，只为长按能弹来历
      ui.hit(`wh.${it.id}/lp`, hitRect(r), { hint: ITEMS[it.id].src, pass: true });
    }
    if (!items.length) ui.label(f.row(24), '　还没有入库', { size: 13, color: COLOR.textFaint });
    f.space(8);
  }
  f.space(4);
  ui.endScroll(f.cursor);
}
