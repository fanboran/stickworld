/* 战斗核心总出口——真实横版战斗的无头确定性模拟。
   玩家侧只做三件事：开战（createBattle/runBattle）、下号令与接管（issueOrder/setControlled）、读结算（settle）。 */

import type { BattleState, Side, Unit } from './types';

export * from './catalog';
export * from './types';
export { createBattle, weaponOf } from './setup';
export { step } from './tick';
export { runBattle, settle, type RunHooks } from './run';
export { issueOrder, anchorGoalFor, setSquadOrder } from './command';
export { dmgOf, kill } from './melee';
export { endBattle, END_TEXT } from './end';

/** 接管一个己方的兵：之后他的走位听 input，出手自动打够得着的最近敌人。交还传 -1 */
export function takeControl(s: BattleState, unitId: number): boolean {
  if (unitId < 0) {
    s.controlled = -1;
    return true;
  }
  const u: Unit | undefined = s.units[unitId];
  if (!u || u.state === 'dead' || u.state === 'departed' || u.state === 'routing') return false;
  s.controlled = unitId;
  return true;
}

/** 接管输入：归一化方向（模长不超过 1） */
export function setInput(s: BattleState, dx: number, dy: number): void {
  const m = Math.hypot(dx, dy);
  const k = m > 1 ? 1 / m : 1;
  s.input.dx = dx * k;
  s.input.dy = dy * k;
}

/** 一方现在还剩多少能打的人（界面上的兵力条用） */
export function headcount(s: BattleState, side: Side): number {
  return s.units.filter(u => u.side === side && u.squad >= 0 && u.state !== 'dead' && u.state !== 'departed').length;
}
