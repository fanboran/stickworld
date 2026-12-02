/* 室内动线——设备落位、离门口的距离折算、改布局的返工与旧档默认布局。
   判定看模拟差异：同一座作坊，设备挪近门口后稳态吞吐升，挪远后降；返工期间打折。 */

import { describe, expect, it } from 'vitest';
import {
  addOrgRaw, advance, defaultLayoutOf, deserialize, dispatch, layoutFactor, layoutOf,
  newGame, newPerson, orgThroughput, putPerson, serialize, travelOf,
  type GameState, type Org,
} from '@/core';
import { buildingSheet } from '@/view/hud';

const ATTR = { str: 5, int: 5, agi: 5, cft: 5, cmd: 5 };

/** 一座只有锯木坊的城：锯架＋制梁台，两名工序工；默认布局从左往右排 */
function mill(): { s: GameState; saw: Org } {
  const s = newGame(7);
  s.buildings.sawmill.push({ interior: { saw_horse: true, beam_bench: true }, org: 0, storeys: 1 });
  const saw = addOrgRaw(s, 'sawmill');
  saw.settings.stockTarget = '不限';
  putPerson(s, saw, 'saw', newPerson(s, '锯匠', { attr: ATTR }).id, true);
  putPerson(s, saw, 'beam', newPerson(s, '梁匠', { attr: ATTR }).id, true);
  s.res.log = 100;
  return { s, saw };
}

const sawRate = (s: GameState, saw: Org) => orgThroughput(s, saw).steps.find(r => r.id === 'saw')!.ratePerHour;
const instOf = (s: GameState) => s.buildings.sawmill[0];

describe('室内动线：布局与产出', () => {
  it('默认布局按目录顺序落位，旧档没有 layout 时动线系数为 1', () => {
    const { s } = mill();
    const inst = instOf(s);
    const layout = layoutOf('sawmill', inst);
    expect(layout.saw_horse).toEqual({ f: 0, c: 0, w: 2 });
    expect(layout.beam_bench).toEqual({ f: 0, c: 2, w: 2 });
    expect(layoutFactor('sawmill', inst)).toBeCloseTo(1);
    // 剖面用的视图同样给出落位与动线
    const sh = buildingSheet(s, 'sawmill#0')!;
    expect(sh.travel.factor).toBeCloseTo(1);
    expect(sh.interior.find(i => i.id === 'saw_horse')?.f).toBe(0);
    expect(sh.interior.find(i => i.id === 'saw_horse')?.c).toBe(0);
  });

  it('设备挪近门口：动线系数升、吞吐升；返工期间先打折，返工完回到高位', () => {
    const { s, saw } = mill();
    const before = sawRate(s, saw);
    // 锯架挪到门口正中（sawmill 16 格，门在第 8 格；锯架宽 2，左缘 7）
    const moved = dispatch(s, { type: 'building.layout', b: 'sawmill', idx: 0, item: 'saw_horse', f: 0, c: 9 });
    expect(moved.ok).toBe(true);
    expect(instOf(s).layout?.saw_horse).toEqual([0, 9]);
    expect(instOf(s).rework).toBeGreaterThan(0);
    expect(layoutFactor('sawmill', instOf(s))).toBeGreaterThan(1);
    // 返工期间打折，先低于原来
    expect(sawRate(s, saw)).toBeLessThan(before);
    advance(s, 2.1);
    expect(instOf(s).rework ?? 0).toBe(0);
    expect(sawRate(s, saw)).toBeGreaterThan(before);
  });

  it('设备挪远：动线系数降，吞吐跟着降', () => {
    const { s, saw } = mill();
    const before = sawRate(s, saw);
    // 制梁台从默认第 2 格挪到最右（16 格宽，左缘 14）
    expect(dispatch(s, { type: 'building.layout', b: 'sawmill', idx: 0, item: 'beam_bench', f: 0, c: 14 }).ok).toBe(true);
    advance(s, 2.1);
    expect(layoutFactor('sawmill', instOf(s))).toBeLessThan(1);
    expect(sawRate(s, saw)).toBeLessThan(before);
  });

  it('落位校验：不越层、不越界、不压别的设备、不挪没装的设备', () => {
    const { s } = mill();
    const base = { type: 'building.layout' as const, b: 'sawmill' as const, idx: 0 };
    expect(dispatch(s, { ...base, item: 'saw_horse', f: 1, c: 0 }).ok).toBe(false);
    expect(dispatch(s, { ...base, item: 'saw_horse', f: 0, c: 15 }).ok).toBe(false);
    // 制梁台默认在 2..3，锯架挪到 3 会压住它
    expect(dispatch(s, { ...base, item: 'saw_horse', f: 0, c: 3 }).ok).toBe(false);
    expect(dispatch(s, { ...base, item: 'kiln', f: 0, c: 5 }).ok).toBe(false);
  });

  it('默认布局的路程是动线系数的分母：挪近只按相对默认的比例算', () => {
    const { s } = mill();
    const inst = instOf(s);
    const base = travelOf(defaultLayoutOf('sawmill', inst), 'sawmill');
    expect(base).toBeGreaterThan(0);
    expect(travelOf(layoutOf('sawmill', inst), 'sawmill')).toBeCloseTo(base);
  });

  it('存档往返保住落位与返工；旧档没有 layout 字段也能读', () => {
    const { s } = mill();
    dispatch(s, { type: 'building.layout', b: 'sawmill', idx: 0, item: 'saw_horse', f: 0, c: 9 });
    const back = deserialize(serialize(s))!;
    expect(back.buildings.sawmill[0].layout?.saw_horse).toEqual([0, 9]);
    expect(back.buildings.sawmill[0].rework).toBeGreaterThan(0);

    const old = JSON.parse(serialize(s));
    delete old.buildings.sawmill[0].layout;
    delete old.buildings.sawmill[0].rework;
    const loaded = deserialize(JSON.stringify(old))!;
    expect(loaded.buildings.sawmill[0].layout).toBeUndefined();
    expect(layoutOf('sawmill', loaded.buildings.sawmill[0]).saw_horse).toEqual({ f: 0, c: 0, w: 2 });
    expect(layoutFactor('sawmill', loaded.buildings.sawmill[0])).toBeCloseTo(1);
  });
});
