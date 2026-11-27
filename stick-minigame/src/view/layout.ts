/* 城镇布局——把核心状态里的两条街翼摆成一条横版街景：市政厅居中，两翼向外长，街尾各留一个扩建位，
   再往外是产地（左边树林，右边耕地、矿洞）。位置只由状态决定：同一份状态永远摆成同一个样子，
   新建筑只会接在街尾，已有的不挪窝。 */

import { CITY_W, type BuildingId } from '../core/catalog/buildings';
import type { TerrainId } from '../core/catalog/terrain';
import type { GameState } from '../core/state/types';

/** 一格的宽（H）。民居 4 格、设施 8 格、市政厅 16 格 */
export const CELL = 0.8;
/** 相邻两座建筑之间、建筑与扩建位之间的缝（H） */
const GAP = 0.8;
/** 扩建位的宽（H）：够立牌子围木桩，盖起来的房子可以比它宽 */
const PLOT_W = 4;
/** 产地离街尾多远（H） */
const SITE_GAP = 1.6;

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
  const spots: Spot[] = [];
  const byKey = new Map<string, Spot>();
  const add = (sp: Spot): void => {
    spots.push(sp);
    byKey.set(sp.key, sp);
  };
  const hallW = CITY_W.hall * CELL;
  add({ key: 'hall#0', b: 'hall', idx: 0, x: -hallW / 2, w: hallW, side: 'hall' });

  let right = hallW / 2 + GAP;
  for (const c of s.cityRight) {
    const w = CITY_W[c.b] * CELL;
    add({ key: `${c.b}#${c.idx}`, b: c.b, idx: c.idx, x: right, w, side: 'right' });
    right += w + GAP;
  }
  add({ key: 'plot:right', b: 'plot', idx: -1, x: right, w: PLOT_W, side: 'right' });
  right += PLOT_W + SITE_GAP;
  const field = { x: right, w: 6 };
  right = field.x + field.w + SITE_GAP;
  const mine = { x: right, w: 6 };
  right = mine.x + mine.w + GAP;
  // 卫星建筑（矿洞口的卫星仓）接在矿洞右边，矿洞口自己不挪
  for (const c of s.citySat) {
    const w = CITY_W[c.b] * CELL;
    add({ key: `${c.b}#${c.idx}`, b: c.b, idx: c.idx, x: right, w, side: 'sat' });
    right += w + GAP;
  }
  const x1 = right + 2;

  let left = -hallW / 2 - GAP;
  for (const c of s.cityLeft) {
    const w = CITY_W[c.b] * CELL;
    left -= w;
    add({ key: `${c.b}#${c.idx}`, b: c.b, idx: c.idx, x: left, w, side: 'left' });
    left -= GAP;
  }
  left -= PLOT_W;
  add({ key: 'plot:left', b: 'plot', idx: -1, x: left, w: PLOT_W, side: 'left' });
  left -= SITE_GAP;
  const forest = { x: left - 14, w: 14 };

  spots.sort((a, b) => a.x - b.x);
  return { spots, byKey, sites: { forest, field, mine }, bounds: { x0: forest.x - 2, x1 } };
}
