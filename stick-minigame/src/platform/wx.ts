/* 微信小游戏平台实现——只认平台给的 wx 对象，不碰 DOM。
   存档走 wx storage（字符串），时钟走 Date.now，震动走 vibrateShort；
   音效用 wx.createWebAudioContext 现合成（没有这个能力就静默）；激励视频等配了广告位才生效。
   画布、字体、图标这些"装配材料"归入口（src/wx/start.ts），这里只管游戏外壳要的平台能力。 */

import { makeKnock } from './knock';
import type { Platform } from './types';

/** 微信小游戏里用得着的 API（只写到本工程用到的几样，别把整份 wx 类型抄进来） */
export interface WxTouch {
  identifier: number;
  clientX?: number;
  clientY?: number;
  pageX?: number;
  pageY?: number;
}

export interface WxTouchEvent {
  touches: WxTouch[];
  changedTouches: WxTouch[];
}

export interface WxCanvas {
  width: number;
  height: number;
  getContext(type: '2d'): CanvasRenderingContext2D | null;
}

export interface WxImage {
  src: string;
  width: number;
  height: number;
  onload: (() => void) | null;
  onerror: (() => void) | null;
}

export interface WxSafeArea {
  top: number;
  left: number;
  right: number;
  bottom: number;
  width: number;
  height: number;
}

export interface WxSystemInfo {
  windowWidth: number;
  windowHeight: number;
  screenWidth: number;
  screenHeight: number;
  pixelRatio: number;
  safeArea?: WxSafeArea;
}

export interface WxMenuRect {
  top: number;
  bottom: number;
  left: number;
  right: number;
  width: number;
  height: number;
}

export interface WxRewardedVideoAd {
  load(): Promise<void>;
  show(): Promise<void>;
  onClose(cb: (res: { isEnded?: boolean }) => void): void;
  onError(cb: (err: unknown) => void): void;
}

export interface WxApi {
  getStorageSync(key: string): unknown;
  setStorageSync(key: string, value: string): void;
  removeStorageSync(key: string): void;
  vibrateShort?(o?: { type?: 'light' | 'medium' | 'heavy' }): void;
  createCanvas(): WxCanvas;
  createImage(): WxImage;
  createWebAudioContext?(): unknown;
  getSystemInfoSync(): WxSystemInfo;
  getMenuButtonBoundingClientRect?(): WxMenuRect;
  onHide(cb: () => void): void;
  offHide?(cb: () => void): void;
  onShow(cb: () => void): void;
  offShow?(cb: () => void): void;
  onTouchStart(cb: (e: WxTouchEvent) => void): void;
  onTouchMove(cb: (e: WxTouchEvent) => void): void;
  onTouchEnd(cb: (e: WxTouchEvent) => void): void;
  onTouchCancel?(cb: (e: WxTouchEvent) => void): void;
  loadFont?(path: string): string | undefined;
  createRewardedVideoAd?(o: { adUnitId: string }): WxRewardedVideoAd;
}

export interface WxPlatformOpts {
  /** 激励视频广告位；没配就当作看不了广告 */
  adUnitId?: string;
}

/** 微信音频上下文第一次真播时才建；平台不支持就静默 */
function knockCtx(wx: WxApi): AudioContext | null {
  try {
    return (wx.createWebAudioContext?.() as AudioContext | undefined) ?? null;
  } catch {
    return null;
  }
}

/** 把 wx 的 on/off 全局回调包成 Platform 的退订函数 */
function subscription(wx: WxApi, on: (cb: () => void) => void, off?: (cb: () => void) => void): (cb: () => void) => () => void {
  return cb => {
    const once = (): void => cb();
    on(once);
    return () => off?.(once);
  };
}

export function wxPlatform(wx: WxApi, opts: WxPlatformOpts = {}): Platform {
  /** 广告只建一次；onClose/onError 是常驻监听，靠 pending 找当前这一次 */
  let ad: WxRewardedVideoAd | null = null;
  let pending: ((ok: boolean) => void) | null = null;
  const settle = (ok: boolean): void => {
    const p = pending;
    pending = null;
    p?.(ok);
  };
  const adOf = (id: string): WxRewardedVideoAd | null => {
    if (ad) return ad;
    if (!wx.createRewardedVideoAd) return null;
    try {
      ad = wx.createRewardedVideoAd({ adUnitId: id });
      ad.onClose(res => settle(res?.isEnded !== false));
      ad.onError(() => settle(false));
    } catch {
      ad = null;
    }
    return ad;
  };
  return {
    storage: {
      get: key => {
        try {
          const v = wx.getStorageSync(key);
          return typeof v === 'string' && v ? v : null;
        } catch {
          return null;
        }
      },
      set: (key, value) => {
        try {
          wx.setStorageSync(key, value);
        } catch {
          // 存不下（满了、被禁）：这次不存，游戏照跑
        }
      },
      remove: key => {
        try {
          wx.removeStorageSync(key);
        } catch {
          /* 清不掉也当清掉了 */
        }
      },
    },
    now: () => Date.now(),
    vibrate: ms => {
      try {
        wx.vibrateShort?.({ type: ms >= 30 ? 'medium' : 'light' });
      } catch {
        /* 旧基础库只认无参调用 */
      }
    },
    sfx: makeKnock(() => knockCtx(wx)),
    showAd: () => {
      if (!opts.adUnitId) return Promise.resolve(false);
      const a = adOf(opts.adUnitId);
      if (!a) return Promise.resolve(false);
      return new Promise<boolean>(resolve => {
        pending = resolve;
        a.show().catch(() => a.load().then(() => a.show()).catch(() => settle(false)));
      });
    },
    onHide: subscription(wx, cb => wx.onHide(cb), wx.offHide),
    onShow: subscription(wx, cb => wx.onShow(cb), wx.offShow),
  };
}
