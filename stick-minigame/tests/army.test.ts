/* 军备——编班、配装、出征试炼：人从待业编进班，兵器从仓库现取，
   打完伤亡与战利品真的落回城里；同一局面重复打结果一致。 */

import { describe, expect, it } from 'vitest';
import { addOrgRaw, addImmigrant, advance, armyView, equipArmy, muster, newGame, runTrial, type GameState } from '@/core';
import { bootstrap } from './helpers/bootstrap';

/** 一支有常备军、也有待业者的城：兵营/编制先白盒立起来，再走玩家的编班与配装 */
function armyTown(): GameState {
  const s = bootstrap(3).s;
  addOrgRaw(s, 'army');
  for (let i = 0; i < 10; i++) addImmigrant(s);
  return s;
}

describe('军备', () => {
  it('编班：没有班就立一班，待业者补进兵位；人够就接着立满三个班', () => {
    const s = armyTown();
    expect(armyView(s).has).toBe(true);
    expect(armyView(s).total).toBe(0);
    const r = muster(s);
    expect(r.ok).toBe(true);
    const view = armyView(s);
    expect(view.squads.length).toBeGreaterThanOrEqual(1);
    expect(view.total).toBeGreaterThan(1);
    expect(view.squads[0].leader).not.toBe('（缺班长）');
    // 人够时一次编班就把三个班立满，不用反复点
    const big = armyTown();
    for (let i = 0; i < 30; i++) addImmigrant(big);
    expect(muster(big).ok).toBe(true);
    expect(armyView(big).squads.length).toBe(3);
    expect(armyView(big).total).toBe(24);
    // 没有待业者了就编不动
    for (const p of Object.values(s.people)) if (p.org === 0) { p.org = 1; p.slot = 'x'; }
    expect(muster(s).ok).toBe(false);
  });

  it('配装：从仓库现取剑、盾、盔，发完库存就少', () => {
    const s = armyTown();
    muster(s);
    s.res.sword = 6;
    s.res.shield = 2;
    s.res.helm = 2;
    s.res.arrow = 40;
    const r = equipArmy(s);
    expect(r.ok).toBe(true);
    const all = armyView(s).squads.flatMap(q => q.soldiers);
    expect(all.filter(x => x.weapon !== '徒手').length).toBeGreaterThan(0);
    expect(all.some(x => x.shield)).toBe(true);
    expect(s.res.sword).toBeLessThan(6);
    // 仓库空了就发不动
    const s2 = armyTown();
    muster(s2);
    for (const id of ['sword', 'spear', 'bow', 'arrow', 'shield', 'lamellar', 'padded_armor', 'helm'] as const) s2.res[id] = 0;
    expect(equipArmy(s2).ok).toBe(false);
  });

  it('出征：打完战报落地，阵亡真的减员；同一局面两遍结果一致', () => {
    const s = armyTown();
    muster(s);
    s.res.sword = 10;
    equipArmy(s);
    const twin = structuredClone(s);
    const ironBefore = s.res.iron_ore ?? 0;
    const before = Object.keys(s.people).length;
    const r = runTrial(s);
    expect(r.ok).toBe(true);
    expect(s.army.last).toBeTruthy();
    expect(Object.keys(s.people).length).toBeLessThanOrEqual(before);
    const again = runTrial(twin);
    expect(again.ok).toBe(true);
    expect(twin.army.last).toEqual(s.army.last);
    if (s.army.last!.won) {
      const loot = s.army.last!.loot.find(l => l.id === 'iron_ore')!;
      expect(loot.amount).toBeGreaterThan(0);
      // 战利品按件数入账，库存是浮点账：比到六位小数即可
      expect((s.res.iron_ore ?? 0) - ironBefore).toBeCloseTo(loot.amount, 6);
    }
  });

  it('打完要休整：连点出征被挡，歇够再来', () => {
    const s = armyTown();
    muster(s);
    s.res.sword = 10;
    equipArmy(s);
    expect(runTrial(s).ok).toBe(true);
    const again = runTrial(s);
    expect(again.ok).toBe(false);
    if (!again.ok) expect(again.why).toContain('休整');
    s.hours += 13;
    expect(runTrial(s).ok).toBe(true);
  });

  it('据点逐处解锁：没平过前一处不让打；首胜记入已清剿并给额外缴获', () => {
    const s = armyTown();
    muster(s);
    s.res.sword = 10;
    equipArmy(s);
    // 一处没平过：后面所有据点的门槛都不够
    const locked = runTrial(s, 'toll');
    expect(locked.ok).toBe(false);
    if (!locked.ok) expect(locked.why).toContain('先清剿');
    // 山贼营地稳赢：首胜把据点记进取舍，并带回额外缴获
    const r = runTrial(s, 'camp');
    expect(r.ok).toBe(true);
    expect(r.report?.won).toBe(true);
    expect(r.report?.firstClear).toBe(true);
    expect(s.army.cleared).toEqual(['camp']);
    expect(r.report?.loot.some(l => l.id === 'cloth')).toBe(true);
    // 第二遍不再算首胜，也不会重复记
    s.hours += 13;
    const again = runTrial(s, 'camp');
    expect(again.ok).toBe(true);
    expect(again.report?.firstClear).toBe(false);
    expect(s.army.cleared).toEqual(['camp']);
    // 平了营地，税卡的门槛就够了
    s.hours += 13;
    expect(armyView(s).sites.find(x => x.id === 'toll')?.open).toBe(true);
    expect(armyView(s).sites.find(x => x.id === 'ferry')?.open).toBe(false);
  });

  it('没有兵就出不了征', () => {
    const s = newGame(9);
    addOrgRaw(s, 'army');
    const r = runTrial(s);
    expect(r.ok).toBe(false);
    if (!r.ok) expect(r.why).toContain('没有能上阵的兵');
  });

  it('伤会养好：伤兵按游戏时回落，重伤有药水就直接归队', () => {
    const s = armyTown();
    const p = Object.values(s.people)[0];
    p.injured = 20;
    advance(s, 5);
    expect(p.injured).toBeLessThan(20);
    p.injured = 20;
    s.res.potion = 1;
    advance(s, 0.1);
    expect(p.injured).toBe(0);
    expect(s.res.potion).toBe(0);
  });
});
