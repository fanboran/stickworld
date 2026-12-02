/* 管理页——组织页、人员页与仓库页：压在街景上的一块黑玻璃面板，标题行固定、正文整块是滚动视图（小屏放不下就滚，不删内容）。
   组织页是"谁在干什么、卡在哪"的总账：一个组织一张卡，卡里是槽位列表——点空槽补人，点坐人的槽去人员页，点卡头跳到它驻的建筑。
   人员页反过来：一人一行，点有组织的人回到他的组织面板，点待业的给"去组织页点空岗"的落点。
   与抽屉共用的小件（槽位行、料单文字）也从这里出口。 */

import type { BuildingId } from '@/core';
import { ITEMS, ORGS, ORG_TPL_IDS, QUIET } from '@/core';
import { COLOR } from '@/render/tokens';
import type { Ui } from '@/ui/core/ui';
import { Rect } from '@/ui/core/types';
import { drawIcon } from '@/ui/draw/icons';
import { drawText } from '@/ui/draw/text';
import { KIT, hitRect } from '@/ui/draw/theme';
import { vflow } from '@/ui/layout/flow';
import type { HudModel, OrgCard, PersonRow, SlotRow, WarehouseRow } from '@/view/contracts';
import type { Bridge } from '../shell';
import { itemIcon, orgIcon } from './icons';
import { drawOrgTree, layoutTree, TREE_ROW } from './orgTree';

const ORG_HINT = '点空岗派人 · 点坐人的槽看人 · 点卡头去建筑';

/** 组织页当前展开的那一株（编制图点谁看谁）；只在界面侧记，不进存档 */
const SELECTED_ORG = new WeakMap<Ui, number>();
/** 上一次从外壳接到的 prefer：只在它变化时改选中，别把玩家在树上的点击每帧盖回去 */
const PREFER_SEEN = new WeakMap<Ui, number | undefined>();


/** 一张卡里在岗／应有的人数：直属槽＋下辖机构（父组织的功能是子槽功能的并集） */
export const headcount = (o: OrgCard): { on: number; need: number } => {
  let on = o.sub.on;
  let need = o.sub.need;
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

/** 一个岗位槽：在岗几个人、是谁；机构入驻的点进去看子组织，人顶岗的点去人员页，空位点了补人。
    槽里坐的可能是人，也可能是机构——两种占用者都只占一个坑位，也都可以在同一槽里共存。 */
export function slotRow(ui: Ui, o: OrgCard, s: SlotRow, r: Rect, br: Bridge, indent: boolean): void {
  const names = s.persons.map(p => p.name).join('、');
  const inst = s.inst;
  const staffed = !inst && s.on > 0;
  const full = s.on >= s.cap || !!inst;
  const empty = s.cap > 0 && s.on === 0 && !inst;
  const sub = inst ? `入驻：${inst.name}` : s.cap === 0 ? '不需人' : staffed ? names || '在岗' : '空着';
  if (
    ui.row(`slot.${o.id}.${s.id}`, r, {
      title: `${indent ? '　' : ''}${s.name}`,
      sub,
      value: inst ? '机构' : s.lead && s.on > 0 ? '长官' : `${s.on}/${s.cap}`,
      tone: inst ? 'accent' : s.cap === 0 ? 'dim' : empty ? (s.kind === 'must' ? 'danger' : 'warn') : full ? 'success' : 'warn',
      chevron: !!inst || staffed,
      hint: `${s.lead ? '主管岗：在编即该组织的主官。' : ''}${s.desc}。${s.kind === 'must' ? '必须岗：没人就停工。' : s.kind === 'semi' ? '半必须岗：没人降效。' : '增益岗：有人更快。'}${
        inst ? `　入驻机构：${inst.name}（点开看它的岗位）` : staffed ? `　在岗：${names || '在岗'}（点开人员页）` : ''
      }`,
    })
  ) {
    if (inst) br.focus({ kind: 'org', id: inst.id });
    else if (staffed) {
      ui.toast(`${s.name}在岗：${names || '在岗'}`, 'info');
      br.tab('personnel');
    } else if (s.cap > 0) br.command({ type: 'slot.putBest', org: o.id, slot: s.id });
  }
}

/** 组织卡头：名字、在岗人数、有没有卡住；点了把镜头带到它驻的建筑 */
export function orgHead(ui: Ui, o: OrgCard, r: Rect, br: Bridge): void {
  const { on, need } = headcount(o);
  // 规则停线/库存达标是"歇着"：卡头不报红、不写"卡住"
  const stalled = o.stalls.some(x => !QUIET.includes(x));
  const under = o.sub.orgs ? ` · 下辖 ${o.sub.orgs}` : '';
  // 有下辖时卡头只报总在岗：子树里大半是增益岗，拿"总坑位"当分母会把父组织永远显示成缺人
  const value = stalled ? '卡住' : on === 0 ? '没人' : o.sub.orgs ? `${on} 人` : `${on}/${need}`;
  if (
    ui.row(`org.${o.id}`, r, {
      title: o.name,
      sub: `${o.homeless ? `${o.tplName} · 未驻建筑` : o.tplName}${under}`,
      icon: orgIcon(o.tpl),
      value,
      tone: stalled || on === 0 ? 'danger' : o.sub.stalled ? 'warn' : o.sub.orgs ? 'success' : on < need ? 'warn' : 'success',
      chevron: true,
      badge: stalled || o.sub.stalled ? true : undefined,
      hint: `${o.desc}${o.sub.orgs ? `　下辖 ${o.sub.orgs} 支：在岗 ${o.sub.on} 人${o.sub.stalled ? `，${o.sub.stalled} 支卡住` : ''}` : ''}`,
    })
  ) {
    const at = o.home.indexOf('#');
    if (at > 0) br.focus({ kind: 'building', b: o.home.slice(0, at) as BuildingId, idx: Number(o.home.slice(at + 1)) });
    else br.focus({ kind: 'org', id: o.id });
  }
}

function nextPanelValue(p: { value: string; options: string[] }): string {
  const i = p.options.indexOf(p.value);
  return p.options[(i + 1) % Math.max(1, p.options.length)] || p.value;
}

/** 一张组织卡：卡头＋全部槽位＋运行策略＋卡住的原因。返回这一张卡画完后写到哪 */
export function orgCard(ui: Ui, o: OrgCard, br: Bridge, y: number, w: number, gap: number): number {
  let cy = y;
  orgHead(ui, o, { x: 0, y: cy, w, h: 54 }, br);
  cy += 54 + 2;
  // 吞吐一行：这台机器每时吃什么、出什么、卡在哪。没有采制岗的组织不铺这一行
  if (o.flow && (o.flow.input || o.flow.output || o.flow.bind)) {
    const text = o.flow.input || o.flow.output ? `进 ${o.flow.input || '—'} → 出 ${o.flow.output || '—'}` : '';
    if (text) drawText(ui.ctx, text, 14, cy + 17, { size: 12, color: COLOR.textDim, maxWidth: w - (o.flow.bind ? 132 : 28) }, ui.dpr);
    if (o.flow.bind) drawText(ui.ctx, o.flow.bind, w, cy + 17, { size: 12, color: o.flow.quiet ? COLOR.textDim : COLOR.warn, align: 'right', maxWidth: 126 }, ui.dpr);
    cy += 26;
  }
  for (const s of o.slots) {
    slotRow(ui, o, s, { x: 0, y: cy, w, h: 46 }, br, false);
    cy += 46 + 2;
    // 空着的上级岗可以直接成立下辖组织（生产局→工程队、工程队→木作/泥瓦班……），
    // 紧跟在这个岗下面；原来这一步只能靠"下一步·照做"触发，玩家在组织页找不到入口
    if (!s.inst) {
      const kid = ORG_TPL_IDS.find(t => ORGS[t].host === s.id);
      if (kid) {
        const r: Rect = { x: 0, y: cy, w, h: 44 };
        const clicked = ui.row(`found.${o.id}.${s.id}`, r, {
          title: `成立${ORGS[kid].name}`,
          sub: '',
          icon: orgIcon(kid),
          value: '',
          tone: 'accent',
          chevron: true,
          hint: `在「${s.name}」岗成立${ORGS[kid].name}：经筹建后它接管这个岗`,
        });
        cy += 44 + 2;
        if (clicked) br.act({ kind: 'ensureOrg', tpl: kid });
      }
    }
  }
  // 扩编：单厂/单队升成总坊/总队。原班人马整体迁过去，岗位与产能翻上去——
  // 组织形态本身就是核心构筑点，不能只在数据里有模板、界面上没有入口
  if (o.upgrade) {
    const up = o.upgrade;
    const r: Rect = { x: 0, y: cy, w, h: 46 };
    const clicked = ui.row(`up.${o.id}`, r, {
      title: `扩编为${up.name}`,
      sub: up.why || `总管＋三株${o.tplName}：岗位与产能都翻上去`,
      value: up.why ? '未满足' : '扩编',
      tone: up.why ? 'dim' : 'accent',
      chevron: true,
      hint: up.why || `解散这株${o.tplName}，成立${up.name}，原班人马按岗位分进三株；三株各要一座自己的建筑`,
    });
    cy += 46 + 2;
    if (clicked) br.command({ type: 'org.upgrade', org: o.id });
  }
  // 扩岗：同一株组织再加一层班组，所有班组岗各多一人；料随层数涨，是长线最常用的"再买一个"
  if (o.expand) {
    const e = o.expand;
    const cost = billText(e.cost);
    const r: Rect = { x: 0, y: cy, w, h: 46 };
    const clicked = ui.row(`xp.${o.id}`, r, {
      title: `扩岗 +1（第 ${e.lv + 1} 班）`,
      sub: e.why || cost.text,
      value: e.why ? (e.lv >= e.max ? '满编' : '料不齐') : '扩岗',
      tone: e.why ? 'dim' : cost.lacking ? 'warn' : 'accent',
      chevron: !e.why,
      hint: e.why || `加一层班组：这株所有班组岗各多一个坑位，产出等人来坐。${cost.lacking ? '仓库料还不齐' : '料齐，点了就扣'}`,
    });
    cy += 46 + 2;
    if (clicked && !e.why) br.command({ type: 'org.expand', org: o.id });
    else if (clicked && e.why) ui.toast(e.why, 'warn');
  }
  // 托管：组织自己补必须岗。主管在岗、编制够大才开得起来——这是"组织越复杂、自己处理得越多"的第一级
  if (o.auto) {
    const a = o.auto;
    const r: Rect = { x: 0, y: cy, w, h: 44 };
    const clicked = ui.row(`au.${o.id}`, r, {
      title: '托管',
      sub: a.on ? '自己补必须岗：待业优先，不够从富余岗抽' : a.why || '开：必须岗缺人时自己补，不用每小时盯',
      value: a.on ? '开' : a.can ? '关' : '未满足',
      tone: a.on ? 'success' : a.can ? 'plain' : 'dim',
      chevron: a.can || a.on,
      hint: a.on ? '关掉后必须岗空着要你自己派人' : a.why || '主管在岗、编制至少 4 人才能托管',
    });
    cy += 44 + 2;
    if (clicked) {
      if (a.on) br.command({ type: 'org.auto', org: o.id, on: false });
      else if (a.can) br.command({ type: 'org.auto', org: o.id, on: true });
      else ui.toast(a.why || '还不能托管', 'warn');
    }
  }
  // 规则：条件→动作的管线，组织页上先摆出来；点开才进搭规则的抽屉。
  // 规则是"机器怎么自己转"，排在运行策略前面——策略是单点开关，规则是编好的连锁反应
  if (o.rules.length) {
    ui.label({ x: 14, y: cy, w: w - 14, h: 20 }, '规则 · 条件 → 动作', { size: 12, color: COLOR.textDim, maxLines: 1 });
    cy += 22;
    for (const r of o.rules) {
      const rect: Rect = { x: 0, y: cy, w, h: 44 };
      const clicked = ui.row(`rule.${o.id}.${r.index}`, rect, {
        title: `规则 ${r.index + 1}`,
        sub: r.summary || '点开搭：则 → 当',
        value: r.done ? '生效' : r.summary ? '待补' : '搭',
        tone: r.done ? 'success' : r.summary ? 'warn' : 'dim',
        chevron: true,
        hint: r.summary ? `改规则：${r.summary}` : '搭一条规则：先选动作（停线／增产／配额落在哪道工序），再按需收紧条件（仓里某样料低于多少）；动作一选即生效',
      });
      cy += 44 + 2;
      if (clicked) br.openRule(o.id, r.index);
    }
  }
  // 供料接线：哪样料由谁供、给收货方留多少。一行汇总，点开抽屉切料/换供货方/改预留
  if (o.wires.length) {
    const done = o.wires.filter(w => w.done);
    const r: Rect = { x: 0, y: cy, w, h: 44 };
    const clicked = ui.row(`wire.${o.id}`, r, {
      title: '供料接线',
      sub: done.length
        ? done.slice(0, 2).map(x => x.summary).join(' · ')
        : '未接：点开给进料接供货方，留一份保底',
      value: `${done.length}/${o.wires.length}`,
      tone: done.length ? 'success' : 'dim',
      chevron: true,
      hint: done.length
        ? '改供料接线：切料、换供货方或改预留档；预留的这份别的组织先不动'
        : '给这株吃的料接供货方并留一份保底；别的组织（含供货方）取料时先扣掉这份',
    });
    cy += 44 + 2;
    if (clicked) br.openWire(o.id);
  }
  // 运行策略：库存目标、运输计划、兵役制度……每点一下换一项，是本作主要的"调参"决策
  for (const p of o.panels) {
    const r: Rect = { x: 0, y: cy, w, h: 42 };
    const clicked = ui.row(`set.${o.id}.${p.key}`, r, {
      title: p.label,
      sub: '',
      value: p.value,
      tone: 'plain',
      chevron: true,
      hint: p.hint,
    });
    cy += 42 + 2;
    if (clicked) br.command({ type: 'org.setting', org: o.id, key: p.key, value: nextPanelValue(p) });
  }
  for (const text of o.stalls) {
    // 歇线（库存达标/规则停线/规则配额到线）用灰字；只有真卡住的才用黄字
    ui.label({ x: 14, y: cy, w: w - 14, h: 22 }, text, { size: 13, color: QUIET.includes(text) ? COLOR.textDim : COLOR.warn, maxLines: 1 });
    cy += 22;
  }
  // 父组织只报结论：下级有几支卡住；具体原因在各支自己的卡上
  if (o.sub.stalled) {
    ui.label({ x: 14, y: cy, w: w - 14, h: 22 }, `下属 ${o.sub.stalled} 支卡住`, { size: 13, color: COLOR.warn, maxLines: 1 });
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
