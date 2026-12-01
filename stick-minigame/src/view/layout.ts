/* 城镇布局——把核心街面（core/street.ts，单位格）换成场景坐标（单位 H）：
   市政厅居中，两翼向外长，街尾各留一个扩建位，再往外是产地（左边树林，右边耕地、矿洞）。
   位置只由状态决定：同一份状态永远摆成同一个样子；新建筑接在街尾，已有的不挪窝。
   排序与占宽的唯一真相源在核心——这里只乘 CELL，不再自己排一遍。 */

import type { BuildingId } from '../core/catalog/buildings';
import type { TerrainId } from '../core/catalog/terrain';
import type { GameState } from '../core/state/types';
import { streetOf } from '../core/street';

/** 一格的宽（H）。民居 4 格、设施 8 格、市政厅 16 格 */
export const CELL = 0.8;

export type SpotSide = 'hall' | 'left' | 'right' | 'sat';

export interface Spot {
  /** `${建筑}#${下标}`；扩建位是 `plot:${side}` */
  key: string;
  b: BuildingId | 'plot';
  idx: number;
  /** 左边缘与占地宽 */
  x: number;
  w: number;
  side: SpotSide;
}

export interface Layout {
  /** 从左到右 */
  spots: Spot[];
  byKey: Map<string, Spot>;
  sites: Record<TerrainId, { x: number; w: number }>;
  bounds: { x0: number; x1: number };
}

export function layoutTown(s: GameState): Layout {
  const st = streetOf(s);
  const spots: Spot[] = st.spans.map(sp => ({
    key: sp.key,
    b: sp.b,
    idx: sp.idx,
    x: sp.x * CELL,
    w: sp.w * CELL,
    side: sp.side,
  }));
  spots.sort((a, b) => a.x - b.x);
  const byKey = new Map(spots.map(sp => [sp.key, sp]));
  const sites: Record<TerrainId, { x: number; w: number }> = {
    forest: { x: st.sites.forest.x * CELL, w: st.sites.forest.w * CELL },
    field: { x: st.sites.field.x * CELL, w: st.sites.field.w * CELL },
    mine: { x: st.sites.mine.x * CELL, w: st.sites.mine.w * CELL },
  };
  const minX = Math.min(...spots.map(sp => sp.x), sites.forest.x);
  const maxX = Math.max(...spots.map(sp => sp.x + sp.w), sites.mine.x + sites.mine.w);
  return { spots, byKey, sites, bounds: { x0: minX - 2, x1: maxX + 2 } };
}
