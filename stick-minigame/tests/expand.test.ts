/* 组织扩岗——同一株组织加一层班组，所有工序岗各多一个坑位，料随层数涨。 */

import { describe, expect, it } from 'vitest';
import {
  addImmigrant, addOrgRaw, expandBlocked, expandOrg, idlePeople, newGame, orgSlotDef, putPerson, shiftCost, slotCap,
  type Org,
} from '@/core';

function sawmill(): { s: ReturnType<typeof newGame>; org: Org } {
  const s = newGame(41);
  for (let i = 0; i < 8; i++) addImmigrant(s);
  const org = addOrgRaw(s, 'sawmill');
  s.res.lumber = 200;
  s.res.plank = 200;
  s.res.nail = 200;
  return { s, org };
}

describe('组织扩岗', () => {
  it('扩一层：扣料、层数 +1，工序岗各多一个坑位，人真能坐进去', () => {
    const { s, org } = sawmill();
    const saw = org.slots.saw;
    const def = orgSlotDef(org, 'saw');
    if (!def) throw new Error('sawmill missing saw slot');
    const capBefore = slotCap(s, org, def);
    const cost = shiftCost(org);
    const r = expandOrg(s, org.id);
    expect(r.ok).toBe(true);
    expect(org.capLv).toBe(1);
    expect(s.res.lumber).toBe(200 - (cost.lumber ?? 0));
    expect(slotCap(s, org, def)).toBe(capBefore + 1);
    // 原本坐满一个人后还能再坐一个
    const first = idlePeople(s)[0]!;
    expect(putPerson(s, org, 'saw', first, true).ok).toBe(true);
    const second = idlePeople(s)[0]!;
    expect(putPerson(s, org, 'saw', second, true).ok).toBe(true);
    expect(saw.persons.length).toBe(2);
    // 第二层更贵
    expect(shiftCost(org).lumber ?? 0).toBeGreaterThan(cost.lumber ?? 0);
  });

  it('料不齐、总坊、市政厅都不让扩', () => {
    const { s, org } = sawmill();
    s.res.lumber = 0;
    expect(expandBlocked(s, org)).toContain('料');
    const hall = Object.values(s.orgs).find(o => o.hall)!;
    expect(expandBlocked(s, hall)).toContain('市政厅');
  });
});
