/* 动效原语——立即模式下"按 id 记住动画进度"的两件套。全部由 ui.time/ui.dt 驱动，
   不读真实时钟：演示页冻结时间后同一帧序必得同一画面，截图比对才可信。

   - transition：定时过渡。给目标值（0 关 / 1 开），返回当前进度；目标一变就从当前值
     重新走满时长。面板开合用它——0.18 秒是设计语言的硬口径，不能因帧率变化而变长变短。
   - approachKey：无时长的指数趋近。按下量、滑钮位置、滚动条淡入淡出这类"跟着状态走"
     的量用它，帧率无关且不会过冲。 */

import { easeOut, approach } from "./types";
import type { Ui } from "./ui";

interface Tween {
  from: number;
  to: number;
  /** 过渡起点时刻；-1e9＝从没过渡过（直接停在目标值） */
  t0: number;
}

/** 定时过渡到 target（0..1），时长 dur 秒，缓出 */
export function transition(ui: Ui, id: string, target: number, dur: number): number {
  const s = ui.remember(`tw:${id}`, (): Tween => ({ from: target, to: target, t0: -1e9 }));
  if (s.to !== target) {
    const k = Math.min(1, Math.max(0, (ui.time - s.t0) / dur));
    s.from = s.from + (s.to - s.from) * easeOut(k);
    s.to = target;
    s.t0 = ui.time;
  }
  return s.from + (s.to - s.from) * easeOut(Math.min(1, Math.max(0, (ui.time - s.t0) / dur)));
}

/** 指数趋近 target：rate 越大跟得越紧（20≈一帧内到位大半） */
export function approachKey(ui: Ui, id: string, target: number, rate: number): number {
  const s = ui.remember(`ap:${id}`, () => ({ v: target }));
  s.v = approach(s.v, target, rate, ui.dt);
  return s.v;
}
