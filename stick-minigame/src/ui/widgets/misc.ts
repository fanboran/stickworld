/* 小件——进度条、芯片、徽标、分隔波浪线、标签文字。都不带跨帧状态（种子除外），画完即走。 */

import { COLOR, SKETCH } from "@/render/tokens";
import type { Ui } from "../core/ui";
import { Rect, centerX, centerY, clamp } from "../core/types";
import { approachKey } from "../core/anim";
import { rgba } from "../draw/color";
import { drawGlyphIn, drawIcon } from "../draw/icons";
import type { GlyphName } from "../draw/glyphs";
import { sketchBox, wavyLine } from "../draw/sketch";
import { drawText, measure } from "../draw/text";
import { KIT, hitRect } from "../draw/theme";
import { pressScale } from "./button";

export interface BarOpts {
  /** 填充色；缺省近白。内容色（不是操作色）：血条红、建造绿从这里传 */
  color?: string;
  track?: string;
  /** 种子 id；同一屏多条进度条各给一个，扰动相位才错得开 */
  id?: string;
}

/** 手绘进度条：凹槽轨道 + 内缩填充（相位错开的独立沸腾） */
export function progressBar(ui: Ui, r: Rect, ratio: number, o: BarOpts = {}): void {
  const k = clamp(Number.isFinite(ratio) ? ratio : 0, 0, 1);
  const seed = ui.seedOf(`bar:${o.id ?? ""}`);
  sketchBox(ui, r, seed, { fill: o.track ?? COLOR.grooveBg, outline: rgba(COLOR.text, 0.14), lineWidth: 1.3, radius: r.h / 2 });
  const pad = 2.5;
  const fw = (r.w - pad * 2) * k;
  if (fw > 3) {
    const fr = { x: r.x + pad, y: r.y + pad, w: fw, h: r.h - pad * 2 };
    sketchBox(ui, fr, seed + 77, { fill: o.color ?? rgba(COLOR.text, 0.86), radius: fr.h / 2, amp: SKETCH.wobble * 0.6 });
  }
}

export interface ChipOpts {
  text: string;
  icon?: string;
  glyph?: GlyphName;
  hint?: string;
}

/** 芯片的自然宽度：横排几条芯片时，下一条要知道上一条多宽 */
export function chipWidth(ui: Ui, text: string, hasIcon: boolean): number {
  return KIT.chipPadX * 2 + 12 + (hasIcon ? 26 : 0) + measure(ui.ctx, text, KIT.text.chip);
}

/** 呈报芯片：图标 + 文字 + 琥珀描边的药丸。r.w 是宽度上限，实际宽度随文字收缩；
    命中区纵向撑到触控下限。返回是否被点中 */
export function chip(ui: Ui, id: string, r: Rect, o: ChipOpts): boolean {
  const down = ui.isDown(id);
  const hover = ui.isHovered(id);
  ui.hit(id, hitRect(r), { hint: o.hint });
  const clicked = ui.takeClick(id);
  const press = approachKey(ui, `btn:${id}`, down ? 1 : 0, 34);
  const ctx = ui.ctx;
  const seed = ui.seedOf(id);
  const size = KIT.text.chip;
  const w = Math.min(r.w, chipWidth(ui, o.text, !!(o.icon || o.glyph)));
  const box = { x: r.x, y: centerY(r) - KIT.chipH / 2, w, h: KIT.chipH };
  ctx.save();
  pressScale(ctx, box, press);
  sketchBox(ui, box, seed, {
    fill: down ? "rgba(24, 20, 12, 0.94)" : COLOR.windowBg,
    outline: rgba(COLOR.accent, hover || down ? 1 : 0.9),
    lineWidth: KIT.line,
    radius: box.h / 2,
  });
  let x = box.x + KIT.chipPadX;
  const hasIcon = !!(o.icon || o.glyph);
  const iconSize = 20;
  if (hasIcon) {
    const ib = { x, y: centerY(box) - iconSize / 2, w: iconSize, h: iconSize };
    if (o.glyph) drawGlyphIn(ctx, o.glyph, ib, COLOR.text, seed, 1);
    else drawIcon(ctx, o.icon ?? "", ib, seed);
    x += iconSize + 6;
  }
  drawText(ctx, o.text, x, centerY(box) + 0.5, { size, color: COLOR.text, maxWidth: box.x + box.w - x - 20 }, ui.dpr);
  drawGlyphIn(ctx, "chevron", { x: box.x + box.w - 18, y: centerY(box) - 7, w: 14, h: 14 }, COLOR.textDim, seed, 1);
  ctx.restore();
  return clicked;
}

/** 徽标：画在 anchor 右上角。n 为数字＝圆底计数（99 封顶），true＝圆点，0＝不画。
    缺省红——提醒语义；琥珀留给"该点哪"，不拿来当角标 */
export function badge(ui: Ui, anchor: Rect, n?: number | true, color: string = COLOR.danger): void {
  const text = n === true || n === undefined ? "" : n > 99 ? "99+" : String(n);
  if (text === "0") return;
  const h = text ? 17 : 11;
  const w = text ? Math.max(h, measure(ui.ctx, text, 11, true) + 10) : h;
  const r = { x: anchor.x + anchor.w - w + 4, y: anchor.y - 4, w, h };
  const seed = ui.seedOf(`badge:${anchor.x | 0},${anchor.y | 0}`);
  sketchBox(ui, r, seed, { fill: color, radius: h / 2, amp: 0.5 });
  if (text) drawText(ui.ctx, text, centerX(r), centerY(r) + 0.5, { size: 11, color: COLOR.ink, bold: true, align: "center" }, ui.dpr);
}

/** 分隔波浪线：横穿 r 的中线 */
export function separator(ui: Ui, r: Rect, color = rgba(COLOR.text, 0.2)): void {
  wavyLine(ui.ctx, r.x + 2, centerY(r), r.x + r.w - 2, centerY(r), ui.seedOf(`sep:${r.x | 0},${r.y | 0}`), color, 1.4);
}

export interface LabelOpts {
  size?: number;
  color?: string;
  bold?: boolean;
  align?: "left" | "center" | "right";
  /** 最多几行；超出的部分由省略号收尾 */
  maxLines?: number;
}

/** 标签：把一段文字放进矩形（竖直居中，超宽省略，可多行）。没有交互，不登记命中 */
export function label(ui: Ui, r: Rect, text: string, o: LabelOpts = {}): void {
  const size = o.size ?? KIT.text.body;
  const style = { size, color: o.color ?? COLOR.text, bold: o.bold };
  const lines = o.maxLines && o.maxLines > 1 ? ui.wrap(text, size, r.w, o.bold, o.maxLines) : [text];
  const lh = size * KIT.lineHeight;
  const y0 = centerY(r) - (lh * lines.length) / 2 + lh / 2;
  lines.forEach((l, i) => drawText(ui.ctx, l, o.align === "center" ? centerX(r) : o.align === "right" ? r.x + r.w : r.x, y0 + lh * i, { ...style, align: o.align ?? "left", maxWidth: r.w }, ui.dpr));
}
