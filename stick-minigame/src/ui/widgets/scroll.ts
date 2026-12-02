/* ScrollView——纵向滚动视图：裁剪、跟手、惯性、越界阻尼、滚动条。
   用法：
     const s = ui.beginScroll("list", viewport);
     …子项按内容坐标画（y 从 0 起）…
     ui.endScroll(f.y);          // 报这一帧实际排出来的内容高度
   框架负责把这一层平移 -offset 并裁剪进视口；落在视口里的指针由滚动状态接管
   （core/input.ts），拖动超过阈值就滚动，否则照常算子项的点击。 */

import { COLOR } from "@/render/tokens";
import type { Ui } from "../core/ui";
import { Rect, intersect } from "../core/types";
import { ScrollState } from "../core/scroll";
import { rgba } from "../draw/color";
import { wavyLine } from "../draw/sketch";

/** 开一层滚动视图。contentH＝内容总高；不给（或给 0）就沿用上一帧的值，
    等子项排完在 endScroll 里报实数——立即模式下高度本来就是画出来才知道 */
export function beginScroll(ui: Ui, id: string, r: Rect, contentH = 0): ScrollState {
  const s = ui.remember(`scroll:${id}`, () => new ScrollState());
  if (contentH > 0) s.contentH = contentH;
  s.viewH = r.h;
  s.view = { x: r.x + ui.ox, y: r.y + ui.oy, w: r.w, h: r.h };
  s.update(ui.dt);
  // 视口自己也要可命中（手指落在行距上也得能滚）：登记时先把它标成「当前滚动视图」
  const outer = ui.scroll;
  ui.scroll = s;
  ui.hit(id, r);
  ui.scroll = outer;
  // 内容坐标 (0,0) 对齐视口左上角，再减去卷上去的偏移
  ui.push(r, r.x, r.y - s.snapped(ui.dpr));
  ui.scroll = s;
  return s;
}

/** 收滚动视图：还原层并把滚动条画在内容之上 */
export function endScroll(ui: Ui, contentH?: number): void {
  const s = ui.scroll;
  ui.pop();
  if (!s || !s.view) return;
  if (contentH !== undefined && contentH > 0) s.contentH = contentH;
  const v: Rect = s.view;
  // 视口比屏幕还小时（被上层裁掉一部分）滚动条跟着收
  const clip = ui.clip ? intersect(ui.clip, v) : v;
  if (!clip || s.bar <= 0.01 || s.max <= 0 || clip.h < 40) return;
  const len = Math.max(28, (clip.h * v.h) / s.contentH);
  const k = Math.max(0, Math.min(1, s.offset / s.max));
  const y = clip.y + 3 + (clip.h - len - 6) * k;
  const x = clip.x + clip.w - 4;
  wavyLine(ui.ctx, x, y + 2, x, y + len - 2, ui.seedOf(`sb:${v.y | 0}`), rgba(COLOR.text, 0.55 * s.bar), 3, 0.5);
}
