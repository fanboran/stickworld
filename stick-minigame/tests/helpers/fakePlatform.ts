/* 假平台层——测试里替浏览器/小游戏平台的那一个：存档在内存、时钟可手动拨、震动记一笔。 */

import type { Platform } from '@/platform/types';

export function fakePlatform(start = 1_000_000): { platform: Platform; clock: { t: number }; buzz: number[] } {
  const clock = { t: start };
  const buzz: number[] = [];
  const mem = new Map<string, string>();
  return {
    clock,
    buzz,
    platform: {
      storage: { get: k => mem.get(k) ?? null, set: (k, v) => void mem.set(k, v), remove: k => void mem.delete(k) },
      now: () => clock.t,
      vibrate: ms => void buzz.push(ms),
      showAd: async () => true,
      onHide: () => () => {},
      onShow: () => () => {},
    },
  };
}
