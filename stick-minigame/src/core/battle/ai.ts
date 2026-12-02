/* 士兵层决策——每个兵每 0.25 秒想一次（按个体相位错开，全场没有齐步节拍）。
   分层纪律：士兵层只动手脚不动方向——方向由班的号令定，这里只管锁谁、站哪儿、要不要还手。
   决策承诺感：近战锁定一个目标就决斗到死（目标死了、跑远了、号令变了才换）。 */

import { KNOBS, WEAPONS } from './catalog';
import { attackersOf, blockerAt, clearShot, gateOf, gap, homeX, inReach, isAlive, isArcher, wallBetween } from './query';
import { range01 } from '../util/hash';
import { clamp } from '../util/math';
import { GATE, type BattleState, type Unit } from './types';

/** 目标还能不能打 */
function targetable(e: Unit | undefined): e is Unit {
  return e !== undefined && isAlive(e);
}

/** 离得最近的敌人有多远（没有敌人时为无穷）——弓手判断有没有被贴身、要不要退步 */
export function nearestFoe(s: BattleState, u: Unit): number {
  let d = Infinity;
  for (const o of s.units) {
    if (o.side === u.side || !isAlive(o) || o.state === 'departed' || o.onWall !== u.onWall) continue;
    const g = gap(u, o);
    if (g < d) d = g;
  }
  return d;
}

/** 索敌打分：越近越好；已被两人缠住的目标排后；正在打我的优先；传令兵优先盯上 */
function scoreTarget(s: BattleState, u: Unit, e: Unit): number {
  if (e.onWall && !u.giant && !isArcher(u)) return Infinity;
  if (!isArcher(u) && wallBetween(s, u.x, e.x)) return Infinity;
  let d = gap(u, e);
  if (e.state === 'routing') d += 4;
  if (attackersOf(s, e.id) >= KNOBS.maxAttackers) d += 6;
  if (e.target === u.id) d *= 0.7;
  if (e.task) d *= 0.6;
  return d;
}

function acquire(s: BattleState, u: Unit, radius: number): number {
  let best = -1;
  let bestScore = radius;
  for (const e of s.units) {
    if (e.side === u.side || !targetable(e)) continue;
    const sc = scoreTarget(s, u, e);
    if (sc < bestScore) {
      bestScore = sc;
      best = e.id;
    }
  }
  return best;
}

/** 现有目标还留不留：坚守不追远、进攻有拴绳、冲锋追到死、撤退只还手 */
function keepTarget(u: Unit, e: Unit, order: Unit['order']): boolean {
  const d = gap(u, e);
  // 追不上的不追：传令兵、溃兵跑得比我快，放远了就各回各位（贴得近的照打）
  if ((e.task || e.state === 'routing') && d > 2.5) return false;
  if (order === 'retreat') return inReach(u, e);
  if (order === 'hold') return d <= (isArcher(u) ? WEAPONS.bow.ranged!.range * 1.05 : KNOBS.acquireHold * 2.2);
  if (order === 'charge') return true;
  return d <= (isArcher(u) ? WEAPONS.bow.ranged!.range * 1.1 : 9);
}

/** 索敌半径由号令定（弓手在射程内找目标，撤退时不射） */
function acquireRadius(u: Unit, order: Unit['order']): number {
  const range = WEAPONS.bow.ranged!.range;
  if (isArcher(u)) return order === 'retreat' ? 0 : range;
  if (order === 'hold') return KNOBS.acquireHold;
  if (order === 'retreat') return WEAPONS[u.weapon].reach + 0.3;
  if (order === 'charge') return 40;
  return KNOBS.acquire;
}

/** 本拍的号令：班里的号令变了，过一段错开的反应时间才生效 */
function refreshOrder(s: BattleState, u: Unit, issuedAt: number, order: Unit['order']): void {
  if (issuedAt !== u.orderSeenAt) {
    u.orderSeenAt = issuedAt;
    u.reactAt = s.t + range01(s.seed, u.id, Math.round(issuedAt * 1000) + 1, 0, KNOBS.command.reaction);
  }
  if (s.t < u.reactAt || u.order === order) return;
  u.order = order;
  // 冲锋令：全速压上；换任何别的令都收住
  u.charge = order === 'charge';
  if (order === 'retreat') u.target = -1;
}

/** 班方阵里的槽位：锚点＋槽位偏移＋个性纵深漂移；指挥官守自己的位置 */
function slotGoal(s: BattleState, u: Unit): [number, number] {
  if (u.squad < 0) return [u.slotX, s.depth / 2];
  const q = s.squads[u.squad];
  const drift = Math.sin(s.t * 0.6 + u.phase * 6.283) * 0.25;
  return [q.anchorX + u.slotX, clamp(q.anchorY + u.slotY + drift, 0.3, s.depth - 0.3)];
}

/** 绕路：直线走会撞进房屋就先绕到离目标近的那条屋边外，撞上城墙就先走到城门口 */
function route(s: BattleState, u: Unit, gx: number, gy: number): [number, number] {
  const d = Math.hypot(gx - u.x, gy - u.y);
  const steps = Math.max(1, Math.ceil(d / 0.4));
  for (let i = 1; i <= steps; i++) {
    const t = i / steps;
    const o = blockerAt(s, u.x + (gx - u.x) * t, u.y + (gy - u.y) * t);
    if (!o) continue;
    if (o.kind === 'house') {
      const top = o.y - 0.35;
      const bottom = o.y + o.h + 0.35;
      return [u.x, Math.abs(gy - top) < Math.abs(gy - bottom) ? top : bottom];
    }
    const gate = gateOf(s);
    return [u.x, gate ? gate.y + gate.h / 2 : s.depth / 2];
  }
  return [gx, gy];
}

/** 城门前还轮不轮得到我砸门：门关着、我在门外贴着门、我在攻方 */
function atGate(s: BattleState, u: Unit): boolean {
  const g = gateOf(s);
  if (!g || g.broken || u.side !== 0 || u.onWall) return false;
  const near = u.x <= g.x && u.x >= g.x - WEAPONS[u.weapon].reach - 1.2;
  const across = u.y >= g.y - 0.6 && u.y <= g.y + g.h + 0.6;
  return near && across;
}

export function think(s: BattleState, u: Unit): void {
  if (!isAlive(u)) return;
  // 溃逃：掉头往自家边缘跑
  if (u.state === 'routing') {
    u.goalX = u.side === 0 ? -4 : s.length + 4;
    u.goalY = u.y;
    u.run = true;
    return;
  }
  // 传令兵：先到指挥官跟前领令，再跑向目标班的班长
  if (u.task) {
    const c = s.sides[u.side].commander;
    const boss = c >= 0 ? s.units[c] : undefined;
    if (u.task.viaCommander && boss && isAlive(boss) && gap(u, boss) > KNOBS.command.deliverDist) {
      [u.goalX, u.goalY] = [boss.x, boss.y];
    } else {
      u.task.viaCommander = false;
      const at = squadCenter(s, u.task.squad, true);
      [u.goalX, u.goalY] = [at.x, at.y];
    }
    u.run = true;
    u.state = 'runner';
    return;
  }
  // 接管：走位听摇杆，出手自动打够得着的最近敌人
  if (s.controlled === u.id) {
    u.goalX = u.x + s.input.dx * 3;
    u.goalY = u.y + s.input.dy * 3;
    u.run = true;
    if (u.stun <= 0) u.target = acquire(s, u, WEAPONS[u.weapon].reach * 1.1);
    u.state = u.target >= 0 ? 'fight' : 'ready';
    if (u.target < 0 && Math.abs(s.input.dx) > 0.2) u.facing = s.input.dx > 0 ? 1 : -1;
    return;
  }
  const squad = u.squad >= 0 ? s.squads[u.squad] : undefined;
  const side = s.sides[u.side];
  refreshOrder(s, u, squad ? squad.orderAt : side.lastOrderAt, squad ? squad.order : side.order);
  const order = u.order;
  const cur = u.target >= 0 ? s.units[u.target] : undefined;
  if (u.target >= 0 && (!targetable(cur) || !keepTarget(u, cur, order))) u.target = -1;
  if (u.target < 0 && u.stun <= 0) {
    // 指挥官后方留守：只还手贴到跟前来的，敌远不追
    const radius = u.role === 'commander' ? WEAPONS[u.weapon].reach + 0.4 : acquireRadius(u, order);
    u.target = acquire(s, u, radius);
    if (u.target >= 0 && isArcher(u) && !clearShot(s, u, s.units[u.target])) u.target = -1;
    // 近战够不着人（门关着）就去砸门
    if (u.target < 0 && order !== 'retreat' && !isArcher(u) && atGate(s, u)) u.target = GATE;
  }
  const dir = u.side === 0 ? 1 : -1;
  // 砸城门：站到门前
  if (u.target === GATE) {
    const g = gateOf(s);
    if (!g || g.broken) {
      u.target = -1;
    } else {
      u.state = 'fight';
      u.goalX = g.x - WEAPONS[u.weapon].reach * 0.85;
      u.goalY = clamp(g.y + g.h / 2 + ((u.id % 3) - 1) * 0.55, 0.3, s.depth - 0.3);
      u.run = u.charge;
      return;
    }
  }
  const e = u.target >= 0 ? s.units[u.target] : undefined;
  if (e && targetable(e)) {
    u.state = 'fight';
    if (isArcher(u)) {
      // 驻射：目标在射程七成以内就站定放箭；够不着且不是坚守令，走回方阵槽位（槽位跟着战线压上去）。
      // 不边退边打——脚下不停拉不开弓，退了也只是把后背留给追上来的人
      const far = gap(u, e) > WEAPONS.bow.ranged!.range * KNOBS.bow.stand && order !== 'hold' && !u.onWall;
      if (far) {
        [u.goalX, u.goalY] = route(s, u, ...slotGoal(s, u));
        u.run = false;
      } else {
        [u.goalX, u.goalY] = [u.x, u.y];
        u.run = false;
      }
      return;
    }
    // 端平的长矛不迎上去：坚守的矛手站定了等——矛尖的威慑来自站定，迎上去就只是根慢棍
    if (u.weapon === 'spear' && order === 'hold' && u.braced >= KNOBS.spear.braceTime) {
      [u.goalX, u.goalY] = [u.x, u.y];
      u.run = false;
      return;
    }
    // 近战：站到自己的触及距离上与他顶住。只进不退——敌人自己贴上来就站稳还手，不被顶着往后挪；
    // 但敌人绕到了身后（比我更靠近我家），就得转身去打。同打一个人的两人一上一下错开
    const want = e.x - dir * WEAPONS[u.weapon].reach * 0.85;
    const forward = (want - u.x) * dir >= 0;
    const behind = (e.x - u.x) * dir < 0;
    const standX = forward || behind ? want : u.x;
    const standY = clamp(e.y + (u.id < e.id ? -0.28 : 0.28), 0.3, s.depth - 0.3);
    [u.goalX, u.goalY] = route(s, u, standX, standY);
    u.run = u.charge;
    return;
  }
  // 没有目标：回方阵槽位；撤退令下则回自家边缘（指挥官也一样）
  const slot: [number, number] = order === 'retreat' ? [homeX(s, u.side) + (u.side === 0 ? 0.8 : -0.8), u.y] : slotGoal(s, u);
  [u.goalX, u.goalY] = route(s, u, slot[0], slot[1]);
  u.run = order === 'retreat';
  if (order === 'retreat') {
    // 撤到自家边缘就走人
    const home = u.side === 0 ? u.x : s.length - u.x;
    if (home < 2.2) {
      u.state = 'departed';
      return;
    }
    u.state = 'retreating';
    return;
  }
  if (u.state === 'enter') {
    if (Math.hypot(u.x - slot[0], u.y - slot[1]) < 0.4) u.state = 'ready';
    return;
  }
  if (u.state !== 'ready') u.state = 'ready';
}

/** 班的重心：toLeader＝优先取班长位置（传令兵找的是人）；没人了返回战场中线 */
export function squadCenter(s: BattleState, squadId: number, toLeader = false): { x: number; y: number } {
  const q = s.squads[squadId];
  if (!q) return { x: s.length / 2, y: s.depth / 2 };
  if (toLeader && q.leader >= 0) {
    const lead = s.units[q.leader];
    if (lead && isAlive(lead)) return { x: lead.x, y: lead.y };
  }
  let x = 0;
  let y = 0;
  let n = 0;
  for (const id of q.members) {
    const u = s.units[id];
    if (u && isAlive(u) && u.state !== 'departed') {
      x += u.x;
      y += u.y;
      n++;
    }
  }
  return n ? { x: x / n, y: y / n } : { x: s.length / 2, y: s.depth / 2 };
}
