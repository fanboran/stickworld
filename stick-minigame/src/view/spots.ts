/* 城镇各处的定位小工具——制品出自哪座建筑（跳字落在它门口）、施工单的进度与环节。
   生活模拟与视图合成共用，免得两边各记一张"谁产什么"的表。 */

import type { BuildingId } from '../core/catalog/buildings';
import type { ItemId } from '../core/catalog/items';
import type { BuildOrder, GameState } from '../core/state/types';
import type { Layout } from './layout';

/** 制品出自哪座建筑；没列的（产地货）挂仓库 */
const HOME: Partial<Record<ItemId, BuildingId>> = {
  lumber: 'sawmill', plank: 'sawmill', beam: 'sawmill', shingle: 'sawmill', door: 'sawmill', window: 'sawmill',
  charcoal: 'charcoal_kiln', ingot: 'smelter',
  nail: 'forge', plate: 'forge', spearhead: 'forge', arrowhead: 'forge', scale: 'forge', helm: 'forge', sword: 'forge',
  rope: 'woodshop', pole: 'woodshop', spear: 'woodshop', bow: 'woodshop', arrow: 'woodshop', shield: 'woodshop', cart: 'woodshop',
  thread: 'weavery', cloth: 'weavery', padded_armor: 'weavery', lamellar: 'weavery',
  potion: 'pharmacy',
};

/** 某类东西入库时，跳字该挂在街上的哪一点：产它的建筑门口，没有就挂仓库（再没有挂市政厅） */
export function homeSpot(s: GameState, item: ItemId, layout: Layout): { x: number; y: number } {
  const home = HOME[item];
  const key = home && s.buildings[home].length ? `${home}#0` : layout.byKey.has('warehouse#0') ? 'warehouse#0' : 'hall#0';
  const sp = layout.byKey.get(key);
  return sp ? { x: sp.x + sp.w / 2, y: 3.4 } : { x: 0, y: 3.4 };
}

type PhaseLike = { name: string; vol: number; done: number; waiting: boolean; finished: boolean };

/** 施工单的总进度 0~1 */
export const orderProgress = (o: BuildOrder): number => {
  const phases: PhaseLike[] = o.phases;
  const vol = phases.reduce((a, p) => a + p.vol, 0);
  return vol > 0 ? Math.min(1, phases.reduce((a, p) => a + Math.min(p.done, p.vol), 0) / vol) : 0;
};

/** 当前环节名 */
export const orderPhase = (o: BuildOrder): string => o.phases.find(p => !p.finished)?.name ?? '收尾';

/** 有环节在等料 */
export const orderWaiting = (o: BuildOrder): boolean => o.phases.some(p => p.waiting && !p.finished);
