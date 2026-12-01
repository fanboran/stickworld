/* 仓库入库上限——缴获/纳贡这类账面直达的进料同样受 rawCap 约束：
   基础原料（含茅草）夹到上限，溢出进呈报不静默；战报 loot 只记实收，全被挡下就不写 0；
   铁剑、铁锭、木板等非基础原料不受此限。 */

import { describe, expect, it } from 'vitest';
import {
  ATTR_KEYS, BASIC_ITEMS, PLAYER, addImmigrant, addOrgRaw, decidePetition, deliverOffer, ensureWorld, equipArmy, muster, newGame,
  planTrial, settleTrial, worldDay, type GameState,
} from '@/core';
import { runBattle } from '@/core/battle';

/** 满编、全属性 10、全装的常备军：打山贼营地稳定取胜 */
function strongTown(seed: number): GameState {
  const s = newGame(seed);
  addOrgRaw(s, 'army');
  for (let i = 0; i < 30; i++) addImmigrant(s);
  s.res.sword = 100;
  s.res.shield = 100;
  s.res.lamellar = 100;
  s.res.helm = 100;
  muster(s);
  for (const p of Object.values(s.people)) {
    for (const k of ATTR_KEYS) p.attr[k] = 10;
    p.injured = 0;
  }
  equipArmy(s);
  return s;
}

/** 编排 → 无头打完：缴获落账的测试要的是真的赢 */
function winCamp(s: GameState) {
  const p = planTrial(s, 'camp');
  expect(p.ok).toBe(true);
  const plan = p.plan!;
  const result = runBattle(plan.spec);
  expect(result.winner).toBe(0);
  return { plan, result };
}

describe('仓库入库上限', () => {
  it('远征缴获：基础原料夹到 rawCap，战报只记实收，溢出发呈报', () => {
    const s = strongTown(5);
    const { plan, result } = winCamp(s);
    s.knobs.rawCap = 20;
    for (const id of BASIC_ITEMS) s.res[id] = 0;
    s.res.thatch = 0;
    s.res.crop = 15;
    s.res.cloth = 500; // 非基础原料：rawCap 20 也挡不住
    const before = { ...s.res };
    const out = settleTrial(s, plan, result);
    const last = out.report!;
    expect(last.won).toBe(true);
    // 山贼营地缴获农作物 25：库容只剩 5，其余挡在库外
    expect(s.res.crop).toBe(20);
    expect(last.loot.find(l => l.id === 'crop')?.amount).toBe(5);
    // 铁矿 10 全装下
    expect(s.res.iron_ore).toBe(10);
    expect(last.loot.find(l => l.id === 'iron_ore')?.amount).toBe(10);
    // 战报件数与实收一致
    for (const l of last.loot) expect((s.res[l.id] ?? 0) - (before[l.id] ?? 0)).toBeCloseTo(l.amount, 6);
    // 非基础原料不受单品上限
    expect(last.loot.find(l => l.id === 'cloth')?.amount).toBe(3);
    expect(s.res.cloth).toBe(503);
    // 受管的货都不超过上限
    for (const id of [...BASIC_ITEMS, 'thatch' as const]) {
      expect(s.res[id] ?? 0).toBeLessThanOrEqual(s.knobs.rawCap);
    }
    // 溢出不是静默的
    expect(s.feed.some(f => f.text.includes('农作物库满') && f.cls === 'warn')).toBe(true);
  });

  it('基础原料已满时缴获全数挡下：战报不写 0，呈报点名', () => {
    const s = strongTown(6);
    const { plan, result } = winCamp(s);
    s.knobs.rawCap = 20;
    for (const id of BASIC_ITEMS) s.res[id] = 0;
    s.res.thatch = 0;
    s.res.crop = 20;
    s.res.iron_ore = 20;
    const out = settleTrial(s, plan, result);
    const ids = out.report!.loot.map(l => l.id);
    expect(ids).not.toContain('crop');
    expect(ids).not.toContain('iron_ore');
    expect(out.report!.loot.every(l => l.amount > 0)).toBe(true);
    expect(s.res.crop).toBe(20);
    expect(s.res.iron_ore).toBe(20);
    // 非基础原料照旧入账
    expect(ids).toContain('sword');
    expect(s.feed.some(f => f.text.includes('农作物库满'))).toBe(true);
    expect(s.feed.some(f => f.text.includes('铁矿库满'))).toBe(true);
  });

  it('纳贡同样受 rawCap 约束：库满的那一样不入账并呈报', () => {
    const s = newGame(7);
    ensureWorld(s);
    s.world.cities![0].owner = PLAYER;
    s.knobs.rawCap = 50;
    s.res.crop = 50;
    s.res.iron_ore = 0;
    worldDay(s);
    // 农作物已在顶：纳贡全数挡下，库存不涨
    expect(s.res.crop).toBe(50);
    // 铁矿还有余量：照常入账，也不越过上限
    expect(s.res.iron_ore ?? 0).toBeGreaterThan(0);
    expect(s.res.iron_ore ?? 0).toBeLessThanOrEqual(50);
    expect(s.feed.some(f => f.text.includes('农作物库满'))).toBe(true);
  });

  it('商会回礼与议事回礼也受 rawCap 约束：账面直达不能把基础原料塞过上限', () => {
    const s = newGame(7);
    s.knobs.rawCap = 20;
    s.res.crop = 20;
    s.res.iron_ore = 18;
    s.market.offers = [{ id: 1, want: 'crop', n: 5, get: 'iron_ore', getN: 10, until: 100, taken: true }];
    expect(deliverOffer(s, 1).ok).toBe(true);
    expect(s.res.iron_ore).toBe(20);
    expect(s.feed.some(f => f.text.includes('铁矿库满'))).toBe(true);
    s.court.pending = [{
      id: 2, def: 'test', title: '测试', text: '', until: 100,
      choices: [{ id: 'a', label: '收下', hint: '', gain: { log: 10 } }],
    }];
    s.res.log = 18;
    expect(decidePetition(s, 2, 'a').ok).toBe(true);
    expect(s.res.log).toBe(20);
  });
});
