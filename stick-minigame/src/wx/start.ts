/* 微信小游戏的装配——把 wx 给的画布、字体、图片、存储接到游戏上：
   · 画布：第一块 createCanvas 是上屏画布；场景与界面共用这一块（单画布，省一次全屏合成），
     后续 createCanvas 是离屏画布（图标垫边、缓存）；
   · 字体：wx.loadFont 回来的家族名写回 FONT_FAMILY（平台常自己起名）；
   · 图标：wx.createImage；
   · 触点：wx.onTouchStart/Move/End/Cancel → 外壳的 touch()，界面与场景按命中表分家；
   · 安全区：刘海/底部指示条之外，把顶栏再压到右上角胶囊下面，齿轮不被盖住。 */

import { bootGame, type GameHandle } from '@/app/boot';
import type { Frames } from '@/app/ports';
import type { Shell } from '@/app/shell';
import { MINIGAME_MAX_DPR, setCanvasFactory, setDeviceDpr } from '@/render/canvas';
import { loadFonts, setAssetBase, setFontLoader } from '@/render/fonts';
import { wxPlatform, type WxApi, type WxTouchEvent } from '@/platform/wx';
import type { SafeInsets } from '@/ui/core/frame';
import { setAsciiIconNames, type IconCanvasFactory, type IconLoader } from '@/ui/draw/icons';

/** 帧循环：小游戏基础库提供全局 requestAnimationFrame；没有就退回 60Hz 定时器 */
function framesOf(): Frames {
  const raf = (globalThis as { requestAnimationFrame?: (cb: (t: number) => void) => number }).requestAnimationFrame;
  if (raf) {
    return {
      request: cb => raf(cb),
      cancel: id => (globalThis as { cancelAnimationFrame?: (id: number) => void }).cancelAnimationFrame?.(id),
    };
  }
  return {
    request: cb => setTimeout(() => cb(Date.now()), 16) as unknown as number,
    cancel: id => clearTimeout(id as unknown as ReturnType<typeof setTimeout>),
  };
}

/** 安全区：四边留出刘海与指示条；顶边另压到右上角胶囊下面 */
function safeOf(wx: WxApi): SafeInsets {
  const info = wx.getSystemInfoSync();
  const sa = info.safeArea;
  let top = Math.max(0, sa?.top ?? 0);
  try {
    const m = wx.getMenuButtonBoundingClientRect?.();
    if (m) top = Math.max(top, m.bottom + 4);
  } catch {
    // 拿不到胶囊就按状态栏算
  }
  return {
    top,
    left: Math.max(0, sa?.left ?? 0),
    right: Math.max(0, info.windowWidth - (sa?.right ?? info.windowWidth)),
    bottom: Math.max(0, info.windowHeight - (sa?.bottom ?? info.windowHeight)),
  };
}

/** 一根touch的坐标：clientX/Y 优先，老基础库退回 pageX/Y */
const at = (t: { clientX?: number; clientY?: number; pageX?: number; pageY?: number }): { x: number; y: number } => ({
  x: t.clientX ?? t.pageX ?? 0,
  y: t.clientY ?? t.pageY ?? 0,
});

function wireTouch(wx: WxApi, shell: Shell): void {
  const now = (): number => (typeof performance !== 'undefined' ? performance.now() : Date.now());
  const each = (e: WxTouchEvent, fn: (id: number, x: number, y: number) => void): void => {
    for (const t of e.changedTouches ?? []) {
      const p = at(t);
      fn(t.identifier, p.x, p.y);
    }
  };
  wx.onTouchStart(e => each(e, (id, x, y) => shell.touch('down', id, x, y, now())));
  wx.onTouchMove(e => each(e, (id, x, y) => shell.touch('move', id, x, y, now())));
  wx.onTouchEnd(e => each(e, (id, x, y) => shell.touch('up', id, x, y, now())));
  wx.onTouchCancel?.(e => each(e, id => shell.touch('cancel', id, 0, 0, now())));
}

export interface StartWxOpts {
  /** 激励视频广告位；没配就当作看不了广告 */
  adUnitId?: string;
  /** 自己驱动帧循环（验收演示页用）；缺省 true＝启动 rAF 循环 */
  start?: boolean;
  /** 包内图标用 ASCII 哈希文件名（真机包用；浏览器假体仍用中文名） */
  asciiIcons?: boolean;
}

/** 启动微信小游戏。返回句柄（真机调试时挂到全局，方便在控制台看状态） */
export async function startWxGame(wx: WxApi, o: StartWxOpts = {}): Promise<GameHandle> {
  const info = wx.getSystemInfoSync();
  const w = Math.max(1, Math.round(info.windowWidth));
  const h = Math.max(1, Math.round(info.windowHeight));
  const dpr = Math.min(MINIGAME_MAX_DPR, info.pixelRatio || 1);
  setDeviceDpr(dpr);

  const main = wx.createCanvas();
  main.width = Math.round(w * dpr);
  main.height = Math.round(h * dpr);
  setCanvasFactory({
    main: () => main as unknown as HTMLCanvasElement,
    offscreen: (cw, ch) => {
      const c = wx.createCanvas();
      c.width = Math.max(1, Math.ceil(cw));
      c.height = Math.max(1, Math.ceil(ch));
      return c as unknown as HTMLCanvasElement;
    },
  });

  // 包内相对路径：wx.createImage 的 src 直接写 assets/...
  setAssetBase('');
  setAsciiIconNames(!!o.asciiIcons);
  setFontLoader(async (_role, url) => {
    try {
      return wx.loadFont?.(url) || null;
    } catch {
      return null;
    }
  });

  const makeCanvas: IconCanvasFactory = (cw, ch) => {
    const c = wx.createCanvas();
    c.width = Math.max(1, Math.ceil(cw));
    c.height = Math.max(1, Math.ceil(ch));
    const ctx = c.getContext('2d');
    return ctx ? { canvas: c as unknown as CanvasImageSource, ctx } : null;
  };
  const loadImage: IconLoader = (src, done) => {
    const im = wx.createImage();
    im.onload = () => done(true);
    im.onerror = () => done(false);
    im.src = src;
    return im as unknown as CanvasImageSource;
  };

  // 字体先到位再装配：控件测宽有缓存，字体没到就量，排版会一直偏
  await loadFonts(2500);

  const handle = bootGame(null, {
    w,
    h,
    safe: safeOf(wx),
    dpr,
    canvas: main as unknown as HTMLCanvasElement,
    makeCanvas,
    loadImage,
    platform: wxPlatform(wx, o),
    frames: framesOf(),
  });
  wireTouch(wx, handle.shell);
  if (o.start !== false) handle.start();
  return handle;
}
