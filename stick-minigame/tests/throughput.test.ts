/* 吞吐与瓶颈模型的回归——只读快照必须与模拟同口径：
   缺人/缺料/缺设备/库存目标各卡各的工序；人手够料够时，模型报的每时产出要和实际跑出来的一致。 */

import { describe, expect, it } from 'vitest';
import {
  addOrgRaw, advance, newGame, newPerson, orgThroughput, productionOverview, putPerson,
  type GameState, type Org,
} from '@/core';

interface SawmillOpts {
  /** 装锯架（锯解的设备） */
  equip?: boolean;
  log?: number;
  lumber?: number;
  /** 库存目标（默认满20，与面板默认一致） */
  target?: string;
  /** 派一个人上锯解岗 */
  staff?: boolean;
}

/** 一座只有锯木坊的城：锯架、一个工艺 5 的匠人、指定的仓料 */
function sawmill(opts: SawmillOpts = {}): { s: GameState; saw: Org } {
  const s = newGame(7);
  s.buildings.sawmill.push({
    interior: opts.equip === false ? {} : { saw_horse: true },
    org: 0,
    storeys: 1,
  });
  const saw = addOrgRaw(s, 'sawmill');
  saw.settings.stockTarget = opts.target ?? '满20';
  if (opts.staff !== false) {
    const p = newPerson(s, '木匠', { attr: { str: 5, int: 5, agi: 5, cft: 5, cmd: 5 } });
    putPerson(s, saw, 'saw', p.id, true);
  }
  s.res.log = opts.log ?? 10;
  s.res.lumber = opts.lumber ?? 0;
  return { s, saw };
}

const sawRow = (s: GameState, saw: Org) => orgThroughput(s, saw).steps.find(r => r.id === 'saw')!;

describe('组织吞吐：工序岗的卡点', () => {
  it('缺人卡工序：岗上没人，这段产线不出数', () => {
    const { s, saw } = sawmill({ staff: false });
    const t = orgThroughput(s, saw);
    const row = sawRow(s, saw);
    expect(row.bind).toBe('staff');
    expect(row.ratePerHour).toBe(0);
    expect(t.binding?.bind).toBe('staff');
    expect(t.outPerHour.lumber ?? 0).toBe(0);
  });

  it('缺料卡工序：设备与人都在，仓库没有原木', () => {
    const { s, saw } = sawmill({ log: 0, lumber: 0 });
    const row = sawRow(s, saw);
    expect(row.bind).toBe('input');
    expect(row.detail).toContain('原木');
    expect(row.ratePerHour).toBe(0);
  });

  it('缺设备卡工序：人上了岗，但没装锯架', () => {
    const { s, saw } = sawmill({ equip: false });
    const row = sawRow(s, saw);
    expect(row.bind).toBe('equip');
    expect(row.detail).toContain('锯架');
    expect(row.ratePerHour).toBe(0);
  });

  it('库存目标停机：木材已到线，这道工序自己歇', () => {
    const { s, saw } = sawmill({ log: 100, lumber: 20 });
    const t = orgThroughput(s, saw);
    const row = sawRow(s, saw);
    expect(row.bind).toBe('target');
    expect(row.ratePerHour).toBe(0);
    // 目标歇线不是"卡住"：卡点清单不列这道工序
    expect(t.blocked.some(b => b.id === 'saw')).toBe(false);
    expect(t.binding?.bind).toBe('target');
  });

  it('产出率大致正确：一个工艺 5 的匠人锯解约 0.6 木材/时', () => {
    const { s, saw } = sawmill({ log: 100, lumber: 0, target: '不限' });
    const row = sawRow(s, saw);
    expect(row.bind).toBe('none');
    // knobs.craft 0.6 × 工艺 5 的属性系数 1.0 × 1 人 = 0.6 批/时
    expect(row.ratePerHour).toBeCloseTo(0.6, 6);
    expect(row.outputs.find(l => l.id === 'lumber')?.perHour).toBeCloseTo(0.6, 6);
    // 其余工序岗空着是可选空位，不盖过"这株正在转"的结论
    expect(orgThroughput(s, saw).binding).toBeNull();
    // 产出先堆在门口货堆，运输队来收才进仓；这一局没有运输队，所以看门口
    const start = s.buildings.sawmill[0].out?.lumber ?? 0;
    advance(s, 10);
    const made = (s.buildings.sawmill[0].out?.lumber ?? 0) - start;
    expect(made).toBeCloseTo(6, 1);
  });
});

describe('组织吞吐：生产总览', () => {
  it('汇总产线产出，并把卡住的工序列出来', () => {
    const { s, saw } = sawmill({ log: 100, lumber: 0, target: '不限' });
    // 另一株没驻建筑、没人上工的锻造坊：应当作为卡点出现
    const forge = addOrgRaw(s, 'forge');
    const ov = productionOverview(s);
    expect(ov.orgs.map(o => o.id)).toContain(saw.id);
    expect(ov.orgs.map(o => o.id)).toContain(forge.id);
    expect(ov.outPerHour.lumber ?? 0).toBeCloseTo(0.6, 6);
    // 采集还没开，进场堆一栏为空
    expect(ov.pilePerHour).toEqual({});
    expect(ov.bottlenecks.some(b => b.org === forge.id && b.bind === 'staff')).toBe(true);
    expect(ov.idle).toBeGreaterThan(0);
  });

  it('采集岗按地形出数，并计入"进场堆"而不是仓库', () => {
    const s = newGame(9);
    const crew = addOrgRaw(s, 'logging_crew');
    const p = newPerson(s, '伐木工', { attr: { str: 5, int: 5, agi: 5, cft: 5, cmd: 5 } });
    putPerson(s, crew, 'feller', p.id, true);
    const row = orgThroughput(s, crew).steps.find(r => r.id === 'feller')!;
    expect(row.bind).toBe('none');
    expect(row.outputs.find(l => l.id === 'log')?.perHour).toBeCloseTo(0.8, 6);
    const ov = productionOverview(s);
    expect(ov.pilePerHour.log ?? 0).toBeCloseTo(0.8, 6);
    expect(ov.outPerHour.log ?? 0).toBeCloseTo(0.8, 6);
  });
});
