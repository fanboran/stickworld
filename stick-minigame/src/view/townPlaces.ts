/* 城镇里"站得下的范围"——每个小人被派到哪一类地方、那类地方在街上的坐标范围。
   y 是离墙脚线往街面方向的前后位置：建筑门口是一条活儿线（贴着墙脚），产地是一片开阔地（一直铺到街沿）。 */

import type { ItemId } from '../core/catalog/items';
import { parsePileKey, type TerrainId } from '../core/catalog/terrain';
import type { GameState } from '../core/state/types';
import type { Layout } from './layout';

export type Place =
  | { kind: 'site'; terrain: TerrainId }
  | { kind: 'spot'; key: string }
  | { kind: 'hall' }
  | { kind: 'wander' }
  | { kind: 'haul' };

export interface Area {
  x0: number;
  x1: number;
  y0: number;
  y1: number;
}

/** 市政厅门前两侧的空场 */
export const hallArea = (layout: Layout): Area => {
  const hall = layout.byKey.get('hall#0');
  return hall ? { x0: hall.x - 2.5, x1: hall.x + hall.w + 2.5, y0: 0.2, y1: 2.8 } : { x0: -8, x1: 8, y0: 0.2, y1: 2.8 };
};

export const areaOf = (place: Place, layout: Layout): Area => {
  switch (place.kind) {
    case 'site': {
      const st = layout.sites[place.terrain];
      return { x0: st.x + 0.8, x1: st.x + st.w - 0.8, y0: 0.4, y1: 2.8 };
    }
    case 'spot': {
      // 建筑门口一条活儿线；找不到这一格就回市政厅前
      const sp = layout.byKey.get(place.key);
      return sp ? { x0: sp.x + 0.3, x1: sp.x + sp.w - 0.3, y0: 0.15, y1: 1.4 } : hallArea(layout);
    }
    case 'hall':
      return hallArea(layout);
    default: {
      // 整条街：两个扩建位之间
      const l = layout.byKey.get('plot:left');
      const r = layout.byKey.get('plot:right');
      return { x0: (l?.x ?? -12) + 1, x1: (r?.x ?? 12) + (r?.w ?? 0) - 1, y0: 0.2, y1: 2.8 };
    }
  }
};

export const pointIn = (area: Area, rnd: () => number): [number, number] => [
  area.x0 + rnd() * (area.x1 - area.x0),
  area.y0 + rnd() * (area.y1 - area.y0),
];

/** 搬运工去哪产地拉货：场地堆里货最多的那处 */
export const bestPile = (s: GameState): { terrain: TerrainId; item: ItemId } | null => {
  let best: { terrain: TerrainId; item: ItemId } | null = null;
  let most = 0.5;
  for (const [key, v] of Object.entries(s.piles)) {
    if (v <= most) continue;
    const { terrain, item } = parsePileKey(key);
    most = v;
    best = { terrain, item };
  }
  return best;
};
