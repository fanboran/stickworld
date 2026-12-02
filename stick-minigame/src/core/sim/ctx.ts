/* 一拍的上下文——模拟各系统共用的"本拍临时账"：流速、通报状态、被借走的人、在路上的借调。
   每拍开头新建、拍完即弃，不进存档。库存/场地堆/半成品的增减一律走这里的 add*，流速才记得全。 */

import type { ItemId, WipId } from '../catalog/items';
import type { GameState, Org, Person } from '../state/types';
import { notePeak, onDuty } from '../org/base';

/** 借调：谁、从哪个岗、被借去做什么（表现层据此画小人跑动） */
export interface Borrow {
  org: number;
  slot: string;
  pid: number;
  /** 去向：'hall'＝去市政厅报信；其余为去帮工的工序 id */
  to: string;
}

export interface TickCtx {
  s: GameState;
  dt: number;
  /** 全城节拍倍率（动员减产时 0.5） */
  mult: number;
  /** 各路流速（每时），键："res|log"、"pile|forest|log"、"wip|7|molten" */
  flow: Record<string, number>;
  /** 本拍已通报的组织 id */
  notified: Set<number>;
  /** "orgId|slotId" → 本拍被借走的人数 */
  away: Record<string, number>;
  /** 本拍的借调记录 */
  borrows: Borrow[];
}

export function beginTick(s: GameState, dt: number, mult: number): TickCtx {
  return { s, dt, mult, flow: {}, notified: new Set(), away: {}, borrows: [] };
}

function flow(ctx: TickCtx, key: string, delta: number): void {
  ctx.flow[key] = (ctx.flow[key] ?? 0) + delta / ctx.dt;
}

/** 在岗且没被借走的人（借调先记账的系统排在前面跑，被借走的人本拍不产出） */
export function present(ctx: TickCtx, org: Org, slotId: string): Person[] {
  const list = onDuty(ctx.s, org, slotId);
  const n = ctx.away[`${org.id}|${slotId}`] ?? 0;
  return n > 0 ? list.slice(0, Math.max(0, list.length - n)) : list;
}

export function borrow(ctx: TickCtx, b: Borrow): void {
  ctx.borrows.push(b);
  const key = `${b.org}|${b.slot}`;
  ctx.away[key] = (ctx.away[key] ?? 0) + 1;
}

/** 仓库库存增减（不负责容量/非负检查——调用方先算好转多少） */
export function addRes(ctx: TickCtx, item: ItemId, delta: number): void {
  ctx.s.res[item] = (ctx.s.res[item] ?? 0) + delta;
  if (delta > 0) notePeak(ctx.s, item);
  flow(ctx, `res|${item}`, delta);
}

export function addPile(ctx: TickCtx, key: string, delta: number): void {
  ctx.s.piles[key] = (ctx.s.piles[key] ?? 0) + delta;
  flow(ctx, `pile|${key}`, delta);
}

export function addWip(ctx: TickCtx, orgId: number, id: WipId, delta: number): void {
  const w = (ctx.s.wip[orgId] ??= {});
  w[id] = (w[id] ?? 0) + delta;
  flow(ctx, `wip|${orgId}|${id}`, delta);
}

/** 一拍结束后把流速写回状态（表现层平滑显示用）；本拍没动的键清零 */
export function commitRates(ctx: TickCtx): void {
  const r = ctx.s.rates;
  for (const k of Object.keys(r)) {
    if (!(k in ctx.flow)) delete r[k];
  }
  Object.assign(r, ctx.flow);
}
