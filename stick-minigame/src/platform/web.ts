/* 浏览器实现——Web 端开发与试玩用。存档走 localStorage，时钟走 Date.now；
   没有震动、没有广告（激励视频直接算看完，方便试玩加速类功能）。 */

import type { Platform } from './types';

export function webPlatform(): Platform {
  const memory = new Map<string, string>();
  let store: Storage | null = null;
  try {
    store = globalThis.localStorage ?? null;
  } catch {
    // 隐私模式等情况下 localStorage 不可用：退到内存，关页即失
    store = null;
  }
  return {
    storage: {
      get: key => (store ? store.getItem(key) : memory.get(key) ?? null),
      set: (key, value) => {
        if (store) store.setItem(key, value);
        else memory.set(key, value);
      },
      remove: key => {
        if (store) store.removeItem(key);
        else memory.delete(key);
      },
    },
    now: () => Date.now(),
    vibrate: () => {},
    showAd: () => Promise.resolve(true),
    onHide: cb => listenVisibility(cb, true),
    onShow: cb => listenVisibility(cb, false),
  };
}

/** 页面可见性变化时回调；hidden＝只在切到后台时触发，否则只在回到前台时触发。返回退订函数 */
function listenVisibility(cb: () => void, hidden: boolean): () => void {
  const doc = globalThis.document;
  if (!doc?.addEventListener) return () => {};
  const handler = (): void => {
    if ((doc.visibilityState === 'hidden') === hidden) cb();
  };
  doc.addEventListener('visibilitychange', handler);
  return () => doc.removeEventListener('visibilitychange', handler);
}
