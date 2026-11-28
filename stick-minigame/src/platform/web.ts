/* 浏览器实现——Web 端开发与试玩用。存档走 localStorage，时钟走 Date.now；
   没有震动、没有广告（激励视频直接算看完，方便试玩加速类功能）。
   音效是程序合成的短音：不引音频文件，小游戏包体里也不占地方。 */

import type { Platform, SfxName } from './types';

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
    sfx: makeSfx(),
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

/** 程序合成的音效：一把木槌敲在脚手架上。第一次点击时才建 AudioContext（浏览器要求手势里起） */
function makeSfx(): (name: SfxName) => void {
  let ac: AudioContext | null = null;
  let noise: AudioBuffer | null = null;
  const ctxOf = (): AudioContext | null => {
    if (ac) return ac;
    const AC = globalThis.AudioContext ?? (globalThis as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
    if (!AC) return null;
    try {
      ac = new AC();
    } catch {
      return null;
    }
    return ac;
  };
  return (name: SfxName): void => {
    if (name !== 'knock') return;
    const c = ctxOf();
    if (!c) return;
    if (c.state === 'suspended') void c.resume();
    const t = c.currentTime;
    // 一记闷响：三角波从 200Hz 掉到 90Hz，像槌头落在木头上
    const o = c.createOscillator();
    const g = c.createGain();
    o.type = 'triangle';
    o.frequency.setValueAtTime(200, t);
    o.frequency.exponentialRampToValueAtTime(90, t + 0.07);
    g.gain.setValueAtTime(0.045, t);
    g.gain.exponentialRampToValueAtTime(0.0001, t + 0.1);
    o.connect(g).connect(c.destination);
    o.start(t);
    o.stop(t + 0.11);
    // 木屑声：40 毫秒的低通噪声
    if (!noise) {
      const n = Math.floor(c.sampleRate * 0.04);
      noise = c.createBuffer(1, n, c.sampleRate);
      const d = noise.getChannelData(0);
      for (let i = 0; i < n; i++) d[i] = (Math.random() * 2 - 1) * (1 - i / n);
    }
    const src = c.createBufferSource();
    const lp = c.createBiquadFilter();
    const ng = c.createGain();
    src.buffer = noise;
    lp.type = 'lowpass';
    lp.frequency.value = 900;
    ng.gain.value = 0.022;
    src.connect(lp).connect(ng).connect(c.destination);
    src.start(t);
  };
}
