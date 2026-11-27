/* 立即模式内核（UiFrame）——帧、变换与裁剪栈、命中登记表、每控件种子、按 id 的状态表。
   不含任何控件与输入语义，只回答四件事：现在画在哪、这一帧谁可点、扰动种子是几、上次记住的状态。

   立即模式的分工：界面函数每帧照常调用（ui.button(id, rect, …)），框架在调用发生的
   那一刻登记命中区并画出来。没有控件树要维护——界面内容天然数据驱动，加一个条目
   就是多调一次函数。代价是状态要按 id 另存，所以这里有 remember 与 seedOf。

   命中规则：登记顺序＝绘制顺序，后登记者在上层，命中从后往前找第一个包住指针的。
   遮罩、抽屉、模态只要先登记一块整屏区域，下面的一切就自然点不到——层级不靠
   "页面路由"，只靠这一帧的登记顺序。 */

import { SHAPE, SKETCH } from "@/render/tokens";
import { Rect, contains, intersect, offsetRect } from "./types";
import type { ScrollState } from "./scroll";

export type PointerKind = "touch" | "mouse" | "pen";

/** 一根活动指针（触屏每根手指一个，鼠标恒为同一个 id） */
export interface PointerState {
  id: number;
  kind: PointerKind;
  /** 当前位置 */
  x: number;
  y: number;
  startX: number;
  startY: number;
  downTime: number;
  /** 按下时命中的登记项 */
  target: HitEntry | null;
  /** 被控件独占（摇杆）：移动不再参与拖动/滚动判定 */
  captured: boolean;
  /** 被滚动视图接管 */
  scrolling: boolean;
  /** 横向起手，纵向列表不再接管这次手势 */
  scrollRejected: boolean;
  /** 已交给拖动处理器（抽屉把手） */
  dragging: boolean;
  /** 累计位移超过阈值：点击作废 */
  moved: boolean;
  longFired: boolean;
  /** 最近 0.1 秒的轨迹 [t, x, y, …]，估松手速度用 */
  trail: number[];
}

export interface DragHandlers {
  /** 每移动一步；dx/dy＝自按下起的总位移 */
  move(p: PointerState, dx: number, dy: number): void;
  /** 松手；vy＝松手前的纵向速度（px/s，向下为正），用于甩动判定 */
  end(p: PointerState, vy: number): void;
}

export interface HitOptions {
  /** 长按到点弹出的说明——触屏没有悬停，说明一律长按或点「i」看 */
  hint?: string;
  /** 独占指针：按下后这根手指归该控件直到抬起 */
  capture?: boolean;
  /** 点按回调：给了就不走 id 点击队列（遮罩、禁用示因之类不走控件状态的场合） */
  onTap?: (p: PointerState) => void;
  /** 拖动处理 */
  drag?: DragHandlers;
  /** 只接长按，点击穿透给压在下面的控件（给别的控件挂说明时用） */
  pass?: boolean;
}

export interface HitEntry extends HitOptions {
  id: string;
  /** 屏幕坐标（已含各级偏移） */
  rect: Rect;
  /** 可见范围（屏幕坐标）；null＝不受裁剪 */
  clip: Rect | null;
  /** 所在最内层滚动视图 */
  scroll: ScrollState | null;
}

export interface SafeInsets {
  top?: number;
  right?: number;
  bottom?: number;
  left?: number;
}

export interface FrameOptions {
  ctx: CanvasRenderingContext2D;
  /** 画布逻辑尺寸 */
  w: number;
  h: number;
  dpr?: number;
  /** 安全区内缩（刘海、胶囊按钮、底部指示条），由平台层量好传进来 */
  safe?: SafeInsets;
  /** 离屏画布工厂（纸感噪点贴图用）；平台拿不到就不画噪点 */
  makeCanvas?: (w: number, h: number) => CanvasRenderingContext2D | null;
}

interface Frame {
  clip: Rect | null;
  ox: number;
  oy: number;
  scroll: ScrollState | null;
}

const EMPTY: Rect = { x: 0, y: 0, w: 0, h: 0 };

/** FNV-1a 32 位：把控件 id 揉成种子基底，同一 id 每帧同一基底 */
function fnv1a(s: string): number {
  let h = 0x811c9dc5;
  for (let i = 0; i < s.length; i++) {
    h ^= s.charCodeAt(i);
    h = Math.imul(h, 0x01000193);
  }
  return h >>> 0;
}

export class UiFrame {
  readonly ctx: CanvasRenderingContext2D;
  readonly dpr: number;
  readonly makeCanvas?: (w: number, h: number) => CanvasRenderingContext2D | null;
  /** 画布逻辑尺寸 */
  w: number;
  h: number;
  /** 根矩形＝整块画布 */
  root: Rect;
  /** 安全区内容矩形：根矩形去掉安全区与屏幕边距，常驻部件一律落在它里面 */
  safe: Rect;
  /** 帧时间（秒，绝对）与帧间隔（秒，封顶 0.1） */
  time = 0;
  dt = 0;
  /** 当前层原点相对屏幕的平移（逻辑像素） */
  ox = 0;
  oy = 0;
  /** 当前裁剪（屏幕坐标）；null＝整块画布 */
  clip: Rect | null = null;
  /** 当前所在的最内层滚动视图；null＝不在滚动视图里 */
  scroll: ScrollState | null = null;
  /** 本帧登记表（绘制中不断追加） */
  hits: HitEntry[] = [];
  /** 上一帧登记表：帧间到达的指针事件按它做命中 */
  prevHits: HitEntry[] = [];
  /** 为 false 时登记空转：正在关闭的层还画着，但不再可点 */
  hittable = true;
  /** 钉住沸腾：种子不再随时间重掷（自检冻结模式用——画面只随交互变，不随手绘扰动变） */
  boilPinned = false;
  /** 纸感噪点贴图（懒建；拿不到离屏画布则恒为 null） */
  grain: CanvasPattern | null = null;

  private insets: Required<SafeInsets>;
  private readonly stack: Frame[] = [];
  private readonly store = new Map<string, unknown>();
  private readonly seedCache = new Map<string, number>();

  constructor(o: FrameOptions) {
    this.ctx = o.ctx;
    this.dpr = o.dpr ?? 1;
    this.makeCanvas = o.makeCanvas;
    this.w = o.w;
    this.h = o.h;
    this.insets = { top: 0, right: 0, bottom: 0, left: 0, ...o.safe };
    this.root = { x: 0, y: 0, w: o.w, h: o.h };
    this.safe = this.calcSafe();
  }

  private calcSafe(): Rect {
    const m = SHAPE.screenMargin;
    const i = this.insets;
    return {
      x: i.left + m,
      y: i.top + m,
      w: Math.max(0, this.w - i.left - i.right - m * 2),
      h: Math.max(0, this.h - i.top - i.bottom - m * 2),
    };
  }

  /** 画布尺寸变了（转屏、分屏）：重算根矩形与安全区 */
  resize(w: number, h: number): void {
    this.w = w;
    this.h = h;
    this.root = { x: 0, y: 0, w, h };
    this.safe = this.calcSafe();
  }

  /** 安全区变了（小游戏切后台回来、网页端探针变化） */
  setSafeArea(s: SafeInsets): void {
    this.insets = { ...this.insets, ...s };
    this.safe = this.calcSafe();
  }

  /** 开帧：换登记表、复位画布状态。t＝绝对秒 */
  begin(t: number): void {
    this.dt = this.time > 0 ? Math.min(0.1, Math.max(0, t - this.time)) : 0;
    this.time = t;
    const prev = this.prevHits;
    this.prevHits = this.hits;
    this.hits = prev;
    this.hits.length = 0;
    this.stack.length = 0;
    this.ox = 0;
    this.oy = 0;
    this.clip = null;
    this.scroll = null;
    this.hittable = true;
    const c = this.ctx;
    c.setTransform(this.dpr, 0, 0, this.dpr, 0, 0);
    c.globalAlpha = 1;
    c.lineJoin = "round";
    c.lineCap = "round";
    c.textBaseline = "middle";
    c.textAlign = "left";
  }

  /** 收帧：配平没关的栈（漏写 endXxx 也不至于把画布状态带到下一帧） */
  end(): void {
    while (this.stack.length > 0) {
      this.ctx.restore();
      this.stack.pop();
    }
    this.ox = 0;
    this.oy = 0;
    this.clip = null;
    this.scroll = null;
  }

  // ───────────── 变换与裁剪 ─────────────

  /** 压一层：之后画的都再平移 (dx,dy)，并可选裁剪进 clipLocal（当前层坐标） */
  push(clipLocal?: Rect | null, dx = 0, dy = 0): void {
    const c = this.ctx;
    c.save();
    let clip: Rect | null = null;
    if (clipLocal) {
      // local 是"当前层坐标"（画布此刻的变换还不含这次的平移），裁剪直接用它；
      // 换算到屏幕坐标只加当前层的原点偏移——这次的 (dx,dy) 是给下一层坐标用的，不能再加一遍
      const local = this.clip ? (intersect(this.toLocal(this.clip), clipLocal) ?? EMPTY) : clipLocal;
      c.beginPath();
      c.rect(local.x, local.y, local.w, local.h);
      c.clip();
      clip = offsetRect(local, this.ox, this.oy);
    }
    c.translate(dx, dy);
    this.stack.push({ clip, ox: this.ox + dx, oy: this.oy + dy, scroll: this.scroll });
    this.clip = clip;
    this.ox += dx;
    this.oy += dy;
  }

  pop(): void {
    const top = this.stack.pop();
    if (!top) return;
    this.ctx.restore();
    const up = this.stack[this.stack.length - 1];
    this.clip = up ? up.clip : null;
    this.ox = up ? up.ox : 0;
    this.oy = up ? up.oy : 0;
    this.scroll = up ? up.scroll : null;
  }

  /** 屏幕坐标 → 当前层坐标 */
  toLocal(r: Rect): Rect {
    return offsetRect(r, -this.ox, -this.oy);
  }

  // ───────────── 命中登记 ─────────────

  /** 登记一块可命中区域（当前层坐标）。返回登记项，便于调用方附带状态 */
  hit(id: string, r: Rect, o: HitOptions = {}): HitEntry {
    const e: HitEntry = { id, rect: offsetRect(r, this.ox, this.oy), clip: this.clip, scroll: this.scroll, ...o };
    if (this.hittable) this.hits.push(e);
    return e;
  }

  /** 顶层向下找第一个包住点的登记项 */
  pick(x: number, y: number): HitEntry | null {
    const hits = this.prevHits;
    for (let i = hits.length - 1; i >= 0; i--) {
      const e = hits[i];
      if (contains(e.rect, x, y) && (!e.clip || contains(e.clip, x, y))) return e;
    }
    return null;
  }

  /** 在 skip 之下继续找下一个包住点的登记项（穿透层用） */
  pickUnder(x: number, y: number, skip: HitEntry): HitEntry | null {
    const hits = this.prevHits;
    let passed = false;
    for (let i = hits.length - 1; i >= 0; i--) {
      const e = hits[i];
      if (!passed) {
        if (e === skip) passed = true;
        continue;
      }
      if (contains(e.rect, x, y) && (!e.clip || contains(e.clip, x, y))) return e;
    }
    return null;
  }

  /** 某 id 上一帧的屏幕矩形（给测试定位、"直达问题处"用）；没画过返回 null */
  rectOf(id: string): Rect | null {
    const hits = this.prevHits;
    for (let i = hits.length - 1; i >= 0; i--) if (hits[i].id === id) return hits[i].rect;
    return null;
  }

  /** 上一帧全部登记项（调试与截图自检定位控件） */
  dumpHits(): Array<{ id: string; rect: Rect }> {
    return this.prevHits.map(e => ({ id: e.id, rect: e.rect }));
  }

  // ───────────── 状态与种子 ─────────────

  /** 按 id 取状态；第一次给 init() 的结果。立即模式的"控件成员变量"都存这里 */
  remember<T>(id: string, init: () => T): T {
    let v = this.store.get(id);
    if (v === undefined) {
      v = init();
      this.store.set(id, v);
    }
    return v as T;
  }

  /** 清掉一批 id 的状态（前缀匹配）：页面销毁时调用，防状态表无限长大 */
  forget(prefix: string): void {
    for (const k of this.store.keys()) if (k.startsWith(prefix)) this.store.delete(k);
  }

  /** 控件的扰动种子：id 的哈希与"沸腾相位"揉在一起。
      相位每 SKETCH.boil 秒进一格＝手绘边缘整体重画一次；各控件按 id 错开，
      全屏不在同一瞬间抽动。同一 id 同一时刻种子恒定；钉住沸腾后种子只取决于 id。 */
  seedOf(id: string): number {
    let base = this.seedCache.get(id);
    if (base === undefined) {
      base = fnv1a(id);
      this.seedCache.set(id, base);
    }
    const phase = this.boilPinned ? 0 : Math.floor(this.time / SKETCH.boil + (base % 97) / 97);
    return ((base ^ Math.imul(phase + 1, 0x9e3779b1)) >>> 0) & 0xffff;
  }
}
