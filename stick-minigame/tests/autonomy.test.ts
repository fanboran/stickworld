/* 组织托管——编制够大、主管在岗才能开；开了以后必须岗缺人会自己补。 */

import { describe, expect, it } from 'vitest';
import {
  addImmigrant, addOrgRaw, advance, autoBlocked, dispatch, idlePeople, newGame, orgSlotDef, putPerson, type Org,
} from '@/core';

function crew(): { s: ReturnType<typeof newGame>; org: Org } {
  const s = newGame(71);
  for (let i = 0; i < 8; i++) addImmigrant(s);
  const org = addOrgRaw(s, 'logging_crew');
  // 主管＋三个伐木，留一个伐木空位
  for (const slot of ['leader', 'feller', 'feller', 'feller']) {
    const pid = idlePeople(s)[0];
    if (pid !== undefined) putPerson(s, org, slot, pid, true);
  }
  return { s, org };
}

describe('组织托管', () => {
  it('主管在岗、编制够大才能开；开了以后每个托管周期自己补必须岗', () => {
    const { s, org } = crew();
    expect(autoBlocked(s, org)).toBeNull();
    expect(dispatch(s, { type: 'org.auto', org: org.id, on: true }).ok).toBe(true);
    expect(org.auto).toBe(true);
    const before = org.slots.feller.persons.length;
    advance(s, 4.2);
    expect(org.slots.feller.persons.length).toBe(before + 1);
  });

  it('编制太小开不了；关掉后不再自动补', () => {
    const s = newGame(73);
    const org = addOrgRaw(s, 'logging_crew');
    const pid = idlePeople(s)[0]!;
    putPerson(s, org, 'leader', pid, true);
    expect(autoBlocked(s, org)).toContain('编制太小');
    expect(dispatch(s, { type: 'org.auto', org: org.id, on: true }).ok).toBe(false);
    // 关着的组织，缺人不会自己补
    for (let i = 0; i < 5; i++) addImmigrant(s);
    const before = org.slots.feller.persons.length;
    advance(s, 5);
    expect(org.slots.feller.persons.length).toBe(before);
    expect(orgSlotDef(org, 'feller')).toBeTruthy();
  });
});
