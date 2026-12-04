/* 签到——按真实日期，一天一次；昨天签过续连续，断一天从 1 重起；奖励是现有物资，七天一轮。 */

import { describe, expect, it } from 'vitest';
import { CHECKIN_REWARDS, checkinView, dispatch, newGame, resOf } from '@/core';

describe('签到', () => {
  it('第一次签：发当天奖励、连续 1 天、轮次往前走', () => {
    const s = newGame(31);
    const before = resOf(s, CHECKIN_REWARDS[0].id);
    expect(dispatch(s, { type: 'checkin.claim', day: '2026-12-01' }).ok).toBe(true);
    expect(resOf(s, CHECKIN_REWARDS[0].id)).toBeGreaterThan(before);
    const v = checkinView(s, '2026-12-01');
    expect(v.index).toBe(1);
    expect(v.streak).toBe(1);
    expect(v.total).toBe(1);
    expect(v.doneToday).toBe(true);
  });

  it('同一天只能签一次；第二天续上连续；断一天重起', () => {
    const s = newGame(32);
    dispatch(s, { type: 'checkin.claim', day: '2026-12-01' });
    expect(dispatch(s, { type: 'checkin.claim', day: '2026-12-01' }).ok).toBe(false);
    expect(dispatch(s, { type: 'checkin.claim', day: '2026-12-02' }).ok).toBe(true);
    expect(checkinView(s, '2026-12-02').streak).toBe(2);
    // 跳过一天：12-04 签，连续从 1 重起
    expect(dispatch(s, { type: 'checkin.claim', day: '2026-12-04' }).ok).toBe(true);
    expect(checkinView(s, '2026-12-04').streak).toBe(1);
    expect(checkinView(s, '2026-12-04').total).toBe(3);
  });

  it('坏日期拒绝', () => {
    const s = newGame(33);
    expect(dispatch(s, { type: 'checkin.claim', day: '2026-13-40' }).ok).toBe(false);
  });
});
