/* 远程——弓手拉弓放箭：箭是有质量的抛物线投射物，单体碰撞命中，会被掩体和盾挡下。
   没箭的弓手不进这套（走近战循环，肉搏）。箭射出去就是消耗。 */

import { KNOBS, WEAPONS } from './catalog';
import { hesitation, applyHit } from './melee';
import { u01 } from '../util/hash';
import { coverAt, gap, isAlive, isArcher } from './query';
import type { Arrow, BattleState, Obstacle, Side, Unit } from './types';

/** 箭受的重力（H/s²）——比真实小，弹道平直好看 */
export const GRAVITY = 6;

/** 弓手的出手循环：拉弓 → 放箭 → 收招 */
export function updateArcher(s: BattleState, u: Unit): void {
  if (!isArcher(u) || !isAlive(u)) return;
  // 拉弓要稳：传令、溃逃、撤退、受击都会把弓放下从头再来
  if (u.state === 'runner' || u.state === 'routing' || u.state === 'departed' || u.order === 'retreat' || u.stun > 0) {
    u.atk.phase = 0;
    return;
  }
  // 脚下不停弓就拉不满：跑动着放不了箭（拉到一半的作废）
  if (u.speedNow > 0.5) {
    u.atk.phase = 0;
    return;
  }
  const r = WEAPONS.bow.ranged!;
  const e = u.target >= 0 ? s.units[u.target] : undefined;
  if (!e || !isAlive(e) || gap(u, e) > r.range * 1.08) {
    u.target = -1;
    u.atk.phase = 0;
    return;
  }
  u.state = 'fight';
  if (u.atk.phase === 0) {
    if (u.cooldown > 0) u.cooldown -= s.dt;
    else u.atk = { phase: 1, t: 0 };
    return;
  }
  u.atk.t += s.dt;
  if (u.atk.phase === 1) {
    if (u.atk.t >= r.draw) {
      fireArrow(
        s, { x: u.x, y: u.y, z: u.z + 1.2, side: u.side }, e, r.dmg * (KNOBS.dmgStr.base + KNOBS.dmgStr.per * u.attr.str), r.speed, u.id,
        KNOBS.bow.spread0 + KNOBS.bow.spreadPer * gap(u, e),
      );
      u.atk.phase = 2;
      u.atk.t = 0;
    }
  } else if (u.atk.t >= r.draw * 0.45 * hesitation(s, u)) {
    u.atk.phase = 0;
  }
}

/** 放一箭：按目标当前速度预判提前量，弹道按重力反解初速 */
export function fireArrow(
  s: BattleState,
  from: { x: number; y: number; z: number; side: Side },
  aim: Unit,
  dmg: number,
  speed: number,
  owner: number,
  spread: number,
): void {
  // 瞄准点有散布：越远越难指哪打哪
  const lead = Math.hypot(aim.x - from.x, aim.y - from.y) / speed;
  const ax = aim.x + aim.vx * lead + (u01(s.seed, s.tick, owner * 7 + 1) - 0.5) * 2 * spread;
  const ay = aim.y + aim.vy * lead + (u01(s.seed, s.tick, owner * 7 + 2) - 0.5) * 2 * spread;
  const t = Math.max(0.1, Math.hypot(ax - from.x, ay - from.y) / speed);
  const dz = aim.z + 1.0 - from.z;
  const arrow: Arrow = {
    id: s.nextArrow++,
    side: from.side,
    owner,
    x: from.x,
    y: from.y,
    z: from.z,
    vx: (ax - from.x) / t,
    vy: (ay - from.y) / t,
    vz: dz / t + 0.5 * GRAVITY * t,
    dmg,
    ttl: 3,
  };
  s.arrows.push(arrow);
  if (owner >= 0) {
    const u = s.units[owner];
    if (u) u.ammo -= 1;
    s.sides[from.side].arrowsShot += 1;
  }
}

/** 箭飞一拍：积分、撞掩体、撞人、落地 */
export function updateArrows(s: BattleState): void {
  const dt = s.dt;
  for (let i = s.arrows.length - 1; i >= 0; i--) {
    const a = s.arrows[i];
    a.vz -= GRAVITY * dt;
    a.x += a.vx * dt;
    a.y += a.vy * dt;
    a.z += a.vz * dt;
    a.ttl -= dt;
    let dead = a.ttl <= 0 || a.z <= 0 || coverAt(s, a.x, a.y, a.z) !== undefined;
    if (!dead) {
      for (const e of s.units) {
        if (e.side === a.side || !isAlive(e)) continue;
        // 纵深有压缩，命中容差按压缩比放宽——视觉上擦到即中
        const rx = e.giant ? 0.7 : 0.35;
        const ry = e.giant ? 0.8 : 0.5;
        const top = e.z + (e.giant ? 3.8 : 1.75);
        if (Math.abs(e.x - a.x) > rx || Math.abs(e.y - a.y) > ry || a.z < e.z + 0.5 || a.z > top) continue;
        const owner = a.owner >= 0 ? s.units[a.owner] : undefined;
        const src = owner ? { kind: 'unit' as const, unit: owner } : { kind: 'tower' as const, side: a.side, x: a.x };
        s.sides[e.side].arrowHits += 1;
        applyHit(s, src, e, a.dmg, 'arrow', 0.1, 0.22, false, false, a.vx >= 0 ? 1 : -1);
        dead = true;
        break;
      }
    }
    if (dead) s.arrows.splice(i, 1);
  }
}

/** 箭塔：朝射程内最近的攻方单位放箭 */
export function towerShoot(s: BattleState, tower: Obstacle): void {
  const f = KNOBS.fortress;
  let best: Unit | undefined;
  let bestD: number = f.towerRange;
  for (const u of s.units) {
    if (u.side !== 0 || !isAlive(u) || u.state === 'routing') continue;
    const d = Math.hypot(u.x - tower.x, u.y - tower.y);
    if (d < bestD) {
      bestD = d;
      best = u;
    }
  }
  if (best) fireArrow(s, { x: tower.x, y: tower.y, z: tower.tall, side: 1 }, best, f.towerDmg, WEAPONS.bow.ranged!.speed, -1, 0.6);
}
