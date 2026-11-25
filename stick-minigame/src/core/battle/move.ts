/* 移动——往哪儿走、走多快、怎么绕开挡路的东西。
   纵深浅带：不做硬车道，每个兵有自己的纵深位置并在带内缓慢漂移；分离力只把挤在一起的人推开；
   城墙、关着的门、房屋走不进去（沿边滑），拒马踩进去减速、冲锋失效。 */

import { KNOBS } from './catalog';
import { blockerAt, homeX, inChevaux, isAlive } from './query';
import { clamp } from '../util/math';
import type { BattleState, Unit } from './types';

/** 期望速度：敏捷折算（均值 5 为基准 1.0）；传令兵跑得最快，巨人身沉，冲锋提速 */
export function speedOf(s: BattleState, u: Unit, run: boolean): number {
  const agi = KNOBS.agiSpeed.base + KNOBS.agiSpeed.per * u.attr.agi;
  let sp = (run ? KNOBS.run : KNOBS.walk) * agi;
  if (u.task) sp = KNOBS.messenger * agi * (s.sides[u.side].commanderDead ? KNOBS.command.noCommanderSpeed : 1);
  if (u.giant) sp *= 0.8;
  if (u.charge) sp *= 1.2;
  return sp;
}

/** 本拍的期望速度：朝目标点走，快到了减速（不冲过点）；前摇中脚下不动 */
export function steer(s: BattleState, u: Unit): void {
  u.vx = 0;
  u.vy = 0;
  if (!isAlive(u) || u.onWall) return;
  if (u.state === 'enter' && s.t < u.enterAt) return;
  if (u.stun > 0) return;
  if (u.atk.phase === 1) return;
  const dx = u.goalX - u.x;
  const dy = u.goalY - u.y;
  const d = Math.hypot(dx, dy);
  if (d < 0.06) return;
  let sp = speedOf(s, u, u.run);
  if (d < 0.6) sp *= d / 0.6;
  // 动摇的班脚下犹豫
  if (u.squad >= 0 && s.squads[u.squad].state === 'wavering') sp *= 0.9;
  if (inChevaux(s, u.x, u.y)) {
    sp *= 0.4;
    u.charge = false;
  }
  u.vx = (dx / d) * sp;
  u.vy = (dy / d) * sp;
}

/** 两人该保持的最小间距（巨人与人按大的算） */
function sepOf(a: Unit, b: Unit): number {
  return 0.5 * (a.giant || b.giant ? 1.9 : 1);
}

/** 走一步：位置积分、分离、障碍滑边、边界钳制、朝向、离场 */
export function integrate(s: BattleState): void {
  const dt = s.dt;
  const live: Unit[] = [];
  for (const u of s.units) {
    u.speedNow = 0;
    if (!isAlive(u)) continue;
    u.x += u.vx * dt;
    u.y += u.vy * dt;
    live.push(u);
  }
  // 分离：挤在一起的人互相推开（沿重叠较小的那根轴）。
  // 推不动的方向就不推（身后是墙、是门）：硬推会把人一拍一拍挤进城门，推力改由让得开的那边独自承担
  const block = (u: Unit, x: number, y: number): boolean => !u.onWall && blockerAt(s, x, y) !== undefined;
  const shove = (u: Unit, v: Unit, dx: number, dy: number): void => {
    const half = dx !== 0 ? dx / 2 : dy / 2;
    const aOk = !block(u, u.x - half, u.y - half);
    const bOk = !block(v, v.x + half, v.y + half);
    if (aOk && bOk) {
      u.x -= half;
      u.y -= half;
      v.x += half;
      v.y += half;
    } else if (bOk) {
      v.x += dx;
      v.y += dy;
    } else if (aOk) {
      u.x -= dx;
      u.y -= dy;
    }
  };
  for (let i = 0; i < live.length; i++) {
    const a = live[i];
    for (let j = i + 1; j < live.length; j++) {
      const b = live[j];
      if (a.onWall !== b.onWall) continue;
      const dx = b.x - a.x;
      const dy = b.y - a.y;
      const min = sepOf(a, b);
      const ox = min - Math.abs(dx);
      if (ox <= 0) continue;
      const oy = min - Math.abs(dy);
      if (oy <= 0) continue;
      if (ox < oy) shove(a, b, ox * (dx >= 0 ? 1 : -1), 0);
      else shove(a, b, 0, oy * (dy >= 0 ? 1 : -1));
    }
  }
  for (const u of live) {
    let moving = u.vx !== 0 || u.vy !== 0;
    if (!u.onWall) {
      // 走不进去的地方：先试只挪纵深，再试只挪横向（沿墙滑），都不行就退回原位
      const fx = u.x - u.vx * dt;
      const fy = u.y - u.vy * dt;
      if (block(u, u.x, u.y)) {
        if (!block(u, fx, u.y)) u.x = fx;
        else if (!block(u, u.x, fy)) u.y = fy;
        else {
          u.x = fx;
          u.y = fy;
          moving = false;
        }
      }
      u.x = clamp(u.x, -2.5, s.length + 2.5);
      u.y = clamp(u.y, 0.3, s.depth - 0.3);
    } else {
      moving = false;
    }
    u.speedNow = moving ? Math.hypot(u.vx, u.vy) : 0;
    u.braced = u.speedNow > 0.5 ? 0 : Math.min(1, u.braced + dt);
    // 朝向：交战中看着目标，否则跟着走的方向
    const target = u.target >= 0 ? s.units[u.target] : undefined;
    if (u.state === 'fight' && target && isAlive(target)) {
      if (Math.abs(target.x - u.x) > 0.05) u.facing = target.x > u.x ? 1 : -1;
    } else if (moving && Math.abs(u.vx) > 0.05) {
      u.facing = u.vx > 0 ? 1 : -1;
    }
    // 跑出自家边缘即离场：人活着，但这一仗不在了
    const home = homeX(s, u.side);
    const out = u.side === 0 ? u.x <= home - 1.2 : u.x >= home + 1.2;
    if (out && (u.state === 'routing' || u.state === 'retreating')) {
      u.state = 'departed';
      u.target = -1;
    }
  }
}
