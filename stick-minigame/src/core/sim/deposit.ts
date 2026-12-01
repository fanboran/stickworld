/* 按上限入库——缴获、纳贡这类"账面直达"的进料统一走这里。
   基础原料（含茅草，与搬运同口径）受单品入库上限 knobs.rawCap 约束：超出部分不入库，
   只在真的溢出时报一句呈报；铁锭、木板这类工序产物不受此限。
   正常搬运自算分类余量与单品上限（haul.ts），不走这里。 */

import { ITEMS, type ItemId } from '../catalog/items';
import type { GameState } from '../state/types';
import { notePeak, resOf } from '../org/base';
import { report } from '../org/ops';
import { EPS } from '../util/math';

/** 这件货受单品入库上限管吗：基础原料与茅草（茅草与农作物同堆同运） */
export const rawCapped = (id: ItemId): boolean => ITEMS[id].cat === 'basic' || id === 'thatch';

/** 按上限入库：返回真正入账的数量。溢出部分不写账，只有溢出时发一句呈报。
    无上限的货（mat/prod）整笔入账，与直接写 s.res 同口径。 */
export function addCappedRes(s: GameState, id: ItemId, amount: number): number {
  if (!(amount > 0)) return 0;
  const room = rawCapped(id) ? Math.max(0, s.knobs.rawCap - resOf(s, id)) : Number.POSITIVE_INFINITY;
  const got = Math.min(amount, room);
  if (got > EPS) {
    s.res[id] = resOf(s, id) + got;
    notePeak(s, id);
  }
  const lost = amount - got;
  if (lost > EPS) report(s, `${ITEMS[id].name}库满，${Math.max(1, Math.round(lost))} 没装下`, 'warn');
  return got > EPS ? got : 0;
}
