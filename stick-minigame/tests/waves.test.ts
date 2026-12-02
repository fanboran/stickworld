/* 远征的复起轮次与兵营扩军：六处全平后据点按轮重开、守军随轮增强；
   每多一座兵营多两个班位，编班真的能把新增班位用起来。 */

import { describe, expect, it } from 'vitest';
import {
  ATTR_KEYS, SITES, addImmigrant, addOrgRaw, armyView, checkMilestones, equipArmy, muster, newGame, runTrial, serialize, deserialize,
  squadsOf, waveSite, type GameState,
} from '@/core';

/** 一支满编、全属性 10、全装的常备军：用来稳定打穿静态据点表 */
function strongArmy(s: GameState): void {
  for (let i = 0; i < 40; i++) addImmigrant(s);
  s.res.sword = 400;
  s.res.shield = 400;
  s.res.lamellar = 400;
  s.res.helm = 400;
  muster(s);
  for (const p of Object.values(s.people)) {
    for (const k of ATTR_KEYS) p.attr[k] = 10;
    p.injured = 0;
  }
  equipArmy(s);
}

function armyTown(seed = 3): GameState {
  const s = newGame(seed);
  addOrgRaw(s, 'army');
  return s;
}

describe('匪患复起', () => {
  it('六处全平后开下一轮：据点重新逐处解锁，守军更强，永久战绩不被清', () => {
    const s = armyTown();
    for (const def of SITES) {
      s.hours += 40;
      strongArmy(s);
      const r = runTrial(s, def.id);
      expect(r.ok, `${def.name} 应该打得成`).toBe(true);
      expect(r.report?.won, `${def.name} 应该打赢`).toBe(true);
    }
    expect(s.army.round).toBe(1);
    expect(s.army.waveCleared).toEqual([]);
    expect(s.army.cleared).toHaveLength(SITES.length);
    // 本轮从第一处重新解锁
    expect(armyView(s).sites[0].open).toBe(true);
    expect(armyView(s).sites[1].open).toBe(false);
    expect(runTrial(s, 'toll').ok).toBe(false);
    // 守军随轮增强：营地 4 → 6，缴获也更厚
    expect(waveSite(SITES[0], 0)).toBe(SITES[0]);
    expect(waveSite(SITES[0], 1).enemies).toBe(SITES[0].enemies + 2);
    expect(waveSite(SITES[0], 1).loot[0].amount).toBeGreaterThan(SITES[0].loot[0].amount);
    expect(armyView(s).sites[0].enemies).toBe(SITES[0].enemies + 2);
    // 复起轮次的第一仗不再算首胜
    s.hours += 40;
    strongArmy(s);
    const again = runTrial(s, 'camp');
    expect(again.report?.won).toBe(true);
    expect(again.report?.firstClear).toBe(false);
    expect(s.army.waveCleared).toEqual(['camp']);
    expect(s.army.cleared).toHaveLength(SITES.length);
  });

  it('复起轮次记进图章，旧档六处全平会直接进入下一轮', () => {
    const s = armyTown(5);
    s.army.round = 2;
    checkMilestones(s);
    expect(s.meta.stamps.wave_1).toBeDefined();
    expect(s.meta.stamps.wave_3).toBeUndefined();
    // 旧档：有已清剿表、没有轮次字段——读档后进第一轮复起而不是无处可打
    const old = armyTown(7);
    old.army.cleared = SITES.map(x => x.id);
    delete (old.army as { round?: number }).round;
    delete (old.army as { waveCleared?: string[] }).waveCleared;
    const back = deserialize(serialize(old))!;
    expect(back.army.round).toBe(1);
    expect(back.army.waveCleared).toEqual([]);
  });

  it('兵营每多一座多两个班位，编班认全部班位', () => {
    const s = newGame(11);
    while (s.buildings.barracks.length < 2) s.buildings.barracks.push({ interior: {}, org: 0, storeys: 1 });
    // 兵营先盖好、军队后成立：成立时也要把班位补齐
    const army = addOrgRaw(s, 'army');
    expect(Object.keys(army.slots).filter(id => /^squad\d+$/.test(id))).toHaveLength(5);
    for (let i = 0; i < 45; i++) addImmigrant(s);
    expect(muster(s).ok).toBe(true);
    expect(squadsOf(s)).toHaveLength(5);
    expect(armyView(s).total).toBe(40);
    // 班位与兵位都满了就编不动了
    expect(armyView(s).canMuster).toBe(false);
  });
});
