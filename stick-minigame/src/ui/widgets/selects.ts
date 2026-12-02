/* 选择类控件——开关、单选段、底部页签栏。
   三者同一口径：选中态琥珀只上底不上字（字一律白，选中靠琥珀描边/底线与伪粗区分）；
   取值受控与非受控两用——传 value 即受控（返回新值，状态归调用方），不传则状态存在框架
   的按 id 状态表里（设置项这类"界面自己的状态"不必再往上冒）。 */

import { COLOR } from "@/render/tokens";
import type { Ui } from "../core/ui";
import { Rect, centerX, centerY, clamp, inset, lerp } from "../core/types";
import { approachKey } from "../core/anim";
import { rgba } from "../draw/color";
import { drawGlyphIn, drawIcon } from "../draw/icons";
import type { GlyphName } from "../draw/glyphs";
import { sketchBox, sketchCircle, wavyLine } from "../draw/sketch";
import { drawText } from "../draw/text";
import { KIT, hitRect } from "../draw/theme";
import { pressScale } from "./button";
import { badge } from "./misc";

export interface ToggleOpts {
  label?: string;
  /** 标签下方的说明小字 */
  sub?: string;
  hint?: string;
  disabled?: boolean;
}

/** 开关。整行 r 是命中区（不小于 44 高），轨道靠右。返回这一帧之后的取值 */
export function toggle(ui: Ui, id: string, r: Rect, value?: boolean, o: ToggleOpts = {}): boolean {
  const key = `tg:${id}`;
  const box = ui.remember(key, () => ({ v: false }));
  const on = value ?? box.v;
  const off = !!o.disabled;
  ui.hit(id, r, { hint: o.hint });
  const clicked = !off && ui.takeClick(id);
  const next = clicked ? !on : on;
  if (clicked && value === undefined) box.v = next;

  const ctx = ui.ctx;
  const seed = ui.seedOf(id);
  const cy = centerY(r);
  const hasSub = !!o.sub;
  const textColor = off ? COLOR.textDisabled : COLOR.text;
  if (o.label) {
    const lx = r.x + 2;
    const tw = r.x + r.w - KIT.trackW - 16 - lx;
    drawText(ctx, o.label, lx, hasSub ? cy - 10 : cy, { size: KIT.text.body, color: textColor, maxWidth: tw }, ui.dpr);
    if (o.sub) drawText(ctx, o.sub, lx, cy + 11, { size: KIT.text.sub, color: off ? COLOR.textDisabled : COLOR.textDim, maxWidth: tw }, ui.dpr);
  }

  // 轨道：手绘胶囊。开＝琥珀 14% 底 + 琥珀描边；关＝浅槽 + 32% 白描边
  const tr = { x: r.x + r.w - KIT.trackW - 2, y: cy - KIT.trackH / 2, w: KIT.trackW, h: KIT.trackH };
  const dim = off ? 0.45 : 1;
  sketchBox(ui, tr, seed, {
    fill: on ? rgba(COLOR.accent, 0.14 * dim) : rgba(COLOR.text, 0.06 * dim),
    outline: on ? rgba(COLOR.accent, 0.95 * dim) : rgba(COLOR.text, (ui.isHovered(id) ? 0.5 : 0.32) * dim),
    lineWidth: 1.5,
    radius: tr.h / 2,
  });
  // 圆钮：位置 0.12 秒内滑到位
  const t = approachKey(ui, `${key}:k`, next ? 1 : 0, 26);
  const kx = lerp(tr.x + KIT.knobR + 3, tr.x + tr.w - KIT.knobR - 3, t);
  sketchCircle(ctx, kx, cy, KIT.knobR, seed + 31, on ? rgba(COLOR.accent, dim) : rgba(COLOR.text, dim * 0.92), rgba(COLOR.ink, 0.9 * dim), 1.5);
  return next;
}

export interface SegOpts {
  hint?: string;
  disabled?: boolean;
}

/** 单选段（指令面板的单选组）：凹槽底 + 等宽格，选中格琥珀描边。返回选中的下标 */
export function segmented(ui: Ui, id: string, r: Rect, options: readonly string[], value?: number, o: SegOpts = {}): number {
  const key = `sg:${id}`;
  const box = ui.remember(key, () => ({ v: 0 }));
  let cur = value ?? box.v;
  const off = !!o.disabled;
  const n = Math.max(1, options.length);
  const cw = r.w / n;
  const seed = ui.seedOf(id);
  const ctx = ui.ctx;
  const size = clamp(r.h * 0.42, 14, 18);
  sketchBox(ui, r, seed, { fill: COLOR.grooveBg, outline: off ? "rgba(255, 255, 255, 0.08)" : COLOR.border, radius: KIT.radius });
  for (let i = 0; i < n; i++) {
    const cid = `${id}.${i}`;
    const cell = { x: r.x + cw * i, y: r.y, w: cw, h: r.h };
    const sel = i === cur;
    const down = !off && ui.isDown(cid);
    const hover = !off && ui.isHovered(cid);
    ui.hit(cid, hitRect(cell), { hint: o.hint });
    if (!off && ui.takeClick(cid)) {
      cur = i;
      box.v = i;
    }
    if (sel || down || hover) {
      sketchBox(ui, inset(cell, 3), seed + i * 17, {
        fill: sel ? (down ? COLOR.accentHover : COLOR.accentBg) : rgba(COLOR.text, 0.07),
        outline: sel ? rgba(COLOR.accent, 0.95) : COLOR.borderStrong,
        lineWidth: 1.5,
        radius: KIT.radius - 3,
      });
    }
    const s = i === cur;
    drawText(ctx, options[i], centerX(cell), centerY(cell) + 0.5, {
      size,
      color: off ? COLOR.textDisabled : s ? COLOR.text : COLOR.textDim,
      bold: s,
      align: "center",
      maxWidth: cw - 8,
    }, ui.dpr);
  }
  return cur;
}

export interface TabSpec {
  label: string;
  /** 图标母题名 / 矢量字形（二选一） */
  icon?: string;
  glyph?: GlyphName;
  /** 未解锁：图标压暗带锁；点一下用 Toast 说明解锁条件 */
  locked?: boolean;
  reason?: string;
  badge?: number | true;
}

/** 底部页签栏：图标在上、字在下的等宽格。选中＝白字伪粗 + 强描边 + 琥珀马克笔底线。
    返回选中的下标 */
export function tabBar(ui: Ui, id: string, r: Rect, tabs: readonly TabSpec[], value?: number): number {
  const key = `tb:${id}`;
  const box = ui.remember(key, () => ({ v: 0 }));
  let cur = value ?? box.v;
  const n = tabs.length;
  if (n === 0) return cur;
  const cw = r.w / n;
  const seed = ui.seedOf(id);
  const ctx = ui.ctx;
  const iconSize = KIT.tabIcon;
  const iconY = r.y + 6;
  const labelY = iconY + iconSize + KIT.tabGap + KIT.text.tab * 0.6 + 1;
  sketchBox(ui, r, seed, { fill: COLOR.windowBgLight, outline: COLOR.borderPanel, radius: KIT.radiusPanel, grain: true });
  tabs.forEach((t, i) => {
    const cid = `${id}.${i}`;
    const cell = { x: r.x + cw * i, y: r.y, w: cw, h: r.h };
    const sel = i === cur;
    const locked = !!t.locked;
    const down = !locked && ui.isDown(cid);
    const hover = !locked && ui.isHovered(cid);
    if (locked) ui.hit(cid, cell, { onTap: () => ui.toast(t.reason ?? "尚未解锁", "warn") });
    else ui.hit(cid, cell);
    if (!locked && ui.takeClick(cid)) {
      cur = i;
      box.v = i;
    }
    if (sel || down || hover) {
      sketchBox(ui, inset(cell, 3, 4), seed + i * 17, {
        fill: down ? COLOR.btnPressed : undefined,
        outline: sel ? COLOR.borderStrong : COLOR.border,
        lineWidth: 1.4,
        radius: KIT.radius,
      });
    }
    // 选中态：琥珀马克笔底线，圆头收笔
    const uy = r.y + r.h - 4;
    if (sel) wavyLine(ctx, cell.x + 10, uy, cell.x + cw - 10, uy, seed + 53, rgba(COLOR.accent, 0.95), 2.4);

    const press = approachKey(ui, `btn:${cid}`, down ? 1 : 0, 34);
    ctx.save();
    pressScale(ctx, cell, press);
    const cx = centerX(cell);
    const ib = { x: Math.round(cx - iconSize / 2), y: iconY, w: iconSize, h: iconSize };
    const alpha = locked ? 0.3 : sel ? 1 : 0.8;
    if (t.glyph) {
      ctx.globalAlpha = alpha;
      drawGlyphIn(ctx, t.glyph, ib, sel ? COLOR.text : COLOR.textDim, seed, 1);
      ctx.globalAlpha = 1;
    } else drawIcon(ctx, t.icon ?? "", ib, seed + i, alpha);
    if (locked) drawGlyphIn(ctx, "lock", { x: ib.x + ib.w - 13, y: ib.y + ib.h - 13, w: 15, h: 15 }, COLOR.textDim, seed, 1);
    drawText(ctx, t.label, cx, labelY, {
      size: KIT.text.tab,
      color: locked ? COLOR.textFaint : sel ? COLOR.text : COLOR.textDim,
      bold: sel,
      align: "center",
      maxWidth: cw - 6,
    }, ui.dpr);
    ctx.restore();
    if (t.badge) badge(ui, ib, t.badge);
  });
  return cur;
}
