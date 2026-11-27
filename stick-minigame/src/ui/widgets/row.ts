/* 列表行——主文 + 副文 + 右侧数值或箭头，可带图标、徽标、选中态。
   行高由调用方给（触屏不小于 48）。行不画分隔线：分隔由 ui.separator 按需画，
   最后一行后面拖一条孤线是列表最常见的毛刺。行是"能点的"才有按下态；
   纯展示行传 static，既不登记命中也不吃按下。 */

import { COLOR } from "@/render/tokens";
import type { Ui } from "../core/ui";
import { Rect, centerY } from "../core/types";
import { approachKey } from "../core/anim";
import { rgba } from "../draw/color";
import { drawGlyphIn, drawIcon } from "../draw/icons";
import type { GlyphName } from "../draw/glyphs";
import { sketchBox } from "../draw/sketch";
import { drawText, measure } from "../draw/text";
import { KIT } from "../draw/theme";
import { badge } from "./misc";

/** 右侧数值的语义色。琥珀只给"这一屏最要紧的那个数"，别拿来当装饰 */
export type Tone = "plain" | "accent" | "danger" | "warn" | "success" | "dim";

const TONE: Record<Tone, string> = {
  plain: COLOR.text,
  accent: COLOR.accent,
  danger: COLOR.danger,
  warn: COLOR.warn,
  success: COLOR.success,
  dim: COLOR.textDim,
};

export interface RowOpts {
  title: string;
  sub?: string;
  icon?: string;
  glyph?: GlyphName;
  /** 右侧数值 / 状态文字 */
  value?: string;
  tone?: Tone;
  /** 右端画向右箭头（进下层） */
  chevron?: boolean;
  hint?: string;
  selected?: boolean;
  badge?: number | true;
  /** 纯展示行 */
  static?: boolean;
}

/** 画一行。可点的行返回这一帧是否被点中 */
export function row(ui: Ui, id: string, r: Rect, o: RowOpts): boolean {
  const still = !!o.static;
  const down = !still && ui.isDown(id);
  const hover = !still && ui.isHovered(id);
  if (!still) ui.hit(id, r, { hint: o.hint });
  const clicked = !still && ui.takeClick(id);
  const press = approachKey(ui, `btn:${id}`, down ? 1 : 0, 34);
  const ctx = ui.ctx;
  const seed = ui.seedOf(id);
  const cy = centerY(r);
  // 底：选中＝琥珀 14% + 琥珀描边；按下/悬停＝一层白
  if (o.selected) {
    sketchBox(ui, { x: r.x + 2, y: r.y + 3, w: r.w - 4, h: r.h - 6 }, seed, {
      fill: COLOR.accentBg,
      outline: rgba(COLOR.accent, 0.95),
      lineWidth: 1.4,
      radius: KIT.radius - 2,
    });
  } else if (press > 0.01 || hover) {
    ctx.fillStyle = rgba(COLOR.text, 0.05 + 0.03 * press);
    ctx.fillRect(r.x + 4, r.y + 2, r.w - 8, r.h - 4);
  }

  let x = r.x + KIT.rowPadX;
  let ib: Rect | null = null;
  if (o.icon || o.glyph) {
    ib = { x, y: cy - KIT.rowIcon / 2, w: KIT.rowIcon, h: KIT.rowIcon };
    if (o.glyph) drawGlyphIn(ctx, o.glyph, ib, COLOR.text, seed, 1);
    else drawIcon(ctx, o.icon ?? "", ib, seed);
    x += KIT.rowIcon + 10;
  }
  const size = KIT.text.value;
  const vw = o.value ? measure(ctx, o.value, size, o.tone === "accent") : 0;
  const rightW = (o.value ? vw + 8 : 0) + (o.chevron ? 18 : 0);
  const tw = r.x + r.w - KIT.rowPadX - rightW - x;
  const hasSub = !!o.sub;
  drawText(ctx, o.title, x, hasSub ? cy - 10 : cy, { size, color: COLOR.text, maxWidth: tw }, ui.dpr);
  if (o.sub) drawText(ctx, o.sub, x, cy + 11, { size: KIT.text.sub, color: COLOR.textDim, maxWidth: tw }, ui.dpr);
  let rx = r.x + r.w - KIT.rowPadX;
  if (o.chevron) {
    drawGlyphIn(ctx, "chevron", { x: rx - 14, y: cy - 8, w: 16, h: 16 }, COLOR.textDim, seed, 1);
    rx -= 18;
  }
  if (o.value) drawText(ctx, o.value, rx, cy + 0.5, { size, color: TONE[o.tone ?? "plain"], bold: o.tone === "accent", align: "right" }, ui.dpr);
  if (o.badge && ib) badge(ui, ib, o.badge);
  return clicked;
}
