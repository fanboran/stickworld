/* 触屏控件族自己的尺寸与字号口径——补 tokens.ts 里没有的部分（令牌表是桌面端正片的口径，
   只读不改；触屏侧的"按钮字跟控件高走""正文 17~18"在这里落成数字）。
   控件一律从这里取形，不散落魔法数；要整体调大调小只改这一处。 */

import { FONT, SHAPE, SKETCH, TOUCH } from "@/render/tokens";
import { Rect } from "../core/types";

/** 间距只允许的五档（与 SHAPE.spacing 同源）；排布局时从这里取值 */
export const GAP = SHAPE.spacing;
export type Gap = (typeof GAP)[number];

export const KIT = {
  /** 圆角：按钮/芯片/单选段 / 面板 / 抽屉与模态 */
  radius: 9,
  radiusPanel: 12,
  /** 面板内边距 */
  padPanel: 16,
  padPanelY: 14,

  /** 开关：轨道与圆钮 */
  trackW: 54,
  trackH: 32,
  knobR: 11,

  /** 列表行：图标边长、左右内边距 */
  rowIcon: 28,
  rowPadX: 12,

  /** 页签栏：图标边长、字与图标的间距 */
  tabIcon: 24,
  tabGap: 3,

  /** 芯片：视觉高度（命中区仍撑到触控下限）、内边距 */
  chipH: 34,
  chipPadX: 12,

  /** 进度条高度 */
  barH: 14,

  /** 字号（逻辑像素）。触屏正文比正片大两档：手机上一臂距离阅读 */
  text: {
    title: FONT.title,
    section: 15,
    body: 18,
    sub: 14,
    value: 17,
    chip: 15,
    tab: 13,
    note: 13,
    caption: FONT.hint,
  },

  /** 行高倍率：手写字重心偏低，行距略松才不粘 */
  lineHeight: 1.42,

  /** 触控目标下限（与 TOUCH.minTarget 同源；视觉可以更小，命中区不许更小） */
  minTarget: TOUCH.minTarget,
  /** 常驻部件高度 */
  topBar: TOUCH.topBar,
  tabBar: TOUCH.tabBar,
  btn: TOUCH.btn,

  /** 描边：普通马克笔 / 强调马克笔（页签下划线、对勾、选中框） */
  line: SKETCH.lineWidth,
  marker: SKETCH.markerWidth,
} as const;

/** 按钮字号跟控件高走：不低于控件高的一半，封顶 22（再大字就顶到边了） */
export function fontForHeight(h: number): number {
  return Math.max(16, Math.min(22, h * 0.5));
}

/** 视觉矩形比触控下限矮时，把命中区在纵向对称外扩到下限 */
export function hitRect(r: Rect, min = KIT.minTarget): Rect {
  if (r.h >= min) return r;
  const pad = (min - r.h) * 0.5;
  return { x: r.x, y: r.y - pad, w: r.w, h: min };
}
