/* 供料接线——组织之间的「保底预留」合同，自动化阶梯的第二级：规则管一株，接线让两株咬合。
   仓库是全城共用的：接线不搬货，只在取料时给收货方锁一份——别家（含供货方自己）先扣掉这份预留，
   收货方自己不受限。同一份料多家预留时各按「扣掉别家预留」取用，不做先后排序（优先级/超量转出待后续）。
   口径见 docs/设计/系统/01-组织系统.md §4.7；碰撞点见 docs/项目/待办/放置小游戏核心循环重定位.md。 */

import { ITEMS, type ItemId } from '../catalog/items';
import { ORGS } from '../catalog/orgs';
import { TERRAIN } from '../catalog/terrain';
import type { GameState, Org, OrgWire } from '../state/types';
import { liveOrgs, resOf } from './base';

/** 预留档：10／20／40／80 件 */
export const WIRE_KEEPS: readonly number[] = [10, 20, 40, 80];

/** 收货方给某样料预留的默认档：中档 20，与默认库存目标同量级 */
export const WIRE_DEFAULT_KEEP = 20;

export const wiresOf = (org: Org): OrgWire[] => org.wires ?? [];

/** 本株工序吃得到的仓料（去重）——接线的候选只有这些，免得列一堆不相干的货 */
export function inputItemsOf(org: Org): ItemId[] {
  const out: ItemId[] = [];
  for (const st of ORGS[org.tpl].steps ?? []) {
    for (const bill of [st.inCity, st.altCity]) {
      if (!bill) continue;
      for (const id of Object.keys(bill) as ItemId[]) {
        if (ITEMS[id] && !out.includes(id)) out.push(id);
      }
    }
  }
  return out;
}

/** 这样料这株组织吃不吃 */
export const eatsItem = (org: Org, item: ItemId): boolean => inputItemsOf(org).includes(item);

/** 仓库里某种料，这个组织此刻动得了多少（扣掉施工与别家接线预留） */
export const freeOf = (s: GameState, held: Partial<Record<ItemId, number>>, id: ItemId): number =>
  Math.max(0, resOf(s, id) - (held[id] ?? 0));

/** 别家供料接线订走、本株取料时要让出的量（按料合计）。供货方不在册的接线不算数；
    收货方自己不受自己预留的限制（本函数只统计别家）。 */
export function wireHeldOf(s: GameState, org: Org): Partial<Record<ItemId, number>> {
  const held: Partial<Record<ItemId, number>> = {};
  for (const other of liveOrgs(s)) {
    if (other.id === org.id) continue;
    for (const w of other.wires ?? []) {
      if (!s.orgs[w.from] || !(w.keep > 0)) continue;
      held[w.item] = (held[w.item] ?? 0) + w.keep;
    }
  }
  return held;
}

/** 本株自己的产出（工序仓产出＋本株采集岗的地形产出），不含下辖——
    接线要签给真正干活的株，别把聚落/生产局这些沿子树汇总的上级列成供货方 */
export function ownOutputsOf(org: Org): Set<ItemId> {
  const out = new Set<ItemId>();
  const def = ORGS[org.tpl];
  for (const st of def.steps ?? []) {
    for (const id of Object.keys(st.outCity ?? {}) as ItemId[]) if (ITEMS[id]) out.add(id);
  }
  for (const sl of def.slots) {
    if (!sl.terrain) continue;
    for (const id of TERRAIN[sl.terrain].products) out.add(id);
  }
  return out;
}

/** 能供这样料的其他组织：自己真产这样料（含本株采集岗的地形产出，如伐木队供原木） */
export const suppliersOf = (s: GameState, org: Org, item: ItemId): Org[] =>
  Object.values(s.orgs).filter(o => o.id !== org.id && ownOutputsOf(o).has(item));

/** 一条接线指不指得着当前目录：收货方真吃这样料，供货方自己真产这样料，预留为正 */
export function wireValid(s: GameState, org: Org, w: OrgWire): boolean {
  if (!ITEMS[w.item] || !(w.keep > 0)) return false;
  if (w.from === org.id || !eatsItem(org, w.item)) return false;
  const from = s.orgs[w.from];
  return !!from && ownOutputsOf(from).has(w.item);
}
