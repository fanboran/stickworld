/* 无头整场快跑——扫荡、批量配平、自动观战都走这里：开战、逐拍推进到收束、出结算。 */

import { endBattle } from './end';
import { createBattle } from './setup';
import { step } from './tick';
import type { BattleResult, BattleSpec, BattleState, UnitOutcome } from './types';

export interface RunHooks {
  /** 每拍回调（表现层逐帧喂视图用） */
  onStep?: (s: BattleState) => void;
}

/** 跑完整场。时限之外留半分钟余量给溃逃的人跑出战场，再没完就按到点判 */
export function runBattle(spec: BattleSpec, hooks: RunHooks = {}): BattleResult {
  const s = createBattle(spec);
  const maxTicks = Math.ceil((s.timeLimit + 30) / s.dt);
  while (!s.over && s.tick < maxTicks) {
    step(s);
    hooks.onStep?.(s);
  }
  if (!s.over) endBattle(s, 1, 'timeout');
  return settle(s);
}

/** 一个人的去向：阵亡／活着离场（溃逃、撤退、传令途中跑出去的）／跟着队伍 */
function outcomeOf(u: BattleState['units'][number]): UnitOutcome['outcome'] {
  if (u.state === 'dead') return 'dead';
  return u.state === 'routing' || u.state === 'departed' ? 'departed' : 'alive';
}

/** 结算：每个单位的去向、战报时间线、双方战绩。战后回城里的账由调用方按 outcomes 处理 */
export function settle(s: BattleState): BattleResult {
  const over = s.over ?? { winner: -1 as const, reason: 'timeout' as const };
  return {
    winner: over.winner,
    reason: over.reason,
    duration: s.t,
    outcomes: s.units.map(u => ({
      unitId: u.id,
      pid: u.pid,
      side: u.side,
      name: u.name,
      outcome: outcomeOf(u),
      hp: Math.max(0, u.hp),
      hpMax: u.hpMax,
      kills: u.kills,
      ammo: u.ammo,
      shield: u.shield,
      armor: u.armor,
    })),
    log: s.log,
    stats: [
      { kills: s.sides[0].kills, arrows: s.sides[0].arrowsShot },
      { kills: s.sides[1].kills, arrows: s.sides[1].arrowsShot },
    ],
  };
}
