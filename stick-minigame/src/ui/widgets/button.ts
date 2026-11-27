/* 按钮——手绘涂鸦按钮族：普通 / 主行动 / 危险 / 选中强调 / 幽灵 / 禁用，可带图标或字形。
   变体口径沿用正片 SketchStyle 的按钮变体表：
   - 普通：黑玻璃上叠一层白（按下更沉、悬停更亮），白字，琥珀只出现在"按下去"的描边上；
   - 主行动：实底琥珀 + 深墨描边 + 墨字伪粗。一屏只该有一处——它是"该点哪"的唯一答案；
   - 危险：红 16% 底 + 红描边 + 红字；选中强调：琥珀 14% 底 + 琥珀描边 + 白字伪粗（选中态只上底不上字）；
   - 禁用：置灰。禁用必带原因：矮按钮把原因写在右侧，高按钮写在第二行，写不下就点一下用 Toast 说——
     触屏没有悬停，任何"为什么不能点"都必须点得到。
   按下 0.97 缩放是设计语言允许的唯一缩放动效，枢轴居中。 */

import { COLOR, MOTION } from "@/render/tokens";
import type { Ui } from "../core/ui";
import { Rect, centerX, centerY } from "../core/types";
import { approachKey } from "../core/anim";
import { darken, rgba } from "../draw/color";
import { drawGlyphIn, drawIcon } from "../draw/icons";
import { GLYPH_NAMES, type GlyphName } from "../draw/glyphs";
import { sketchBox } from "../draw/sketch";
import { drawText, measure } from "../draw/text";
import { KIT, fontForHeight, hitRect } from "../draw/theme";

export type ButtonKind = "normal" | "primary" | "danger" | "accent" | "ghost";

export interface ButtonOpts {
  kind?: ButtonKind;
  /** 图标母题名（行内，文字左侧）；没有文字时居中 */
  icon?: string;
  /** 矢量字形（与 icon 二选一） */
  glyph?: GlyphName;
  /** 图标在上、字在下（号令钮这类方按钮） */
  stack?: boolean;
  disabled?: boolean;
  /** 禁用原因（禁用时强烈建议给）：画在按钮上，点一下还会 Toast */
  reason?: string;
  /** 长按说明 */
  hint?: string;
  /** 字号；缺省跟控件高走 */
  size?: number;
}

interface Look {
  fill?: string;
  outline?: string;
  text: string;
  bold?: boolean;
}

interface Face {
  down: boolean;
  hover: boolean;
}

function look(kind: ButtonKind, f: Face): Look {
  switch (kind) {
    case "primary":
      return { fill: f.down ? darken(COLOR.accent, 0.14) : COLOR.accent, outline: COLOR.ink, text: COLOR.accentText, bold: true };
    case "danger":
      return { fill: rgba(COLOR.danger, f.hover ? 0.26 : 0.16), outline: rgba(COLOR.danger, 0.95), text: COLOR.danger, bold: true };
    case "accent":
      return { fill: f.down ? COLOR.accentHover : COLOR.accentBg, outline: rgba(COLOR.accent, 0.95), text: COLOR.text, bold: true };
    case "ghost":
      return { fill: f.hover ? COLOR.btnBg : undefined, text: COLOR.textDim };
    default:
      return {
        fill: f.down ? COLOR.btnPressed : f.hover ? COLOR.btnHover : COLOR.btnBg,
        outline: f.down ? rgba(COLOR.accent, 0.9) : f.hover ? COLOR.borderStrong : COLOR.border,
        text: COLOR.text,
      };
  }
}

/** 居中缩放：按下量 1 → MOTION.pressScale */
export function pressScale(ctx: CanvasRenderingContext2D, r: Rect, press: number): void {
  const s = 1 - (1 - MOTION.pressScale) * press;
  if (s >= 0.9999) return;
  ctx.translate(centerX(r), centerY(r));
  ctx.scale(s, s);
  ctx.translate(-centerX(r), -centerY(r));
}

const ICON_BOX = 26;

/** 画一个按钮。返回这一帧是否被点中 */
export function button(ui: Ui, id: string, r: Rect, text: string, o: ButtonOpts = {}): boolean {
  const off = !!o.disabled;
  const kind = o.kind ?? "normal";
  const f: Face = { down: !off && ui.isDown(id), hover: !off && ui.isHovered(id) };
  const reason = off ? (o.reason ?? "") : "";
  // 命中区纵向撑到触控下限：视觉可以比 44 矮，手指落点不许比 44 小
  if (off) ui.hit(id, hitRect(r), reason ? { onTap: () => ui.toast(reason, "warn") } : {});
  else ui.hit(id, hitRect(r), { hint: o.hint });
  const clicked = !off && ui.takeClick(id);
  const press = approachKey(ui, `btn:${id}`, f.down ? 1 : 0, 34);
  const lk: Look = off ? { fill: COLOR.btnDisabled, outline: "rgba(255, 255, 255, 0.08)", text: COLOR.textDisabled } : look(kind, f);

  const ctx = ui.ctx;
  const seed = ui.seedOf(id);
  const size = o.size ?? fontForHeight(r.h);
  const hasIcon = !!(o.icon || o.glyph);
  const iconSize = Math.min(ICON_BOX, r.h * 0.58);
  const gap = hasIcon && text ? 6 : 0;
  const textW = text ? measure(ctx, text, size, lk.bold) : 0;
  const lead = hasIcon ? iconSize + gap : 0;
  // 禁用原因的落位：高按钮写第二行；矮按钮与文字同排——整体居中放得下就居中，
  // 否则左字右因；再放不下就只留字（点一下有 Toast 说原因）
  const rSize = KIT.text.caption;
  const reasonW = reason === "" ? 0 : measure(ctx, reason, rSize);
  const reasonBelow = reason !== "" && r.h >= 60;
  const reasonInline = reason !== "" && !reasonBelow && lead + textW + 8 + reasonW + 24 <= r.w;
  const reasonSplit = reason !== "" && !reasonBelow && !reasonInline && lead + textW + reasonW + 36 <= r.w;
  const groupW = lead + textW + (reasonInline ? 8 + reasonW : 0);
  const labelSize = reasonBelow ? Math.min(size, 20) : size;
  const cy = centerY(r);
  const ty = reasonBelow ? cy - 11 : cy;

  ctx.save();
  pressScale(ctx, r, press);
  sketchBox(ui, r, seed, { fill: lk.fill, outline: lk.outline, lineWidth: KIT.line, radius: KIT.radius });
  const iconAlpha = off ? 0.45 : 1;
  const paintIcon = (box: Rect): void => {
    if (o.glyph) drawGlyphIn(ctx, o.glyph, box, lk.text, seed, 1);
    else drawIcon(ctx, o.icon ?? "", box, seed, iconAlpha);
  };
  if (o.stack && hasIcon) {
    // 图标在上、字在下（号令钮这类方而矮的按钮）
    const iconSize = Math.min(28, r.h * 0.46);
    const labelSize = Math.min(size, 18);
    const top = cy - (iconSize + 4 + labelSize) / 2;
    paintIcon({ x: centerX(r) - iconSize / 2, y: top, w: iconSize, h: iconSize });
    if (text) drawText(ctx, text, centerX(r), top + iconSize + 4 + labelSize / 2, { size: labelSize, color: lk.text, bold: lk.bold, align: "center", maxWidth: r.w - 8 }, ui.dpr);
    ctx.restore();
    return clicked;
  }
  let x = reasonSplit ? r.x + 12 : centerX(r) - groupW / 2;
  if (hasIcon) {
    paintIcon({ x, y: ty - iconSize / 2, w: iconSize, h: iconSize });
    x += lead;
  }
  if (text) drawText(ctx, text, x, ty, { size: labelSize, color: lk.text, bold: lk.bold }, ui.dpr);
  if (reasonInline) drawText(ctx, reason, x + textW + 8, cy, { size: rSize, color: COLOR.textDim }, ui.dpr);
  if (reasonSplit) drawText(ctx, reason, r.x + r.w - 12, cy, { size: rSize, color: COLOR.textDim, align: "right" }, ui.dpr);
  if (reasonBelow) drawText(ctx, reason, centerX(r), cy + 15, { size: rSize, color: COLOR.textDim, align: "center", maxWidth: r.w - 16 }, ui.dpr);
  ctx.restore();
  return clicked;
}

export interface IconButtonOpts {
  hint?: string;
  disabled?: boolean;
  /** 图形占控件短边的比例 */
  size?: number;
  /** 不画方底：只画图形（标题行里的「i」、抽屉的关闭叉这类嵌在别的件里的触发器）。
      命中区仍是整个 r——所以 r 要给到 44，图形大小靠 size 收 */
  bare?: boolean;
}

/** 纯图标方钮（设置齿轮、关闭叉、加减号…）。face 是字形名或图标母题名 */
export function iconButton(ui: Ui, id: string, r: Rect, face: string, o: IconButtonOpts = {}): boolean {
  const off = !!o.disabled;
  const down = !off && ui.isDown(id);
  const hover = !off && ui.isHovered(id);
  ui.hit(id, hitRect(r), { hint: o.hint });
  const clicked = !off && ui.takeClick(id);
  const press = approachKey(ui, `btn:${id}`, down ? 1 : 0, 34);
  const ctx = ui.ctx;
  const seed = ui.seedOf(id);
  ctx.save();
  pressScale(ctx, r, press);
  if (!o.bare) {
    const fill = off ? COLOR.btnDisabled : down ? COLOR.btnPressed : hover ? COLOR.btnHover : COLOR.btnBg;
    const outline = off ? "rgba(255, 255, 255, 0.08)" : down ? rgba(COLOR.accent, 0.9) : hover ? COLOR.borderStrong : COLOR.border;
    sketchBox(ui, r, seed, { fill, outline, lineWidth: KIT.line, radius: KIT.radius * 0.75 });
  }
  const s = Math.round(Math.min(r.w, r.h) * (o.size ?? 0.58));
  const box = { x: Math.round(centerX(r) - s / 2), y: Math.round(centerY(r) - s / 2), w: s, h: s };
  const ink = off ? COLOR.textDisabled : o.bare ? (hover || down ? COLOR.text : COLOR.textDim) : hover ? "#ffffff" : COLOR.text;
  if (GLYPH_NAMES.has(face)) drawGlyphIn(ctx, face as GlyphName, box, ink, seed, 1);
  else drawIcon(ctx, face, box, seed, off ? 0.45 : 1);
  ctx.restore();
  return clicked;
}
