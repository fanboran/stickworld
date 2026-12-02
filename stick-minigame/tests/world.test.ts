/* 世界层——平原八城邦：确定性生成、世界日成长/迁移/纳贡、攻取易手。
   账本口径取自正片世界模型分支（pop logistic×活力、财富饱和、守军补员），这里只锁语义不锁小数。 */

import { describe, expect, it } from 'vitest';
import {
  ATTR_KEYS, WORLD_DAY, addImmigrant, addOrgRaw, assaultCity, deserialize, ensureWorld, equipArmy, muster, newGame, ownedCities,
  serialize, worldDay, worldView, type GameState,
} from '@/core';

function game(seed = 21): GameState {
  const s = newGame(seed);
  ensureWorld(s);
  return s;
}

/** 满编、全属性 10、全装的常备军：攻城稳定 */
function strongArmy(s: GameState): void {
  addOrgRaw(s, 'army');
  for (let i = 0; i < 30; i++) addImmigrant(s);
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

describe('世界层', () => {
  it('同 seed 生成同一张地图：八座城、四家各两城、玩家城不在列表里', () => {
    const a = game(31);
    const b = game(31);
    expect(a.world.cities).toHaveLength(8);
    expect(a.world.cities).toEqual(b.world.cities);
    for (const c of a.world.cities!) {
      expect(c.owner).not.toBe('player');
      expect(c.pop).toBeGreaterThan(0);
      expect(c.cap).toBeGreaterThan(c.pop);
      expect(c.garrison).toBeGreaterThan(0);
    }
    const owners = new Set(a.world.cities!.map(c => c.owner));
    expect(owners.size).toBe(4);
  });

  it('世界日：人口/财富/守军往前长；占下的城按日纳贡', () => {
    const s = game(33);
    const c = s.world.cities![0];
    const pop = c.pop;
    const wealth = c.wealth;
    const gar = c.garrison;
    worldDay(s);
    expect(s.world.day).toBe(1);
    expect(c.pop).toBeGreaterThan(pop);
    expect(c.wealth).toBeGreaterThan(wealth);
    expect(c.garrison).toBeGreaterThanOrEqual(gar);
    // 纳贡：把城记到玩家名下，粮与铁按日入账
    c.owner = 'player';
    const crop = s.res.crop ?? 0;
    worldDay(s);
    expect(ownedCities(s)).toHaveLength(1);
    expect(s.res.crop ?? 0).toBeGreaterThan(crop);
  });

  it('近满的城向空城迁人', () => {
    const s = game(35);
    const src = s.world.cities![0];
    const dst = s.world.cities![1];
    src.pop = src.cap;
    dst.pop = 10;
    const before = dst.pop;
    worldDay(s);
    expect(src.pop).toBeLessThan(src.cap);
    expect(dst.pop).toBeGreaterThan(before - 1); // 成长也在加，迁入至少抵掉成长前的基数
    expect(dst.pop).toBeGreaterThan(before);
  });

  it('攻取：打赢易手、缴获入账、此后归玩家；已占的不能再打', () => {
    const s = game(37);
    strongArmy(s);
    const weakest = [...s.world.cities!].sort((a, b) => a.garrison - b.garrison)[0];
    const r = assaultCity(s, weakest.id);
    expect(r.ok).toBe(true);
    expect(r.report?.won).toBe(true);
    expect(weakest.owner).toBe('player');
    expect(ownedCities(s)).toHaveLength(1);
    expect(r.report?.loot.length).toBeGreaterThan(0);
    expect(assaultCity(s, weakest.id).ok).toBe(false);
    // 攻完要休整，地图上其余城暂时打不了
    expect(worldView(s).cities.find(c => c.id !== weakest.id && !c.player)?.canGo).toBe(false);
  });

  it('一片打完残部退守下一片：新版图八城、地名更新、纳贡跨片累计', () => {
    const s = game(43);
    for (const c of s.world.cities!) c.owner = 'player';
    const oldNames = s.world.cities!.map(c => c.name);
    worldDay(s);
    expect(s.world.region).toBe(1);
    expect(s.world.cities).toHaveLength(16);
    const view = worldView(s);
    expect(view.cities).toHaveLength(8);
    expect(view.regionName).toBe('山地');
    expect(view.empire).toBe(8);
    expect(view.owned).toBe(0);
    expect(view.cities.some(c => !oldNames.includes(c.name))).toBe(true);
    // 旧片纳贡仍在：纳贡量按全部名下的城算
    expect(view.tribute.crop).toBeGreaterThan(0);
  });

  it('存档：世界随档走；旧档缺世界时按 seed 复原，不丢档', () => {
    const s = game(39);
    worldDay(s);
    const back = deserialize(serialize(s))!;
    expect(back.world.day).toBe(1);
    expect(back.world.cities).toHaveLength(8);
    const old = game(41);
    delete (old as { world?: unknown }).world;
    const revived = deserialize(serialize(old))!;
    expect(revived.world.cities).toHaveLength(8);
    expect(revived.world.day).toBe(0);
    expect(WORLD_DAY).toBe(24);
  });
});
