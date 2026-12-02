/* 战后回账——一仗打完后，把每个兵的结局落回城里。
   匪患远征与城邦攻取共用这一处：阵亡删人、活下来的带伤，打掉的盾甲与箭耗跟着掉。
   单独成文件是为了让两条战线的伤亡口径只有一个来源。 */

import type { BattleResult } from '../battle';
import type { GameState } from '../state/types';
import { removePerson } from '../org/people';

export function applyOutcomes(s: GameState, result: BattleResult): void {
  for (const o of result.outcomes) {
    if (o.side !== 0 || o.pid <= 0) continue;
    const p = s.people[o.pid];
    if (!p) continue;
    if (o.outcome === 'dead') {
      removePerson(s, o.pid, 'died');
      continue;
    }
    if (!o.shield) p.gear.shield = false;
    if (!o.armor) p.gear.armor = null;
    if (p.gear.weapon === 'bow') p.gear.ammo = o.ammo;
    if (o.outcome === 'departed' || o.hp < o.hpMax * 0.55) p.injured = Math.max(p.injured, 18 + Math.round((1 - o.hp / Math.max(1, o.hpMax)) * 36));
  }
}
