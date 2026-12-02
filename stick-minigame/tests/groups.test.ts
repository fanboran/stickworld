/* 组织扩编——单厂升总坊：原班人马整体迁进三株，建筑与岗位跟着翻；条件不齐时给得出原因。 */

import { describe, expect, it } from 'vitest';
import {
  addImmigrant, addOrgRaw, idlePeople, newGame, orgsOfTpl, putPerson, upgradeOrg, upgradePlan,
  type GameState, type Org,
} from '@/core';

/** 一棵最小组织树：市政厅 → 生产局 → 制造中心 → 锯木坊；三座锯木坊建筑、六个在岗的人 */
function tree(buildings = 3): { s: GameState; saw: Org; mfg: Org } {
  const s = newGame(31);
  for (let i = 0; i < 10; i++) addImmigrant(s);
  const hall = orgsOfTpl(s, 'hall')[0];
  const prod = addOrgRaw(s, 'prod_bureau');
  prod.hostOrg = hall.id;
  prod.hostSlot = 'prod';
  hall.slots.prod.inst = prod.id;
  const mfg = addOrgRaw(s, 'mfg_center');
  mfg.hostOrg = prod.id;
  mfg.hostSlot = 'craft';
  prod.slots.craft.inst = mfg.id;
  for (let i = 0; i < buildings; i++) s.buildings.sawmill.push({ interior: {}, org: 0, storeys: 1 });
  const saw = addOrgRaw(s, 'sawmill');
  saw.hostOrg = mfg.id;
  saw.hostSlot = 'sawing';
  mfg.slots.sawing.inst = saw.id;
  for (const slot of ['saw', 'plane', 'beam', 'shingle', 'door', 'window']) {
    const pid = idlePeople(s)[0];
    if (pid !== undefined) putPerson(s, saw, slot, pid, true);
  }
  return { s, saw, mfg };
}

describe('组织扩编', () => {
  it('条件齐了就能扩：原班人马迁进总坊三株，三座建筑各驻一株', () => {
    const { s, saw, mfg } = tree(3);
    const plan = upgradePlan(s, saw);
    expect(plan?.name).toBe('锯木总坊');
    expect(plan?.why).toBe('');
    const before = Object.keys(s.people).length;
    const r = upgradeOrg(s, saw.id);
    expect(r.ok).toBe(true);
    const group = s.orgs[mfg.slots.sawing.inst];
    expect(group.tpl).toBe('sawmill_group');
    const leaves = ['leaf1', 'leaf2', 'leaf3'].map(id => s.orgs[group.slots[id].inst]);
    expect(leaves.every(o => o?.tpl === 'sawmill')).toBe(true);
    // 三座建筑都驻上了，人数没丢
    expect(leaves.every(o => !!o.bldg)).toBe(true);
    const members = leaves.reduce((n, o) => n + Object.values(o.slots).reduce((k, sl) => k + sl.persons.length, 0), 0);
    expect(members + (group.slots.general?.persons.length ?? 0)).toBe(6);
    expect(Object.keys(s.people).length).toBe(before);
    // 总坊本身没有扩编路径
    expect(upgradePlan(s, group)).toBeNull();
  });

  it('建筑不够时挡住并说清差几座', () => {
    const { s, saw } = tree(1);
    const plan = upgradePlan(s, saw);
    expect(plan?.why).toContain('3 座');
    expect(plan?.why).toContain('还差 2 座');
    const r = upgradeOrg(s, saw.id);
    expect(r.ok).toBe(false);
    // 没动手：原组织与建筑关系不变
    expect(s.orgs[saw.id]).toBe(saw);
    expect(s.buildings.sawmill[0].org).toBe(saw.id);
  });
});
