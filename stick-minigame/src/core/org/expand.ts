/* 组织扩岗——给一株已经在转的组织加一层班组：所有 homog 岗各多一个坑位，产出随人手长。
   这是城市长线的主要"再买一个"：岗位不是固定的，有钱料就能把同一株组织的编制一层层加上去，
   每层比上一层贵。总坊不直接扩岗，扩它的下辖单株；市政厅不扩。 */

import type { Bill } from '../catalog/items';
import { ORGS } from '../catalog/orgs';
import type { GameState, Org } from '../state/types';
import { fail, ok, type Result } from '../util/result';
import { canPay, pay } from './base';
import { report } from './ops';

/** 一株组织最多加几层班组 */
export const SHIFT_MAX = 10;

/** 加下一层班组要的料：随层数线性涨——越往上越贵，但始终够得着。
    只用锯材不用铁件：扩岗是长线里最频繁的"再买一个"，不能每层都卡在铁钉上。 */
export function shiftCost(org: Org): Bill {
  const lv = org.capLv ?? 0;
  return { lumber: 6 + 3 * lv, plank: 3 + 2 * lv };
}

/** 这株能不能扩岗；不能时给一句原因 */
export function expandBlocked(s: GameState, org: Org): string | null {
  if (org.hall) return '市政厅不扩岗';
  if (org.tpl === 'army' || org.tpl === 'squad') return '军籍按班编制，不扩岗';
  if (ORGS[org.tpl]?.middle) return '总坊不直接扩岗——扩它的下辖单株';
  if (!ORGS[org.tpl]?.slots.some(sl => sl.step !== undefined || sl.homog)) return '这株没有可加的班组岗';
  if ((org.capLv ?? 0) >= SHIFT_MAX) return '已经满编';
  if (!canPay(s, shiftCost(org))) return '料不齐';
  return null;
}

/** 扩一层班组：扣料、层数 +1。之后新坑位由 slotCap 自然出现，等人来坐 */
export function expandOrg(s: GameState, orgId: number): Result {
  const org = s.orgs[orgId];
  if (!org) return fail('没有这个组织');
  const why = expandBlocked(s, org);
  if (why) return fail(why);
  pay(s, shiftCost(org));
  org.capLv = (org.capLv ?? 0) + 1;
  report(s, `扩岗·${org.name} 第 ${org.capLv} 班`, 'good');
  return ok;
}
