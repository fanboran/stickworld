/* 门口货堆——坊里的产出先堆在自家门口，运输队来收才进仓。
   这样"作坊盖在哪"第一次有了代价：离最近仓库越远，运输队一趟越久，货堆越容易满，产线就停。
   这里只管这一小片缓冲的读写与容量，运距在 core/street.ts，搬运在 sim/haul.ts。 */

import type { ItemId } from '../catalog/items';
import type { BuildingInst, GameState, Org } from '../state/types';

/** 每座建筑门口能堆多少件（不论品种，共用一个坪） */
export const OUT_CAP = 40;

export function outTotal(inst: BuildingInst | undefined): number {
  if (!inst?.out) return 0;
  let n = 0;
  for (const v of Object.values(inst.out)) n += v ?? 0;
  return n;
}

export const outItem = (inst: BuildingInst | undefined, id: ItemId): number => inst?.out?.[id] ?? 0;

/** 门口还能收几件（共用坪）；不限返回 Infinity */
export const outRoom = (inst: BuildingInst | undefined): number =>
  inst ? Math.max(0, OUT_CAP - outTotal(inst)) : Number.POSITIVE_INFINITY;

export function outAdd(inst: BuildingInst, id: ItemId, n: number): void {
  if (n <= 0) return;
  if (!inst.out) inst.out = {};
  inst.out[id] = (inst.out[id] ?? 0) + n;
}

/** 搬走：只减到 0，不留浮点残渣 */
export function outTake(inst: BuildingInst, id: ItemId, n: number): number {
  if (!inst.out) return 0;
  const have = inst.out[id] ?? 0;
  const take = Math.min(have, Math.max(0, n));
  if (take <= 0) return 0;
  const left = have - take;
  if (left > 1e-6) inst.out[id] = left;
  else delete inst.out[id];
  return take;
}

/** 组织驻的那座建筑的门口货堆；无驻址视为没有缓冲 */
export function outOfOrg(s: GameState, org: Org): Partial<Record<ItemId, number>> {
  const at = org.bldg;
  return at ? (s.buildings[at.b]?.[at.idx]?.out ?? {}) : {};
}

export const outTotalOfOrg = (s: GameState, org: Org): number => {
  const at = org.bldg;
  return at ? outTotal(s.buildings[at.b]?.[at.idx]) : 0;
};

/** 组织驻址的门口货堆满了没有 */
export function outFullOfOrg(s: GameState, org: Org): boolean {
  const at = org.bldg;
  if (!at) return false;
  const inst = s.buildings[at.b]?.[at.idx];
  return !!inst && outTotal(inst) >= OUT_CAP - 1e-6;
}
