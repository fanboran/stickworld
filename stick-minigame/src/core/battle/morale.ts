/* 编制士气——个人没有士气，士气以班为单位；只影响行为（迟疑、退让、溃逃），不改伤害。
   永久分量随损失下降（阵亡一人扣一份），临时冲击随时间恢复；班长在，溃逃线更稳；
   班长阵亡由指挥最高的兵顺位接替——指挥永不断链，只降级。
   损失过线全班溃逃，跑出战场边缘离场：人没死，但这一仗他不在了。 */

import { KNOBS } from './catalog';
import { squadCenter } from './ai';
import { addFx } from './fx';
import { dirOf, isAlive } from './query';
import { clamp } from '../util/math';
import type { BattleState, Side, Squad, Unit } from './types';

/** 班长活着且在场 */
export function leaderOf(s: BattleState, q: Squad): Unit | undefined {
  const u = q.leader >= 0 ? s.units[q.leader] : undefined;
  return u && isAlive(u) && u.state !== 'routing' ? u : undefined;
}

/** 有人阵亡：损失记账、士气的永久分量下降、班长阵亡则顺位接替 */
export function onDeath(s: BattleState, u: Unit): void {
  const q = s.squads[u.squad];
  q.deaths += 1;
  q.morale -= KNOBS.morale.perDeath / q.initial;
  if (q.leader !== u.id) return;
  q.shock -= KNOBS.morale.leaderDeath;
  q.leader = -1;
  let best = -1;
  let bestCmd = -1;
  for (const id of q.members) {
    const m = s.units[id];
    if (m && isAlive(m) && m.state !== 'routing' && m.attr.cmd > bestCmd) {
      bestCmd = m.attr.cmd;
      best = id;
    }
  }
  if (best < 0) {
    s.log.push({ t: s.t, kind: 'leader_down', side: u.side, text: `${u.name}（${q.name}班长）阵亡，班里无人可补` });
    return;
  }
  q.leader = best;
  const next = s.units[best];
  next.role = 'leader';
  s.log.push({
    t: s.t,
    kind: 'leader_down',
    side: u.side,
    text: `${u.name}（${q.name}班长）阵亡，${next.name}接替带班`,
  });
}

function rout(s: BattleState, q: Squad): void {
  q.state = 'routed';
  for (const id of q.members) {
    const m = s.units[id];
    if (!isAlive(m)) continue;
    m.state = 'routing';
    m.target = -1;
    m.atk.phase = 0;
    m.task = null;
    m.charge = false;
  }
  const c = squadCenter(s, q.id);
  addFx(s, 'rout', c.x, c.y, 1.2, { side: q.side, text: `${q.name}溃逃` });
  s.log.push({ t: s.t, kind: 'rout', side: q.side, text: `${q.name}溃逃` });
  // 邻班的溃逃吓着自己人
  for (const oq of s.sides[q.side].squads) {
    const other = s.squads[oq];
    if (other.id === q.id || other.state === 'routed' || other.state === 'gone') continue;
    const oc = squadCenter(s, other.id);
    if (Math.abs(oc.x - c.x) < 8) other.shock -= KNOBS.morale.allyRout;
  }
}

/** 集结溃兵：传令兵赶到溃逃的班跟前把他们拉回来。一个班只拉得回一次 */
export function rally(s: BattleState, q: Squad): boolean {
  if (q.state !== 'routed' || q.rallied) return false;
  // 班长没了、人又折了一半多：拉不回来
  if (!leaderOf(s, q) && q.deaths > q.initial * 0.5) return false;
  q.rallied = true;
  q.state = 'wavering';
  q.morale = Math.max(q.morale, KNOBS.morale.routLeader + 12);
  q.shock = 0;
  const c = squadCenter(s, q.id);
  q.anchorX = clamp(c.x + dirOf(q.side) * 1.5, 1, s.length - 1);
  q.anchorGoal = q.anchorX;
  q.anchorY = clamp(c.y, 1, s.depth - 1);
  q.order = 'hold';
  q.orderAt = s.t;
  for (const id of q.members) {
    const m = s.units[id];
    if (m && m.state === 'routing') m.state = 'ready';
  }
  addFx(s, 'order', c.x, c.y, 1.2, { side: q.side, text: `${q.name}集结` });
  s.log.push({ t: s.t, kind: 'rally', side: q.side, text: `${q.name}被传令兵拉了回来` });
  return true;
}

export function updateMorale(s: BattleState): void {
  for (const q of s.squads) {
    q.shock = Math.min(0, q.shock + KNOBS.morale.recover * s.dt);
    const anyAlive = q.members.some(id => isAlive(s.units[id]));
    if (!anyAlive) {
      q.state = 'gone';
      continue;
    }
    if (q.state === 'routed') continue;
    const m = q.morale + q.shock;
    if (m <= (leaderOf(s, q) ? KNOBS.morale.routLeader : KNOBS.morale.routNoLeader)) rout(s, q);
    else q.state = m < KNOBS.morale.wavering ? 'wavering' : 'fighting';
  }
}

/** 一方全部的班都在溃逃或已被消灭 */
export function sideBroken(s: BattleState, side: Side): boolean {
  const squads = s.sides[side].squads;
  if (!squads.length) return true;
  return squads.every(id => {
    const st = s.squads[id].state;
    return st === 'routed' || st === 'gone';
  });
}

/** 一方的人一个不剩（阵亡或离场） */
export function allGone(s: BattleState, side: Side): boolean {
  return !s.units.some(u => u.side === side && isAlive(u));
}
