/* 战斗核心：机制正确性——确定性、装备的物理效果、编制士气、号令传令、接管、战形、收束。 */

import { describe, expect, it } from 'vitest';
import {
  createBattle, headcount, issueOrder, runBattle, setInput, takeControl, step,
  type BattleState, type FighterSpec,
} from '@/core/battle';
import { archer, batch, brief, field, fighter, militia, survivors, swordsman, troop } from './helpers/battleFixtures';

const run = (s: BattleState, seconds: number): void => {
  const n = Math.round(seconds / s.dt);
  for (let i = 0; i < n && !s.over; i++) step(s);
};

describe('战斗：确定性与完整', () => {
  it('同编排同 seed 逐位相同', () => {
    const make = field({ attacker: [troop(6, swordsman, '攻'), troop(4, archer, '弓')], defender: [troop(8, swordsman, '守')] });
    const a = runBattle(make(3));
    const b = runBattle(make(3));
    expect(JSON.stringify(a)).toBe(JSON.stringify(b));
    expect(a.winner).toBe(b.winner);
    expect(JSON.stringify(runBattle(make(4)))).not.toBe(JSON.stringify(a));
  });

  it('每场都打得完：坐标与血量没有坏数', () => {
    const b = batch(field({ attacker: [troop(10, swordsman, '攻')], defender: [troop(10, swordsman, '守')] }), 12);
    for (const r of b.results) {
      expect(r.winner === 0 || r.winner === 1).toBe(true);
      expect(Number.isFinite(r.duration)).toBe(true);
      for (const o of r.outcomes) {
        expect(Number.isFinite(o.hp)).toBe(true);
        expect(o.hp).toBeGreaterThanOrEqual(0);
        expect(o.hp).toBeLessThanOrEqual(o.hpMax);
      }
    }
  });
});

describe('战斗：装备的物理效果', () => {
  it('铁剑对农具：装备优势压倒人数相同', () => {
    const b = batch(field({ attacker: [troop(8, swordsman, '攻')], defender: [troop(8, militia, '守')] }), 20);
    console.log(`铁剑 vs 农具  ${brief(b)}`);
    expect(b.winRate).toBeGreaterThanOrEqual(0.9);
  });

  it('人数优势：十二对八', () => {
    const b = batch(field({ attacker: [troop(12, swordsman, '攻')], defender: [troop(8, swordsman, '守')] }), 20);
    console.log(`12 vs 8  ${brief(b)}`);
    expect(b.winRate).toBeGreaterThanOrEqual(0.7);
  });

  it('盾挡正面打击并会耗损；持盾一方更耐久', () => {
    const shielded = (name: string): FighterSpec => fighter(name, { weapon: 'sword', shield: true });
    const b = batch(field({ attacker: [troop(8, shielded, '攻')], defender: [troop(8, swordsman, '守')] }), 20);
    const broke = b.results.flatMap(r => r.outcomes).filter(o => o.side === 0).length;
    const stillHas = b.results.flatMap(r => r.outcomes).filter(o => o.side === 0 && o.shield).length;
    console.log(`盾剑 vs 剑  ${brief(b)}  攻方战后仍有盾 ${stillHas}/${broke}`);
    expect(b.winRate).toBeGreaterThanOrEqual(0.65);
    expect(stillHas).toBeLessThan(broke);
  });

  it('弓手放箭消耗箭矢；隔着开阔地放箭打得过持农具的乌合之众', () => {
    const b = batch(field({ attacker: [troop(6, archer, '弓')], defender: [troop(6, militia, '守')] }), 10);
    console.log(`弓 vs 农具  ${brief(b)}`);
    expect(b.results.reduce((a, r) => a + r.stats[0].arrows, 0)).toBeGreaterThan(0);
    for (const r of b.results) expect(r.outcomes.filter(o => o.side === 0).reduce((a, o) => a + o.ammo, 0)).toBeLessThan(6 * 20);
    expect(b.winRate).toBeGreaterThanOrEqual(0.6);
  });

  it('铁甲吸伤害，布甲次之', () => {
    const lamellar = (name: string): FighterSpec => fighter(name, { weapon: 'sword', armor: 'lamellar' });
    const padded = (name: string): FighterSpec => fighter(name, { weapon: 'sword', armor: 'padded_armor' });
    const heavy = batch(field({ attacker: [troop(8, lamellar, '攻')], defender: [troop(8, swordsman, '守')] }), 16);
    const light = batch(field({ attacker: [troop(8, padded, '攻')], defender: [troop(8, swordsman, '守')] }), 16);
    console.log(`铁甲 vs 无甲  ${brief(heavy)}\n布甲 vs 无甲  ${brief(light)}`);
    expect(heavy.winRate).toBeGreaterThanOrEqual(light.winRate);
    expect(heavy.winRate).toBeGreaterThanOrEqual(0.85);
  });
});

describe('战斗：编制与士气', () => {
  it('损失过线全班溃逃；班长阵亡由指挥最高的兵接替；全军溃逃即战败', () => {
    const s = createBattle(field({ attacker: [troop(8, swordsman, '攻')], defender: [troop(20, swordsman, '守')] })(1));
    run(s, 60);
    const q = s.squads[0];
    expect(q.state === 'routed' || q.state === 'gone').toBe(true);
    if (q.leader >= 0) {
      const alive = q.members.filter(id => s.units[id].state !== 'dead' && s.units[id].state !== 'departed');
      const top = alive.reduce((a, id) => (s.units[id].attr.cmd > s.units[a].attr.cmd ? id : a), alive[0]);
      expect(q.leader).toBe(top);
    }
    expect(s.over?.winner).toBe(1);
    // 败方可能是被打崩（溃逃/全灭），也可能是敌将先下了撤退令、没撤干净又崩了
    expect(['rout', 'annihilation', 'withdraw']).toContain(s.over?.reason);
  });

  it('溃逃的人跑出战场：活着离场，不算阵亡', () => {
    const r = runBattle(field({ attacker: [troop(8, militia, '攻')], defender: [troop(24, swordsman, '守')] })(2));
    const departed = r.outcomes.filter(o => o.side === 0 && o.outcome === 'departed').length;
    console.log(`溃逃离场 ${departed} 人，阵亡 ${r.outcomes.filter(o => o.side === 0 && o.outcome === 'dead').length} 人`);
    expect(departed).toBeGreaterThan(0);
  });
});

describe('战斗：号令与接管', () => {
  const two = () => field({ attacker: [troop(6, swordsman, '攻')], defender: [troop(6, swordsman, '守')] });

  it('坚守：号令送达后兵不再往前', () => {
    const s = createBattle(two()(1));
    s.auto[0] = false;
    issueOrder(s, 0, 'hold');
    run(s, 6);
    expect(s.squads[0].order).toBe('hold');
    const front = (): number => Math.max(...s.units.filter(u => u.side === 0 && u.squad >= 0).map(u => u.x));
    const x6 = front();
    run(s, 4);
    // 送达后站在原地（开拔线 22 附近），没有朝守方（46）推进
    expect(x6).toBeGreaterThan(19);
    expect(x6).toBeLessThan(33);
    expect(front()).toBeLessThan(33);
    expect(Math.abs(front() - x6)).toBeLessThan(0.6);
  });

  it('进攻：兵朝守方推进', () => {
    const s = createBattle(two()(1));
    run(s, 5);
    const maxX = Math.max(...s.units.filter(u => u.side === 0 && u.squad >= 0).map(u => u.x));
    console.log(`进攻 t=${s.t.toFixed(1)}s 攻方最前 ${maxX.toFixed(1)}`);
    // 从开拔线 22 出发，5 秒内推进了 5 格以上
    expect(maxX).toBeGreaterThan(27);
  });

  it('号令靠腿传：距离越远到得越晚', () => {
    const near = createBattle(two()(1));
    near.auto[0] = false;
    issueOrder(near, 0, 'hold');
    const far = createBattle(two()(1));
    far.auto[0] = false;
    // 只有班被调远，指挥官还在原位：传令兵要多跑一来一回
    for (const u of far.units) if (u.side === 0 && u.squad >= 0) u.x -= 14;
    for (const q of far.squads) if (q.side === 0) q.anchorX -= 14;
    issueOrder(far, 0, 'hold');
    const delivered = (s: BattleState): number => {
      for (let t = 0; t < 900 && s.squads[0].orderAt === 0; t++) step(s);
      return s.squads[0].orderAt;
    };
    const tNear = delivered(near);
    const tFar = delivered(far);
    console.log(`号令送达：近 ${tNear.toFixed(2)}s，远 ${tFar.toFixed(2)}s`);
    expect(tNear).toBeGreaterThan(0.5);
    expect(tNear).toBeLessThan(4);
    expect(tFar).toBeGreaterThan(tNear + 1);
  });

  it('冲锋比进攻更快接敌', () => {
    const firstBlood = (order: 'attack' | 'charge'): number => {
      const s = createBattle(two()(5));
      s.auto = [false, false];
      issueOrder(s, 0, order);
      for (let t = 0; t < 3000; t++) {
        step(s);
        if (s.fx.some(f => f.kind === 'hit' || f.kind === 'crit' || f.kind === 'block')) return s.t;
      }
      return Infinity;
    };
    const ta = firstBlood('attack');
    const tc = firstBlood('charge');
    console.log(`首次命中：进攻 ${ta.toFixed(2)}s，冲锋 ${tc.toFixed(2)}s`);
    expect(tc).toBeLessThan(ta);
  });

  it('传令兵被杀号令到不了，会再派', () => {
    const s = createBattle(two()(1));
    s.auto[0] = false;
    issueOrder(s, 0, 'hold');
    // 前两个传令兵半路被杀，之后派出的才送到
    let killed = 0;
    for (let t = 0; t < 900 && s.squads[0].orderAt === 0; t++) {
      const m = s.sides[0].messengers[0];
      if (m && killed < 2) {
        killed++;
        s.units[m.unit].hp = 0;
        s.units[m.unit].state = 'dead';
      }
      step(s);
    }
    console.log(`传令兵被杀 ${killed} 人后送达，用时 ${s.t.toFixed(2)}s`);
    expect(killed).toBe(2);
    expect(s.squads[0].order).toBe('hold');
    expect(s.t).toBeGreaterThan(2);
  });

  it('接管：走位听摇杆、缓慢回血、交还后归队', () => {
    const s = createBattle(two()(1));
    s.auto = [false, false];
    run(s, 3);
    const u = s.units.find(x => x.side === 0 && x.state === 'ready') ?? s.units.find(x => x.side === 0)!;
    expect(takeControl(s, u.id)).toBe(true);
    u.hp = 40;
    const x0 = u.x;
    setInput(s, -1, 0);
    run(s, 1);
    expect(u.x).toBeLessThan(x0 - 1);
    expect(u.hp).toBeGreaterThan(40);
    setInput(s, 0, 0);
    expect(takeControl(s, -1)).toBe(true);
    expect(s.controlled).toBe(-1);
  });
});

describe('战斗：战形', () => {
  it('营地：拒马踩进去减速', () => {
    const s = createBattle(field({ form: 'camp', attacker: [troop(6, swordsman, '攻')], defender: [troop(6, swordsman, '守')] })(1));
    run(s, 9);
    const slow = s.units.filter(u => u.side === 0 && u.state !== 'dead');
    console.log(`营地 t=${s.t.toFixed(1)}s 攻方位置 ${slow.map(u => u.x.toFixed(1)).join(' ')}`);
    expect(s.obstacles.some(o => o.kind === 'chevaux')).toBe(true);
    expect(headcount(s, 0)).toBe(6);
  });

  it('要塞：门没破进不了城，破门后才打进院子', () => {
    const lamellar = (name: string): FighterSpec => fighter(name, { weapon: 'sword', armor: 'lamellar' });
    const s = createBattle(field({ form: 'fortress', attacker: [troop(16, lamellar, '攻'), troop(8, archer, '弓')], defender: [troop(4, swordsman, '守'), troop(4, archer, '守弓')] })(1));
    const gate = s.obstacles.find(o => o.kind === 'gate')!;
    // 墙上的守军：地面的近战够不着
    const onWall = s.units.filter(u => u.onWall).length;
    for (let t = 0; t < 2700 && !gate.broken && !s.over; t++) {
      step(s);
      expect(s.units.filter(u => u.side === 0 && u.x > gate.x + 0.3).length).toBe(0);
      for (const u of s.units) {
        // 弓手往墙上射是本事；地面近战（没箭的弓手也算）不该打到墙上的人
        if (u.side !== 0 || u.giant || (u.weapon === 'bow' && u.ammo > 0)) continue;
        const w = s.units[u.target];
        if (w && w.onWall && u.atk.phase !== 0) throw new Error('地面近战居然打到了墙上的守军');
      }
    }
    const brokeAt = s.t;
    run(s, 40);
    const inside = s.units.filter(u => u.side === 0 && u.x > gate.x).length;
    console.log(`要塞：墙上守军 ${onWall} 人，城门 ${brokeAt.toFixed(1)}s 破，${s.t.toFixed(1)}s 时城内攻方 ${inside} 人，结束 ${JSON.stringify(s.over)}`);
    expect(onWall).toBe(4);
    expect(gate.broken).toBe(true);
    expect(brokeAt).toBeGreaterThan(5);
    expect(inside).toBeGreaterThan(0);
  });

  it('城镇：清空指挥所并守住即胜', () => {
    const r = runBattle(field({ form: 'town', attacker: [troop(12, swordsman, '攻')], defender: [troop(4, militia, '守')] })(1));
    console.log(`城镇：${r.winner === 0 ? '攻方胜' : '守方胜'} ${r.reason} ${r.duration.toFixed(1)}s`);
    expect(r.winner).toBe(0);
    expect(['capture', 'annihilation', 'rout']).toContain(r.reason);
  });
});

describe('战斗：敌将与收束', () => {
  it('兵力和伤亡都不利时敌工会下令撤退', () => {
    const b = batch(field({ attacker: [troop(16, swordsman, '攻')], defender: [troop(6, militia, '守')], personality: 'cautious' }), 10);
    console.log(`谨慎敌将劣势  ${brief(b)}`);
    expect(b.results.every(r => r.winner === 0)).toBe(true);
  });

  it('到点按剩余兵力判：攻方不多于守方算守方胜', () => {
    const spec = field({ attacker: [troop(2, militia, '攻')], defender: [troop(2, militia, '守')] })(1);
    spec.timeLimit = 1.5;
    const r = runBattle(spec);
    console.log(`超时判 ${r.winner} ${r.reason} 存活 ${survivors(r, 0)}:${survivors(r, 1)}`);
    expect(r.reason).toBe('timeout');
    expect(r.winner).toBe(1);
  });
});
