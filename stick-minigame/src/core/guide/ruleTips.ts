/* 规则类提示——门口货堆到半满时，教玩家搭第一条规则：给堆得最多的那件货定个低配额（只算仓里），
   把往仓里的供货压在 10 件：运输队把门口收进仓、仓里过线后这道工序就歇，等下游用掉再复工。
   这株组织有生效规则后就不再提（半截规则可以补完），剩下的规则位留给玩家自己搭
   （规则是玩家的管线，不是官方的自动补丁）。 */

import { ORGS } from '../catalog/orgs';
import type { ItemId } from '../catalog/items';
import type { GameState } from '../state/types';
import { liveOrgs } from '../org/base';
import { outOfOrg, outTotalOfOrg } from '../org/outbox';
import { ORG_RULE_SLOTS, ruleActive, rulesOf } from '../org/rules';
import type { Tip } from './advisor';

/** 门口堆到多少件才值得提（半坪） */
const PILE_TIP = 20;
/** 堆得最多的那件至少要有多少件，才用它当规则的目标 */
const ITEM_TIP = 8;
/** 教给玩家的配额档：默认库存目标是满 20，10 是真正能收紧的一档 */
const LEAN_QUOTA = 10;

export function ruleTips(s: GameState): Tip[] {
  const out: Tip[] = [];
  for (const org of liveOrgs(s)) {
    const steps = ORGS[org.tpl].steps;
    if (!steps?.length) continue;
    // 有生效规则就不再教；后面交给玩家自己。半截规则不挡提示——照做会把它补完、保留已选的条件
    if (rulesOf(org).some(ruleActive)) continue;
    const total = outTotalOfOrg(s, org);
    if (total < PILE_TIP) continue;
    const pile = outOfOrg(s, org);
    let best: ItemId | null = null;
    let bestN = 0;
    for (const [id, n] of Object.entries(pile)) {
      if ((n ?? 0) > bestN) {
        best = id as ItemId;
        bestN = n ?? 0;
      }
    }
    if (!best || bestN < ITEM_TIP) continue;
    const step = steps.find(st => st.outCity?.[best as ItemId]);
    if (!step) continue;
    // 先填空位；没有空位再补一条半截的（保留玩家已选的条件）。还没有规则时第一条落在 0 号位
    const owned = rulesOf(org).slice(0, ORG_RULE_SLOTS);
    let slot = owned.length === 0 ? 0 : owned.findIndex(r => !r);
    if (slot < 0) slot = owned.findIndex(r => !ruleActive(r));
    if (slot < 0) continue;
    const keep = owned[slot];
    out.push({
      id: `rule:${org.id}`,
      cls: 'info',
      // 提示芯片要说明点下去的后果：给哪一株、多少件、定到哪一档配额
      text: `${org.name}·门口 ${Math.round(total)}·配额${LEAN_QUOTA}`,
      act: {
        kind: 'orgRule',
        org: org.id,
        index: slot,
        rule: { when: keep?.when ?? 'always', act: { kind: 'quota', step: step.id, n: LEAN_QUOTA } },
      },
      focus: { kind: 'org', id: org.id },
    });
  }
  return out;
}
