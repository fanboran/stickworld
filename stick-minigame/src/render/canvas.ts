/* 画布底座——渲染层唯一认识 DOM 的地方。
   小游戏平台（微信/抖音）没有 document：主画布由 wx.createCanvas() 给、离屏画布也由它给。所以这里把"造画布"
   抽成一个可注入的工厂：Web 端默认用 <canvas>，平台适配层用 setCanvasFactory() 换掉，上层只拿 Surface 用。
   设备像素比（DPR）在这里一次处理完：后备缓冲按 dpr 放大，上下文的基础变换设为 dpr，
   之后所有绘制都用逻辑像素，上层代码里不出现 dpr。 */

export const MINIGAME_MAX_DPR = 2;

/** 平台注入的屏幕像素比：小游戏端没有 window，在启动前由平台层给 */
let deviceDpr = 0;
export function setDeviceDpr(d: number): void {
  deviceDpr = Number.isFinite(d) && d > 0 ? d : 0;
}
/** 实际用的像素比：平台给的优先，否则读浏览器的；封顶 2（低端机与内存） */
const dprOf = (): number => Math.min(MINIGAME_MAX_DPR, deviceDpr || (typeof window === "undefined" ? 1 : window.devicePixelRatio || 1));

/** 上层看到的一块画布：尺寸恒为逻辑像素 */
export interface Surface {
  canvas: HTMLCanvasElement;
  ctx: CanvasRenderingContext2D;
  w: number;
  h: number;
  dpr: number;
}

export interface CanvasFactory {
  /** 主画布（上屏那块）。Web 端会把它挂到 container 上；小游戏端返回平台给的第一块画布即可 */
  main(container: HTMLElement, w: number, h: number, dpr: number): HTMLCanvasElement;
  /** 离屏画布（缓存静态背景用） */
  offscreen(w: number, h: number): HTMLCanvasElement;
}

const webFactory: CanvasFactory = {
  main(container, w, h): HTMLCanvasElement {
    const c = document.createElement("canvas");
    c.style.position = "absolute";
    c.style.left = "0";
    c.style.top = "0";
    c.style.width = `${w}px`;
    c.style.height = `${h}px`;
    container.appendChild(c);
    return c;
  },
  offscreen(w, h): HTMLCanvasElement {
    const c = document.createElement("canvas");
    c.width = Math.max(1, Math.ceil(w));
    c.height = Math.max(1, Math.ceil(h));
    return c;
  },
};

let factory: CanvasFactory = webFactory;

/** 平台适配层注入画布工厂（须在创建任何场景前调用） */
export function setCanvasFactory(f: CanvasFactory | null): void {
  factory = f ?? webFactory;
}

/** 离屏画布的像素比：缓存图不必追到 3 倍，封顶 2——内存与重绘成本都省一半 */
export const offscreenDpr = (): number => dprOf();

export interface Offscreen {
  canvas: HTMLCanvasElement;
  ctx: CanvasRenderingContext2D;
  w: number;
  h: number;
}

/** 造（或改尺寸复用）一块离屏画布：尺寸以设备像素计，返回的上下文已设好缩放，之后按逻辑像素画 */
export function offscreen(w: number, h: number, dpr: number, reuse?: Offscreen): Offscreen {
  const pw = Math.max(1, Math.ceil(w * dpr));
  const ph = Math.max(1, Math.ceil(h * dpr));
  let canvas: HTMLCanvasElement;
  if (reuse && reuse.canvas.width === pw && reuse.canvas.height === ph) {
    canvas = reuse.canvas;
  } else {
    canvas = factory.offscreen(pw, ph);
    canvas.width = pw;
    canvas.height = ph;
  }
  const ctx = canvas.getContext("2d")!;
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  return { canvas, ctx, w, h };
}

/** 清空一块可复用的离屏画布（尺寸不变时重画前调用） */
export function clearOffscreen(o: Offscreen): void {
  o.ctx.setTransform(1, 0, 0, 1, 0, 0);
  o.ctx.clearRect(0, 0, o.canvas.width, o.canvas.height);
  o.ctx.setTransform(o.canvas.width / o.w, 0, 0, o.canvas.height / o.h, 0, 0);
}

/** 在 container 里建主画布并返回 Surface。resize 时改后备缓冲尺寸，上层只管逻辑尺寸。
    小游戏端的主画布由平台给，container 传 null 即可（工厂不看它） */
export function createSurface(container: HTMLElement | null, w: number, h: number): Surface {
  const dpr = dprOf();
  const canvas = factory.main(container as HTMLElement, w, h, dpr);
  const s: Surface = { canvas, ctx: canvas.getContext("2d")!, w, h, dpr };
  applySize(s, w, h);
  return s;
}

function applySize(s: Surface, w: number, h: number): void {
  s.w = w;
  s.h = h;
  s.canvas.width = Math.max(1, Math.round(w * s.dpr));
  s.canvas.height = Math.max(1, Math.round(h * s.dpr));
  s.ctx.setTransform(s.dpr, 0, 0, s.dpr, 0, 0);
}

/** 改逻辑尺寸。返回是否真的变了（没变就别去重建缓存） */
export function resizeSurface(s: Surface, w: number, h: number): boolean {
  if (s.w === w && s.h === h) return false;
  applySize(s, w, h);
  if (s.canvas.style) {
    s.canvas.style.width = `${w}px`;
    s.canvas.style.height = `${h}px`;
  }
  return true;
}

/** 把离屏画布销掉（小游戏平台上显式释放更稳妥） */
export function destroySurface(s: Surface): void {
  // 缩到 1x1：立刻回收后备缓冲的内存，不依赖 GC 时机
  s.canvas.width = 1;
  s.canvas.height = 1;
  if (s.canvas.parentNode) s.canvas.parentNode.removeChild(s.canvas);
}
