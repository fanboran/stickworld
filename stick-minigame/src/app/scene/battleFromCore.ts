/* 核心战斗状态 → 渲染视图的适配器——渲染层不认识 core/battle，只认 render/battleView；
   这一层把无头模拟里的单位、箭、障碍、特效与班翻译成画得出来的那份数据。
   只做形状翻译，不改规则；动画名按"这一刻他在干什么"从状态与攻击阶段推出来。 */

import type { BattleState } from '../../core/battle';
import { ORDER_NAMES } from '../../core/battle';
import type { AnimName, BattleView, ViewFx, ViewUnit } from '../../render/battleView';

/** 一具尸体从倒下的时刻算起，渲染层靠它淡出 */
export type DeadSince = Map<number, number>;

const ANIM_LIFE = 0.6;

function animOf(u: BattleState['units'][number]): { name: AnimName; t: number } {
  if (u.state === 'dead') return { name: 'die', t: 1 };
  if (u.state === 'routing' || u.state === 'retreating') return { name: 'rout', t: 0.5 };
  if (u.stun > 0) return { name: 'hit', t: 1 - Math.min(1, u.stun / 0.35) };
  if (u.atk.phase === 1) return { name: u.weapon === 'bow' ? 'shoot' : 'attack', t: Math.min(1, u.atk.t / 0.45) };
  if (u.atk.phase === 2) return { name: u.weapon === 'bow' ? 'shoot' : 'attack', t: 1 };
  if (u.state === 'enter' || u.speedNow > 0.05) return { name: u.run ? 'run' : 'walk', t: 0.5 };
  return { name: 'idle', t: 0.5 };
}

const stateOf = (u: BattleState['units'][number]): ViewUnit['state'] => {
  if (u.state === 'dead') return 'dead';
  if (u.stun > 0) return 'stunned';
  return u.state;
};

export function battleViewOf(s: BattleState, dead: DeadSince): BattleView {
  const units: ViewUnit[] = s.units.map(u => {
    if (u.state === 'dead' && !dead.has(u.id)) dead.set(u.id, s.t);
    const anim = animOf(u);
    return {
      id: u.id,
      side: u.side,
      x: u.x,
      y: u.y,
      z: u.z,
      facing: u.facing,
      hp: Math.max(0, u.hp),
      hpMax: u.hpMax,
      weapon: u.weapon,
      shield: u.shield && u.shieldHp > 0,
      armor: u.armor,
      helm: u.helm,
      state: stateOf(u),
      anim,
      role: u.role,
      controlled: s.controlled === u.id,
      giant: u.giant,
      speed: u.speedNow ?? 0,
      deadFor: u.state === 'dead' ? s.t - (dead.get(u.id) ?? s.t) : undefined,
      aim: u.weapon === 'bow' ? 0.12 : undefined,
    };
  });
  const fx: ViewFx[] = [];
  for (const e of s.fx) {
    const age = s.t - e.t;
    if (age < 0 || age > ANIM_LIFE) continue;
    fx.push({ kind: e.kind, x: e.x, y: e.y, z: e.z, t: age / ANIM_LIFE, side: e.side, text: e.text });
  }
  return {
    time: s.t,
    form: s.form,
    length: s.length,
    depth: s.depth,
    units,
    arrows: s.arrows.map(a => ({ x: a.x, y: a.y, z: a.z, vx: a.vx, vz: a.vz })),
    obstacles: s.obstacles.map(o => ({
      kind: o.kind, x: o.x, y: o.y, w: o.w, h: o.h,
      hp: o.hp, hpMax: o.hpMax, broken: o.broken, tall: o.tall, r: o.r,
    })),
    fx,
    squads: s.squads.map(q => ({
      id: q.id,
      side: q.side,
      leader: q.leader,
      state: q.state,
      morale: q.morale,
      order: ORDER_NAMES[q.order] ?? q.order,
    })),
    speed: 1,
    capture: s.form === 'town' ? { progress: Math.min(1, s.capture / 12), side: 1 } : undefined,
  };
}
