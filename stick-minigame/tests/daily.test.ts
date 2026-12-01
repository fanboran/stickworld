/* 每日任务——同一天同 seed 抽同一组、按当天基线算增量、跨天换一套但累计完成数不清零、
   旧存档缺字段时读档不炸并在下一拍补生成。 */

import { describe, expect, it } from 'vitest';
import {
  addOrgRaw, dailyView, deserialize, newGame, resOf, runDaily, serialize, tick, TICK_H, type GameState,
} from '@/core';

const counts = (s: GameState) => ({
  built: Object.values(s.buildings).reduce((n, list) => n + list.length, 0),
  contracts: s.market.done,
  wins: s.army.wins ?? 0,
  decided: s.court.decided,
  staffed: Object.values(s.people).filter(p => p.org !== 0).length,
});

describe('每日任务', () => {
  it('同 seed 同一天抽出的目标一致，当天内不重抽', () => {
    const a = newGame(21);
    const b = newGame(21);
    runDaily(a);
    runDaily(b);
    expect(a.daily.goals.length).toBe(3);
    expect(a.daily.goals).toEqual(b.daily.goals);
    const snapshot = JSON.stringify(a.daily.goals);
    advanceTo(a, 10);
    expect(a.daily.day).toBe(1);
    expect(JSON.stringify(a.daily.goals)).toBe(snapshot);
  });

  it('第 1 天抽三个任务、基线不认旧账；出货后完成 contract 并发奖励', () => {
    const s = newGame(22);
    runDaily(s);
    expect(s.daily.day).toBe(1);
    expect(s.daily.goals.length).toBe(3);
    expect(new Set(s.daily.goals.map(g => g.kind)).size).toBe(3);
    for (const g of s.daily.goals) {
      expect(g.target).toBe(1);
      expect(g.done).toBe(false);
    }
    // 钉一条契约任务单独考完成口径：基线取当下的出货数
    s.daily.goals = [{ id: 'contract', kind: 'contract', target: 1, done: false }];
    s.daily.base = { ...counts(s), built: 0, wins: 0, decided: 0, staffed: 0 };
    runDaily(s);
    expect(s.daily.goals[0].done).toBe(false);
    expect(dailyView(s).goals[0].progress).toBe(0);
    const before = resOf(s, 'ingot');
    s.market.done += 1;
    runDaily(s);
    expect(s.daily.goals[0].done).toBe(true);
    expect(s.daily.done).toBe(1);
    expect(resOf(s, 'ingot')).toBeCloseTo(before + 3, 6);
    expect(dailyView(s).goals[0].progress).toBe(1);
    expect(s.feed.some(f => f.text === '今日事·收几车')).toBe(true);
  });

  it('跨天换一套、基线归位；累计完成数不清零', () => {
    const s = newGame(23);
    runDaily(s);
    s.daily.goals = [{ id: 'contract', kind: 'contract', target: 1, done: false }];
    s.daily.base = { ...s.daily.base, contracts: s.market.done };
    s.market.done += 1;
    runDaily(s);
    expect(s.daily.done).toBe(1);
    // 一次跳过三天：只生成当前这一套，中途的天不补抽
    s.hours = 24 * 3 + 2.5;
    const contracts = s.market.done;
    runDaily(s);
    expect(s.daily.day).toBe(4);
    expect(s.daily.goals.length).toBe(3);
    expect(s.daily.goals.every(g => !g.done)).toBe(true);
    expect(s.daily.done).toBe(1);
    expect(s.daily.base.contracts).toBe(contracts);
  });

  it('打仗任务只在有常备军组织时进池', () => {
    for (let seed = 1; seed <= 12; seed++) {
      const s = newGame(seed);
      runDaily(s);
      expect(s.daily.goals.some(g => g.kind === 'trial')).toBe(false);
    }
    const s = newGame(3);
    addOrgRaw(s, 'army');
    let seen = false;
    for (let day = 1; day <= 12; day++) {
      s.hours = (day - 1) * 24;
      s.daily.goals = [];
      runDaily(s);
      if (s.daily.goals.some(g => g.kind === 'trial')) seen = true;
    }
    expect(seen).toBe(true);
  });

  it('旧存档缺 daily：读档不炸，下一拍生成任务', () => {
    const raw = JSON.parse(serialize(newGame(24))) as Record<string, unknown>;
    delete raw.daily;
    const s = deserialize(JSON.stringify(raw));
    expect(s).not.toBeNull();
    expect(s!.daily).toBeDefined();
    expect(s!.daily.goals).toEqual([]);
    tick(s!, TICK_H);
    expect(s!.daily.day).toBe(1);
    expect(s!.daily.goals.length).toBe(3);
  });

  it('读档清洗非法的任务字段', () => {
    const raw = JSON.parse(serialize(newGame(25))) as Record<string, unknown>;
    raw.daily = {
      day: 2.8,
      goals: [
        { id: 'x', kind: 'hack', target: 2, done: true },
        { id: 'y', kind: 'build', target: -1, done: true },
        { kind: 'court', target: 2.6, done: 'yes' },
      ],
      base: { built: 'bad', contracts: 3 },
      done: -2,
    };
    const s = deserialize(JSON.stringify(raw))!;
    expect(s.daily.day).toBe(2);
    expect(s.daily.goals).toEqual([{ id: 'court', kind: 'court', target: 2, done: false }]);
    expect(s.daily.base).toEqual({ built: 0, contracts: 3, wins: 0, decided: 0, staffed: 0 });
    expect(s.daily.done).toBe(0);
  });
});

/** 推进若干时（整拍） */
function advanceTo(s: GameState, hours: number): void {
  const n = Math.round(hours / TICK_H);
  for (let i = 0; i < n; i++) tick(s, TICK_H);
}
