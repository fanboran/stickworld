/* 收束判定——每拍看一场仗打完没有。
   一方全部的班都在溃逃或已被消灭＝战败（全灭与撤走是它的两种特例，分开报）；
   城镇以占领指挥所结束（见 forms）；到点按剩余兵力判，攻方不多于守方算守方胜。 */

import { endBattle } from './end';
import { allGone, sideBroken } from './morale';
import { gap, isAlive, strength } from './query';
import type { BattleState, EndReason, Side } from './types';

/** 败方是怎么败的：下了撤退令又走光＝撤走；人一个不剩＝全灭；其余＝溃逃 */
function reasonOf(s: BattleState, loser: Side): EndReason {
  if (s.sides[loser].order === 'retreat') return 'withdraw';
  return allGone(s, loser) ? 'annihilation' : 'rout';
}

/** 一方的班全在撤退令下（溃逃的班不算），且已经脱离开战：没人再挨打，剩下的算全师而退 */
export function withdrawing(s: BattleState, side: Side, clearOf: Side): boolean {
  const squads = s.sides[side].squads;
  if (!squads.length) return false;
  if (!squads.every(id => s.squads[id].state === 'gone' || (s.squads[id].state === 'fighting' && s.squads[id].order === 'retreat'))) return false;
  for (const u of s.units) {
    if (u.side !== side || !isAlive(u) || u.state === 'departed') continue;
    for (const e of s.units) {
      if (e.side === clearOf && isAlive(e) && e.state !== 'departed' && gap(u, e) < 5) return false;
    }
  }
  return true;
}

export function checkEnd(s: BattleState): void {
  if (s.over) return;
  const broken0 = sideBroken(s, 0);
  const broken1 = sideBroken(s, 1);
  if (broken0 && broken1) {
    endBattle(s, -1, 'mutual');
    return;
  }
  if (broken0) {
    endBattle(s, 1, reasonOf(s, 0));
    return;
  }
  if (broken1) {
    endBattle(s, 0, reasonOf(s, 1));
    return;
  }
  // 全军都在撤且已脱离开战：仗打完了
  const out0 = withdrawing(s, 0, 1);
  const out1 = withdrawing(s, 1, 0);
  if (out0 && out1) {
    endBattle(s, -1, 'mutual');
    return;
  }
  if (out0) {
    endBattle(s, 1, 'withdraw');
    return;
  }
  if (out1) {
    endBattle(s, 0, 'withdraw');
    return;
  }
  if (s.t < s.timeLimit) return;
  endBattle(s, strength(s, 0) > strength(s, 1) * 1.02 ? 0 : 1, 'timeout');
}
