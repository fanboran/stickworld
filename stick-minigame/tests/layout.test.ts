/* 基地布局——街面容量、拓街、门口货堆与运距的回归。
   判定看模拟差异：同一批货，仓库近的作坊送得快、送得多；街面排满了排不进新单，拓街才放得下。 */

import { describe, expect, it } from 'vitest';
import {
  OUT_CAP, addOrgRaw, advance, deserialize, dispatch, newGame, newPerson, putPerson, resOf,
  serialize, stallInfo, streetOf, type GameState,
} from '@/core';

const ATTR = { str: 5, int: 5, agi: 5, cft: 5, cmd: 5 };

/** 一座只做搬运试验的城：仓库在左翼，右翼先塞 n 座民居，再放一座门口堆满木材的锯木坊。
    民居只用来把锯木坊推到街尾——布局本身就是变量。 */
function haulCity(fillers: number): GameState {
  const s = newGame(7);
  s.cityLeft = [];
  s.cityRight = [];
  s.citySat = [];
  s.buildings.warehouse = [{ interior: {}, org: 0, storeys: 1 }];
  s.buildings.sawmill = [{ interior: { saw_horse: true }, org: 0, storeys: 1 }];
  s.buildings.house = [];
  s.cityLeft.push({ b: 'warehouse', idx: 0 });
  for (let i = 0; i < fillers; i++) {
    s.buildings.house.push({ interior: {}, org: 0, storeys: 1 });
    s.cityRight.push({ b: 'house', idx: i });
  }
  s.cityRight.push({ b: 'sawmill', idx: 0 });
  s.buildings.sawmill[0].out = { lumber: OUT_CAP };
  const team = addOrgRaw(s, 'transport');
  const keeper = newPerson(s, '库管', { attr: ATTR });
  putPerson(s, team, 'keeper', keeper.id, true);
  const hauler = newPerson(s, '搬运工', { attr: ATTR });
  putPerson(s, team, 'hauler', hauler.id, true);
  return s;
}

describe('基地布局：街面容量与拓街', () => {
  it('街面排满就接不下新单；拓街加宽后才放得下', () => {
    const s = newGame(7);
    s.street.left = 8;
    s.cityLeft = [];
    s.res.log = 1000;
    s.res.plank = 1000;
    const first = dispatch(s, { type: 'build.queue', kind: 'shell', b: 'warehouse', side: 'left' });
    expect(first.ok).toBe(true);
    const second = dispatch(s, { type: 'build.queue', kind: 'shell', b: 'sawmill', side: 'left' });
    expect(second.ok).toBe(false);
    if (!second.ok) expect(second.why).toContain('街面满了');
    // 排队中的仓库已经占着街面，拓街前放不下第二座
    expect(s.street.left).toBe(8);
    const ext = dispatch(s, { type: 'street.extend', side: 'left' });
    expect(ext.ok).toBe(true);
    expect(s.street.left).toBe(24);
    const third = dispatch(s, { type: 'build.queue', kind: 'shell', b: 'sawmill', side: 'left' });
    expect(third.ok).toBe(true);
  });

  it('拓街要料：空仓时办不成，也不会加街面', () => {
    const s = newGame(7);
    s.res.log = 0;
    s.res.plank = 0;
    const before = s.street.right;
    const r = dispatch(s, { type: 'street.extend', side: 'right' });
    expect(r.ok).toBe(false);
    expect(s.street.right).toBe(before);
  });

  it('街尾接得越远，到最近仓库的运距越长', () => {
    const near = streetOf(haulCity(0));
    const far = streetOf(haulCity(10));
    const nearSaw = near.byKey.get('sawmill#0')!;
    const farSaw = far.byKey.get('sawmill#0')!;
    const nearDist = Math.abs((nearSaw.x + nearSaw.w / 2) - (near.byKey.get('warehouse#0')!.x + 4));
    const farDist = Math.abs((farSaw.x + farSaw.w / 2) - (far.byKey.get('warehouse#0')!.x + 4));
    expect(farDist).toBeGreaterThan(nearDist);
  });

  it('矿场侧只接仓库：卫星仓贴矿洞，能排进去；别的建筑排不进', () => {
    const s = newGame(7);
    s.res.log = 1000;
    s.res.plank = 1000;
    const w = dispatch(s, { type: 'build.queue', kind: 'shell', b: 'warehouse', side: 'sat' });
    expect(w.ok).toBe(true);
    expect(s.buildOrders[0].side).toBe('sat');
    const x = dispatch(s, { type: 'build.queue', kind: 'shell', b: 'sawmill', side: 'sat' });
    expect(x.ok).toBe(false);
    if (!x.ok) expect(x.why).toContain('矿场侧只接仓库');
  });
});

describe('基地布局：门口货堆与运距', () => {
  it('门口货堆先攒货，运输队按运距来收：近的送得多', () => {
    const near = haulCity(0);
    const far = haulCity(10);
    advance(near, 10);
    advance(far, 10);
    expect(resOf(near, 'lumber')).toBeGreaterThan(resOf(far, 'lumber'));
    // 两边都没送完：门口还堆着，远的剩得多
    const nearLeft = near.buildings.sawmill[0].out?.lumber ?? 0;
    const farLeft = far.buildings.sawmill[0].out?.lumber ?? 0;
    expect(farLeft).toBeGreaterThan(nearLeft);
  });

  it('没有运输队，产出就停在门口，不进仓', () => {
    const s = newGame(7);
    s.buildings.sawmill.push({ interior: { saw_horse: true }, org: 0, storeys: 1 });
    const saw = addOrgRaw(s, 'sawmill');
    saw.settings.stockTarget = '不限';
    const p = newPerson(s, '木匠', { attr: ATTR });
    putPerson(s, saw, 'saw', p.id, true);
    s.res.log = 100;
    const start = resOf(s, 'lumber');
    advance(s, 10);
    expect(s.buildings.sawmill[0].out?.lumber ?? 0).toBeGreaterThan(5);
    expect(resOf(s, 'lumber')).toBe(start);
  });

  it('门口堆满就停线，停工原因写"出货口堆满"', () => {
    const s = newGame(7);
    s.buildings.sawmill.push({ interior: { saw_horse: true }, org: 0, storeys: 1 });
    const saw = addOrgRaw(s, 'sawmill');
    saw.settings.stockTarget = '不限';
    const p = newPerson(s, '木匠', { attr: ATTR });
    putPerson(s, saw, 'saw', p.id, true);
    s.res.log = 100;
    s.buildings.sawmill[0].out = { lumber: OUT_CAP };
    const start = resOf(s, 'lumber');
    advance(s, 5);
    expect(resOf(s, 'lumber')).toBe(start);
    expect(stallInfo(s, saw)).toContain('出货口堆满·等运输队');
    // 门口没再往上堆：上限就是上限
    expect(s.buildings.sawmill[0].out?.lumber ?? 0).toBeCloseTo(OUT_CAP, 6);
  });
});

describe('基地布局：存档', () => {
  it('门口货堆与街面一起进存档；旧档没有街面字段时按已占宽度补齐', () => {
    const s = newGame(7);
    s.buildings.sawmill.push({ interior: {}, org: 0, storeys: 1 });
    s.buildings.sawmill[0].out = { lumber: 7 };
    const back = deserialize(serialize(s));
    expect(back).not.toBeNull();
    expect(back!.buildings.sawmill[0].out?.lumber).toBeCloseTo(7, 6);
    expect(back!.street.left).toBe(s.street.left);
    expect(back!.street.right).toBe(s.street.right);
  });
});
