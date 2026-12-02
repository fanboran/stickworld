/* 预计时间——估计要跟实际完工对得上：料够时按人手推出来的时刻，就是真跑下去的完工时刻；
   料不够时说得出缺什么、至少多久；料在进时给得出区间；排在前面的单也算进去。 */

import { describe, expect, it } from 'vitest';
import { ITEM_IDS, type ItemId } from '@/core/catalog/items';
import { advance, orderEta, etaText, type GameState } from '@/core';
import { enqueue } from '@/core/sim/construct';
import { bootstrap } from './helpers/bootstrap';

/** 跑到锻造坊成立的一座城：工程队的人都在岗 */
function town() {
  const b = bootstrap(3);
  b.employ();
  b.s.buildOrders.length = 0;
  return b.s;
}

/** 每样料都给够：估计只受人手影响 */
const plenty = (s: GameState, zero: string[] = []): void => {
  for (const id of ITEM_IDS) s.res[id] = zero.includes(id) ? 0 : 50;
};

const isHouse = (o: { b: string }): boolean => o.b === 'house';

/** 队头那张单最靠后的收费环节 */
const lastPaid = (s: GameState) => [...s.buildOrders[0].phases].reverse().find(p => Object.keys(p.cost).length > 0)!;

describe('预计时间', () => {
  it('料够：推出来的时刻就是实际完工的时刻', () => {
    const s = town();
    plenty(s);
    enqueue(s, 'shell', 'house', '', -1, 'left');
    const e = orderEta(s, isHouse)!;
    const t = e.plain!;
    expect(t).toBeGreaterThan(0);
    expect(e.missing).toEqual({});
    expect(etaText(e)).toBe(`还要约 ${t < 1 ? '不到 1' : Math.round(t)} 时`);

    // 估的是连续时间，实际按 0.1 时一拍跑：环节切换的取整误差可能吃掉小半时，
    // 测试留一时余量（界面本身也只显示"约 N 时"）
    const early = structuredClone(s);
    advance(early, Math.max(0, t - 1));
    expect(early.buildOrders.some(isHouse)).toBe(true);
    const done = structuredClone(s);
    advance(done, t + 1);
    expect(done.buildOrders.some(isHouse)).toBe(false);
    expect(done.buildings.house.length).toBeGreaterThan(s.buildings.house.length);
  });

  it('料不够：说得出至少多久、缺的是哪样', () => {
    const s = town();
    enqueue(s, 'shell', 'house', '', -1, 'left');
    // 最靠后的那道收费环节，把它要的头一样料归零：前面的环节照做，到它开工时付不起
    const [item, need] = Object.entries(lastPaid(s).cost)[0] as [ItemId, number];
    plenty(s, [item]);
    const e = orderEta(s, isHouse)!;
    expect(e.work).not.toBeNull();
    expect(e.plain).toBeNull();
    expect(e.drift).toBeNull();
    expect(e.missing[item]).toBeGreaterThanOrEqual(need);
    expect(etaText(e)).toBe(`至少 ${e.work! < 1 ? '不到 1' : Math.round(e.work!)} 时，还要等料`);
  });

  it('料在进：把等料算进去，给的是区间；上界离谱就不给区间；料不进或往外流就估不出', () => {
    const s = town();
    enqueue(s, 'shell', 'house', '', -1, 'left');
    const [item, need] = Object.entries(lastPaid(s).cost)[0] as [ItemId, number];
    plenty(s, [item]);
    const flowing = orderEta(s, isHouse, { [item]: need })!;
    expect(flowing.drift).not.toBeNull();
    expect(flowing.drift!).toBeGreaterThanOrEqual(flowing.work!);
    expect(etaText(flowing)).toMatch(/^还要约 \d+(~\d+)? 时$/);
    // 进得很慢：上界远不止下界的两倍半，不说区间，只说至少多久
    const slow = { ...flowing, drift: flowing.work! * 4 };
    expect(etaText(slow)).toBe(`至少 ${Math.round(slow.work!)} 时，还要等料`);
    expect(orderEta(s, isHouse, { [item]: 0 })!.drift).toBeNull();
    expect(orderEta(s, isHouse, { [item]: -1 })!.drift).toBeNull();
  });

  it('排在前面的单也算进去：队里第二张单比第一张晚完工', () => {
    const s = town();
    plenty(s);
    enqueue(s, 'shell', 'house', '', -1, 'left');
    enqueue(s, 'shell', 'warehouse', '', -1, 'right');
    const first = orderEta(s, isHouse)!;
    const second = orderEta(s, o => o.b === 'warehouse')!;
    expect(second.plain!).toBeGreaterThan(first.plain!);
    // 不在队列里的单不给估计
    expect(orderEta(s, o => o.b === 'forge')).toBeNull();
  });

  it('没有匠人：直说没人在施工，不给数', () => {
    expect(etaText({ work: null, plain: null, drift: null, missing: {} })).toBe('没人在施工');
  });
});
