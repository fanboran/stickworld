/* 施工计划——把"建一座 X"展开成带工种、工作量、料单与依赖的环节链（结构工作量制）。
   环节定义在目录（PHASE_LIB/FORM_PHASES），这里只负责按建筑形制与体量折算。 */

import {
  BUILDINGS, BUILDING_IDS, CITY_W, FORM_PHASES, PHASE_DEPS, PHASE_LIB,
  type BuildingId, type TradeId, unitOf,
} from '../catalog/buildings';
import type { Bill } from '../catalog/items';
import type { BuildOrder, GameState, OrderKind, OrderPhase } from '../state/types';
import { EPS } from '../util/math';
import { hallSlotStaffed, interiorRoom } from '../org/queries';
import { streetRoom } from '../street';

export interface PlanPhase {
  id: string;
  name: string;
  trade: TradeId;
  /** 工作量（结构量） */
  vol: number;
  cost: Bill;
  deps: string[];
}

/** 可新建的建筑（市政厅不可再建；仓库可继续加建） */
export const BUILDABLE: readonly BuildingId[] = BUILDING_IDS.filter(b => b !== 'hall');

/** 新建：形制决定环节集合；架级环节换料；建筑级料单覆盖（patch）最后说话 */
export function planShell(b: BuildingId): PlanPhase[] {
  const def = BUILDINGS[b];
  const unit = unitOf(b);
  const out: PlanPhase[] = [];
  for (const id of FORM_PHASES[def.form]) {
    const lib = PHASE_LIB[id];
    const cost = def.patch?.[id]?.cost ?? lib.cost;
    out.push({
      id,
      name: lib.name,
      trade: lib.trade,
      vol: lib.vol * unit,
      cost: { ...cost },
      deps: [...PHASE_DEPS[id]],
    });
  }
  return out;
}

/** 加层：对既有建筑的六环节（拆顶期房屋无顶） */
export function planFloor(b: BuildingId): PlanPhase[] {
  const unit = unitOf(b);
  const framed = BUILDINGS[b].form === 'framed';
  // 料按体量折算，至少一件
  const sc = (n: number): number => Math.max(1, Math.round(n * unit));
  return [
    { id: 'strip_roof', name: '拆旧顶', trade: 'laborer', vol: 2 * unit, cost: {}, deps: [] },
    { id: 'raise_frame', name: '接柱立架', trade: 'carpenter', vol: 3 * unit, cost: { log: sc(2), beam: sc(1) }, deps: ['strip_roof'] },
    { id: 'lay_floor', name: '架楼板', trade: 'carpenter', vol: 2 * unit, cost: { beam: sc(1), plank: sc(2) }, deps: ['raise_frame'] },
    { id: 'upper_walls', name: '上层墙', trade: 'carpenter', vol: 3 * unit, cost: framed ? { plank: sc(2) } : { log: sc(2) }, deps: ['lay_floor'] },
    { id: 'stairs', name: '楼梯', trade: 'carpenter', vol: 2 * unit, cost: { plank: sc(1) }, deps: ['lay_floor'] },
    { id: 'new_roof', name: '盖新顶', trade: 'roofer', vol: 3 * unit, cost: framed ? { shingle: sc(2) } : { thatch: sc(2) }, deps: ['upper_walls', 'stairs'] },
  ];
}

/** 软装：一道安装环节，小工活 */
export function planInterior(b: BuildingId, item: string): PlanPhase[] {
  const d = BUILDINGS[b].interior.find(i => i.id === item);
  if (!d) return [];
  return [{ id: 'install', name: '安装', trade: 'laborer', vol: d.work * unitOf(b), cost: { ...d.cost }, deps: [] }];
}

const planOf = (kind: OrderKind, b: BuildingId, item: string): PlanPhase[] =>
  kind === 'shell' ? planShell(b) : kind === 'floor' ? planFloor(b) : planInterior(b, item);

/** 总工作量与总料单——报价条用 */
export function planTotal(kind: OrderKind, b: BuildingId, item = ''): { vol: number; cost: Bill } {
  const cost: Bill = {};
  let vol = 0;
  for (const p of planOf(kind, b, item)) {
    vol += p.vol;
    for (const [id, n] of Object.entries(p.cost)) cost[id as keyof Bill] = (cost[id as keyof Bill] ?? 0) + (n ?? 0);
  }
  return { vol, cost };
}

/** 这张施工单被什么卡住；返回 null 即可排队。料不查——各环节开工时才付料，缺料只是停工等料。
    side 只对新建有意义：街面放不下就不接单（排队中的同翼单也占着街面）。 */
export function buildBlocked(s: GameState, kind: OrderKind, b: BuildingId, item = '', idx = -1, side?: 'left' | 'right' | 'sat'): string | null {
  const def = BUILDINGS[b];
  if (!def) return '没有这种建筑';
  // 建造归市政厅生产槽的占用者汇报：生产岗空着，没人接这张单
  if (b !== 'hall' && !hallSlotStaffed(s, 'prod')) return '生产岗空岗';
  if (kind === 'shell') {
    if (b === 'hall') return '市政厅不能再建';
    if (s.buildOrders.some(o => o.b === b)) return `${def.name}已在施工队列里`;
    if (side === 'sat' && b !== 'warehouse') return '矿场侧只接仓库——把仓建在矿洞口';
    if (side && side !== 'sat' && streetRoom(s, side) + EPS < CITY_W[b]) {
      return `${side === 'left' ? '左街' : '右街'}街面满了——先拓街或拆一座`;
    }
    return null;
  }
  const inst = s.buildings[b][idx];
  if (!inst) return '没有这座建筑';
  if (s.buildOrders.some(o => o.b === b && o.idx === idx)) return '这座建筑已在施工队列里';
  if (kind === 'floor') {
    if (inst.storeys >= def.floors) return '层数已到顶';
    return null;
  }
  const d = def.interior.find(i => i.id === item);
  if (!d) return `${def.name}没有这件软装`;
  if (inst.interior[item]) return '已经装过了';
  if (interiorRoom(b, inst) + EPS < d.w) return '室内格宽不够——先加层';
  return null;
}

export function makeOrder(kind: OrderKind, b: BuildingId, item: string, idx: number, side: 'left' | 'right' | 'sat'): BuildOrder {
  const phases: OrderPhase[] = planOf(kind, b, item).map(p => ({
    id: p.id,
    name: p.name,
    trade: p.trade,
    vol: p.vol,
    cost: { ...p.cost },
    deps: [...p.deps],
    done: 0,
    finished: false,
    paid: false,
    waiting: false,
  }));
  return {
    kind,
    b,
    item,
    idx,
    side,
    vol: phases.reduce((a, p) => a + p.vol, 0),
    done: 0,
    helped: 0,
    phases,
  };
}
