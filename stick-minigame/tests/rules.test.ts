/* 生产规则（条件→动作）的回归：停线真的停、增产真的多分工时、配额按工序覆盖组织目标，
   条件按仓里存料门控；存档往返保住规则、悬空规则被清掉；门口堆货会教玩家搭第一条规则。 */

import { describe, expect, it } from 'vitest';
import {
  RULE_STOP, advance, applyAct, condOptions, deserialize, dispatch, newGame, newPerson, orgThroughput, putPerson,
  rulesOf, serialize, stallFix, stallInfo, tips, addOrgRaw,
  type GameState, type Org, type RuleAct, type RuleWhen,
} from '@/core';

/** 一座只有锯木坊的城：锯架（可再加制梁台）、给定仓料与库存目标 */
function sawmill(opts: { log?: number; lumber?: number; target?: string; beam?: boolean; two?: boolean } = {}): { s: GameState; saw: Org } {
  const s = newGame(7);
  s.buildings.sawmill.push({
    interior: opts.beam ? { saw_horse: true, beam_bench: true } : { saw_horse: true },
    org: 0,
    storeys: 1,
  });
  const saw = addOrgRaw(s, 'sawmill');
  saw.settings.stockTarget = opts.target ?? '满20';
  const p = newPerson(s, '木匠', { attr: { str: 5, int: 5, agi: 5, cft: 5, cmd: 5 } });
  putPerson(s, saw, 'saw', p.id, true);
  if (opts.two) {
    const q = newPerson(s, '梁匠', { attr: { str: 5, int: 5, agi: 5, cft: 5, cmd: 5 } });
    putPerson(s, saw, 'beam', q.id, true);
  }
  s.res.log = opts.log ?? 100;
  s.res.lumber = opts.lumber ?? 0;
  return { s, saw };
}

const sawRow = (s: GameState, saw: Org) => orgThroughput(s, saw).steps.find(r => r.id === 'saw')!;
const beamRow = (s: GameState, saw: Org) => orgThroughput(s, saw).steps.find(r => r.id === 'beam')!;

const setAct = (s: GameState, saw: Org, act: RuleAct, when: RuleWhen | null = 'always') =>
  dispatch(s, { type: 'org.rule', org: saw.id, index: 0, when, act });

describe('生产规则：动作接进模拟', () => {
  it('停线：这道工序不转，按"规则停线"歇着而不是报故障', () => {
    const { s, saw } = sawmill();
    expect(sawRow(s, saw).ratePerHour).toBeGreaterThan(0);
    expect(setAct(s, saw, { kind: 'stop', step: 'saw' }).ok).toBe(true);
    const row = sawRow(s, saw);
    expect(row.bind).toBe('rule');
    expect(row.ratePerHour).toBe(0);
    expect(stallInfo(s, saw)).toContain(RULE_STOP);
    expect(stallFix(s, saw)).toBeNull();
    // 真跑也不出木材
    const before = s.buildings.sawmill[0].out?.lumber ?? 0;
    for (let i = 0; i < 20; i++) advance(s, 0.1);
    expect(s.buildings.sawmill[0].out?.lumber ?? 0).toBe(before);
  });

  it('配额：按工序覆盖组织统一库存目标', () => {
    const { s, saw } = sawmill({ lumber: 5, target: '不限' });
    expect(sawRow(s, saw).bind).toBe('none');
    expect(setAct(s, saw, { kind: 'quota', step: 'saw', n: 5 }).ok).toBe(true);
    const row = sawRow(s, saw);
    expect(row.bind).toBe('target');
    expect(row.detail).toContain('规则配额已到：木材 5');
    expect(row.ratePerHour).toBe(0);
  });

  it('配额只按仓库判：门口压着货不算到线，下游仍有料可拿', () => {
    const { s, saw } = sawmill({ lumber: 1, target: '不限' });
    s.buildings.sawmill[0].out = { lumber: 9 };
    expect(setAct(s, saw, { kind: 'quota', step: 'saw', n: 10 }).ok).toBe(true);
    // 仓里只有 1 件、门口 9 件：配额管仓里的供货线，这道工序还要转
    expect(sawRow(s, saw).bind).toBe('none');
    expect(sawRow(s, saw).ratePerHour).toBeGreaterThan(0);
    s.res.lumber = 10;
    expect(sawRow(s, saw).bind).toBe('target');
  });

  it('条件：仓里料低于阈值才生效，货补上来自动恢复', () => {
    const { s, saw } = sawmill({ log: 10 });
    expect(setAct(s, saw, { kind: 'stop', step: 'saw' }, { kind: 'stock', item: 'log', below: 5 }).ok).toBe(true);
    // 原木 10 > 5：条件不成立，照常转
    expect(sawRow(s, saw).bind).toBe('none');
    expect(sawRow(s, saw).ratePerHour).toBeGreaterThan(0);
    s.res.log = 2;
    expect(sawRow(s, saw).bind).toBe('rule');
    expect(sawRow(s, saw).ratePerHour).toBe(0);
    s.res.log = 30;
    expect(sawRow(s, saw).bind).toBe('none');
  });

  it('增产：同株两道工序分工时，被增产的那道拿双倍份额', () => {
    const { s, saw } = sawmill({ beam: true, two: true, target: '不限' });
    expect(sawRow(s, saw).share).toBeCloseTo(0.5, 6);
    expect(setAct(s, saw, { kind: 'boost', step: 'saw' }).ok).toBe(true);
    expect(sawRow(s, saw).share).toBeCloseTo(2 / 3, 6);
    expect(beamRow(s, saw).share).toBeCloseTo(1 / 3, 6);
    expect(sawRow(s, saw).ratePerHour).toBeGreaterThan(beamRow(s, saw).ratePerHour);
  });

  it('只给动作不给条件：按"始终"读，规则当场生效', () => {
    const { s, saw } = sawmill();
    expect(dispatch(s, { type: 'org.rule', org: saw.id, index: 0, act: { kind: 'stop', step: 'saw' } }).ok).toBe(true);
    expect(rulesOf(saw)[0]).toEqual({ when: 'always', act: { kind: 'stop', step: 'saw' } });
    expect(sawRow(s, saw).bind).toBe('rule');
  });
});

describe('生产规则：指令与存档', () => {
  it('悬空规则被拒：没有这道工序、规则位越界', () => {
    const { s, saw } = sawmill();
    expect(dispatch(s, { type: 'org.rule', org: saw.id, index: 0, act: { kind: 'stop', step: 'nope' } }).ok).toBe(false);
    expect(dispatch(s, { type: 'org.rule', org: saw.id, index: 9, act: { kind: 'stop', step: 'saw' } }).ok).toBe(false);
  });

  it('存档往返：规则保住；指向已删工序的半截被清掉', () => {
    const { s, saw } = sawmill();
    setAct(s, saw, { kind: 'quota', step: 'saw', n: 40 }, { kind: 'stock', item: 'log', below: 20 });
    const round = deserialize(serialize(s))!;
    expect(rulesOf(round.orgs[saw.id])[0]).toEqual({ when: { kind: 'stock', item: 'log', below: 20 }, act: { kind: 'quota', step: 'saw', n: 40 } });
    // 手改存档塞一道不存在的工序：读档时清掉动作；条件也没了 → 整条规则不留
    const raw = JSON.parse(serialize(s));
    raw.orgs[saw.id].rules[0] = { when: null, act: { kind: 'stop', step: 'gone' } };
    const bad = deserialize(JSON.stringify(raw))!;
    expect(rulesOf(bad.orgs[saw.id])).toHaveLength(0);
  });
});

describe('生产规则：门口/缺员/下游三类条件', () => {
  it('门口堆积：自家出货口合计到线才生效，货被收走自动撤', () => {
    const { s, saw } = sawmill({ target: '不限' });
    expect(setAct(s, saw, { kind: 'stop', step: 'saw' }, { kind: 'out', above: 10 }).ok).toBe(true);
    s.buildings.sawmill[0].out = { lumber: 9 };
    expect(sawRow(s, saw).bind).toBe('none');
    s.buildings.sawmill[0].out = { lumber: 9, beam: 2 };
    expect(sawRow(s, saw).bind).toBe('rule');
    expect(sawRow(s, saw).ratePerHour).toBe(0);
    s.buildings.sawmill[0].out = {};
    expect(sawRow(s, saw).bind).toBe('none');
  });

  it('岗位缺员：槽空着条件成立，补人后自动撤', () => {
    const { s, saw } = sawmill({ target: '不限' });
    expect(setAct(s, saw, { kind: 'stop', step: 'saw' }, { kind: 'vacancy', slot: 'beam' }).ok).toBe(true);
    expect(sawRow(s, saw).bind).toBe('rule');
    const p = newPerson(s, '梁匠', { attr: { str: 5, int: 5, agi: 5, cft: 5, cmd: 5 } });
    putPerson(s, saw, 'beam', p.id, true);
    expect(sawRow(s, saw).bind).toBe('none');
  });

  it('下游缺料：下游真吃这样料才给候选，仓里见底时触发', () => {
    const { s, saw } = sawmill({ log: 100, target: '不限' });
    const shop = addOrgRaw(s, 'woodshop');
    expect(setAct(s, saw, { kind: 'stop', step: 'saw' }, { kind: 'lack', org: shop.id, item: 'lumber', below: 5 }).ok).toBe(true);
    s.res.lumber = 20;
    expect(sawRow(s, saw).bind).toBe('none');
    s.res.lumber = 2;
    expect(sawRow(s, saw).bind).toBe('rule');
  });

  it('条件候选带齐三类；指令拒绝悬空目标与坏阈值', () => {
    const { s, saw } = sawmill();
    const shop = addOrgRaw(s, 'woodshop');
    const opts = condOptions(s, saw);
    expect(opts).toContainEqual({ kind: 'out', above: 10 });
    expect(opts).toContainEqual({ kind: 'vacancy', slot: 'saw' });
    expect(opts).toContainEqual({ kind: 'lack', org: shop.id, item: 'lumber', below: 10 });
    expect(dispatch(s, { type: 'org.rule', org: saw.id, index: 0, when: { kind: 'lack', org: 999, item: 'lumber', below: 5 } }).ok).toBe(false);
    expect(dispatch(s, { type: 'org.rule', org: saw.id, index: 0, when: { kind: 'vacancy', slot: 'nope' } }).ok).toBe(false);
    expect(dispatch(s, { type: 'org.rule', org: saw.id, index: 0, when: { kind: 'out', above: 0 } }).ok).toBe(false);
  });

  it('旧档 {item, below} 读成仓料条件', () => {
    const { s, saw } = sawmill();
    setAct(s, saw, { kind: 'stop', step: 'saw' }, { kind: 'stock', item: 'log', below: 20 });
    const raw = JSON.parse(serialize(s));
    raw.orgs[saw.id].rules[0].when = { item: 'log', below: 20 };
    const old = deserialize(JSON.stringify(raw))!;
    expect(rulesOf(old.orgs[saw.id])[0]).toEqual({
      when: { kind: 'stock', item: 'log', below: 20 },
      act: { kind: 'stop', step: 'saw' },
    });
  });
});

describe('生产规则：门口堆货的引导', () => {
  it('门口堆到半坪且没有规则：提示教一条低配额，照做后落进规则位', () => {
    const { s, saw } = sawmill({ target: '不限' });
    s.buildings.sawmill[0].out = { lumber: 20, beam: 5 };
    const tip = tips(s).find(t => t.id === `rule:${saw.id}`);
    expect(tip).toBeTruthy();
    expect(tip!.act?.kind).toBe('orgRule');
    expect(applyAct(s, tip!.act!).ok).toBe(true);
    expect(rulesOf(saw)[0]).toEqual({ when: 'always', act: { kind: 'quota', step: 'saw', n: 10 } });
    // 教过一次就不再提
    expect(tips(s).some(t => t.id === `rule:${saw.id}`)).toBe(false);
  });
});
