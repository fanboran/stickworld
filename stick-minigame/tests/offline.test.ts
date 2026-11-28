/* 离线结算——存档里的时刻拨回去再开页：城镇照常运转，汇报进账；
   离开太短不结算，离开太久封顶到三小时（×1 速）。 */

import { describe, expect, it } from 'vitest';
import { Game } from '@/app/game';
import { newTracker } from '@/view/hud';
import type { Platform } from '@/platform/types';
import { bootstrap } from './helpers/bootstrap';

/** 一块时钟可拨、存档在内存里的平台 */
function platformAt(t: number): { platform: Platform; clock: { t: number } } {
  const clock = { t };
  const mem = new Map<string, string>();
  return {
    clock,
    platform: {
      storage: { get: k => mem.get(k) ?? null, set: (k, v) => void mem.set(k, v), remove: k => void mem.delete(k) },
      now: () => clock.t,
      vibrate: () => {},
      showAd: async () => true,
      onHide: () => () => {},
      onShow: () => () => {},
    },
  };
}

describe('离线结算', () => {
  it('离开两小时：补算并报告进账', () => {
    const { platform, clock } = platformAt(1_000_000_000);
    const state = bootstrap(3).s;
    const before = state.hours;
    const game = new Game(platform, state, newTracker());
    game.save();
    clock.t += 2 * 3600 * 1000;
    const loaded = Game.load(platform);
    expect(loaded.offline).not.toBeNull();
    expect(loaded.offline!.hours).toBeGreaterThan(3600 * 1.9);
    expect(loaded.offline!.gains.length).toBeGreaterThan(0);
    expect(loaded.game.s.hours).toBeGreaterThan(before + 3600 * 1.9);
  });

  it('离开不到半分钟不结算；离开一天封顶三小时', () => {
    const { platform, clock } = platformAt(1_000_000_000);
    const game = new Game(platform, bootstrap(3).s, newTracker());
    game.save();
    clock.t += 10 * 1000;
    expect(Game.load(platform).offline).toBeNull();
    // 再存一回、拨一天
    const g = new Game(platform, bootstrap(3).s, newTracker());
    g.save();
    clock.t += 24 * 3600 * 1000;
    const loaded = Game.load(platform);
    expect(loaded.offline!.hours).toBeCloseTo(3 * 3600, 0);
    expect(loaded.offline!.away).toBeGreaterThan(3 * 3600);
  });
});
