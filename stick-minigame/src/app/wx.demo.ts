/* 小游戏装配的浏览器验收页（?demo=wx）：画布、触摸、字体、图标全走 wx 假体，
   与真机同一条装配路径（src/wx/start.ts）。__game.tap 发的是触点，顺带验外壳的界面/场景分家。
   node scripts/probe.mjs --demo wx --script "return __game.snapshot()" */

import { drivable, autoTo as drive } from './autoplay';
import { startWxGame } from '@/wx/start';
import { fakeWx } from '@/wx/shim';
import type { DemoModule } from './devApp';
import type { GameHandle } from './boot';

const mod: DemoModule = {
  async mount(root, opts) {
    const wx = fakeWx({ w: opts.w, h: opts.h, dpr: Math.min(2, window.devicePixelRatio || 1), root });
    const handle: GameHandle = await startWxGame(wx.api, { start: false });
    const hook = {
      snapshot: () => handle.snapshot(),
      model: () => handle.ui.model,
      rectOf: (id: string) => handle.ui.rectOf(id),
      hits: () => handle.ui.ids(),
      hitsAt: (x: number, y: number) => handle.ui.hitsAt(x, y),
      /** 按控件 id 点一下：坐标走 wx 触点，和手指一样经外壳分家 */
      tap: (id: string) => {
        const r = handle.ui.rectOf(id);
        if (!r) return false;
        wx.tap(r.x + r.w / 2, r.y + r.h / 2);
        handle.frame(1 / 30);
        return true;
      },
      tapAt: (x: number, y: number) => {
        wx.tap(x, y);
        handle.frame(1 / 30);
      },
      drag: (x0: number, y0: number, x1: number, y1: number) => {
        wx.drag(x0, y0, x1, y1);
        handle.frame(1 / 30);
      },
      autoTo: (hours: number) => {
        drive(drivable(handle.shell, dt => handle.frame(dt)), handle.ui, hours);
        return handle.snapshot();
      },
      advance: (sec: number) => {
        for (let i = 0, n = Math.round(sec * 30); i < n; i++) handle.frame(1 / 30);
      },
      wx,
    };
    (globalThis as unknown as { __game: typeof hook }).__game = hook;
    (globalThis as unknown as { __stick: GameHandle }).__stick = handle;

    opts.onFrame(dt => handle.frame(dt));
  },
};

export default mod;
