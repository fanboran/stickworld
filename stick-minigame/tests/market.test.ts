/* 商会委托——板上自动来单、接单占位、交货扣库存回礼、过期撤单算错过。 */

import { describe, expect, it } from 'vitest';
import { advance, deliverOffer, dropOffer, marketView, newGame, runMarket, takeOffer } from '@/core';

/** 空板起步的一局＋一张手摆的单（不依赖随机来单，测动作本身） */
function board() {
  const s = newGame(21);
  s.market = {
    offers: [
      { id: 1, want: 'log', n: 20, get: 'iron_ore', getN: 8, until: 100 },
      { id: 2, want: 'crop', n: 15, get: 'lumber', getN: 7, until: 100 },
      { id: 3, want: 'iron_ore', n: 10, get: 'charcoal', getN: 6, until: 100 },
    ],
    nextAt: 1e9, nextId: 4, done: 0, missed: 0,
  };
  return s;
}

describe('商会委托', () => {
  it('到点自动来单，单上的货与回礼都在目录里', () => {
    const s = newGame(7);
    advance(s, 6.2);
    const v = marketView(s);
    expect(v.rows.length).toBe(1);
    const o = s.market.offers[0];
    expect(o.want).not.toBe(o.get);
    expect(o.n).toBeGreaterThan(0);
    expect(o.getN).toBeGreaterThan(0);
    expect(o.until).toBeGreaterThan(s.hours);
    // 板上最多三张，久了也不超
    advance(s, 80);
    expect(s.market.offers.length).toBeLessThanOrEqual(3);
  });

  it('接单占承接位：同时最多两单，没接的单不能交', () => {
    const s = board();
    expect(deliverOffer(s, 1).ok).toBe(false);
    expect(takeOffer(s, 1).ok).toBe(true);
    expect(takeOffer(s, 2).ok).toBe(true);
    expect(takeOffer(s, 3).ok).toBe(false);
    expect(marketView(s).taken).toBe(2);
  });

  it('交货：扣仓库的货、回礼入库、计一张已交', () => {
    const s = board();
    s.res.log = 30;
    s.res.iron_ore = 0;
    takeOffer(s, 1);
    const r = deliverOffer(s, 1);
    expect(r.ok).toBe(true);
    expect(s.res.log).toBe(10);
    expect(s.res.iron_ore).toBe(8);
    expect(s.market.done).toBe(1);
    expect(s.market.offers.some(o => o.id === 1)).toBe(false);
  });

  it('库存不够就不让交；撤掉接过的单记一次错过', () => {
    const s = board();
    s.res.log = 5;
    takeOffer(s, 1);
    const r = deliverOffer(s, 1);
    expect(r.ok).toBe(false);
    if (!r.ok) expect(r.why).toContain('还差');
    dropOffer(s, 1);
    expect(s.market.missed).toBe(1);
    expect(s.market.offers.some(o => o.id === 1)).toBe(false);
  });

  it('到期撤单：接过的单过期算错过，没接的静默撤掉', () => {
    const s = board();
    s.res.log = 30;
    takeOffer(s, 1);
    s.market.offers[1].until = s.hours;
    s.hours = 200;
    runMarket(s);
    expect(s.market.missed).toBe(1);
    expect(s.market.offers.map(o => o.id)).not.toContain(1);
    expect(s.market.offers.map(o => o.id)).not.toContain(2);
  });
});
