/* 供料接线（组织间保底预留）的回归：别家订走的料先扣、收货方自己不受限、
   指令校验（料/供货方/预留档）、存档清悬空、旧档无接线。 */

import { describe, expect, it } from 'vitest';
import {
  ORGS, addOrgRaw, deserialize, dispatch, hasInputs, newGame, newPerson, putPerson, serialize, wiresOf,
  type GameState, type Org,
} from '@/core';

/** 一座只有锯木坊的城：锯架（可再加制梁台）、给定仓料 */
function sawmill(opts: { lumber?: number } = {}): { s: GameState; saw: Org } {
  const s = newGame(7);
  s.buildings.sawmill.push({ interior: { saw_horse: true }, org: 0, storeys: 1 });
  const saw = addOrgRaw(s, 'sawmill');
  const p = newPerson(s, '木匠', { attr: { str: 5, int: 5, agi: 5, cft: 5, cmd: 5 } });
  putPerson(s, saw, 'saw', p.id, true);
  s.res.log = 100;
  s.res.lumber = opts.lumber ?? 10;
  return { s, saw };
}

const stepOf = (tpl: 'sawmill' | 'woodshop', id: string) => ORGS[tpl].steps!.find(st => st.id === id)!;

describe('供料接线：预留语义', () => {
  it('别家订走的料先扣：锯木坊的刨光要让出木器坊的预留', () => {
    const { s, saw } = sawmill({ lumber: 10 });
    const shop = addOrgRaw(s, 'woodshop');
    const plane = stepOf('sawmill', 'plane');
    const shaft = stepOf('woodshop', 'shaft');
    expect(hasInputs(s, saw, plane)).toBe(true);
    expect(dispatch(s, { type: 'org.wire', org: shop.id, item: 'lumber', from: saw.id, keep: 10 }).ok).toBe(true);
    // 木材全被木器坊订走：刨光拿不到料，但收货方自己不受自己的预留限制
    expect(hasInputs(s, saw, plane)).toBe(false);
    expect(hasInputs(s, shop, shaft)).toBe(true);
    // 库存超过预留的部分照常可用
    s.res.lumber = 25;
    expect(hasInputs(s, saw, plane)).toBe(true);
  });

  it('撤掉接线后恢复；供货方不在册的接线不算数', () => {
    const { s, saw } = sawmill({ lumber: 10 });
    const shop = addOrgRaw(s, 'woodshop');
    const plane = stepOf('sawmill', 'plane');
    dispatch(s, { type: 'org.wire', org: shop.id, item: 'lumber', from: saw.id, keep: 10 });
    expect(hasInputs(s, saw, plane)).toBe(false);
    dispatch(s, { type: 'org.wire', org: shop.id, item: 'lumber', from: saw.id, keep: null });
    expect(wiresOf(shop)).toHaveLength(0);
    expect(hasInputs(s, saw, plane)).toBe(true);
    // 手改存档把供货方指到不存在的组织：读档清掉，预留不再生效
    dispatch(s, { type: 'org.wire', org: shop.id, item: 'lumber', from: saw.id, keep: 10 });
    const raw = JSON.parse(serialize(s));
    raw.orgs[shop.id].wires[0].from = 999;
    const old = deserialize(JSON.stringify(raw))!;
    expect(wiresOf(old.orgs[shop.id])).toHaveLength(0);
  });
});

describe('供料接线：指令校验', () => {
  it('不吃的料、自供、不产这样料的供货方、坏预留都拒', () => {
    const { s, saw } = sawmill();
    const shop = addOrgRaw(s, 'woodshop');
    // 锯木坊不吃木材以外的成品，也不吃自己不出现在进料里的东西
    expect(dispatch(s, { type: 'org.wire', org: saw.id, item: 'lumber', from: shop.id, keep: 10 }).ok).toBe(false);
    expect(dispatch(s, { type: 'org.wire', org: shop.id, item: 'lumber', from: shop.id, keep: 10 }).ok).toBe(false);
    expect(dispatch(s, { type: 'org.wire', org: shop.id, item: 'ingot', from: saw.id, keep: 10 }).ok).toBe(false);
    expect(dispatch(s, { type: 'org.wire', org: shop.id, item: 'lumber', from: saw.id, keep: 0 }).ok).toBe(false);
    expect(dispatch(s, { type: 'org.wire', org: shop.id, item: 'lumber', from: 999, keep: 10 }).ok).toBe(false);
  });

  it('同一样料只留一条：再落一条就是改供货方/预留档', () => {
    const { s, saw } = sawmill();
    const shop = addOrgRaw(s, 'woodshop');
    expect(dispatch(s, { type: 'org.wire', org: shop.id, item: 'lumber', from: saw.id, keep: 10 }).ok).toBe(true);
    expect(dispatch(s, { type: 'org.wire', org: shop.id, item: 'lumber', from: saw.id, keep: 40 }).ok).toBe(true);
    expect(wiresOf(shop)).toEqual([{ item: 'lumber', from: saw.id, keep: 40 }]);
  });

  it('存档往返：接线保住；旧档没有接线字段不报错', () => {
    const { s, saw } = sawmill();
    const shop = addOrgRaw(s, 'woodshop');
    dispatch(s, { type: 'org.wire', org: shop.id, item: 'lumber', from: saw.id, keep: 20 });
    const round = deserialize(serialize(s))!;
    expect(wiresOf(round.orgs[shop.id])).toEqual([{ item: 'lumber', from: saw.id, keep: 20 }]);
    const raw = JSON.parse(serialize(s));
    delete raw.orgs[shop.id].wires;
    const old = deserialize(JSON.stringify(raw))!;
    expect(wiresOf(old.orgs[shop.id])).toHaveLength(0);
  });
});
