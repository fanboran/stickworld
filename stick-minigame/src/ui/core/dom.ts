/* Web 端适配——在浏览器里给 Ui 接上画布、设备像素比、Pointer Events 与安全区探针。
   只在 Web 调试页与 H5 发布用。小游戏平台另写适配器，对接点一模一样：
     wx.onTouchStart(e => e.touches.forEach(t => ui.pointerDown(t.identifier, t.clientX, t.clientY)))
     wx.onTouchMove  (… ui.pointerMove …)      wx.onTouchEnd (… ui.pointerUp …)
   框架内核不认识这里的任何东西。 */

import { type FrameOptions, type PointerKind, type SafeInsets } from "./frame";
import { Ui } from "./ui";
import { setIconCanvasFactory, setIconLoader, type IconCanvasFactory } from "../draw/icons";

export interface DomView {
  canvas: HTMLCanvasElement;
  ui: Ui;
  dispose(): void;
}

export interface DomMountOpts {
  /** 画布逻辑尺寸 */
  w: number;
  h: number;
  /** 设备像素比；缺省取屏幕的 */
  dpr?: number;
  /** 安全区覆盖（调试时模拟刘海与底部指示条）；缺省读 CSS env() */
  safe?: SafeInsets;
}

/** 读 CSS env(safe-area-inset-*)：没有探针元素拿不到——JS 没有直接读 env 的口子 */
function readSafeArea(): SafeInsets {
  const probe = document.createElement("div");
  probe.style.cssText =
    "position:fixed;top:0;left:0;visibility:hidden;pointer-events:none;" +
    "padding-top:env(safe-area-inset-top);padding-right:env(safe-area-inset-right);" +
    "padding-bottom:env(safe-area-inset-bottom);padding-left:env(safe-area-inset-left)";
  document.body.appendChild(probe);
  const cs = getComputedStyle(probe);
  const n = (v: string): number => parseFloat(v) || 0;
  const out = { top: n(cs.paddingTop), right: n(cs.paddingRight), bottom: n(cs.paddingBottom), left: n(cs.paddingLeft) };
  probe.remove();
  return out;
}

/** 在 root 里建画布并接好输入。返回画布与 Ui；页面卸载时调 dispose */
export function mountUi(root: HTMLElement, o: DomMountOpts): DomView {
  const dpr = o.dpr ?? (typeof window === "undefined" ? 1 : window.devicePixelRatio || 1);
  const canvas = document.createElement("canvas");
  canvas.width = Math.round(o.w * dpr);
  canvas.height = Math.round(o.h * dpr);
  canvas.style.cssText = `width:${o.w}px;height:${o.h}px;display:block;touch-action:none;user-select:none;-webkit-user-select:none;-webkit-tap-highlight-color:transparent`;
  root.appendChild(canvas);
  const ctx = canvas.getContext("2d");
  if (!ctx) throw new Error("拿不到 2D 画布上下文");
  // 图标成品 64 像素，画到屏幕上多半要缩：缩图走高质量一档
  ctx.imageSmoothingQuality = "high";

  // 离屏画布：纸感噪点贴图与图标的浅色边都用它
  const makeCanvas: IconCanvasFactory = (w, h) => {
    const c = document.createElement("canvas");
    c.width = w;
    c.height = h;
    const cx = c.getContext("2d");
    return cx ? { canvas: c, ctx: cx } : null;
  };

  const frame: FrameOptions = {
    ctx,
    w: o.w,
    h: o.h,
    dpr,
    safe: o.safe ?? readSafeArea(),
    makeCanvas: (w, h) => makeCanvas(w, h)?.ctx ?? null,
  };
  const ui = new Ui(frame);
  setIconCanvasFactory(makeCanvas);
  setIconLoader((src, done) => {
    const im = new Image();
    im.onload = () => done(true);
    im.onerror = () => done(false);
    im.src = src;
    return im;
  });

  // 画布可能被 CSS 缩放：按实际显示尺寸换算回逻辑坐标
  const pos = (e: PointerEvent): { x: number; y: number } => {
    const b = canvas.getBoundingClientRect();
    return { x: ((e.clientX - b.left) * o.w) / (b.width || o.w), y: ((e.clientY - b.top) * o.h) / (b.height || o.h) };
  };
  const kind = (e: PointerEvent): PointerKind => (e.pointerType === "mouse" ? "mouse" : e.pointerType === "pen" ? "pen" : "touch");
  const onDown = (e: PointerEvent): void => {
    e.preventDefault();
    const p = pos(e);
    try {
      canvas.setPointerCapture(e.pointerId);
    } catch {
      /* 某些合成事件没有可捕获的指针 */
    }
    ui.pointerDown(e.pointerId, p.x, p.y, kind(e));
  };
  const onMove = (e: PointerEvent): void => {
    const p = pos(e);
    ui.pointerMove(e.pointerId, p.x, p.y, kind(e));
  };
  const onUp = (e: PointerEvent): void => {
    const p = pos(e);
    ui.pointerUp(e.pointerId, p.x, p.y);
  };
  const onCancel = (e: PointerEvent): void => ui.pointerCancel(e.pointerId);
  const onEnter = (): void => {
    ui.mouseInside = true;
  };
  const onLeave = (): void => ui.pointerLeave();
  const noMenu = (e: Event): void => e.preventDefault();

  const on = canvas.addEventListener.bind(canvas);
  on("pointerdown", onDown);
  on("pointermove", onMove);
  on("pointerup", onUp);
  on("pointercancel", onCancel);
  on("pointerenter", onEnter);
  on("pointerleave", onLeave);
  on("contextmenu", noMenu);

  return {
    canvas,
    ui,
    dispose(): void {
      canvas.remove();
    },
  };
}
