/* 打包产物验收（?demo=wxbundle）：把 dist-wx/game.js 原样当脚本加载，配一个 wx 假体，
   验的是"打包之后"的那份代码，而不只是源码。先 npm run build:wx 再开这一页。
   钩子只做只读与点按；帧循环由包自己跑（和真机一样）。 */

import type { DemoModule } from './devApp';
import { fakeWx } from '@/wx/shim';
import type { GameHandle } from './boot';

const waitFor = async <T>(get: () => T | undefined, ms: number): Promise<T> => {
  const until = Date.now() + ms;
  for (;;) {
    const v = get();
    if (v !== undefined) return v;
    if (Date.now() > until) throw new Error('等不到打包产物的启动句柄 __stick');
    await new Promise(r => setTimeout(r, 50));
  }
};

const mod: DemoModule = {
  async mount(root, opts) {
    const wx = fakeWx({ w: opts.w, h: opts.h, dpr: Math.min(2, window.devicePixelRatio || 1), root });
    (globalThis as unknown as { wx: typeof wx.api }).wx = wx.api;
    await new Promise<void>((resolve, reject) => {
      const s = document.createElement('script');
      s.src = '/dist-wx/game.js';
      s.onload = () => resolve();
      s.onerror = () => reject(new Error('dist-wx/game.js 加载失败：先 npm run build:wx'));
      document.head.appendChild(s);
    });
    const handle = await waitFor<GameHandle>(() => (globalThis as unknown as { __stick?: GameHandle }).__stick, 20000);
    const hook = {
      snapshot: () => handle.snapshot(),
      model: () => handle.ui.model,
      rectOf: (id: string) => handle.ui.rectOf(id),
      hits: () => handle.ui.ids(),
      /** 走 wx 假体的触点；包自己的帧循环会把点击落地 */
      tap: (id: string) => {
        const r = handle.ui.rectOf(id);
        if (!r) return false;
        wx.tap(r.x + r.w / 2, r.y + r.h / 2);
        return true;
      },
      tapAt: (x: number, y: number) => wx.tap(x, y),
      advance: (sec: number) => {
        // 包自己在跑；这里只等真实时间，让它的循环推进
        return new Promise<void>(r => setTimeout(r, sec * 1000));
      },
    };
    (globalThis as unknown as { __game: typeof hook }).__game = hook;
  },
};

export default mod;
