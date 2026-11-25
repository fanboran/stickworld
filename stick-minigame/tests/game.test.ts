/* 游戏控制器——固定步长推进、倍速、照做反馈、存档读档、离线结算。用假的平台层跑，不碰浏览器。 */

import { describe, expect, it } from 'vitest';
import { Game } from '@/app/game';
import type { Platform } from '@/platform/types';

function fake(start = 1_000_000): { platform: Platform; clock: { t: number } } {
  const clock = { t: start };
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

const run = (g: Game, seconds: number, fps = 60): void => {
  for (let i = 0; i < seconds * fps; i++) g.update(1 / fps);
};

describe('游戏控制器', () => {
  it('固定步长推进：一秒一时，倍速只是多推几拍', () => {
    const { platform } = fake();
    const g = Game.create(platform, 5);
    run(g, 10);
    expect(g.s.hours).toBeGreaterThan(9.7);
    expect(g.s.hours).toBeLessThan(10.3);
    g.setSpeed(3);
    run(g, 10);
    expect(g.s.hours).toBeGreaterThan(39.5);
    expect(g.s.hours).toBeLessThan(40.6);
    g.dispose();
  });

  it('照做：成功弹确认，被拒把原因弹出来', () => {
    const { platform } = fake();
    const g = Game.create(platform, 5);
    expect(g.act({ kind: 'ensureOrg', tpl: 'prod_bureau' }).ok).toBe(true);
    expect(g.tr.toast?.cls).toBe('good');
    // 筹建单已经在跑，再点一次被拒，原因给出来
    expect(g.act({ kind: 'ensureOrg', tpl: 'prod_bureau' }).ok).toBe(false);
    expect(g.tr.toast?.cls).toBe('bad');
    expect(g.tr.toast?.text).toContain('筹建');
    g.dispose();
  });

  it('存档读档：状态接得上，离开的时间补算出来', () => {
    const { platform, clock } = fake();
    const g = Game.create(platform, 9);
    g.setSpeed(2);
    g.act({ kind: 'ensureOrg', tpl: 'prod_bureau' });
    run(g, 20);
    g.save();
    const hours = g.s.hours;
    clock.t += 10 * 60 * 1000;
    const { game, offline } = Game.load(platform);
    expect(offline).not.toBeNull();
    expect(offline!.away).toBe(600);
    expect(offline!.hours).toBeCloseTo(600, 0);
    expect(game.s.hours).toBeCloseTo(hours + 600, 0);
    expect(game.tr.speed).toBe(2);
    game.dispose();
    g.dispose();
  });

  it('坏档当没有存档；离开不到半分钟不算离线', () => {
    const { platform, clock } = fake();
    platform.storage.set('stickminigame.save.v1', '{坏掉的存档');
    const a = Game.load(platform);
    expect(a.offline).toBeNull();
    expect(a.game.s.hours).toBe(0);
    a.game.save();
    clock.t += 10 * 1000;
    const b = Game.load(platform);
    expect(b.offline).toBeNull();
    a.game.dispose();
    b.game.dispose();
  });
});
