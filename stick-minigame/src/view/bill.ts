/* 料单一行——要什么、要多少、仓里有多少。建筑面板与组织卡共用。 */

import { ITEMS, type ItemId } from '../core/catalog/items';
import { resOf } from '../core/org/base';
import type { GameState } from '../core/state/types';

export const bill = (s: GameState, cost: Partial<Record<ItemId, number>>) =>
  Object.entries(cost).map(([id, need]) => ({
    id: id as ItemId,
    name: ITEMS[id as ItemId].name,
    need: need ?? 0,
    have: Math.floor(resOf(s, id as ItemId)),
  }));
