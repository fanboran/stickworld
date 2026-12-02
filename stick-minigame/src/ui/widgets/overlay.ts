/* 顶层覆盖件——Toast 与说明气泡。两者都画在一帧的最后（Ui.end），压在抽屉与模态之上，
   与"当前在哪个页面、开着几层"无关。

   - Toast：点一下没反应的地方总得有个说法。黑玻璃药丸 + 语义色字形，淡入 0.12 秒、停 3 秒、
     淡出 0.12 秒；新 Toast 顶掉旧的（最新的事最重要）。不拦截输入。
   - 说明气泡：触屏没有悬停，任何"这是什么"都必须点得到或按得住。长按任意登记了说明的
     控件，或点它旁边的「i」弹出；气泡下铺一层透明拦截——点哪儿都先关气泡，不误触底下。 */

import { COLOR, MOTION } from "@/render/tokens";
import type { Ui } from "../core/ui";
import { Rect, centerX, centerY, clamp } from "../core/types";
import { rgba } from "../draw/color";
import { drawGlyphIn } from "../draw/icons";
import type { GlyphName } from "../draw/glyphs";
import { sketchBox } from "../draw/sketch";
import { drawText, lineHeight, measure, wrapLines } from "../draw/text";
import { KIT } from "../draw/theme";
import { iconButton } from "./button";

export type ToastKind = "info" | "success" | "warn" | "danger";

const KIND_GLYPH: Record<ToastKind, GlyphName> = { info: "info", success: "check", warn: "warn", danger: "close" };
const KIND_COLOR: Record<ToastKind, string> = {
  info: COLOR.info,
  success: COLOR.success,
  warn: COLOR.warn,
  danger: COLOR.danger,
};

interface ToastState {
  text: string;
  kind: ToastKind;
  t0: number;
}

interface BubbleState {
  id: string | null;
  text: string;
  anchor: Rect;
  t0: number;
}

const getToast = (ui: Ui): ToastState => ui.remember("toast", () => ({ text: "", kind: "info", t0: -1e9 }));
const getBubble = (ui: Ui): BubbleState =>
  ui.remember("bubble", () => ({ id: null, text: "", anchor: { x: 0, y: 0, w: 0, h: 0 }, t0: -1e9 }));

/** 收掉正在显示的 Toast（离线报告这类整页结算压上来时用） */
export function hideToast(ui: Ui): void {
  const st = getToast(ui);
  st.text = "";
  st.t0 = -1e9;
}

/** 弹一条 Toast */
export function toast(ui: Ui, text: string, kind: ToastKind = "info"): void {
  const st = getToast(ui);
  st.text = text;
  st.kind = kind;
  st.t0 = ui.time;
}

function drawToast(ui: Ui): void {
  const st = getToast(ui);
  const total = MOTION.toast + MOTION.fade;
  const age = ui.time - st.t0;
  if (age > total || !st.text) return;
  const aIn = clamp(age / MOTION.fade, 0, 1);
  const a = Math.min(aIn, clamp((total - age) / MOTION.fade, 0, 1));
  const ctx = ui.ctx;
  const size = KIT.text.value;
  const maxW = Math.min(320, ui.safe.w - 48);
  const lines = wrapLines(ctx, st.text, size, maxW - 56, false, 2);
  const tw = Math.max(...lines.map(l => measure(ctx, l, size)));
  const lh = lineHeight(size);
  const cy = ui.toastAnchorY ?? ui.safe.y + ui.safe.h * 0.36;
  const pill = { x: centerX(ui.safe) - (tw + 56) / 2, y: cy - (lines.length * lh + 22) / 2, w: tw + 56, h: lines.length * lh + 22 };
  const color = KIND_COLOR[st.kind];
  ctx.save();
  ctx.globalAlpha = a;
  ctx.translate(0, (1 - aIn) * 8);
  sketchBox(ui, pill, ui.seedOf("toast"), { fill: "rgba(3, 4, 5, 0.94)", outline: rgba(color, 0.85), radius: pill.h / 2, lineWidth: 1.6 });
  drawGlyphIn(ctx, KIND_GLYPH[st.kind], { x: pill.x + 16, y: centerY(pill) - 11, w: 22, h: 22 }, color, ui.seedOf("toast"), 1);
  lines.forEach((l, i) => drawText(ctx, l, pill.x + 48, pill.y + 11 + lh * (i + 0.5), { size, color: COLOR.text }, ui.dpr));
  ctx.restore();
}

/** 正在显示的 Toast 文案；过了停留期返回 null（测试钩子用） */
export function toastText(ui: Ui): string | null {
  const st = getToast(ui);
  return st.text && ui.time - st.t0 <= MOTION.toast + MOTION.fade ? st.text : null;
}

/** 弹出说明气泡（同一时刻只开一个） */
export function showBubble(ui: Ui, id: string, text: string, anchor: Rect): void {
  const st = getBubble(ui);
  if (st.id === id) return;
  st.id = id;
  st.text = text;
  st.anchor = anchor;
  st.t0 = ui.time;
}

export function closeBubble(ui: Ui): void {
  getBubble(ui).id = null;
}

/** 点一下开、再点一下关 */
export function toggleBubble(ui: Ui, id: string, text: string, anchor: Rect): void {
  if (bubbleOpen(ui, id)) closeBubble(ui);
  else showBubble(ui, id, text, anchor);
}

export function bubbleOpen(ui: Ui, id?: string): boolean {
  const cur = getBubble(ui).id;
  return id === undefined ? cur !== null : cur === id;
}

function drawBubble(ui: Ui): void {
  const st = getBubble(ui);
  if (!st.id || !st.text) return;
  // 透明拦截：这一层登记在最后，下一次按下无论落点都先关气泡
  ui.hit("#bubble", ui.root, { onTap: () => closeBubble(ui) });
  const ctx = ui.ctx;
  const safe = ui.safe;
  const size = KIT.text.chip + 1;
  const maxW = Math.min(300, safe.w + 24);
  const lines = wrapLines(ctx, st.text, size, maxW - 28, false, 6);
  const tw = Math.max(...lines.map(l => measure(ctx, l, size)));
  const w = tw + 28;
  const h = lines.length * lineHeight(size) + 18;
  const an = st.anchor;
  const ax = clamp(centerX(an), safe.x + 14, safe.x + safe.w - 14);
  const x = clamp(ax - w / 2, safe.x, safe.x + safe.w - w);
  const below = an.y + an.h + 10 + h <= ui.safe.y + ui.safe.h + 12;
  const y = below ? an.y + an.h + 10 : Math.max(safe.y, an.y - 10 - h);
  const a = clamp((ui.time - st.t0) / MOTION.fade, 0, 1);
  const seed = ui.seedOf(`bubble:${st.id}`);
  const fill = "rgba(8, 9, 12, 0.97)";
  const edge = COLOR.borderStrong;

  ctx.save();
  ctx.globalAlpha = a;
  sketchBox(ui, { x, y, w, h }, seed, { fill, outline: edge, radius: 10, lineWidth: 1.4 });
  // 小尾巴：指向锚点的手绘三角。先填后描——填充盖掉盒边被尾巴压住的那一段线
  const tipY = below ? an.y + an.h + 3 : an.y - 3;
  const baseY = below ? y + 1.5 : y + h - 1.5;
  const tx = clamp(ax, x + 16, x + w - 16);
  ctx.beginPath();
  ctx.moveTo(tx - 8, baseY);
  ctx.lineTo(tx, tipY);
  ctx.lineTo(tx + 8, baseY);
  ctx.closePath();
  ctx.fillStyle = fill;
  ctx.fill();
  ctx.beginPath();
  ctx.moveTo(tx - 8, baseY);
  ctx.lineTo(tx, tipY);
  ctx.lineTo(tx + 8, baseY);
  ctx.strokeStyle = edge;
  ctx.lineWidth = 1.4;
  ctx.stroke();
  const lh = lineHeight(size);
  lines.forEach((l, i) => drawText(ctx, l, x + 14, y + 9 + lh * (i + 0.5), { size, color: COLOR.text }, ui.dpr));
  ctx.restore();
}

export interface HintOpts {
  /** 在锚点右上角画「i」触发器（缺省画；锚点太小时不画） */
  trigger?: boolean;
}

/** 给任意一块区域挂说明：长按弹出气泡；右上角「i」点一下也弹。点击照常穿透给下面的控件。
    返回这块区域的气泡此刻是否开着 */
export function hint(ui: Ui, id: string, anchor: Rect, text: string, o: HintOpts = {}): boolean {
  ui.hit(`${id}/lp`, anchor, { hint: text, pass: true });
  if (o.trigger !== false && anchor.w >= 44 && anchor.h >= 44) {
    const ib = { x: anchor.x + anchor.w - 44, y: anchor.y, w: 44, h: 44 };
    if (iconButton(ui, id, ib, "info", { bare: true, size: 0.4 })) toggleBubble(ui, id, text, anchor);
  }
  return bubbleOpen(ui, id);
}

/** 框架启动时接上：长按 → 气泡；每帧收尾画 Toast 与气泡 */
export function attachOverlays(ui: Ui): void {
  ui.onHint = (id, text, anchor) => showBubble(ui, id, text, anchor);
  ui.hooks.push(() => {
    drawToast(ui);
    drawBubble(ui);
  });
}
