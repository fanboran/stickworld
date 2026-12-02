/* 每日任务——一天三个活口：建几座、派几人、设几条规则、接几条供料线、打几仗。
   进度按"当天开始时的基线"算增量（进度 = 当前累计 − base），跨天清零；完成数 done 跨天累计不清零。
   任务由 seed + 天确定性抽取：同一天同一 seed 抽出来的是同一组，离线补跑、读档重进都不会变。
   做完要点一下领取：奖励是现有资源，统一走 addCappedRes（受仓储上限约束，满库不硬塞）。 */

import { ITEMS, type ItemId } from '../catalog/items';
import type { DailyBase, DailyGoal, DailyKind, DailyState, GameState } from '../state/types';
import { orgsOfTpl } from '../org/base';
import { report } from '../org/ops';
import { u01 } from '../util/hash';
import { fail, ok, type Result } from '../util/result';
import { addCappedRes } from './deposit';

/** 一天多少时（与界面「第 N 天」同口径：floor(hours/24)+1） */
const DAY_H = 24;

/** 每天几个任务 */
const GOALS_PER_DAY = 3;

/** 抽取用的随机盐：同一天逐位取，互不串味 */
const DRAW_SALT = 31;

/** 任务名——呈报与界面共用 */
export const DAILY_NAMES: Record<DailyKind, string> = {
  build: '建几座',
  staff: '派几人',
  rule: '设几条规则',
  wire: '接几条供料线',
  trial: '打几仗',
};

/** 当前累计计数：进度 = 当前值 − 当天基线 */
function counts(s: GameState): DailyBase {
  let built = 0;
  for (const list of Object.values(s.buildings ?? {})) built += list.length;
  let staffed = 0;
  for (const p of Object.values(s.people ?? {})) if (p.org !== 0) staffed++;
  let rules = 0;
  let wires = 0;
  for (const o of Object.values(s.orgs ?? {})) {
    for (const r of o.rules ?? []) if (r?.act) rules++;
    wires += o.wires?.length ?? 0;
  }
  return { built, staffed, rules, wires, wins: s.army?.wins ?? 0 };
}

/** 任务种类对应的累计计数项 */
function baseOf(base: DailyBase, kind: DailyKind): number {
  switch (kind) {
    case 'build': return base.built;
    case 'staff': return base.staffed;
    case 'rule': return base.rules;
    case 'wire': return base.wires;
    case 'trial': return base.wins;
  }
}

/** 进度：当前累计相对当天基线的增量，夹在 0..target */
function progressOf(now: DailyBase, base: DailyBase, kind: DailyKind): number {
  return Math.max(0, baseOf(now, kind) - baseOf(base, kind));
}

/** 目标随天数涨：日子越久，一单要的越多；规则/供料线是组织动作，一天一条就够 */
function targetOf(kind: DailyKind, day: number): number {
  switch (kind) {
    case 'build': return 1 + Math.min(3, Math.floor(day / 3));
    case 'staff': return 1 + Math.min(2, Math.floor(day / 4));
    case 'rule': return 1;
    case 'wire': return 1;
    case 'trial': return 1;
  }
}

/** 奖励口径：按任务种类给，数量随天数微涨；全部取整、至少 1 */
function rewardOf(kind: DailyKind, day: number): { id: ItemId; n: number } {
  switch (kind) {
    case 'build': return { id: 'plank', n: Math.max(1, Math.floor(6 + day)) };
    case 'staff': return { id: 'log', n: Math.max(1, Math.floor(25 + day * 2)) };
    case 'rule': return { id: 'ingot', n: Math.max(1, Math.floor(3 + day / 2)) };
    case 'wire': return { id: 'lumber', n: Math.max(1, Math.floor(8 + day)) };
    case 'trial': return { id: 'sword', n: 1 };
  }
}

/** 今天能抽的池子：打仗要有常备军组织才开张，其余常驻 */
function poolOf(s: GameState): DailyKind[] {
  const pool: DailyKind[] = ['build', 'staff', 'rule', 'wire'];
  if (orgsOfTpl(s, 'army').length > 0) pool.push('trial');
  return pool;
}

/** 抽三个不重样的种类；池子不足三个时用建/派补齐 */
function drawKinds(s: GameState, day: number): DailyKind[] {
  const pool = poolOf(s);
  const picks: DailyKind[] = [];
  for (let i = 0; i < GOALS_PER_DAY && pool.length > 0; i++) {
    const at = Math.floor(u01(s.seed, day, DRAW_SALT + i) * pool.length);
    picks.push(pool.splice(at, 1)[0]);
  }
  const fill: readonly DailyKind[] = ['build', 'staff'];
  for (let i = 0; picks.length < GOALS_PER_DAY; i++) picks.push(fill[i % fill.length]);
  return picks;
}

/** 把种类落成任务：id 默认就是种类，补齐时可能撞名，撞了加序号 */
function goalsFor(day: number, kinds: DailyKind[]): DailyGoal[] {
  const used = new Set<string>();
  return kinds.map(kind => {
    let id: string = kind;
    let n = 2;
    while (used.has(id)) id = `${kind}-${n++}`;
    used.add(id);
    return { id, kind, target: targetOf(kind, day), done: false };
  });
}

/** 开一套新任务：换上新的基线，未完成的旧任务直接丢弃（不计惩罚） */
function startDay(s: GameState, day: number): void {
  const d = s.daily;
  d.day = day;
  d.base = counts(s);
  d.goals = goalsFor(day, drawKinds(s, day));
}

/** 一拍：到了新的一天就换任务；当天项达到目标就标完成，奖励等玩家点领取。
    跳过跨多天时只生成当前这一套（day 直接设成当前天）。 */
export function runDaily(s: GameState): void {
  const d = s.daily;
  if (!d || !Array.isArray(d.goals)) return;
  const day = Math.floor(s.hours / DAY_H) + 1;
  if (day > d.day || d.goals.length === 0) {
    startDay(s, day);
    return;
  }
  const now = counts(s);
  for (const g of d.goals) {
    if (g.done) continue;
    if (progressOf(now, d.base, g.kind) < g.target) continue;
    g.done = true;
    d.done = (d.done ?? 0) + 1;
  }
}

/** 领今日事的奖励：做完才可领，每项一次 */
export function claimDaily(s: GameState, id: string): Result {
  const d = s.daily;
  const g = d?.goals.find(x => x.id === id);
  if (!g) return fail('没有这项');
  if (!g.done) return fail('还没做完');
  if (g.claimed) return fail('奖励已经领过');
  g.claimed = true;
  const r = rewardOf(g.kind, d.day);
  addCappedRes(s, r.id, r.n);
  report(s, `今日事·${DAILY_NAMES[g.kind]}`, 'good');
  return ok;
}

export interface DailyGoalView {
  id: string;
  kind: DailyKind;
  name: string;
  target: number;
  /** 当前进度（完成的任务直接显示满目标） */
  progress: number;
  done: boolean;
  claimed: boolean;
  /** 完成后能领的实物（界面上写"领 X×n"） */
  reward: { id: ItemId; n: number; name: string };
}

export interface DailyView {
  day: number;
  goals: DailyGoalView[];
  /** 累计完成的任务数 */
  done: number;
}

/** 只读视图：给界面用，不暴露内部状态引用 */
export function dailyView(s: GameState): DailyView {
  const d: DailyState | undefined = s.daily;
  const now = counts(s);
  return {
    day: d?.day ?? Math.floor(s.hours / DAY_H) + 1,
    goals: (d?.goals ?? []).map(g => {
      const r = rewardOf(g.kind, d?.day ?? 1);
      return {
        id: g.id,
        kind: g.kind,
        name: DAILY_NAMES[g.kind] ?? g.kind,
        target: g.target,
        progress: g.done ? g.target : Math.min(g.target, progressOf(now, d!.base, g.kind)),
        done: g.done === true,
        claimed: g.claimed === true,
        reward: { id: r.id, n: r.n, name: ITEMS[r.id]?.name ?? r.id },
      };
    }),
    done: d?.done ?? 0,
  };
}
