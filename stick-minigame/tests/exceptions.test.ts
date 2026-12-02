/* 例外队列的回归：只有"有人上工却干不动"的硬停摆才冒出来；每株一条、全城两条；
   处理选项直接能落成指令（补人/开托管/让上游增产/给采集队补人/先停线/装设备/加搬运）。 */

import { describe, expect, it } from 'vitest';
import {
  OUT_CAP, addOrgRaw, dispatch, newGame, newPerson, orgExceptions, putPerson,
  type GameState, type Org,
} from '@/core';

/** 一座驻进锯木坊的组织（bldg 连上，设备与工序判定才走这条线） */
function mill(opts: { interior?: Record<string, boolean> } = {}): { s: GameState; saw: Org; p: number } {
  const s = newGame(7);
  s.buildings.sawmill.push({ interior: opts.interior ?? { saw_horse: true }, org: 0, storeys: 1 });
  const saw = addOrgRaw(s, 'sawmill');
  saw.bldg = { b: 'sawmill', idx: 0 };
  s.buildings.sawmill[0].org = saw.id;
  saw.settings.stockTarget = '不限';
  const p = newPerson(s, '木匠', { attr: { str: 5, int: 5, agi: 5, cft: 5, cmd: 5 } });
  return { s, saw, p: p.id };
}

const person = (s: GameState): number => newPerson(s, '村民', { attr: { str: 5, int: 5, agi: 5, cft: 5, cmd: 5 } }).id;

describe('例外：从状态里冒出来', () => {
  it('等料：给采集队补人或给上游增产，先停线也留一条', () => {
    const { s, saw, p } = mill();
    putPerson(s, saw, 'saw', p, true);
    s.res.log = 0;
    const crew = addOrgRaw(s, 'logging_crew');
    const ex = orgExceptions(s).find(e => e.org === saw.id)!;
    expect(ex.title).toContain('等原木');
    expect(ex.choices.some(c => c.id.startsWith('raw:'))).toBe(true);
    expect(ex.choices.some(c => c.id.startsWith('stop:'))).toBe(true);
    // 补人选项落得下去：待业的人进了伐木队
    person(s);
    const raw = ex.choices.find(c => c.id.startsWith('raw:'))!;
    expect(dispatch(s, raw.cmd).ok).toBe(true);
    expect(Object.values(crew.slots).some(sl => sl.persons.length > 0)).toBe(true);
  });

  it('等料：上游是作坊时给它的产线增产', () => {
    const s = newGame(7);
    s.buildings.woodshop.push({ interior: { lathe: true }, org: 0, storeys: 1 });
    const shop = addOrgRaw(s, 'woodshop');
    shop.bldg = { b: 'woodshop', idx: 0 };
    s.buildings.woodshop[0].org = shop.id;
    shop.settings.stockTarget = '不限';
    const q = newPerson(s, '木匠', { attr: { str: 5, int: 5, agi: 5, cft: 5, cmd: 5 } });
    putPerson(s, shop, 'shaft', q.id, true);
    s.res.lumber = 0;
    const saw = addOrgRaw(s, 'sawmill');
    const ex = orgExceptions(s).find(e => e.org === shop.id)!;
    expect(ex.title).toContain('等木材');
    const boost = ex.choices.find(c => c.id.startsWith('boost:'))!;
    expect(boost.id).toBe(`boost:${saw.id}:saw`);
    expect(dispatch(s, boost.cmd).ok).toBe(true);
    expect(saw.rules?.[0]?.act).toEqual({ kind: 'boost', step: 'saw' });
  });

  it('门口堆满：给运输队补一个搬运工', () => {
    const { s, saw, p } = mill();
    putPerson(s, saw, 'saw', p, true);
    s.buildings.sawmill[0].out = { lumber: OUT_CAP };
    const team = addOrgRaw(s, 'transport');
    const ex = orgExceptions(s).find(e => e.org === saw.id)!;
    expect(ex.title).toContain('门口堆满');
    const haul = ex.choices.find(c => c.id.startsWith('haul:'))!;
    expect(haul.cmd).toMatchObject({ type: 'slot.putBest', org: team.id });
  });

  it('缺设备：下一张软装建造单，也能先停线', () => {
    const { s, saw, p } = mill({ interior: {} });
    putPerson(s, saw, 'saw', p, true);
    const ex = orgExceptions(s).find(e => e.org === saw.id)!;
    expect(ex.title).toContain('缺设备');
    const ins = ex.choices.find(c => c.id.startsWith('install:'))!;
    expect(ins.cmd).toMatchObject({ type: 'build.queue', kind: 'interior', b: 'sawmill', item: 'saw_horse' });
  });

  it('没人上工：有编制没工序工才算例外；刚成立一个人都没有的不报', () => {
    const s = newGame(7);
    s.buildings.smelter.push({ interior: {}, org: 0, storeys: 1 });
    const smelter = addOrgRaw(s, 'smelter');
    smelter.bldg = { b: 'smelter', idx: 0 };
    s.buildings.smelter[0].org = smelter.id;
    const chief = newPerson(s, '掌炉', { attr: { str: 5, int: 5, agi: 5, cft: 5, cmd: 5 } });
    putPerson(s, smelter, 'chief', chief.id, true);
    const ex = orgExceptions(s).find(e => e.org === smelter.id)!;
    expect(ex.title).toContain('没人上工');
    expect(ex.choices[0].id).toMatch(/^staff:/);
    // 一个人都没派的锯木坊不占例外
    const bare = addOrgRaw(s, 'sawmill');
    void bare;
    expect(orgExceptions(s).some(e => e.org === bare.id)).toBe(false);
  });

  it('正常歇着不报：规则停线、库存达标都不算例外；全城最多两条', () => {
    const { s, saw, p } = mill();
    putPerson(s, saw, 'saw', p, true);
    dispatch(s, { type: 'org.rule', org: saw.id, index: 0, act: { kind: 'stop', step: 'saw' } });
    expect(orgExceptions(s).some(e => e.org === saw.id)).toBe(false);
    // 三株都缺料：只摆前两条
    for (let i = 0; i < 3; i++) {
      const o = addOrgRaw(s, 'sawmill');
      o.bldg = saw.bldg;
      o.settings.stockTarget = '不限';
      const pid = person(s);
      putPerson(s, o, 'saw', pid, true);
    }
    s.res.log = 0;
    expect(orgExceptions(s).length).toBe(2);
  });
});
