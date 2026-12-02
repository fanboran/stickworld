/* 战斗查询——只读小工具：谁还能打、谁在打谁、什么挡在路上。 */

import { WEAPONS } from './catalog';
import { GATE, type BattleState, type Obstacle, type Side, type Unit } from './types';

/** 单位按 id 下标存放 */
export const unitOf = (s: BattleState, id: number): Unit | undefined => s.units[id];

export const isAlive = (u: Unit): boolean => u.state !== 'dead' && u.state !== 'departed';

/** 还在打：活着且没在溃逃（溃逃中的不算战力） */
export const isHere = (u: Unit): boolean => isAlive(u) && u.state !== 'routing';

/** 能自主行动：活着、没被硬直、不在溃逃、不在传令 */
export const canAct = (u: Unit): boolean => u.stun <= 0 && isAlive(u) && u.state !== 'routing' && u.state !== 'runner';

/** 开进方向：攻方向右，守方向左 */
export const dirOf = (side: Side): 1 | -1 => (side === 0 ? 1 : -1);

/** 本方的战场边缘 */
export const homeX = (s: BattleState, side: Side): number => (side === 0 ? 0 : s.length);

/** 接敌距离：横向为主、纵深加权 */
export function gap(a: { x: number; y: number }, b: { x: number; y: number }): number {
  return Math.hypot(a.x - b.x, (a.y - b.y) * 1.6);
}

/** a 现在够不够得着 b：横向在触及距离内、纵深贴得上；墙上的只有巨人够得着 */
export function inReach(a: Unit, b: Unit): boolean {
  if (b.onWall && !a.giant) return false;
  const dy = a.giant || b.giant ? 1.1 : 0.7;
  return Math.abs(a.x - b.x) <= WEAPONS[a.weapon].reach && Math.abs(a.y - b.y) <= dy;
}

/** 正在打这个目标的敌人数 */
export function attackersOf(s: BattleState, target: number): number {
  let n = 0;
  for (const u of s.units) {
    if (u.target === target && u.state === 'fight') n++;
  }
  return n;
}

/** 本方战线：还在打的单位里最靠前那个的 x */
export function frontX(s: BattleState, side: Side): number {
  let x = side === 0 ? 0 : s.length;
  for (const u of s.units) {
    if (u.side !== side || !isHere(u) || u.state === 'enter' || u.onWall) continue;
    x = side === 0 ? Math.max(x, u.x) : Math.min(x, u.x);
  }
  return x;
}

/** 本方还有箭的弓手里最靠前的那一个站的位置（没有弓手时退到自家的起始端） */
export function archerFrontX(s: BattleState, side: Side): number {
  let x = side === 0 ? 0 : s.length;
  for (const u of s.units) {
    if (u.side !== side || u.ammo <= 0 || !isHere(u) || u.state === 'enter' || u.onWall) continue;
    x = side === 0 ? Math.max(x, u.x) : Math.min(x, u.x);
  }
  return x;
}

/** 兵力：还在打的单位按血量比例与兵器分量加总（敌方将判断用） */
export function strength(s: BattleState, side: Side): number {
  let v = 0;
  for (const u of s.units) {
    if (u.side !== side || !isHere(u) || u.squad < 0) continue;
    const spent = u.weapon === 'bow' && u.ammo <= 0;
    v += (u.hp / u.hpMax) * (spent ? 0.5 : VALUE[u.weapon]) * (u.giant ? 3 : 1);
  }
  return v;
}

/** 兵器分量：敌方将与胜负判定衡量兵力用 */
const VALUE: Record<Unit['weapon'], number> = { sword: 1.3, spear: 1.3, bow: 1.15, tool: 0.8, fist: 0.5, giant_club: 3 };

/** 伤亡率：阵亡＋离场占开战人数的比例 */
export function casualtyRate(s: BattleState, side: Side): number {
  let total = 0;
  let lost = 0;
  for (const u of s.units) {
    if (u.side !== side || u.squad < 0) continue;
    total++;
    if (!isAlive(u)) lost++;
  }
  return total ? lost / total : 0;
}

/** 地面单位走不进去的障碍（墙、关着的门、房屋；拒马只减速不挡路） */
export function blockerAt(s: BattleState, x: number, y: number): Obstacle | undefined {
  return s.obstacles.find(o => !o.broken && (o.kind === 'wall' || o.kind === 'gate' || o.kind === 'house') && inside(o, x, y));
}

/** 箭飞不过去的东西：高度不够就被挡下 */
export function coverAt(s: BattleState, x: number, y: number, z: number): Obstacle | undefined {
  return s.obstacles.find(o => !o.broken && o.kind !== 'post' && o.kind !== 'tower' && z <= o.tall && inside(o, x, y));
}

/** 拒马带：踩进去减速、冲锋失效 */
export function inChevaux(s: BattleState, x: number, y: number): boolean {
  return s.obstacles.some(o => !o.broken && o.kind === 'chevaux' && inside(o, x, y));
}

function inside(o: Obstacle, x: number, y: number): boolean {
  return x >= o.x && x <= o.x + o.w && y >= o.y && y <= o.y + o.h;
}

/** 本方还有箭的弓手数 */
export function archersAlive(s: BattleState, side: Side): number {
  let n = 0;
  for (const u of s.units) if (u.side === side && u.ammo > 0 && isAlive(u) && u.state !== 'routing' && u.state !== 'departed') n += 1;
  return n;
}

/** 城门（要塞战形才有） */
export const gateOf = (s: BattleState): Obstacle | undefined => s.obstacles.find(o => o.kind === 'gate');

/** 箭塔：下次放箭的时刻与位置 */
export const towerOf = (s: BattleState): Obstacle | undefined => s.obstacles.find(o => o.kind === 'tower');

/** 本方还在打的单位数（不含指挥官） */
export function fighters(s: BattleState, side: Side): number {
  let n = 0;
  for (const u of s.units) {
    if (u.side === side && u.squad >= 0 && isHere(u)) n++;
  }
  return n;
}

export const isGate = (target: number): boolean => target === GATE;

/** 城门还关着时，两点是不是分居城墙内外——近战隔墙够不着人，只能去砸门 */
export function wallBetween(s: BattleState, ax: number, bx: number): boolean {
  const gate = gateOf(s);
  if (!gate || gate.broken) return false;
  const wx = gate.x + gate.w / 2;
  return ax < wx !== bx < wx;
}

/** 还带着箭的弓手（没箭的弓手走近战循环，肉搏） */
export const isArcher = (u: Unit): boolean => u.weapon === 'bow' && u.ammo > 0;

/** 射得到射不到：沿弹道取样，高度不够就被掩体挡下。
    从高处往下射（城墙上）时取样高度随起点抬升，所以越得过墙；平射院里的目标则被墙挡住 */
export function clearShot(s: BattleState, a: Unit, b: Unit): boolean {
  const z0 = a.z + 1.0;
  const z1 = b.z + 1.0;
  const n = Math.max(2, Math.ceil(Math.hypot(b.x - a.x, b.y - a.y) / 0.5));
  for (let i = 1; i < n; i++) {
    const t = i / n;
    if (coverAt(s, a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, z0 + (z1 - z0) * t)) return false;
  }
  return true;
}

/** 指挥官是否还活着且在场 */
export function commanderAlive(s: BattleState, side: Side): boolean {
  const c = s.sides[side].commander;
  return c >= 0 && s.units[c] !== undefined && isHere(s.units[c]);
}
