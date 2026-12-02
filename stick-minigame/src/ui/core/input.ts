/* 指针输入——把平台层送来的 down/move/up/cancel 翻译成界面语义：命中、按下态、点击、
   长按、拖动、滚动接管。平台无关：Web 端由 Pointer Events 适配（dom.ts），小游戏端由
   wx.onTouchStart 一类适配，都只调这里的函数。

   判定口径：
   - 命中按"上一帧的登记表"算（用户看到的就是上一帧画出来的东西），后登记者在上层。
   - 按下后累计位移超过 SLOP 像素即算拖动，点击作废；手指落在滚动视图里则滚动接管
     这次手势（纵向列表只认纵向起手，横向滑留给别的）。
   - 松手时指针仍在原控件上、没拖动过、没触发过长按，才算点击。点击入列，下一帧
     控件调用时领走——所有输入效果都在帧粒度上可见，画面与状态不会错半拍。
   - 带 hint 的登记项按住满 longPressTime 触发长按，由 Ui 开帧时转给说明气泡。
   - 没有任何界面接住的指针，down 返回 false，交给游戏世界（拖动城镇、双指缩放）。 */

import { contains, Rect } from "./types";
import { PointerState, type PointerKind } from "./frame";
import type { Ui } from "./ui";

/** 拖动阈值（逻辑像素）：手指按下难免抖两下，超过才算拖动 */
export const SLOP = 8;

/** 一次成立的长按 */
export interface LongPress {
  id: string;
  text: string;
  anchor: Rect;
}

function pushTrail(p: PointerState, time: number, x: number, y: number): void {
  const t = p.trail;
  t.push(time, x, y);
  while (t.length > 3 && time - t[0] > 0.1) t.splice(0, 3);
}

function velocityY(p: PointerState, time: number): number {
  const t = p.trail;
  if (t.length < 6) return 0;
  const dt = time - t[t.length - 3];
  if (dt < 0.012) return 0;
  return (p.y - t[2]) / dt;
}

/** 指针按下。返回 true＝被界面接住，平台层不要再把这次触摸交给游戏世界 */
export function pointerDown(ui: Ui, id: number, x: number, y: number, kind: PointerKind = "touch"): boolean {
  const p: PointerState = {
    id, kind, x, y, startX: x, startY: y, downTime: ui.time, target: null,
    captured: false, scrolling: false, scrollRejected: false, dragging: false, moved: false, longFired: false,
    trail: [ui.time, x, y],
  };
  ui.pointers.set(id, p);
  if (kind === "mouse") ui.mouse = { x, y };
  let e = ui.pick(x, y);
  if (!e) return false;
  // 穿透层只管长按：点击交给压在它下面的那个控件
  if (e.pass) {
    const under = ui.pickUnder(x, y, e);
    if (under) e = { ...under, hint: e.hint };
  }
  p.target = e;
  p.captured = !!e.capture;
  return true;
}

/** 指针移动。返回 true＝这根指针正被界面占用 */
export function pointerMove(ui: Ui, id: number, x: number, y: number, kind?: PointerKind): boolean {
  if (kind === "mouse") ui.mouse = { x, y };
  const p = ui.pointers.get(id);
  if (!p) return false;
  pushTrail(p, ui.time, x, y);
  const dy = y - p.y;
  p.x = x;
  p.y = y;
  if (p.captured) return true;
  const e = p.target;
  if (!e) return false;
  if (p.scrolling) {
    e.scroll?.drag(dy);
    e.scroll?.sample(ui.time);
    return true;
  }
  const tx = x - p.startX;
  const ty = y - p.startY;
  if (!p.moved) {
    if (tx * tx + ty * ty <= SLOP * SLOP) return true;
    p.moved = true;
    // 先问拖动处理器（抽屉把手），再轮到滚动视图
    if (e.drag) {
      p.dragging = true;
      e.drag?.move(p, tx, ty);
    } else if (e.scroll && e.scroll.max > 0 && Math.abs(ty) >= Math.abs(tx) * 0.75) {
      p.scrolling = true;
      e.scroll.beginDrag(ui.time);
      e.scroll.drag(ty);
    } else {
      p.scrollRejected = true;
    }
    return true;
  }
  if (p.dragging) e.drag?.move(p, tx, ty);
  return true;
}

/** 指针抬起：在这里判定点击、松手惯性、甩动关闭 */
export function pointerUp(ui: Ui, id: number, x: number, y: number): void {
  const p = ui.pointers.get(id);
  if (!p) return;
  ui.pointers.delete(id);
  pushTrail(p, ui.time, x, y);
  p.x = x;
  p.y = y;
  const e = p.target;
  if (!e || p.captured) return;
  if (p.scrolling) {
    e.scroll?.sample(ui.time);
    e.scroll?.endDrag(ui.time);
    return;
  }
  if (p.dragging) {
    e.drag?.end(p, velocityY(p, ui.time));
    return;
  }
  if (p.moved || p.longFired) return;
  // 抬起点得还在同一个控件上：滑出去再松手不算点。登记表每帧重建，按下时拿到的那一项
  // 到抬起时已不是同一个对象——按 id 比，回调用新那一项的（闭包捕获的是本帧的状态）
  const now = ui.pick(x, y);
  if (now && now.id === e.id && now.scroll === e.scroll) {
    if (now.onTap) now.onTap(p);
    else ui.clicks.add(now.id);
  }
}

/** 平台取消这次触摸（来电、系统手势抢走）：不算点击，不留惯性 */
export function pointerCancel(ui: Ui, id: number): void {
  const p = ui.pointers.get(id);
  if (!p) return;
  ui.pointers.delete(id);
  const e = p.target;
  if (p.scrolling) e?.scroll?.endDrag(ui.time);
  if (p.dragging) e?.drag?.end(p, 0);
}

/** 开帧时推进：长按到点的登记项记入 longPresses */
export function tickPointers(ui: Ui): void {
  for (const p of ui.pointers.values()) {
    const e = p.target;
    if (!e || !e.hint || p.captured || p.moved || p.scrolling || p.longFired) continue;
    if (ui.time - p.downTime < ui.longPressTime) continue;
    p.longFired = true;
    ui.longPresses.push({ id: e.id, text: e.hint, anchor: e.rect });
  }
}

/** 该控件此刻是否被按着（触屏按下态与鼠标按下态同此一源） */
export function isDown(ui: Ui, id: string): boolean {
  for (const p of ui.pointers.values()) {
    const e = p.target;
    if (!e || e.id !== id || p.moved || p.scrolling || p.dragging) continue;
    if (p.captured || contains(e.rect, p.x, p.y)) return true;
  }
  return false;
}

/** 该控件是否正被一根手指拖着（抽屉把手） */
export function isHeld(ui: Ui, id: string): boolean {
  for (const p of ui.pointers.values()) if (p.dragging && p.target?.id === id) return true;
  return false;
}
