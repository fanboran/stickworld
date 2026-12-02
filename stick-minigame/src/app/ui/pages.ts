/* 管理页——组织页、人员页与仓库页：压在街景上的一块黑玻璃面板，标题行固定、正文整块是滚动视图（小屏放不下就滚，不删内容）。
   组织页是"谁在干什么、卡在哪"的总账：一个组织一张卡，卡里是槽位列表——点空槽补人，点坐人的槽去人员页，点卡头跳到它驻的建筑。
   人员页反过来：一人一行，点有组织的人回到他的组织面板，点待业的给"去组织页点空岗"的落点。
   与抽屉共用的小件（槽位行、料单文字）也从这里出口。 */

import { ITEMS, QUIET } from '@/core';
import { COLOR } from '@/render/tokens';
import type { Ui } from '@/ui/core/ui';
import { Rect } from '@/ui/core/types';
import { drawText } from '@/ui/draw/text';
import { KIT, hitRect } from '@/ui/draw/theme';
import { vflow } from '@/ui/layout/flow';
import type { HudModel, OrgCard, PersonRow, WarehouseRow } from '@/view/contracts';
import type { Bridge } from '../shell';
import { itemIcon } from './icons';
import { drawOrgTree, layoutTree, TREE_ROW } from './orgTree';
import { orgCard } from './orgCard';

const ORG_HINT = '点空岗派人 · 点坐人的槽看人 · 点卡头去建筑';

/** 组织页当前展开的那一株（编制图点谁看谁）；只在界面侧记，不进存档 */
const SELECTED_ORG = new WeakMap<Ui, number>();
/** 上一次从外壳接到的 prefer：只在它变化时改选中，别把玩家在树上的点击每帧盖回去 */
const PREFER_SEEN = new WeakMap<Ui, number | undefined>();


/** 一张卡里在岗／应有的人数：直属槽＋下辖机构（父组织的功能是子槽功能的并集） */
export function drawOrgPage(ui: Ui, m: HudModel, orgs: OrgCard[], br: Bridge, area: Rect, prefer?: number): void {
  const idle = m.pop.idle;
  const meta = idle ? `${idle} 待业` : '都在岗';
  const page = { x: area.x, y: area.y, w: area.w, h: Math.max(0, area.h - 10) };
  const body = ui.panel(page, { id: 'org', title: '组织', icon: '人口', meta, hint: ORG_HINT });
  ui.beginScroll('page.org', body);
  const f = vflow({ x: 0, y: 6, w: body.w, h: 1e5 }, 2);
  // 组织页里直接跳去最常去的两张页：建造队列（把活交给工程队）、仓库
  const nav = f.row(42);
  const nw = (nav.w - 8) / 2;
  if (ui.button('page.goBuild', { x: nav.x, y: nav.y, w: nw, h: 40 }, '建造', { kind: 'accent', size: 13, hint: '打开建造菜单：先看工程队在不在，再把活交给他们' })) br.buildMenu();
  if (ui.button('page.goWh', { x: nav.x + nw + 8, y: nav.y, w: nw, h: 40 }, '仓库', { size: 13, hint: '看库存、余量与收货政策' })) br.tab('warehouse');
  f.space(6);
  // 派得动才给按钮：没有空着的座位时，"一键派工"点了只会弹一句"派好了"却什么都没变
  if (m.canStaff) {
    if (ui.button('page.staff', f.row(46), idle > 0 ? `派工 ${idle}` : '派工', { kind: 'accent', icon: '人口', hint: '把待业的人按推荐岗位派下去：先补必须岗，再补增益岗' })) {
      br.act({ kind: 'staff' });
    }
    f.space(6);
  } else if (orgs.length) {
    // idle>0 时是"没人可一键派"而不是"没有待业的人"：推荐岗都满了/还没开，
    // 但下面的空岗仍可手动点——文案不能说反，否则玩家以为没人可用
    ui.label(
      f.row(22),
      idle > 0 ? '点空岗派人' : '无待业',
      { size: 13, color: COLOR.textDim, maxLines: 1 },
    );
    f.space(4);
  }
  // 编制图：整摊组织接成一棵树，点谁在下面摊开谁的卡；卡不再从头到尾全铺，页子短一半
  const rows = layoutTree(orgs);
  if (prefer !== undefined && PREFER_SEEN.get(ui) !== prefer) {
    SELECTED_ORG.set(ui, prefer);
    PREFER_SEEN.set(ui, prefer);
  } else if (prefer === undefined) PREFER_SEEN.set(ui, undefined);
  const prev = SELECTED_ORG.get(ui);
  const sel = prev !== undefined && orgs.some(o => o.id === prev)
    ? prev
    : (orgs.find(o => o.stalls.some(x => !QUIET.includes(x))) ?? orgs[0])?.id ?? 0;
  if (sel) SELECTED_ORG.set(ui, sel);
  const treeH = 24 + rows.length * TREE_ROW + 6;
  const rt = f.row(treeH);
  drawOrgTree(ui, rows, sel, rt, id => SELECTED_ORG.set(ui, id));
  f.space(6);
  const chosen = orgs.find(o => o.id === sel);
  if (chosen) {
    const y = orgCard(ui, chosen, br, f.cursor, body.w, 8);
    f.space(y - f.cursor + 6);
  }
  ui.endScroll(f.cursor);
}

/** 人员页：一人一行——组织·岗位、长官标记、技能/伤/待业。
    点有组织的人→打开他的组织面板；点待业的人→去组织页点空岗（那里才是派人的地方）。 */
export function drawPersonnelPage(ui: Ui, rows: PersonRow[], br: Bridge, area: Rect): void {
  const idle = rows.filter(r => r.idle).length;
  const page = { x: area.x, y: area.y, w: area.w, h: Math.max(0, area.h - 10) };
  const body = ui.panel(page, {
    id: 'page.personnel',
    title: '人员',
    icon: '火柴人',
    meta: `${rows.length} 人 · ${idle} 待业`,
    hint: '每人一行：组织·岗位与手艺。点有组织的人回到他的组织面板；待业的人去组织页点空岗。',
  });
  ui.beginScroll('page.personnel', body);
  const f = vflow({ x: 0, y: 6, w: body.w, h: 1e5 }, 2);
  for (const p of rows) {
    const r = f.row(52);
    const hurt = p.injured > 0 ? `伤 ${p.injured} 时` : '';
    const where = p.idle ? '' : `${p.orgName}·${p.slotName}`;
    const sub = [where, hurt].filter(Boolean).join(' · ');
    const clicked = ui.row(`pr.${p.id}`, r, {
      title: p.name,
      sub,
      icon: '火柴人',
      value: p.leader ? '长官' : hurt || (p.idle ? '待业' : ''),
      tone: p.leader ? 'accent' : hurt ? 'warn' : p.idle ? 'dim' : 'plain',
      chevron: true,
      hint: p.idle
        ? '待业：去组织页找一个空着的岗位'
        : `${where}${p.leader ? '（长官）' : ''}。点一下打开${p.orgName}的面板`,
    });
    if (!clicked) continue;
    if (p.idle) {
      br.tab('org');
      ui.toast('去组织页点空岗', 'info');
    } else br.focus({ kind: 'org', id: p.orgId, first: true });
  }
  if (!rows.length) ui.label(f.row(28), '城里还没有人', { size: 13, color: COLOR.textFaint });
  ui.endScroll(f.cursor);
}

/** 仓库页：收货政策开关，再按类别列出库存与余量 */
export function drawWarehousePage(ui: Ui, m: HudModel, rows: WarehouseRow[], br: Bridge, area: Rect): void {
  let total = 0;
  for (const g of rows) for (const it of g.items) total += it.amount;
  // 先压底再画面板：底色要垫在面板下面，压在标题上会把标题压暗
  const page = { x: area.x, y: area.y, w: area.w, h: Math.max(0, area.h - 10) };
  const body = ui.panel(page, {
    id: 'page.wh',
    title: '仓库',
    icon: '木桶',
    meta: `共存 ${Math.floor(total)}`,
    hint: '产出默认堆在产地，收货政策开着才回运入库。每类库存有上限，堆满了对应的产线会停——那就再盖一座仓库。',
  });
  const ctx = ui.ctx;
  ui.beginScroll('page.wh', body);
  const f = vflow({ x: 0, y: 6, w: body.w, h: 1e5 }, 2);
  // 收货开关：三条基础原料各一个。产地堆着不往回运，就是这里关着
  for (const it of m.intake) {
    const r = f.row(50);
    const on = ui.toggle(`wh.in.${it.id}`, r, it.on, { label: `收${it.name}`, sub: '开着才从场地回运入库' });
    if (on !== it.on) br.command({ type: 'policy.intake', item: it.id, on });
  }
  f.space(4);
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
