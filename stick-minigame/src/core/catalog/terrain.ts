/* 自然地形（城市自带；采集需要对应地形在场）。产地三态（05 §四＋裁决 23/24）：
   树林＝不可到达——产出仍进场堆待运，堆不设上限；
   矿洞＝卫星城——唯一堆容有限（40＋卫星仓）的唯一可建卫星仓处；
   耕地＝主城内。三线产出都进场地堆，都要搬运工搬回。 */

import type { ItemId } from './items';

export type TerrainId = 'forest' | 'mine' | 'field';

export interface TerrainDef {
  id: TerrainId;
  name: string;
  products: readonly ItemId[];
  /** 场地堆是否有容量上限（矿洞有，其余无限） */
  capped: boolean;
  /** 运距物理折算：有卫星仓集中短驳 ×1，无仓远背 ×0.6；主城侧的线 ×1 */
  far: boolean;
}

export const TERRAIN_IDS: readonly TerrainId[] = ['forest', 'mine', 'field'];

export const TERRAIN: Record<TerrainId, TerrainDef> = {
  forest: { id: 'forest', name: '树林', products: ['log'], capped: false, far: false },
  mine:   { id: 'mine', name: '矿洞', products: ['iron_ore'], capped: true, far: true },
  field:  { id: 'field', name: '耕地', products: ['crop'], capped: false, far: false },
};

/** 场地堆键："地形|物品"（耕地另有副产茅草堆） */
export const pileKey = (t: TerrainId, item: ItemId): string => `${t}|${item}`;

export function parsePileKey(key: string): { terrain: TerrainId; item: ItemId } {
  const i = key.indexOf('|');
  return { terrain: key.slice(0, i) as TerrainId, item: key.slice(i + 1) as ItemId };
}
