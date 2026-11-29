/* 搭把手——点一下真的往前走一小段、帮到头就停；缺料、没人时直说帮不上。
   口径：一下 3% 总工作量（小单至少 0.5），每张单最多帮 30%。 */

import { describe, expect, it } from 'vitest';
import { ITEM_IDS } from '@/core/catalog/items';
import { advance, handStatus, lendHand, newGame, serialize, deserialize, HELP_CAP, HELP_SHARE, type GameState } from '@/core';
import { enqueue } from '@/core/sim/construct';
import { bootstrap } from './helpers/bootstrap';

/** 跑到锻造坊成立的一座城：工程队的人都在岗 */
function town() {
  const b = bootstrap(3);
  b.employ();
  b.s.buildOrders.length = 0;
  return b.s;
}

/** 每样料都给够：只受人手与上限影响 */
const plenty = (s: GameState, zero: string[] = []): void => {
  for (const id of ITEM_IDS) s.res[id] = zero.includes(id) ? 0 : 50;
};

const total = (s: GameState): number => s.buildOrders[0].phases.reduce((a, p) => a + p.vol, 0);

describe('搭把手', () => {
  it('搭一下：总进度往前走一小段，一下正好是总工作量的百分之三', () => {
    const s = town();
    plenty(s);
    enqueue(s, 'shell', 'house', '', -1, 'left');
    advance(s, 0.1); // 先让第一道环节付料开工（施工 5 倍速，半时已快做完备料）
    const ord = s.buildOrders[0];
    const before = ord.done;
    const r = lendHand(s);
    expect(r.ok).toBe(true);
    expect(r.amount).toBeCloseTo(Math.max(0.5, HELP_SHARE * total(s)), 6);
    expect(ord.done - before).toBeCloseTo(r.amount, 6);
    expect(r.left).toBeGreaterThan(0);
    expect(handStatus(s).ok).toBe(true);
  });

  it('帮到头：一张单最多帮三成，之后按钮变成帮够了', () => {
    const s = town();
    plenty(s);
    enqueue(s, 'shell', 'house', '', -1, 'left');
    const ord = s.buildOrders[0];
    // 只验搭把手自己的上限：把料一次付清，不推施工队，免得 5 倍速下整单先干完
    for (const p of ord.phases) p.paid = true;
    const vol = total(s);
    let sum = 0;
    for (let i = 0; i < 40; i++) {
      const r = lendHand(s);
      if (!r.ok) break;
      sum += r.amount;
    }
    expect(sum).toBeLessThanOrEqual(HELP_CAP * vol + 1e-6);
    expect(sum).toBeGreaterThan(HELP_CAP * vol - 1);
    expect(handStatus(s).ok).toBe(false);
    expect(handStatus(s).why).toContain('帮得差不多');
  });

  it('缺料：帮不上，直说缺料——不替玩家垫料款', () => {
    const s = town();
    plenty(s);
    enqueue(s, 'shell', 'house', '', -1, 'left');
    // 等第一道（免费的）做完，下一道就是要料的环节
    for (let i = 0; i < 100 && !s.buildOrders[0]?.phases[0].finished; i++) advance(s, 0.5);
    expect(s.buildOrders[0].phases[0].finished).toBe(true);
    // 把料清空、在办环节退回没付料：模拟下一道工序停在等料（不动采集端，免得跑出料来）
    for (const id of ITEM_IDS) s.res[id] = 0;
    for (const p of s.buildOrders[0].phases) if (!p.finished) p.paid = false;
    const r = lendHand(s);
    expect(r.ok).toBe(false);
    expect(r.why).toContain('缺料');
    expect(handStatus(s).why).toContain('缺料');
  });

  it('没人：没派工种就搭不上手', () => {
    const s = newGame(5);
    plenty(s);
    enqueue(s, 'shell', 'house', '', -1, 'left');
    expect(handStatus(s).ok).toBe(false);
    expect(handStatus(s).why).toContain('没人');
    expect(lendHand(s).ok).toBe(false);
  });

  it('旧档里的施工单没有搭把手字段：读档补零，不崩', () => {
    const s = town();
    plenty(s);
    enqueue(s, 'shell', 'house', '', -1, 'left');
    const raw = JSON.parse(serialize(s)) as { buildOrders: Array<Record<string, unknown>> };
    delete raw.buildOrders[0].helped;
    const back = deserialize(JSON.stringify(raw))!;
    expect(back.buildOrders[0].helped).toBe(0);
  });
});
