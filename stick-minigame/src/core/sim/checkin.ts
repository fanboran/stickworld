/* 签到——七天一轮，按真实日期签；奖励是现有物资，第七天稍大，不发新货币、不碰蓝图/人才。
   日期由界面层从平台时间取（core 不认时钟），这里只校验收到的日期与发奖。 */

import type { ItemId } from '../catalog/items';
import { ITEMS } from '../catalog/items';
import type { GameState } from '../state/types';
import { report } from '../org/ops';
import { fail, ok, type Result } from '../util/result';
import { addCappedRes } from './deposit';

/** 七天奖励：全是消耗性物资 */
export const CHECKIN_REWARDS: readonly { id: ItemId; n: number }[] = [
  { id: 'log', n: 30 },
  { id: 'plank', n: 8 },
  { id: 'crop', n: 30 },
  { id: 'iron_ore', n: 20 },
  { id: 'lumber', n: 10 },
  { id: 'ingot', n: 3 },
  { id: 'ingot', n: 6 },
];

export const CHECKIN_CYCLE = CHECKIN_REWARDS.length;

export interface CheckinView {
  /** 今天签的是第几天（0~6） */
  index: number;
  /** 连续签到天数 */
  streak: number;
  /** 累计签到数 */
  total: number;
  /** 今天能领的奖励 */
  reward: { id: ItemId; n: number; name: string };
  /** 今天签过没有（界面据此把按钮置灰） */
  doneToday: boolean;
}

/** 昨天：把 YYYY-MM-DD 往前推一天（按 UTC 整天算，不掺本地时区） */
const dayBefore = (day: string): string =>
  new Date(Date.parse(`${day}T00:00:00Z`) - 86400000).toISOString().slice(0, 10);

export function checkinView(s: GameState, today = ''): CheckinView {
  const c = s.meta.checkin;
  const index = c?.index ?? 0;
  const r = CHECKIN_REWARDS[index];
  return {
    index,
    streak: c?.streak ?? 0,
    total: c?.total ?? 0,
    reward: { id: r.id, n: r.n, name: ITEMS[r.id]?.name ?? r.id },
    doneToday: !!today && c?.last === today,
  };
}

/** 签今天的到：同一天只能签一次；昨天签过就续上连续，否则从 1 重新起 */
export function claimCheckin(s: GameState, day: string): Result {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(day) || Number.isNaN(Date.parse(`${day}T00:00:00Z`))) {
    return fail('日期不对');
  }
  const c = s.meta.checkin ?? (s.meta.checkin = { last: '', streak: 0, index: 0, total: 0 });
  if (c.last === day) return fail('今天已经签过');
  const r = CHECKIN_REWARDS[c.index % CHECKIN_CYCLE];
  c.streak = c.last === dayBefore(day) ? c.streak + 1 : 1;
  c.last = day;
  c.index = (c.index + 1) % CHECKIN_CYCLE;
  c.total++;
  addCappedRes(s, r.id, r.n);
  report(s, `签到·${ITEMS[r.id]?.name ?? r.id}×${r.n}`, 'good');
  return ok;
}
