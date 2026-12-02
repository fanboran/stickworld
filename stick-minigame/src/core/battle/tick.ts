/* 固定步长主循环——一拍 1/30 秒。先指挥后士兵再物理，最后结算。
   指挥层（敌将意图、传令）→ 班锚点 → 每个兵：计时、决策、转向、出手 → 位置积分 → 箭 →
   战形（城门/箭塔/退守/占领）→ 士气 → 收束判定。
   同一份开战编排、同一个 seed，逐拍结果相同——扫荡与亲眼看的是同一场仗。 */

import { nearestFoe, think } from './ai';
import { runCommand, thinkAI, updateAnchors } from './command';
import { KNOBS } from './catalog';
import { checkEnd } from './checkEnd';
import { updateForms } from './forms';
import { steer, integrate } from './move';
import { updateMelee } from './melee';
import { updateMorale } from './morale';
import { isAlive, isArcher } from './query';
import { updateArcher, updateArrows } from './ranged';
import type { BattleState } from './types';

export function step(s: BattleState): void {
  if (s.over) return;
  const dt = s.dt;
  s.t += dt;
  s.tick += 1;
  thinkAI(s, 0);
  thinkAI(s, 1);
  runCommand(s, 0);
  runCommand(s, 1);
  updateAnchors(s);
  for (const u of s.units) {
    if (!isAlive(u)) continue;
    if (u.stun > 0) u.stun = Math.max(0, u.stun - dt);
    if (u.stunImmune > 0) u.stunImmune = Math.max(0, u.stunImmune - dt);
    // 接管中缓慢回血
    if (s.controlled === u.id) u.hp = Math.min(u.hpMax, u.hp + KNOBS.takeover.regen * dt);
    if (s.t >= u.thinkAt) {
      think(s, u);
      u.thinkAt = s.t + KNOBS.think;
    }
    steer(s, u);
    // 弓手没被贴身就放箭；敌人贴到跟前弓当棍使（近战栏很弱）
    if (isArcher(u) && nearestFoe(s, u) > KNOBS.bow.press) updateArcher(s, u);
    else updateMelee(s, u);
  }
  integrate(s);
  updateArrows(s);
  updateForms(s);
  updateMorale(s);
  checkEnd(s);
}
