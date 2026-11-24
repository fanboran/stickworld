/* 施工与筹建——两张单子按先来后到办。
   施工单一次只办一张（队列头）：各环节按依赖并行推进，同一批匠人分摊在所有可施工的环节上；
   环节开工时付料，缺料停工等料（waiting）。工种来自全城施工队（工程队各槽＋入驻的匠班）。
   筹建单：经办人坐在上级槽里跑腿，跑满时限组织成立。 */

import { BUILDINGS, TRADE_ATTR, type BuildingId } from '../catalog/buildings';
import { ORGS } from '../catalog/orgs';
import type { BuildOrder, GameState, Org, OrgTask } from '../state/types';
import { bus } from '../state/events';
import { EPS } from '../util/math';
import { personById } from '../org/people';
import { attrMult, canPay, orgsOfTpl, pay } from '../org/base';
import { collectCrews } from '../org/queries';
import { addOrgSlot, createOrgAt, report, seatHomelessOrg } from '../org/ops';
import { TickCtx } from './ctx';
import { makeOrder } from './plan';

/** 常备军每多一座兵营多养两个班 */
export function growSquads(army: Org, n: number): void {
  let k = 1;
  while (army.slots[`squad${k}`]) k++;
  for (let i = 0; i < n; i++, k++) addOrgSlot(army, `squad${k}`);
}

function complete(ctx: TickCtx, ord: BuildOrder): void {
  const { s } = ctx;
  const def = BUILDINGS[ord.b];
  if (ord.kind === 'shell') {
    const idx = s.buildings[ord.b].length;
    s.buildings[ord.b].push({ interior: {}, org: 0, storeys: 1 });
    (ord.side === 'left' ? s.cityLeft : ord.side === 'right' ? s.cityRight : s.citySat).push({ b: ord.b, idx });
    seatHomelessOrg(s);
    if (ord.b === 'barracks' && s.buildings.barracks.length > 1) {
      for (const army of orgsOfTpl(s, 'army')) growSquads(army, 2);
    }
    report(s, `${def.name}落成`, 'good');
    bus.emit('built', { b: ord.b, idx, kind: 'shell' });
    return;
  }
  if (ord.kind === 'floor') {
    s.buildings[ord.b][ord.idx].storeys += 1;
    report(s, `${def.name}加了一层`, 'good');
    bus.emit('built', { b: ord.b, idx: ord.idx, kind: 'floor' });
    return;
  }
  s.buildings[ord.b][ord.idx].interior[ord.item] = true;
  report(s, `${def.name}装好了${def.interior.find(i => i.id === ord.item)?.name ?? ord.item}`, 'good');
  bus.emit('installed', { b: ord.b, idx: ord.idx, item: ord.item });
}

/** 新单入队（不经指令校验——自动扩建等内部排队用） */
export function enqueue(s: GameState, kind: BuildOrder['kind'], b: BuildingId, item = '', idx = -1, side: 'left' | 'right' | 'sat' = 'right'): void {
  s.buildOrders.push(makeOrder(kind, b, item, idx, side));
}

export function runConstruct(ctx: TickCtx): void {
  const { s, mult, dt } = ctx;
  const ord = s.buildOrders[0];
  if (!ord) return;
  const crews = collectCrews(s);
  if (!crews.carpenter.length && !crews.roofer.length && !crews.laborer.length) return;
  // 在办环节＝没完成且依赖已满足的环节；同一批匠人分摊在所有在办环节上
  const active = ord.phases.filter(p => !p.finished && p.deps.every(d => ord.phases.find(x => x.id === d)?.finished));
  if (!active.length) return;
  for (const p of active) {
    if (!p.paid) {
      if (!canPay(s, p.cost)) {
        p.waiting = true;
        continue;
      }
      pay(s, p.cost);
      p.paid = true;
    }
    const crew = crews[p.trade];
    if (!crew.length) {
      p.waiting = true;
      continue;
    }
    p.waiting = false;
    p.done = Math.min(p.vol, p.done + (crew.length * attrMult(crew, TRADE_ATTR[p.trade]) * mult * dt) / active.length);
    if (p.done >= p.vol - EPS) {
      p.done = p.vol;
      p.finished = true;
    }
  }
  ord.done = ord.phases.reduce((a, p) => a + p.done, 0);
  if (ord.phases.every(p => p.finished)) {
    s.buildOrders.shift();
    complete(ctx, ord);
  }
}

export function runOrgTasks(ctx: TickCtx): void {
  const { s, mult, dt } = ctx;
  const ready: OrgTask[] = [];
  for (let i = s.orgTasks.length - 1; i >= 0; i--) {
    const t = s.orgTasks[i];
    if (!t) continue;
    const p = personById(s, t.pid);
    const host = s.orgs[t.hostOrg];
    // 经办人不在上级槽里了，或槽已被别的机构占了 → 单子作废
    if (!p || !host || p.org !== t.hostOrg || p.slot !== t.slot || host.slots[t.slot]?.inst !== 0) {
      s.orgTasks.splice(i, 1);
      continue;
    }
    t.prog += mult * dt;
    if (t.prog >= t.need - EPS) {
      s.orgTasks.splice(i, 1);
      ready.push(t);
    }
  }
  for (const t of ready) {
    const host = s.orgs[t.hostOrg];
    // 成立时槽位若已被别的机构占了，经办人留在原岗，单子作废
    if (host && host.slots[t.slot]?.inst === 0) createOrgAt(s, host, t.slot, t.tpl, t.pid);
    else report(s, `${ORGS[t.tpl].name}没筹成——位置被占了`, 'warn');
  }
}
