/* 组织扩编——一株单厂/单队升级成总坊/总队：总管坐镇，三株同型分驻三座建筑。
   这是城市从"一条产线"走到"一个产线群"的关口：岗位与产能都翻三倍，但要先备够建筑与人手。
   扩编不是替换模板再补人，而是把原班人马整体迁过去——原组织的成员、岗位分工尽量保持，
   多出来的人回待业，玩家再往新株里派。 */

import { BUILDINGS } from '../catalog/buildings';
import { GROUP_OF, ORGS, type OrgTplId } from '../catalog/orgs';
import type { GameState, Org } from '../state/types';
import { fail, ok, type Result } from '../util/result';
import { leadSlotId, membersOf } from './base';
import { idlePeople } from './people';
import { createOrgAt, delOrg, putPerson, report } from './ops';

/** 扩编计划：这株能升成什么、还差什么（why 空串＝现在就能扩） */
export interface UpgradePlan {
  tpl: OrgTplId;
  name: string;
  why: string;
}

/** 这株组织有没有扩编路径、能不能现在扩。没有总坊模板的（市政厅/军队/班）返回 null */
export function upgradePlan(s: GameState, org: Org): UpgradePlan | null {
  const tpl = GROUP_OF[org.tpl];
  if (!tpl) return null;
  const name = ORGS[tpl].name;
  const host = org.hostOrg !== 0 ? s.orgs[org.hostOrg] : undefined;
  if (!host) return { tpl, name, why: '要挂在上级岗位上才能扩编' };
  if (host.slots[org.hostSlot]?.inst !== org.id) return { tpl, name, why: '上级岗位没有入驻这株组织' };
  if (ORGS[host.tpl]?.middle) return { tpl, name, why: '总队下面不再套总队' };
  // 三株各要自驻一座建筑：现有空座加上这株腾出来的那座
  const bldg = ORGS[org.tpl].bldg;
  if (bldg) {
    const free = s.buildings[bldg].filter(i => i.org === 0).length + (org.bldg ? 1 : 0);
    if (free < 3) return { tpl, name, why: `先盖够 3 座${BUILDINGS[bldg].name}（还差 ${3 - free} 座）` };
  }
  // 总管＋三株主管：原班人不够就从待业里补
  if (membersOf(org).length + idlePeople(s).length < 4) return { tpl, name, why: '人手不够：至少要 4 人（总管＋三株主管）' };
  return { tpl, name, why: '' };
}

/** 扩编：解散原株、成立总坊/总队，再把原班人马按原岗位分进三株 */
export function upgradeOrg(s: GameState, orgId: number): Result {
  const org = s.orgs[orgId];
  if (!org) return fail('没有这个组织');
  const plan = upgradePlan(s, org);
  if (!plan) return fail('这株组织没有可扩编的总坊');
  if (plan.why) return fail(plan.why);
  const host = s.orgs[org.hostOrg];
  if (!host) return fail('上级组织不在了');
  const slotId = org.hostSlot;
  const leafTpl = org.tpl;
  const leadSlot = leadSlotId(org);
  // 先把原班人马的岗位记下来：解散后组织对象就没了
  const crew: { pid: number; slot: string }[] = [];
  for (const [slot, seat] of Object.entries(org.slots)) {
    for (const pid of seat.persons) crew.push({ pid, slot });
  }
  if (!crew.length) return fail('扩编要先有人');
  const pool = [...crew];
  while (pool.length < 4) {
    const pid = idlePeople(s)[0];
    if (pid === undefined) break;
    pool.push({ pid, slot: '' });
  }
  delOrg(s, org.id);
  // 原主管升总管；其余三人各领一株，剩下的人按原岗位分进人最少的那株
  const general = pool.find(c => c.slot === leadSlot) ?? pool[0];
  const rest = pool.filter(c => c.pid !== general.pid);
  const group = createOrgAt(s, host, slotId, plan.tpl, general.pid);
  const leaves: Org[] = [];
  for (let i = 1; i <= 3; i++) {
    const leader = rest.shift();
    if (!leader) break;
    leaves.push(createOrgAt(s, group, `leaf${i}`, leafTpl, leader.pid));
  }
  for (const c of rest) {
    if (!crew.some(x => x.pid === c.pid)) continue; // 从待业补进来的人只当主管，不硬塞岗位
    let best: Org | null = null;
    let bestN = Number.POSITIVE_INFINITY;
    for (const leaf of leaves) {
      if (!leaf.slots[c.slot]) continue;
      const n = leaf.slots[c.slot].persons.length;
      if (n < bestN) {
        best = leaf;
        bestN = n;
      }
    }
    if (best) putPerson(s, best, c.slot, c.pid, true);
  }
  report(s, `扩编·${group.name}`, 'good');
  return ok;
}
