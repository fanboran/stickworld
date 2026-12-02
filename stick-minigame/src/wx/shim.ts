/* 浏览器里的 wx 假体——让同一条小游戏装配路径（src/wx/start.ts）在网页里跑，供验收截图与自动化。
   只为验收：第一块画布上屏并挂到舞台，其余画布与图片走 DOM；触点可以手动模拟，也可以直接用鼠标拖点。
   右上角画一颗假胶囊，验证顶栏真的让开了它（真机由微信自己画）。 */

import type { WxApi, WxCanvas, WxImage, WxTouch, WxTouchEvent } from '@/platform/wx';

export interface FakeWxOpts {
  w: number;
  h: number;
  dpr: number;
  root: HTMLElement;
}

export interface FakeWx {
  api: WxApi;
  /** 一按一抬（走 wx 的触点回调，和真机同一条路） */
  tap(x: number, y: number): void;
  /** 拖一段（场景手势用） */
  drag(x0: number, y0: number, x1: number, y1: number, steps?: number): void;
  /** 上屏画布（截图与定位用） */
  canvas(): HTMLCanvasElement;
}

export function fakeWx(o: FakeWxOpts): FakeWx {
  const storage = new Map<string, string>();
  const handlers: { start: ((e: WxTouchEvent) => void)[]; move: ((e: WxTouchEvent) => void)[]; end: ((e: WxTouchEvent) => void)[]; cancel: ((e: WxTouchEvent) => void)[] } = {
    start: [], move: [], end: [], cancel: [],
  };
  const active = new Map<number, { x: number; y: number }>();
  const pt = (id: number, p: { x: number; y: number }): WxTouch => ({ identifier: id, clientX: p.x, clientY: p.y });
  let seq = 1;
  let main: HTMLCanvasElement | null = null;

  const fire = (kind: keyof typeof handlers, changed: WxTouch[], remaining?: Map<number, { x: number; y: number }>): void => {
    const all = [...(remaining ?? active)].map(([id, p]) => pt(id, p));
    for (const fn of handlers[kind]) fn({ touches: all, changedTouches: changed });
  };

  const api: WxApi = {
    getStorageSync: key => storage.get(key) ?? '',
    setStorageSync: (key, value) => void storage.set(key, value),
    removeStorageSync: key => void storage.delete(key),
    vibrateShort: () => {},
    createCanvas: () => {
      if (!main) {
        const c = document.createElement('canvas');
        c.style.cssText = `position:absolute;left:0;top:0;width:${o.w}px;height:${o.h}px;touch-action:none;display:block`;
        o.root.appendChild(c);
        main = c;
        mouse(c);
        return c as unknown as WxCanvas;
      }
      // 后续都是离屏画布：绝不能把上屏那块再交出去，否则尺寸会被离屏用途改掉
      return document.createElement('canvas') as unknown as WxCanvas;
    },
    createImage: () => new Image() as unknown as WxImage,
    createWebAudioContext: () => new (globalThis.AudioContext ?? (globalThis as unknown as { webkitAudioContext: typeof AudioContext }).webkitAudioContext)(),
    getSystemInfoSync: () => ({
      windowWidth: o.w,
      windowHeight: o.h,
      screenWidth: o.w,
      screenHeight: o.h,
      pixelRatio: o.dpr,
      safeArea: { top: 20, left: 0, right: o.w, bottom: o.h - 20, width: o.w, height: o.h - 40 },
    }),
    // 真机上胶囊在右上角：顶栏要让开它
    getMenuButtonBoundingClientRect: () => ({ top: 24, bottom: 56, left: o.w - 104, right: o.w - 8, width: 96, height: 32 }),
    onHide: () => {},
    onShow: () => {},
    onTouchStart: fn => void handlers.start.push(fn),
    onTouchMove: fn => void handlers.move.push(fn),
    onTouchEnd: fn => void handlers.end.push(fn),
    onTouchCancel: fn => void handlers.cancel.push(fn),
    loadFont: path => (path.includes('StickHand') ? 'StickHand' : path.includes('ZCOOL') ? 'ZCOOLKuaiLe' : undefined),
  };

  // 假胶囊：真机上由微信盖在画布上方，这里画一颗同尺寸的，方便看让位
  const capsule = document.createElement('div');
  capsule.style.cssText = `position:absolute;top:24px;right:8px;width:96px;height:32px;border-radius:16px;background:rgba(0,0,0,0.55);border:1px solid rgba(255,255,255,0.25);z-index:3;display:flex;align-items:center;justify-content:center;color:#fff;font:14px sans-serif;letter-spacing:3px`;
  capsule.textContent = '···';
  o.root.appendChild(capsule);

  const down = (x: number, y: number): number => {
    const id = seq++;
    active.set(id, { x, y });
    fire('start', [pt(id, { x, y })]);
    return id;
  };
  const up = (id: number): void => {
    const p = active.get(id);
    if (!p) return;
    active.delete(id);
    fire('end', [pt(id, p)], active);
  };

  /** 鼠标拖点也走同一条路（浏览器里手玩） */
  function mouse(c: HTMLCanvasElement): void {
    const local = (e: PointerEvent): { x: number; y: number } => {
      const b = c.getBoundingClientRect();
      return { x: ((e.clientX - b.left) * o.w) / (b.width || o.w), y: ((e.clientY - b.top) * o.h) / (b.height || o.h) };
    };
    let held: number | null = null;
    c.addEventListener('pointerdown', e => {
      e.preventDefault();
      const p = local(e);
      held = down(p.x, p.y);
      c.setPointerCapture(e.pointerId);
    });
    c.addEventListener('pointermove', e => {
      if (held === null) return;
      const p = local(e);
      active.set(held, p);
      fire('move', [pt(held, p)]);
    });
    const end = (): void => {
      if (held !== null) up(held);
      held = null;
    };
    c.addEventListener('pointerup', end);
    c.addEventListener('pointercancel', end);
  }

  return {
    api,
    canvas: () => main as HTMLCanvasElement,
    tap: (x, y) => {
      const id = down(x, y);
      up(id);
    },
    drag: (x0, y0, x1, y1, steps = 6) => {
      const id = down(x0, y0);
      for (let i = 1; i <= steps; i++) {
        const p = { x: x0 + ((x1 - x0) * i) / steps, y: y0 + ((y1 - y0) * i) / steps };
        active.set(id, p);
        fire('move', [pt(id, p)]);
      }
      up(id);
    },
  } as FakeWx;
}
