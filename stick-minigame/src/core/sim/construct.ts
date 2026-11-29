/* 施工与筹建——两张单子按先来后到办。
   施工单一次只办一张（队列头）：各环节按依赖并行推进，同一批匠人分摊在所有可施工的环节上；
   环节开工时付料，缺料停工等料（waiting）。工种来自全城施工队（工程队各槽＋入驻的匠班）。
   筹建单：经办人坐在上级槽里跑腿，跑满时限组织成立。 */

import { BUILDINGS, TRADE_ATTR, type BuildingId } from '../catalog/buildings';
import { ORGS } from '../catalog/orgs';
import type { BuildOrder, GameState, OrderPhase, Org, OrgTask } from '../state/types';
import { bus } from '../state/events';
import { EPS } from '../util/math';
import { personById } from '../org/people';
import { attrMult, canPay, orgsOfTpl, pay } from '../org/base';
import { collectCrews } from '../org/queries';
import { addOrgSlot, createOrgAt, report, seatHomelessOrg } from '../org/ops';
import { TickCtx } from './ctx';
import { makeOrder } from './plan';

/** 施工节奏：早盘要看得见进度（增量游戏的第一座房子不该让人等一整个游戏日），
    全工序 2 倍速；ETA 用同一个系数，浮条上的时间才不会和实际差一倍 */
export const BUILD_PACE = 2;

/** 常备军每多一座兵营多养两个班 */
export function growSquads(army: Org, n: number): void {
  let k = 1;
  while (army.slots[`squad${k}`]) k++;
  for (let i = 0; i < n; i++, k++) addOrgSlot(army, `squad${k}`);
}

function complete(s: GameState, ord: BuildOrder): void {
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
  const active = activePhases(ord);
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
    p.done = Math.min(p.vol, p.done + (crew.length * attrMult(crew, TRADE_ATTR[p.trade]) * mult * dt * BUILD_PACE) / active.length);
    if (p.done >= p.vol - EPS) {
      p.done = p.vol;
      p.finished = true;
    }
  }
  ord.done = ord.phases.reduce((a, p) => a + p.done, 0);
  if (ord.phases.every(p => p.finished)) {
    s.buildOrders.shift();
    complete(s, ord);
  }
}

/** 搭把手：一次点掉总工作量的 3%，每张单最多帮 30%——连点明显更快，不点也不亏太多 */
export const HELP_SHARE = 0.03;
export const HELP_CAP = 0.3;

export interface HandStatus {
  ok: boolean;
  /** 现在为什么搭不上手（ok 时为空串） */
  why: string;
  /** 这张单还能搭几下 */
  left: number;
}

export interface HandOut extends HandStatus {
  /** 这一下真正垫进去的工作量 */
  amount: number;
}

/** 在办环节＝没完成且依赖已满足的环节；施工与搭把手共用这一判据 */
export function activePhases(ord: BuildOrder): OrderPhase[] {
  return ord.phases.filter(p => !p.finished && p.deps.every(d => ord.phases.find(x => x.id === d)?.finished));
}

const totalWork = (ord: BuildOrder): number => ord.phases.reduce((a, p) => a + p.vol, 0);
/** 一下搭多少：按总工作量算，小单至少 0.5——点一下要看得见进度动 */
const handStep = (ord: BuildOrder): number => Math.max(0.5, HELP_SHARE * totalWork(ord));
const handsLeft = (ord: BuildOrder): number => {
  const step = handStep(ord);
  const budget = HELP_CAP * totalWork(ord) - (ord.helped ?? 0);
  return Math.max(0, Math.ceil(budget / step - EPS));
};

/** 这一下能落在哪些环节上：在办、已付料、有对应工种。缺料的环节不代付——等料就是等料 */
function openPhases(s: GameState, ord: BuildOrder): OrderPhase[] {
  const crews = collectCrews(s);
  return activePhases(ord).filter(p => p.paid && crews[p.trade].length > 0);
}

/** 帮不上时说清卡在哪：没人、缺料、工种不齐、正在备料 */
function handBlocked(s: GameState, ord: BuildOrder): string {
  const crews = collectCrews(s);
  if (!crews.carpenter.length && !crews.roofer.length && !crews.laborer.length) return '没人在施工——先派人上工';
  const active = activePhases(ord);
  if (!active.length) return '这道工序刚做完，等下一道';
  if (active.some(p => !p.paid && !canPay(s, p.cost))) return '缺料停着——先补料';
  if (active.every(p => !crews[p.trade].length)) return '工地上缺这个工种的人';
  return '正在备料，稍等';
}

/** 搭把手此刻能不能点、还能点几下（界面画按钮用） */
export function handStatus(s: GameState): HandStatus {
  const ord = s.buildOrders[0];
  if (!ord) return { ok: false, why: '现在没有在建的东西', left: 0 };
  const left = handsLeft(ord);
  if (left <= 0) return { ok: false, why: '这处已经帮得差不多了——剩下的交给施工队', left: 0 };
  if (!openPhases(s, ord).length) return { ok: false, why: handBlocked(s, ord), left };
  return { ok: true, why: '', left };
}

/** 搭把手：往在办环节里垫一小段工作量，累计不超过 HELP_CAP。
    不代付料款、不代替人——没开工的环节帮不上。返回这一下垫了多少、还能再搭几下。 */
export function lendHand(s: GameState): HandOut {
  const ord = s.buildOrders[0];
  if (!ord) return { ok: false, why: '现在没有在建的东西', left: 0, amount: 0 };
  const left0 = handsLeft(ord);
  if (left0 <= 0) return { ok: false, why: '这处已经帮得差不多了——剩下的交给施工队', left: 0, amount: 0 };
  const open = openPhases(s, ord);
  if (!open.length) return { ok: false, why: handBlocked(s, ord), left: left0, amount: 0 };
  const budget = HELP_CAP * totalWork(ord) - (ord.helped ?? 0);
  const each = Math.min(handStep(ord), budget) / open.length;
  let amount = 0;
  for (const p of open) {
    const add = Math.min(each, p.vol - p.done);
    if (add <= 0) continue;
    p.done += add;
    amount += add;
    if (p.done >= p.vol - EPS) {
      p.done = p.vol;
      p.finished = true;
    }
  }
  if (amount <= 0) return { ok: false, why: '这一小段已经做完，等下一道', left: left0, amount: 0 };
  ord.helped = (ord.helped ?? 0) + amount;
  ord.done = ord.phases.reduce((a, p) => a + p.done, 0);
  const finished = ord.phases.every(p => p.finished);
  if (finished) {
    s.buildOrders.shift();
    complete(s, ord);
  }
  return { ok: true, why: '', left: finished ? 0 : handsLeft(ord), amount };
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
