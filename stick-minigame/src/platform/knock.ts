/* 木槌音的合成——浏览器与小游戏共用。不引音频文件：一声三角波闷响加一小撮低通噪声，
   听起来像槌头落在木头上；包体里一个字节也不占。平台只要给一个 WebAudio 上下文。 */

import type { SfxName } from './types';

/** 造一个播放入口。上下文在第一次真播时才建（浏览器要求手势里起）；建不出来就一直静默 */
export function makeKnock(getCtx: () => AudioContext | null): (name: SfxName) => void {
  let ctx: AudioContext | null = null;
  let tried = false;
  let noise: AudioBuffer | null = null;
  return (name: SfxName): void => {
    if (name !== 'knock') return;
    if (!tried) {
      tried = true;
      try {
        ctx = getCtx();
      } catch {
        ctx = null;
      }
    }
    if (!ctx) return;
    if (ctx.state === 'suspended') void ctx.resume();
    const c = ctx;
    const t = c.currentTime;
    // 一记闷响：三角波从 200Hz 掉到 90Hz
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
