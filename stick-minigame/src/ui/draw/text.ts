/* 文字——StickHand 手写字在 Canvas 上的排版层：字体串、测宽缓存、换行、省略、伪粗。

   为什么要有这一层：
   - measureText 不便宜（设字体要走一遍字体匹配），逐帧逐控件直接调会白烧；测宽只与
     （字号，粗细，文本）有关，全局缓存一次就够。
   - StickHand 只有 Regular 一个字重。强调靠"伪粗"：同色描一圈很细的边把笔画加粗——
     与正片 SketchFonts.bold() 的 embolden 同一思路。
   - 文字落点对齐到设备像素格：滚动与动画里的字不因亚像素位置发虚（"线不虚、不糊"）。 */

import { FONT_FAMILY } from "@/render/tokens";
import type { Align } from "../core/types";

const widthCache = new Map<string, null | number>();
const ELL = "…";
/** 行首不许出现的闭合标点 / 行尾不许出现的开括号（中文排版的简单禁则） */
const NO_START = "，。、；：？！）】》」』…·%,.;:!?)]}";
const NO_END = "（【《「『([{";

type Ctx = CanvasRenderingContext2D;

/** 设字体：StickHand 打头，站酷快乐体与系统字体兜底（小游戏平台缺字时不至于开天窗）。
    字重恒写 400——StickHand 只有 Regular 一个字重，写 700 浏览器会合成粗体（把字横向抹糊），
    再叠一层伪粗就彻底糊死。强调一律走 drawText 里那一丝描边 */
export function setFont(ctx: Ctx, size: number): void {
  ctx.font = `400 ${Math.round(size * 100) / 100}px ${FONT_FAMILY.hand}, ${FONT_FAMILY.round}, ${FONT_FAMILY.fallback}`;
}

/** 测宽（缓存）。同字号同文本第二次起不再碰画布 */
export function measure(ctx: Ctx, text: string, size: number, bold = false): number {
  const key = `${size}|${bold ? 1 : 0}|${text}`;
  let w = widthCache.get(key);
  if (w !== undefined) return w ?? 0;
  setFont(ctx, size);
  w = ctx.measureText(text).width;
  // 文本里带不断变化的数字（计时器、资源数），缓存封顶后整体重置
  if (widthCache.size > 8000) widthCache.clear();
  widthCache.set(key, w);
  return w;
}

/** 截到 maxWidth 内，尾部补省略号；一个字都放不下返回空串 */
export function clipText(ctx: Ctx, text: string, size: number, maxWidth: number, bold = false): string {
  if (measure(ctx, text, size, bold) <= maxWidth) return text;
  const chars = Array.from(text);
  const ellW = measure(ctx, ELL, size, bold);
  let lo = 0;
  let hi = chars.length;
  while (lo < hi) {
    const mid = (lo + hi + 1) >> 1;
    if (measure(ctx, chars.slice(0, mid).join(""), size, bold) + ellW <= maxWidth) lo = mid;
    else hi = mid - 1;
  }
  return lo > 0 ? chars.slice(0, lo).join("") + ELL : "";
}

export interface TextStyle {
  size: number;
  color: string;
  bold?: boolean;
  align?: Align;
  /** 最宽；超了截断加省略号 */
  maxWidth?: number;
}

/** 画一行。x 按对齐方式解释；y＝行的竖直中心。返回实际画出的宽度 */
export function drawText(ctx: Ctx, text: string, x: number, y: number, o: TextStyle, dpr = 1): number {
  const t = o.maxWidth !== undefined ? clipText(ctx, text, o.size, o.maxWidth, o.bold) : text;
  setFont(ctx, o.size);
  ctx.textAlign = o.align ?? "left";
  ctx.fillStyle = o.color;
  const sx = Math.round(x * dpr) / dpr;
  const sy = Math.round(y * dpr) / dpr;
  if (o.bold) {
    ctx.strokeStyle = o.color;
    ctx.lineWidth = Math.max(0.45, o.size * 0.04);
    ctx.lineJoin = "round";
    ctx.strokeText(t, sx, sy);
  }
  ctx.fillText(t, sx, sy);
  ctx.textAlign = "left";
  return measure(ctx, t, o.size, o.bold);
}

/** 切词：拉丁字母数字连成一个词（中间的 . : / % + - 不拆），汉字与标点一字一词 */
function tokenize(text: string): string[] {
  const out: string[] = [];
  for (const ch of Array.from(text)) {
    const word = /[0-9A-Za-z.%+:/\-]/.test(ch);
    const last = out[out.length - 1];
    if (word && last && /[0-9A-Za-z.%+:/\-]$/.test(last) && !/[\-/]$/.test(last)) out[out.length - 1] = last + ch;
    else out.push(ch);
  }
  return out;
}

/** 折行（带禁则）。行宽绝不超 maxWidth：
    - 行尾禁则：开括号不留在行尾，带到下一行；
    - 行首禁则：闭合标点不开头——连同它前面一个字一起挪到下一行（推出处理）；
    - 行里只有一个字、后面紧跟闭合标点时无处可推，这一行只好略超。
    超过 maxLines 时余下的内容并进最后一行，由 drawText 的省略号收尾 */
export function wrapLines(ctx: Ctx, text: string, size: number, maxWidth: number, bold = false, maxLines = 99): string[] {
  const tokens = tokenize(text);
  const lines: string[] = [];
  let line = "";
  let lineW = 0;
  for (let i = 0; i < tokens.length; i++) {
    const tk = tokens[i];
    const w = measure(ctx, tk, size, bold);
    if (line === "" || lineW + w <= maxWidth) {
      line += tk;
      lineW += w;
      continue;
    }
    // 行满：先看这个字符能不能开头
    const chars = Array.from(line);
    const noStart = tk !== " " && NO_START.includes(tk[0]);
    const noEnd = tk !== " " && NO_END.includes(chars[chars.length - 1]);
    if (noStart && chars.length < 2) {
      line += tk;
      lineW += w;
      continue;
    }
    const carry = noEnd || noStart ? chars[chars.length - 1] : "";
    lines.push((carry ? chars.slice(0, -1).join("") : line).trimEnd());
    line = tk === " " ? carry : carry + tk;
    lineW = measure(ctx, line, size, bold);
    if (lines.length >= maxLines) return [...lines.slice(0, -1), line + tokens.slice(i + 1).join("")];
  }
  if (line.trim()) lines.push(line.trimEnd());
  return lines;
}

/** 行高：手写字重心偏低，行距略松才不粘 */
export const lineHeight = (size: number, k = 1.42): number => size * k;

/** 从 yTop 往下画多行。返回占用高度 */
export function drawLines(
  ctx: Ctx,
  lines: readonly string[],
  x: number,
  yTop: number,
  o: TextStyle,
  dpr = 1,
): number {
  const lh = lineHeight(o.size);
  lines.forEach((l, i) => drawText(ctx, l, x, yTop + lh * (i + 0.5), o, dpr));
  return lh * lines.length;
}
