/* 核心层基础性质——开局形态、确定性、库存非负、存档往返与拒读。 */

import { describe, expect, it } from 'vitest';
import {
  FEED_MAX, ITEM_IDS, SAVE_VERSION, START_POP, advance, deserialize, dispatch, housingCap, newGame, orgOutputs, orgRollup,
  orgsOfTpl, personById, resOf, sanityCheck, serialize, tick,
  type GameState,
} from '@/core';
import { Bot } from './helpers/bot';
import { bootstrap } from './helpers/bootstrap';

const nonNegative = (s: GameState): void => {
  for (const id of ITEM_IDS) expect(resOf(s, id)).toBeGreaterThanOrEqual(-1e-6);
  for (const v of Object.values(s.piles)) expect(v).toBeGreaterThanOrEqual(-1e-6);
  for (const wips of Object.values(s.wip)) {
    for (const v of Object.values(wips)) expect(v as number).toBeGreaterThanOrEqual(-1e-6);
  }
};

describe('核心：开局', () => {
  it('十个人、一座市政厅、一翼一座仓库', () => {
    const s = newGame(1);
    expect(Object.keys(s.people).length).toBe(START_POP);
    expect(s.orgOrder.length).toBe(1);
    const hall = s.orgs[s.orgOrder[0]];
    expect(hall.hall).toBe(true);
    expect(hall.slots.mayor.persons.length).toBe(1);
    expect(s.people[hall.slots.mayor.persons[0]].name).toBe('你');
    expect(s.buildings.warehouse.length).toBe(1);
    expect(s.cityLeft.length + s.cityRight.length).toBe(1);
    expect(housingCap(s)).toBe(12);
    expect(s.feed.length).toBeGreaterThan(0);
    expect(sanityCheck(s)).toEqual([]);
  });

  it('仓库落在哪一翼由 seed 决定，且大致对半', () => {
    let left = 0;
    for (let seed = 1; seed <= 40; seed++) {
      if (newGame(seed).cityLeft.length === 1) left++;
    }
    expect(left).toBeGreaterThan(8);
    expect(left).toBeLessThan(32);
  });

  it('开局家底带够铁钉——梁柱构的门窗环节等不到锻造坊出钉', () => {
    const s = newGame(1);
    expect(resOf(s, 'nail')).toBeGreaterThanOrEqual(2);
    expect(resOf(s, 'log')).toBeGreaterThan(0);
  });
});

describe('核心：确定性', () => {
  const snapshot = (s: GameState): string =>
    JSON.stringify(Object.values(s.people).map(p => [p.name, p.attr, p.skills]));

  it('同 seed 同人：档案逐位相同，异 seed 不同', () => {
    expect(snapshot(newGame(7))).toBe(snapshot(newGame(7)));
    expect(serialize(newGame(7))).toBe(serialize(newGame(7)));
    expect(snapshot(newGame(7))).not.toBe(snapshot(newGame(8)));
  });

  it('分步等价：一次推 100 时与分十次推，结果逐位相同', () => {
    const setup = (): GameState => {
      const b = new Bot(newGame(3));
      b.try({ type: 'org.found', host: b.hall.id, slot: 'prod', tpl: 'prod_bureau' });
      advance(b.s, 10);
      for (const item of ['log', 'crop'] as const) dispatch(b.s, { type: 'policy.intake', item, on: true });
      b.employ();
      return b.s;
    };
    const a = setup();
    const c = setup();
    advance(a, 100);
    for (let i = 0; i < 10; i++) {
      advance(c, 10);
      // 中途读一遍状态不许影响结果
      void serialize(c);
    }
    expect(serialize(a)).toBe(serialize(c));
  });
});

describe('核心：账目', () => {
  it('库存无负：跑起来之后所有库存、场地堆、半成品都不为负', () => {
    const b = new Bot(newGame(5));
    b.try({ type: 'org.found', host: b.hall.id, slot: 'prod', tpl: 'prod_bureau' });
    b.until(() => b.orgOf('prod_bureau') !== undefined, 48, '生产局成立');
    const prod = b.orgOf('prod_bureau')!;
    b.found(prod, 'build', 'engineers');
    b.employ();
    for (const item of ['log', 'crop', 'iron_ore'] as const) b.try({ type: 'policy.intake', item, on: true });
    b.hours(300);
    nonNegative(b.s);
    expect(sanityCheck(b.s)).toEqual([]);
    expect(b.s.feed.length).toBeLessThanOrEqual(FEED_MAX);
  });
});

describe('核心：父组织门面', () => {
  it('父组织的在岗与产出是下辖子树的并集——不是另一个"一人组织"', () => {
    const s = bootstrap(1).s;
    const prod = orgsOfTpl(s, 'prod_bureau')[0];
    expect(prod).toBeDefined();
    const roll = orgRollup(s, prod);
    // 生产局下辖采集/建造/制造三摊，再往下还有伐木队等
    expect(roll.orgs).toBeGreaterThanOrEqual(3);
    expect(roll.on).toBeGreaterThan(0);
    const outputs = orgOutputs(s, prod);
    // 自己的模板没有工序，产出全从子槽来
    expect(outputs).toContain('log');
    expect(outputs).toContain('lumber');
  });
});

describe('核心：存档', () => {
  it('往返：写出再读回，状态一致且还能继续发指令', () => {
    const b = new Bot(newGame(9));
    b.try({ type: 'org.found', host: b.hall.id, slot: 'prod', tpl: 'prod_bureau' });
    advance(b.s, 25);
    const json = serialize(b.s);
    const loaded = deserialize(json);
    expect(loaded).not.toBeNull();
    const s2 = loaded as GameState;
    expect(s2.ver).toBe(SAVE_VERSION);
    expect(s2.feed.length).toBe(b.s.feed.length);
    // 人还在原来的岗上，索引已重建
    const hall = s2.orgs[s2.orgOrder[0]];
    const mayorId = hall.slots.mayor.persons[0];
    expect(personById(s2, mayorId)?.name).toBe('你');
    expect(sanityCheck(s2)).toEqual([]);
    const before = serialize(s2);
    // 开局六槽已坐满，找一个空槽（教育）验读档后还能发指令
    expect(dispatch(s2, { type: 'slot.putBest', org: hall.id, slot: 'edu' }).ok).toBe(true);
    expect(serialize(s2)).not.toBe(before);
    advance(s2, 5);
    tick(s2, 0.1);
    expect(sanityCheck(s2)).toEqual([]);
  });

  it('坏档与超前版本一律拒读', () => {
    expect(deserialize('')).toBeNull();
    expect(deserialize('{not json')).toBeNull();
    expect(deserialize('{"ver":1}')).toBeNull();
    expect(deserialize('{"ver":999,"people":{},"orgs":{}}')).toBeNull();
    expect(deserialize(serialize(newGame(2)).replace('"ver":1', '"ver":2'))).toBeNull();
  });
});
