/* 黑玻璃面板、底部抽屉、模态对话框——"窗户不是海报"的三种窗体。
   - 面板：纯黑半透明底 + 细描边 + 2~3% 纸感噪点（黑场是材料），游戏画面从底下透出来。
   - 抽屉：从屏底滑上来，露出背后的页面；下滑或点遮罩关闭。开合 0.18 秒，只做位移与透明度。
   - 模态：整屏压暗 60% 居中对话框，屏蔽下面一切输入。
   层级靠登记顺序：抽屉/模态先登记一块整屏遮罩（beginLayer），之后的控件自然在它之上、
   之前的自然点不到。调用方只管 open 布尔值——关闭动画由框架走完再回调 onClosed。 */

import { COLOR, MOTION, SHAPE, SKETCH } from "@/render/tokens";
import type { Ui } from "../core/ui";
import { Rect, centerX, centerY, contains, inset } from "../core/types";
import { transition } from "../core/anim";
import { rgba } from "../draw/color";
import { drawGlyphIn, drawIcon } from "../draw/icons";
import type { GlyphName } from "../draw/glyphs";
import { sketchBox, wavyLine } from "../draw/sketch";
import { drawText } from "../draw/text";
import { KIT } from "../draw/theme";
import { iconButton } from "./button";

const boxSeed = (ui: Ui, id: string, r: Rect): number => ui.seedOf(`${id}:${r.x | 0},${r.y | 0},${r.w | 0}`);

export interface PanelOpts {
  /** 稳定 id（有说明气泡时必给，用来派生「i」的 id） */
  id?: string;
  title?: string;
  icon?: string;
  glyph?: GlyphName;
  /** 标题右侧的辅助文字（在编、计数） */
  meta?: string;
  /** 说明：给了就在标题行右端画「i」 */
  hint?: string;
  tone?: "dark" | "light";
}

/** 画面板底；有标题再画标题行。返回内容区（已去内边距与标题行） */
export function panel(ui: Ui, r: Rect, o: PanelOpts = {}): Rect {
  const ctx = ui.ctx;
  const seed = boxSeed(ui, "panel", r);
  sketchBox(ui, r, seed, {
    fill: o.tone === "light" ? COLOR.windowBgLight : COLOR.windowBg,
    outline: COLOR.borderPanel,
    radius: KIT.radiusPanel,
    amp: SKETCH.wobblePanel,
    grain: true,
  });
  if (!o.title) return inset(r, KIT.padPanel, KIT.padPanelY);
  const head: Rect = { x: r.x, y: r.y, w: r.w, h: 52 };
  let x = r.x + KIT.padPanel;
  if (o.icon || o.glyph) {
    const ib = { x, y: centerY(head) - 14, w: 28, h: 28 };
    if (o.glyph) drawGlyphIn(ctx, o.glyph, ib, COLOR.text, seed, 1);
    else drawIcon(ctx, o.icon ?? "", ib, seed);
    x += 36;
  }
  drawText(ctx, o.title, x, centerY(head) + 1, { size: KIT.text.title, color: COLOR.text, bold: true, maxWidth: r.x + r.w - x - 110 }, ui.dpr);
  let right = r.x + r.w;
  if (o.hint) {
    const hid = `${o.id ?? "panel"}/hint`;
    const hb = { x: right - 44, y: centerY(head) - 22, w: 44, h: 44 };
    if (iconButton(ui, hid, hb, "info", { bare: true, size: 0.6 })) ui.toggleBubble(hid, o.hint, head);
    right -= 44;
  }
  if (o.meta) drawText(ctx, o.meta, right - 14, centerY(head) + 1, { size: KIT.text.sub, color: COLOR.textDim, align: "right", maxWidth: 120 }, ui.dpr);
  return { x: r.x + KIT.padPanel, y: head.y + head.h, w: r.w - KIT.padPanel * 2, h: r.h - head.h - KIT.padPanelY };
}

interface SheetState {
  /** 被手指拖下来的距离 */
  drag: number;
  /** 松手后 drag 要去的距离：0＝回位，整高＝甩动关闭 */
  to: number;
  wasOpen: boolean;
  closed: boolean;
}

export interface SheetOpts {
  open: boolean;
  /** 内容高度（不含把手与标题行） */
  height: number;
  title?: string;
  icon?: string;
  glyph?: GlyphName;
  /** 关闭动画走完：调用方在这里把 open 落定为 false */
  onClosed?: () => void;
  /** 请求关闭（点了遮罩、下滑、点了叉）：调用方在这里把 open 置 false */
  onRequestClose?: () => void;
  /** 遮罩压暗 0..1 */
  dim?: number;
}

/** 开一层底部抽屉。返回内容区（落位坐标——动画位移由框架叠加）；完全关闭时返回 null */
export function beginSheet(ui: Ui, id: string, o: SheetOpts): Rect | null {
  const st = ui.remember(`sheet:${id}`, (): SheetState => ({ drag: 0, to: 0, wasOpen: false, closed: true }));
  if (o.open) {
    if (!st.wasOpen) {
      st.drag = 0;
      st.to = 0;
    }
    st.wasOpen = true;
    st.closed = false;
  }
  const a = transition(ui, `sheet:${id}`, o.open ? 1 : 0, MOTION.panel);
  if (a <= 0.001 && !o.open) {
    st.wasOpen = false;
    if (!st.closed) {
      st.closed = true;
      o.onClosed?.();
    }
    return null;
  }
  const ctx = ui.ctx;
  // 没被手指按着时，拖拽量趋近 to（松手回位 / 甩动继续下滑）
  if (!ui.isHeld(`${id}/handle`)) st.drag += (st.to - st.drag) * (1 - Math.exp(-22 * ui.dt));

  const safe = ui.safe;
  const m = SHAPE.screenMargin;
  const headH = o.title !== undefined ? 60 : 26;
  const padBottom = 16;
  const h = Math.min(o.height + headH + padBottom, safe.h + padBottom);
  const left = Math.max(0, safe.x - m);
  const full: Rect = { x: left, y: safe.y + safe.h + m - h, w: ui.w - left * 2, h };
  const dy = Math.max((1 - a) * h, st.drag);

  // 遮罩只认"点在抽屉外面"：点抽屉自己的空白处（行距、忠告文字）不算请求关闭
  ui.beginLayer(p => {
    if (p.y < full.y + dy) o.onRequestClose?.();
  });
  ui.hittable = o.open;
  // 遮罩：随开合与拖拽量变淡——抽屉露到多少，背后就亮到多少
  const dim = (o.dim ?? 0.32) * a * (1 - Math.min(1, st.drag / h));
  if (dim > 0.004) {
    ctx.fillStyle = `rgba(0, 0, 0, ${Math.round(dim * 1000) / 1000})`;
    ctx.fillRect(0, 0, ui.w, ui.h);
  }
  // 本体：底边伸到屏外，只见上圆角
  const body = { x: full.x, y: full.y + dy, w: full.w, h: full.h + KIT.radiusPanel + 2 };
  sketchBox(ui, body, boxSeed(ui, "sheet", full), {
    fill: COLOR.windowBg,
    outline: COLOR.borderPanel,
    radius: KIT.radiusPanel,
    amp: SKETCH.wobblePanel,
    grain: true,
  });
  const hy = full.y + 10 + dy;
  wavyLine(ctx, centerX(full) - 18, hy, centerX(full) + 18, hy, ui.seedOf(`${id}:handle`), rgba(COLOR.text, 0.4), 3.4, 0.5);
  // 把手与标题行：按住往下拖关抽屉。甩动阈值：拖过四分之一高度，或松手速度够快。
  // 先于关闭叉登记——后登记者在上层，这样点叉才是点叉、按住其余地方才是拖
  ui.hit(`${id}/handle`, { x: full.x, y: full.y + dy, w: full.w, h: headH - 8 }, {
    drag: {
      move: (_p, _dx, y) => {
        st.drag = Math.max(0, y);
        st.to = st.drag;
      },
      end: (_p, vy) => {
        if (st.drag > h * 0.25 || vy > 520) {
          st.to = h;
          o.onRequestClose?.();
        } else st.to = 0;
      },
    },
  });
  if (o.title !== undefined) {
    const head = { x: full.x, y: full.y + 24 + dy, w: full.w, h: 44 };
    let tx = head.x + KIT.padPanel;
    if (o.icon || o.glyph) {
      const ib = { x: tx, y: centerY(head) - 13, w: 26, h: 26 };
      if (o.glyph) drawGlyphIn(ctx, o.glyph, ib, COLOR.text, ui.seedOf(id), 1);
      else drawIcon(ctx, o.icon ?? "", ib, ui.seedOf(id));
      tx += 32;
    }
    drawText(ctx, o.title, tx, centerY(head) + 1, { size: 22, color: COLOR.text, bold: true, maxWidth: head.w - (tx - head.x) - 56 }, ui.dpr);
    const cb = { x: head.x + head.w - 52, y: centerY(head) - 22, w: 44, h: 44 };
    if (iconButton(ui, `${id}/close`, cb, "close", { bare: true, size: 0.5 })) o.onRequestClose?.();
  }

  ui.push(full, 0, dy);
  const pad = KIT.padPanel;
  return { x: full.x + pad, y: full.y + headH, w: full.w - pad * 2, h: h - headH - padBottom };
}

export function endSheet(ui: Ui): void {
  ui.pop();
  ui.endLayer();
}

export interface ModalOpts {
  open: boolean;
  width: number;
  /** 内容区高度（不含标题行与内边距）——调用方按行高加出来 */
  height: number;
  title?: string;
  icon?: string;
  glyph?: GlyphName;
  /** 点遮罩是否算请求关闭（确认框一般不算，免得误触） */
  dismissOnBackdrop?: boolean;
  onRequestClose?: () => void;
}

/** 开一层模态对话框。返回内容区（高度＝传入的 height）；完全关闭时返回 null */
export function beginModal(ui: Ui, id: string, o: ModalOpts): Rect | null {
  const a = transition(ui, `modal:${id}`, o.open ? 1 : 0, MOTION.panel);
  if (a <= 0.001 && !o.open) return null;
  const ctx = ui.ctx;
  const safe = ui.safe;
  const w = Math.min(o.width, safe.w + SHAPE.screenMargin * 2 - 16);
  const headH = o.title !== undefined ? 50 : 0;
  const h = Math.min(o.height + headH + KIT.padPanelY * 2, safe.h + KIT.padPanelY * 2);
  const r: Rect = { x: centerX(safe) - w / 2, y: centerY(safe) - h / 2 + (1 - a) * 10, w, h };
  // 遮罩只认"点在对话框外面"：点对话框自己的空白处（说明文字、行距）不算请求关闭
  ui.beginLayer(
    o.dismissOnBackdrop
      ? p => {
          if (!contains(r, p.x, p.y)) o.onRequestClose?.();
        }
      : undefined,
  );
  ctx.fillStyle = rgba(COLOR.modalDim, 0.6 * a);
  ctx.fillRect(0, 0, ui.w, ui.h);
  ctx.save();
  ctx.globalAlpha *= a;
  sketchBox(ui, r, boxSeed(ui, "modal", r), {
    fill: COLOR.windowBg,
    outline: COLOR.borderStrong,
    radius: KIT.radiusPanel,
    amp: SKETCH.wobblePanel,
    grain: true,
  });
  let top = r.y + KIT.padPanelY;
  if (o.title !== undefined) {
    const head = { x: r.x, y: r.y + KIT.padPanelY, w: r.w, h: 40 };
    let tx = head.x + KIT.padPanel;
    if (o.icon || o.glyph) {
      const ib = { x: tx, y: centerY(head) - 13, w: 26, h: 26 };
      if (o.glyph) drawGlyphIn(ctx, o.glyph, ib, COLOR.text, ui.seedOf(id), 1);
      else drawIcon(ctx, o.icon ?? "", ib, ui.seedOf(id));
      tx += 34;
    }
    drawText(ctx, o.title, tx, centerY(head) + 1, { size: 22, color: COLOR.text, bold: true, maxWidth: head.w - (tx - head.x) - 16 }, ui.dpr);
    top = head.y + head.h;
  }
  ui.hittable = o.open;
  ui.push(r);
  return { x: r.x + KIT.padPanel, y: top, w: r.w - KIT.padPanel * 2, h: r.y + r.h - KIT.padPanelY - top };
}

export function endModal(ui: Ui): void {
  ui.pop();
  ui.ctx.restore();
  ui.endLayer();
}
