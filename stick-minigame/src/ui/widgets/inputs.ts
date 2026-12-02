/* 连续输入控件——步进器与浮动摇杆。 */

import { COLOR } from "@/render/tokens";
import type { Ui } from "../core/ui";
import { Rect, centerX, centerY, approach, clamp } from "../core/types";
import { approachKey } from "../core/anim";
import { rgba } from "../draw/color";
import { sketchBox, sketchCircle } from "../draw/sketch";
import { drawText } from "../draw/text";
import { KIT } from "../draw/theme";
import { iconButton } from "./button";

export interface StepperOpts {
  min?: number;
  max?: number;
  step?: number;
  /** 数值后面的单位（" 个"、" 人"） */
  unit?: string;
}

/** 步进器：减钮 | 数值 | 加钮，右对齐落在 r 里。每格是边长 min(r.h, r.w/3) 的方块（不小于 44）。
    返回这一帧之后的取值 */
export function stepper(ui: Ui, id: string, r: Rect, value: number, o: StepperOpts = {}): number {
  const lo = o.min ?? 0;
  const hi = o.max ?? Number.MAX_SAFE_INTEGER;
  const step = o.step ?? 1;
  const s = clamp(r.h, KIT.minTarget, r.w / 3);
  const y = centerY(r) - s / 2;
  const bx = r.x + r.w - s * 3;
  if (iconButton(ui, `${id}.-`, { x: bx, y, w: s, h: s }, "minus", { disabled: value <= lo })) value = Math.max(lo, value - step);
  const mid = { x: bx + s, y, w: s, h: s };
  sketchBox(ui, mid, ui.seedOf(id), { fill: COLOR.grooveBg, outline: COLOR.border, radius: KIT.radius - 2 });
  drawText(ui.ctx, `${value}${o.unit ?? ""}`, centerX(mid), centerY(mid) + 0.5, { size: KIT.text.value, color: COLOR.text, bold: true, align: "center", maxWidth: s - 6 }, ui.dpr);
  if (iconButton(ui, `${id}.+`, { x: bx + s * 2, y, w: s, h: s }, "plus", { disabled: value >= hi })) value = Math.min(hi, value + step);
  return value;
}

export interface JoyOpts {
  /** 底座半径（手指的有效行程） */
  radius?: number;
  hint?: string;
  /** 空闲时底座下方的提示字 */
  label?: string;
}

/** 摇杆输出：x/y 为归一化向量（-1..1，y 向下为正），带死区；cx/cy 为底座中心（屏幕坐标） */
export interface JoyOut {
  x: number;
  y: number;
  active: boolean;
  cx: number;
  cy: number;
}

interface JoyState {
  cx: number;
  cy: number;
  /** 当前占着摇杆的指针 */
  pid: number | null;
  /** 底座显隐量 0..1 */
  a: number;
  ox: number;
  oy: number;
}

/** 浮动摇杆：zone 是起手区，手指落在哪儿底座就出现在哪儿；这根手指被摇杆独占到抬起。
    手指拖出行程圈时底座跟着走（不用把拇指缩回来重新起手）。 */
export function joystick(ui: Ui, id: string, zone: Rect, o: JoyOpts = {}): JoyOut {
  const R = o.radius ?? 44;
  const st = ui.remember(`joy:${id}`, (): JoyState => ({ cx: centerX(zone), cy: centerY(zone), pid: null, a: 0, ox: 0, oy: 0 }));
  ui.hit(id, zone, { capture: true, hint: o.hint });

  for (const p of ui.pointers.values()) {
    if (p.target?.id !== id) continue;
    if (st.pid !== p.id) {
      // 起手：底座中心＝按下点，钳在屏幕内留出一个半径
      st.pid = p.id;
      st.cx = clamp(p.startX, R + 8, ui.w - R - 8);
      st.cy = clamp(p.startY, R + 8, ui.h - R - 8);
    }
  }
  if (st.pid !== null && !ui.pointers.has(st.pid)) st.pid = null;
  const active = st.pid !== null;

  let vx = 0;
  let vy = 0;
  const pid = st.pid;
  if (pid !== null) {
    const p = ui.pointers.get(pid)!;
    let dx = p.x - st.cx;
    let dy = p.y - st.cy;
    const len = Math.hypot(dx, dy);
    if (len > R) {
      st.cx += (dx / len) * (len - R);
      st.cy += (dy / len) * (len - R);
      dx = (dx / len) * R;
      dy = (dy / len) * R;
    }
    // 死区 10%：拇指落点很难正好在圆心，不留死区人物会自己飘
    const m = Math.hypot(dx, dy) / R;
    const k = m < 0.1 ? 0 : (m - 0.1) / 0.9;
    if (m > 0) {
      vx = (dx / R / m) * k;
      vy = (dy / R / m) * k;
    }
  }
  // 输出平滑：按住时跟得紧（走位要跟手），松手时快速归零
  st.ox = approach(st.ox, vx, active ? 40 : 24, ui.dt);
  st.oy = approach(st.oy, vy, active ? 40 : 24, ui.dt);
  st.a = approachKey(ui, `joy:${id}:a`, active ? 1 : 0, 18);

  const ctx = ui.ctx;
  const seed = ui.seedOf(id);
  const ink = rgba(COLOR.ink, 0.9);
  ctx.save();
  // 空闲：一块深色玻璃圆垫标出起手区，提示字写在垫里——摇杆常浮在亮战场（沙地、天空）上，
  // 只靠白描边在亮底上读不出
  const idle = 1 - st.a;
  const zx = centerX(zone);
  const zy = centerY(zone);
  if (idle > 0.01) {
    ctx.globalAlpha = idle * 0.78;
    sketchCircle(ctx, zx, zy, R, seed, "rgba(3, 4, 5, 0.72)", rgba(COLOR.text, 0.55), 1.6);
    ctx.globalAlpha = idle;
    if (o.label) drawText(ctx, o.label, zx, zy + 0.5, { size: KIT.text.chip, color: COLOR.textDim, align: "center" }, ui.dpr);
  }
  if (st.a > 0.01) {
    ctx.globalAlpha = st.a;
    sketchCircle(ctx, st.cx, st.cy, R, seed, "rgba(3, 4, 5, 0.62)", rgba(COLOR.text, 0.72), 1.8);
    sketchCircle(ctx, st.cx + st.ox * R, st.cy + st.oy * R, 23, seed + 31, rgba("#f2f4f8", 0.94), ink, 1.6);
  }
  ctx.restore();
  return { x: st.ox, y: st.oy, active, cx: st.cx, cy: st.cy };
}
