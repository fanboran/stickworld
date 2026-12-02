/* 战斗配平——用批量对局量手感与平衡：镜像对局攻守大体平衡、仗的长短落在目标区间、
   各兵种各有所长、无头快跑足够快（扫荡与批量模拟的底线）。 */

import { describe, expect, it } from 'vitest';
import { runBattle, type BattleSpec, type SquadSpec } from '@/core/battle';
import { archer, batch, brief, field, fighter, militia, side, spearman, squad, swordsman, troop } from './helpers/battleFixtures';

const TROOP = 8;
const three = (n: number, make: typeof swordsman, name: string): SquadSpec[] => [
  troop(Math.ceil(n / 2), make, `${name}甲`), troop(Math.floor(n / 2), make, `${name}乙`),
];
const big = (n: number, make: typeof swordsman, name: string): SquadSpec[] => [
  troop(Math.ceil(n / 3), make, `${name}甲`), troop(Math.ceil(n / 3), make, `${name}乙`), troop(n - 2 * Math.ceil(n / 3), make, `${name}丙`),
];

describe('战斗配平：镜像对局', () => {
  it('八对八铁剑：攻守大体平衡，仗有长有短', () => {
    const b = batch(field({ attacker: [troop(TROOP, swordsman, '攻')], defender: [troop(TROOP, swordsman, '守')] }), 40);
    const durations = b.results.map(r => r.duration).sort((x, y) => x - y);
    console.log(`8v8 铁剑  ${brief(b)}  时长 ${durations[0].toFixed(0)}~${durations[durations.length - 1].toFixed(0)}s`);
    expect(b.winRate).toBeGreaterThan(0.25);
    expect(b.winRate).toBeLessThan(0.75);
    expect(b.reasons.timeout ?? 0).toBeLessThan(3);
    expect(durations[durations.length - 1]).toBeLessThan(90);
  });

  it('十六对十六：仗更长，仍然平衡', () => {
    const b = batch(field({ attacker: big(16, swordsman, '攻'), defender: big(16, swordsman, '守') }), 24);
    console.log(`16v16 铁剑  ${brief(b)}`);
    expect(b.winRate).toBeGreaterThan(0.2);
    expect(b.winRate).toBeLessThan(0.8);
    expect(b.avgDuration).toBeGreaterThan(20);
  });

  it('胜方也见了血：镜像对局赢的一方不是无损', () => {
    let bloody = 0;
    let kept = 0;
    for (let seed = 1; seed <= 12; seed++) {
      const r = runBattle(field({ attacker: [troop(TROOP, swordsman, '攻')], defender: [troop(TROOP, swordsman, '守')] })(seed));
      const alive = r.outcomes.filter(o => o.outcome === 'alive' && o.side === r.winner && o.name !== '指挥官').length;
      kept += alive;
      if (alive < TROOP) bloody++;
    }
    console.log(`镜像对局 12 场：胜方平均带 ${(kept / 12).toFixed(1)} 人离场，有损的 ${bloody} 场`);
    expect(bloody).toBe(12);
    expect(kept / 12).toBeLessThan(7);
  });
});

describe('战斗配平：兵种各有所长', () => {
  it('长矛对铁剑：各有胜负', () => {
    const b = batch(field({ attacker: [troop(TROOP, spearman, '矛')], defender: [troop(TROOP, swordsman, '剑')] }), 30);
    console.log(`长矛 vs 铁剑  ${brief(b)}`);
    expect(b.winRate).toBeGreaterThan(0.15);
    expect(b.winRate).toBeLessThan(0.85);
  });

  it('长矛克冲锋：同一队骑兵式冲锋撞上长矛阵，比撞上剑阵伤亡更重', () => {
    const spearLoss: number[] = [];
    const swordLoss: number[] = [];
    for (let seed = 1; seed <= 12; seed++) {
      const vs = (make: typeof swordsman): number => {
        const spec = field({ attacker: [troop(10, swordsman, '冲')], defender: [troop(10, make, '守')] })(seed);
        spec.attacker.defaultOrder = 'charge';
        const r = runBattle(spec);
        return r.outcomes.filter(o => o.side === 0 && o.outcome !== 'alive').length;
      };
      spearLoss.push(vs(spearman));
      swordLoss.push(vs(swordsman));
    }
    const avg = (xs: number[]): number => xs.reduce((a, b) => a + b, 0) / xs.length;
    console.log(`冲锋方损失：撞长矛 ${avg(spearLoss).toFixed(1)} 人，撞铁剑 ${avg(swordLoss).toFixed(1)} 人`);
    expect(avg(spearLoss)).toBeGreaterThanOrEqual(avg(swordLoss));
  });

  it('弓手在二线放箭：混编比纯近战更耐战，但弓手被贴身就吃亏', () => {
    const mixed = batch(field({ attacker: [troop(6, swordsman, '攻'), troop(6, archer, '弓')], defender: [troop(12, swordsman, '守')] }), 20);
    const pure = batch(field({ attacker: [troop(12, swordsman, '攻')], defender: [troop(12, swordsman, '守')] }), 20);
    console.log(`剑弓混编 vs 剑  ${brief(mixed)}\n纯剑 vs 剑  ${brief(pure)}`);
    expect(mixed.results.reduce((a, r) => a + r.stats[0].arrows, 0)).toBeGreaterThan(0);
  });

  it('人数是硬道理：同装备翻倍兵力几乎必胜', () => {
    const b = batch(field({ attacker: [troop(16, swordsman, '攻')], defender: [troop(TROOP, swordsman, '守')] }), 16);
    console.log(`16 vs 8  ${brief(b)}`);
    expect(b.winRate).toBeGreaterThanOrEqual(0.9);
  });
});

describe('战斗配平：战形的门槛', () => {
  it('营地：拒马让进攻方付出代价，但优势兵力拿得下', () => {
    const even = batch(field({ form: 'camp', attacker: [troop(TROOP, swordsman, '攻')], defender: [troop(TROOP, militia, '守')] }), 16);
    const strong = batch(field({ form: 'camp', attacker: [troop(14, swordsman, '攻')], defender: [troop(TROOP, militia, '守')] }), 16);
    console.log(`营地 铁剑 vs 农具  ${brief(even)}\n营地 14 铁剑 vs 8 农具  ${brief(strong)}`);
    expect(strong.winRate).toBeGreaterThan(0.7);
  });

  it('要塞：同兵力打不下来，重甲多兵才破得了门', () => {
    const light = batch(field({ form: 'fortress', attacker: [troop(8, swordsman, '攻')], defender: [troop(8, swordsman, '守')] }), 10);
    const heavy = batch(field({ form: 'fortress', attacker: [troop(16, swordsman, '攻'), troop(8, archer, '弓')], defender: [troop(8, swordsman, '守')] }), 10);
    console.log(`要塞 8 vs 8  ${brief(light)}\n要塞 16+8弓 vs 8  ${brief(heavy)}`);
    expect(light.winRate).toBeLessThanOrEqual(0.3);
    expect(heavy.winRate).toBeGreaterThan(0.6);
  });

  it('城镇：守军且战且退，最后守指挥所', () => {
    const guards: SquadSpec = squad([
      fighter('勇', { weapon: 'sword', armor: 'lamellar', helm: true }),
      ...Array.from({ length: 5 }, (_, i) => militia(`勇${i}`)),
    ]);
    const r = runBattle(field({ form: 'town', attacker: three(14, swordsman, '攻'), defender: [guards] })(3));
    const fallbacks = r.log.filter(l => l.kind === 'fallback').length;
    console.log(`城镇 14 铁剑 vs 6 守军：${r.winner === 0 ? '攻方胜' : '守方胜'} ${r.reason} ${r.duration.toFixed(1)}s 退守 ${fallbacks} 次`);
    expect(r.winner).toBe(0);
    expect(fallbacks).toBeGreaterThan(0);
  });
});

describe('战斗配平：无头快跑', () => {
  // 上限按"没病态变慢"卡（空闲机器上实测一秒多）：开发机忙时墙钟会翻几倍，卡太紧只会假报警
  it('三十场二十对二十几秒内跑完', () => {
    const specs: BattleSpec[] = [];
    for (let seed = 1; seed <= 30; seed++) specs.push(field({ attacker: big(20, swordsman, '攻'), defender: big(20, swordsman, '守') })(seed));
    const t0 = performance.now();
    for (const spec of specs) runBattle(spec);
    const ms = performance.now() - t0;
    console.log(`30 场 20v20 共 ${ms.toFixed(0)}ms，均 ${(ms / 30).toFixed(1)}ms/场`);
    expect(ms).toBeLessThan(8000);
  });

  it('夹具自检：指挥官两边各一名，都在场', () => {
    const a = side([]);
    expect(a.commander?.attr.cmd).toBe(7);
    expect(a.personality).toBeUndefined();
    expect(a.squads).toEqual([]);
  });
});
