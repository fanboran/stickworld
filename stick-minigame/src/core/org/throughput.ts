/* 吞吐与瓶颈——只读快照：这株组织按现在的在岗、设备、料与库存目标，每时能进多少、出多少，
   以及卡在哪一环。口径与模拟同源（sim/craft.ts、sim/gather.ts、org/queries.ts），但只算不写：
   不推进时间、不扣料、不借人，表现层可以每帧调用。
   这是"自动化管线"的第一层仪表：先让玩家看见机器怎么转，再谈规则槽与自动排产。 */

import { ITEMS, WIP_NAMES, type Bill, type ItemId, type WipId } from '../catalog/items';
import { BUILDINGS } from '../catalog/buildings';
import { HELPER_STEP, ORGS, type OrgTplId, type StepDef } from '../catalog/orgs';
import { TERRAIN, parsePileKey, pileKey } from '../catalog/terrain';
import type { GameState, Org, Person } from '../state/types';
import { EPS } from '../util/math';
import { attrMult, liveOrgs, mineCap, onDuty, orgActive, orgEquip, orgsOfTpl, resOf } from './base';
import { idlePeople } from './people';
import {
  ALL_PILES, WIP_CAP, catRoom, freeOf, hasInputs, heldForConstruction, itemCat, stepAtTarget, stepSlotId, wipOf,
} from './queries';

/** 卡点分类：缺人／缺设备／缺料／库存目标／库容；none＝在转 */
export type BindKind = 'staff' | 'equip' | 'input' | 'target' | 'store' | 'none';

/** 一条物料流：仓料或厂内半成品，按当前产能折算的每时量 */
export interface FlowLine {
  id: ItemId | WipId;
  name: string;
  perHour: number;
  /** 厂内半成品：只在坊内流转，不进仓库吞吐合计 */
  wip: boolean;
}

/** 一个工序岗或采集岗的吞吐行 */
export interface StepFlow {
  /** craft＝坊内工序；gather＝地形采集岗；dept＝生产局泛采集 */
  kind: 'craft' | 'gather' | 'dept';
  id: string;
  name: string;
  /** 对应的槽 id（采集岗与工序岗都是槽） */
  slot: string;
  /** 在岗人手（含并入这道工序的增益岗） */
  staff: number;
  /** 其中并入的增益岗人数 */
  helpers: number;
  /** 每时批次：craft 是工序批次，gather/dept 是主产出件数 */
  ratePerHour: number;
  /** craft：这道工序分到的产能份额（0~1） */
  share: number;
  inputs: FlowLine[];
  outputs: FlowLine[];
  bind: BindKind;
  /** 一句话说明卡点（在转时为空串） */
  detail: string;
}

export interface OrgBinding {
  step: string;
  name: string;
  bind: BindKind;
  detail: string;
}

export interface OrgThroughput {
  id: number;
  tpl: OrgTplId;
  name: string;
  /** 机构开工（必须岗都有人）——与 orgActive 同口径 */
  active: boolean;
  /** 参与采制的人手合计（不含行政/搬运/军事岗） */
  staff: number;
  /** 仓库物料每时投入（厂内半成品不计） */
  inPerHour: Bill;
  /** 每时产出（工序入库＋采集进场堆；厂内半成品不计） */
  outPerHour: Bill;
  steps: StepFlow[];
  /** 最要紧的卡点：缺人/缺设备/缺料/库容优先；只有库存目标时给第一条目标线 */
  binding: OrgBinding | null;
  /** 真正卡住的工序（不含库存目标歇线） */
  blocked: StepFlow[];
}

export interface OverviewBottleneck extends OrgBinding {
  org: number;
  orgName: string;
}

export interface ProductionOverview {
  /** 有采制岗的组织（按成立顺序，遍历稳定） */
  orgs: OrgThroughput[];
  /** 仓料每时投入合计 */
  inPerHour: Bill;
  /** 每时产出合计（含采集进场堆） */
  outPerHour: Bill;
  /** 其中采集直接进场堆的部分——还没过搬运这一关 */
  pilePerHour: Bill;
  /** 各组织真正卡住的工序（库存目标歇线不列） */
  bottlenecks: OverviewBottleneck[];
  /** 待业人数：缺人的第一手解法 */
  idle: number;
}

/** 与 sim/craft.ts 的 HELPER_BOOST 同口径：增益岗在编时该工序提速两成 */
const HELPER_BOOST = 1.2;

/** 与 sim/craft.ts 的 stepWeight 同口径：锯木坊按出材偏好偏重主料 */
function stepWeight(org: Org, st: StepDef): number {
  if (org.tpl === 'sawmill') {
    if (org.settings.yieldPref === '优先木材' && st.id === 'saw') return 2;
    if (org.settings.yieldPref === '优先木板' && st.id === 'plane') return 2;
  }
  return 1;
}

/** 与 sim/tick.ts 同口径：动员兵役下动员期间全城产率减半；常备兵役不受影响 */
function paceMult(s: GameState): number {
  const standing = orgsOfTpl(s, 'army').some(a => a.settings.conscription === '常备兵役');
  return s.army.mobilized.length > 0 && !standing ? 0.5 : 1;
}

const resLine = (id: ItemId, perHour: number): FlowLine => ({ id, name: ITEMS[id].name, perHour, wip: false });
const wipLine = (id: WipId, perHour: number): FlowLine => ({ id, name: WIP_NAMES[id], perHour, wip: true });

function addBill(bill: Bill, id: ItemId, n: number): void {
  if (n <= EPS) return;
  bill[id] = (bill[id] ?? 0) + n;
}

/** 设备名：以组织所驻建筑（或该模板的固定建筑）的软装表为准 */
function equipName(org: Org, id: string): string {
  const b = org.bldg?.b ?? ORGS[org.tpl].bldg;
  return (b ? BUILDINGS[b].interior.find(i => i.id === id)?.name : undefined) ?? id;
}

/** 产出名（库存目标说明用） */
const outNames = (st: StepDef): string =>
  Object.keys(st.outCity ?? {}).map(id => ITEMS[id as ItemId].name).join('、') || (st.wip ? WIP_NAMES[st.wip] : '');

/** 缺料说明：先看是不是让给施工了，再说真正缺的料 */
function inputDetail(s: GameState, org: Org, st: StepDef): string {
  const held = heldForConstruction(s, org, st);
  const miss: string[] = [];
  let heldBack = false;
  if (st.inCity) {
    for (const [id, n] of Object.entries(st.inCity)) {
      const item = id as ItemId;
      if (freeOf(s, held, item) + EPS >= (n ?? 0)) continue;
      if (resOf(s, item) + EPS >= (n ?? 0)) heldBack = true;
      else miss.push(ITEMS[item].name);
    }
  }
  if (st.wipIn && wipOf(s, org, st.wipIn) < 1 - EPS) {
    const altOk = !!st.altCity && Object.entries(st.altCity).every(
      ([id, n]) => freeOf(s, held, id as ItemId) + EPS >= (n ?? 0),
    );
    if (!altOk) miss.push(st.altCity ? `${WIP_NAMES[st.wipIn]}或替代料` : WIP_NAMES[st.wipIn]);
  }
  if (heldBack) return '料先让给施工';
  return miss.length ? `缺料：${miss.join('、')}` : '缺料';
}

/** 带替代料的工序先吃哪种：跟随指令面板，缺什么就退到另一种 */
function wipSource(s: GameState, org: Org, st: StepDef): 'city' | 'wip' {
  const held = heldForConstruction(s, org, st);
  const cityOk = !!st.altCity && Object.entries(st.altCity).every(
    ([id, n]) => freeOf(s, held, id as ItemId) + EPS >= (n ?? 0),
  );
  const wipOk = !!st.wipIn && wipOf(s, org, st.wipIn) >= 1 - EPS;
  const cityFirst = org.settings.punchInput === '铁锭优先';
  if (cityFirst) return cityOk ? 'city' : 'wip';
  return wipOk ? 'wip' : 'city';
}

/** 坊内工序：人手池、增益并入、设备/料/目标/库容逐道判 */
function craftRows(s: GameState, org: Org): StepFlow[] {
  const def = ORGS[org.tpl];
  const steps = def.steps ?? [];
  if (!steps.length) return [];
  const equip = orgEquip(s, org);
  const cells = steps.map((st, i) => ({
    st,
    i,
    workers: [...onDuty(s, org, stepSlotId(org, i))],
    helpers: 0,
    boost: 1,
    bind: 'none' as BindKind,
    detail: '',
    weight: 0,
  }));
  // 增益岗并入对应工序：自己也上手，且在编时该工序提速（与 sim/craft.ts 同序）
  for (const sl of def.slots) {
    const target = HELPER_STEP[sl.id];
    if (!target) continue;
    const i = steps.findIndex(st => st.id === target);
    if (i < 0) continue;
    const helpers = onDuty(s, org, sl.id);
    if (!helpers.length) continue;
    cells[i].workers.push(...helpers);
    cells[i].helpers += helpers.length;
    cells[i].boost *= HELPER_BOOST;
  }
  const everyone: Person[] = cells.flatMap(c => c.workers);
  const pool = s.knobs.craft * attrMult(everyone, 'cft') * everyone.length * paceMult(s);
  for (const c of cells) {
    const { st } = c;
    if (!c.workers.length) {
      c.bind = 'staff';
      c.detail = '缺人：这一岗没人上工';
      continue;
    }
    if (st.equip && !equip.has(st.equip)) {
      c.bind = 'equip';
      c.detail = org.bldg ? `缺设备：${equipName(org, st.equip)}` : `无工作场所：缺${equipName(org, st.equip)}`;
      continue;
    }
    if (stepAtTarget(s, org, st)) {
      c.bind = 'target';
      c.detail = `库存目标已到：${outNames(st)}`;
      continue;
    }
    if (!hasInputs(s, org, st)) {
      c.bind = 'input';
      c.detail = inputDetail(s, org, st);
      continue;
    }
    if (st.wip && wipOf(s, org, st.wip) >= WIP_CAP - EPS) {
      c.bind = 'store';
      c.detail = `半成品仓满：${WIP_NAMES[st.wip]}`;
      continue;
    }
    if (st.outCity) {
      const full = Object.keys(st.outCity).filter(id => catRoom(s, itemCat(id as ItemId)) <= EPS);
      if (full.length) {
        c.bind = 'store';
        c.detail = `库容满：${full.map(id => ITEMS[id as ItemId].name).join('、')}`;
        continue;
      }
    }
    c.weight = c.workers.length * stepWeight(org, st);
  }
  const wSum = cells.reduce((a, c) => a + c.weight, 0);
  return cells.map((c): StepFlow => {
    const share = wSum > EPS ? c.weight / wSum : 0;
    const rate = c.bind === 'none' ? pool * share * c.boost : 0;
    const inputs: FlowLine[] = [];
    if (c.st.inCity) {
      for (const [id, n] of Object.entries(c.st.inCity)) inputs.push(resLine(id as ItemId, rate * (n ?? 0)));
    }
    if (c.st.wipIn) {
      if (wipSource(s, org, c.st) === 'city' && c.st.altCity) {
        for (const [id, n] of Object.entries(c.st.altCity)) inputs.push(resLine(id as ItemId, rate * (n ?? 0)));
      } else {
        inputs.push(wipLine(c.st.wipIn, rate));
      }
    }
    const outputs: FlowLine[] = [];
    if (c.st.wip) outputs.push(wipLine(c.st.wip, rate));
    if (c.st.outCity) {
      for (const [id, n] of Object.entries(c.st.outCity)) outputs.push(resLine(id as ItemId, rate * (n ?? 0)));
    }
    return {
      kind: 'craft', id: c.st.id, name: c.st.name, slot: stepSlotId(org, c.i),
      staff: c.workers.length, helpers: c.helpers, ratePerHour: rate, share, inputs, outputs,
      bind: c.bind, detail: c.detail,
    };
  });
}

/** 地形采集岗：采集速率 × 力气 × 人数；工具架/提升岗提速；矿场堆满停采 */
function gatherRows(s: GameState, org: Org): StepFlow[] {
  const def = ORGS[org.tpl];
  const work = def.slots.filter(sl => sl.terrain);
  if (!work.length) return [];
  const equip = orgEquip(s, org);
  const toolUp = equip.has('tool_rack') ? 1.25 : 1;
  const hoistUp = def.slots.some(sl => sl.id === 'hoist') && orgActive(s, org) && onDuty(s, org, 'hoist').length > 0 ? 1.25 : 1;
  const cap = mineCap(s);
  return work.map((sl): StepFlow => {
    const crew = onDuty(s, org, sl.id);
    const terrain = TERRAIN[sl.terrain!];
    let bind: BindKind = 'none';
    let detail = '';
    if (!crew.length) {
      bind = 'staff';
      detail = '缺人：这一岗没人上工';
    } else if (terrain.capped && terrain.products.some(id => (s.piles[pileKey(terrain.id, id)] ?? 0) >= cap - EPS)) {
      bind = 'store';
      detail = '卫星堆满·停采';
    }
    const amount = bind === 'none'
      ? (sl.gatherRate ?? s.knobs.gather) * toolUp * hoistUp * crew.length * attrMult(crew, 'str') * paceMult(s)
      : 0;
    const outputs = terrain.products.map(id => resLine(id, amount));
    if (sl.terrain === 'field') outputs.push(resLine('thatch', amount * 0.5));
    return {
      kind: 'gather', id: sl.id, name: sl.name, slot: sl.id, staff: crew.length, helpers: 0,
      ratePerHour: amount, share: 0, inputs: [], outputs, bind, detail,
    };
  });
}

/** 收货开关：茅草跟农作物同堆同运（与 sim/notify.ts 同口径） */
function intakeOn(s: GameState, item: ItemId): boolean {
  if (s.intake[item] !== undefined) return s.intake[item] === true;
  return item === 'thatch' ? intakeOn(s, 'crop') : true;
}

/** 生产局「采集」槽的泛采集：各产地平摊，收货关着的产地不出（与 sim/gather.ts 同口径） */
function deptGatherRows(s: GameState, org: Org): StepFlow[] {
  if (org.tpl !== 'prod_bureau') return [];
  const crew = onDuty(s, org, 'gather');
  const keys = ALL_PILES.filter(k => {
    const { terrain, item } = parsePileKey(k);
    return (terrain !== 'field' || item === 'crop') && intakeOn(s, item);
  });
  let bind: BindKind = 'none';
  let detail = '';
  if (!crew.length) {
    bind = 'staff';
    detail = '缺人：这一岗没人上工';
  } else if (!keys.length) {
    bind = 'input';
    detail = '收货开关全关，采了没去处';
  }
  const each = bind === 'none'
    ? (s.knobs.deptGather * crew.length * attrMult(crew, 'str') * paceMult(s)) / keys.length
    : 0;
  const outputs: FlowLine[] = bind === 'none'
    ? keys.map(k => resLine(parsePileKey(k).item, each))
    : [];
  if (bind === 'none' && keys.some(k => parsePileKey(k).terrain === 'field')) {
    outputs.push(resLine('thatch', each * 0.5));
  }
  return [{
    kind: 'dept', id: 'gather', name: '采集', slot: 'gather', staff: crew.length, helpers: 0,
    ratePerHour: each, share: 0, inputs: [], outputs, bind, detail,
  }];
}

/** 一株组织的吞吐快照：有采制岗才出数，纯行政/军事组织返回空行 */
export function orgThroughput(s: GameState, org: Org): OrgThroughput {
  const rows = [...craftRows(s, org), ...gatherRows(s, org), ...deptGatherRows(s, org)];
  const inPerHour: Bill = {};
  const outPerHour: Bill = {};
  let staff = 0;
  for (const r of rows) {
    staff += r.staff;
    for (const l of r.inputs) if (!l.wip) addBill(inPerHour, l.id as ItemId, l.perHour);
    for (const l of r.outputs) if (!l.wip) addBill(outPerHour, l.id as ItemId, l.perHour);
  }
  const blocked = rows.filter(r => r.bind !== 'none' && r.bind !== 'target');
  // 门面先说"正在干的人被什么卡住"；没人上工的岗只是空位，排在有人的卡点之后
  const staffed = rows.filter(r => r.staff > 0);
  const hard = staffed.filter(r => r.bind !== 'none' && r.bind !== 'target');
  const target = staffed.find(r => r.bind === 'target');
  const vacant = rows.find(r => r.bind === 'staff');
  const pick = hard[0] ?? target ?? (staffed.length ? undefined : vacant);
  const binding: OrgBinding | null = pick
    ? { step: pick.id, name: pick.name, bind: pick.bind, detail: pick.detail }
    : null;
  return {
    id: org.id, tpl: org.tpl, name: org.name, active: orgActive(s, org),
    staff, inPerHour, outPerHour, steps: rows, binding, blocked,
  };
}

/** 全城生产总览：各株吞吐、仓料总投入产出、采集进场堆部分、卡点清单与待业人数 */
export function productionOverview(s: GameState): ProductionOverview {
  const orgs = liveOrgs(s).map(o => orgThroughput(s, o)).filter(o => o.steps.length > 0);
  const inPerHour: Bill = {};
  const outPerHour: Bill = {};
  const pilePerHour: Bill = {};
  const bottlenecks: OverviewBottleneck[] = [];
  for (const o of orgs) {
    for (const [id, n] of Object.entries(o.inPerHour)) addBill(inPerHour, id as ItemId, n ?? 0);
    for (const [id, n] of Object.entries(o.outPerHour)) addBill(outPerHour, id as ItemId, n ?? 0);
    for (const r of o.steps) {
      if (r.kind === 'craft') continue;
      for (const l of r.outputs) if (!l.wip) addBill(pilePerHour, l.id as ItemId, l.perHour);
    }
    for (const b of o.blocked) {
      // 全株没人上工时各工序都是同一个"缺人"，只报一条；有人在转时只报有人的卡点
      if (o.staff === 0) {
        if (b !== o.blocked[0]) continue;
      } else if (b.staff === 0) continue;
      bottlenecks.push({ org: o.id, orgName: o.name, step: b.id, name: b.name, bind: b.bind, detail: b.detail });
    }
  }
  return { orgs, inPerHour, outPerHour, pilePerHour, bottlenecks, idle: idlePeople(s).length };
}
