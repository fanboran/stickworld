/* 施工优先——队头施工单还没付的料，产线只能在余量里取。
   回归一个真实事故：冶炼坊的地基只要两根原木，却排在一口气把六种木料攒到目标库存的锯木坊后面，
   等了一百六十多时——玩家那段时间"下一步"一直写着"施工等料"，什么也做不了。 */

import { describe, expect, it } from 'vitest';
import { ORGS } from '@/core/catalog/orgs';
import { enqueue } from '@/core/sim/construct';
import {
  advance, advise, advisorSpare, applyAct, dispatch, hasInputs, heldForConstruction, HELD, newGame, resOf, reservedOf, stallInfo, tips, type GameState,
} from '@/core';
import { bootstrap } from './helpers/bootstrap';

const SAW = ORGS.sawmill.steps!;
const step = (id: string) => SAW.find(st => st.id === id)!;

/** 跑到锻造坊成立的一座城：锯木坊六道工序的设备都在、人也在 */
function sawmillTown() {
  const b = bootstrap(3);
  b.employ();
  return b;
}

describe('核心：施工优先', () => {
  it('队头施工单还没付的料按品种预留；付掉的环节不再占', () => {
    const s = newGame(1);
    enqueue(s, 'shell', 'house', '', -1, 'left');
    // 地基 2＋立架 6＋铺椽 2＋筑墙 4 根原木，铺顶 4 茅草，门窗 2 木板
    expect(reservedOf(s)).toEqual({ log: 14, thatch: 4, plank: 2 });
    s.buildOrders[0].phases.find(p => p.id === 'foundation')!.paid = true;
    expect(reservedOf(s).log).toBe(12);
    s.buildOrders.length = 0;
    expect(reservedOf(s)).toEqual({});
  });

  it('产线只动余量：施工要的料现存够付的，产它的工序照样让料', () => {
    const b = sawmillTown();
    const s = b.s;
    const mill = b.orgOf('sawmill')!;
    s.buildOrders.length = 0;
    // 冶炼坊开工那一刻的仓库：几种木料都攒够了，原木见底
    Object.assign(s.res, { log: 1, lumber: 5, plank: 0, beam: 20, shingle: 20, door: 20, window: 20 });
    expect(hasInputs(s, mill, step('saw'))).toBe(true);
    enqueue(s, 'shell', 'smelter', '', -1, 'right');
    const reserved = reservedOf(s);
    expect(reserved.log).toBe(14);
    // 锯解把原木变木材，冶炼坊不要木材——它得给地基让出原木
    expect(hasInputs(s, mill, step('saw'))).toBe(false);
    expect(heldForConstruction(s, mill, step('saw'))).toEqual(reserved);
    // 制梁把原木变木梁，冶炼坊要木梁——可仓里二十根够付了，照样让
    expect(heldForConstruction(s, mill, step('beam'))).toEqual(reserved);
    // 刨光把木材变木板，冶炼坊缺木板——它照常吃料，不然施工等它的板、它等施工让料
    expect(hasInputs(s, mill, step('plane'))).toBe(true);
    expect(heldForConstruction(s, mill, step('plane'))).toEqual({});
    // 组织卡上说清为什么歇着：料在仓里，但是队头施工单留着的——不是缺料
    s.buildOrders.length = 0;
    enqueue(s, 'interior', 'forge', 'furnace', 0);
    Object.assign(s.res, { lumber: 3, plank: 8, iron_ore: 2, charcoal: 0 });
    const kiln = b.orgOf('kiln_crew')!;
    expect(stallInfo(s, kiln)).toEqual([HELD]);
  });

  it('产线真让了：原木一进仓就归地基，不会被锯木坊先吃掉', () => {
    const b = sawmillTown();
    const s = b.s;
    s.buildOrders.length = 0;
    Object.assign(s.res, { log: 0, lumber: 0, plank: 0, beam: 0, shingle: 0, door: 0, window: 0 });
    enqueue(s, 'shell', 'smelter', '', -1, 'right');
    // 每时运进一根原木（锯木坊、烧炭队都在等着吃）：场地清完地基一开工，两根原木就该到手
    let paidAt = -1;
    for (let h = 1; h <= 30 && paidAt < 0; h++) {
      s.res.log = resOf(s, 'log') + 1;
      advance(s, 1);
      if (s.buildOrders[0]?.phases.find(p => p.id === 'foundation')!.paid) paidAt = h;
    }
    expect(paidAt).toBeGreaterThan(0);
    expect(paidAt).toBeLessThanOrEqual(12);
  });

  it('歇线与让料不算毛病：提示里不报，缺原料才报', () => {
    const b = sawmillTown();
    const s = b.s;
    s.buildOrders.length = 0;
    for (const org of [b.orgOf('sawmill')!, b.orgOf('kiln_crew')!]) org.settings.stockTarget = '满1';
    // 产出都压到库存线：全线歇着。冶炼/锻造不在本条的考察范围，给足料免得它们缺原料报警
    Object.assign(s.res, { lumber: 5, plank: 5, charcoal: 5, log: 5, iron_ore: 10 });
    expect(stallInfo(s, b.orgOf('kiln_crew')!)).toContain('库存达标·歇线');
    expect(tips(s).some(t => t.id.startsWith('stall:'))).toBe(false);
  });
});

describe('核心：引导篇的节奏', () => {
  /** 照着"下一步"走，直到条件成立；返回走到第几时 */
  function until(s: GameState, cond: () => boolean, max: number): number {
    for (let h = 0; h < max && !cond(); h++) {
      const step = advise(s);
      if (step?.act) applyAct(s, step.act);
      for (const t of tips(s)) if (t.act) applyAct(s, t.act, advisorSpare(s));
      for (const g of s.daily.goals) if (g.done && !g.claimed) dispatch(s, { type: 'daily.claim', id: g.id });
      advance(s, 1);
    }
    return s.hours;
  }

  it('冶炼坊排上队之后，六十时之内落成', () => {
    const s = newGame(7);
    // 引导只走到第一把铁剑（剑由锻造坊直接化铁矿打出）；冶炼坊是剑之后的建材线，这里手动排上队验施工节奏
    expect(until(s, () => resOf(s, 'sword') >= 1, 500)).toBeLessThan(500);
    const queued = s.hours;
    enqueue(s, 'shell', 'smelter', '', -1, 'right');
    expect(until(s, () => s.buildings.smelter.length > 0, 120) - queued).toBeLessThanOrEqual(60);
  });

  it('照着"下一步"点，四百六十时之内打到第一把铁剑', () => {
    const s = newGame(7);
    expect(until(s, () => resOf(s, 'sword') >= 1, 600)).toBeLessThanOrEqual(460);
  });
});
