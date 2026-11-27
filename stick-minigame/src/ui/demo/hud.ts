/* 常驻件——顶部资源条、呈报芯片、底部页签栏，以及不压大面板的「城镇」页。
   常驻件一律落在 ui.safe 里；窄屏（320 宽）时资源条自动降档：小字小图 → 人口只报人数。 */

import { COLOR } from "@/render/tokens";
import type { Ui } from "../core/ui";
import { Rect, centerX, centerY, inset } from "../core/types";
import { drawIcon, drawGlyphIn } from "../draw/icons";
import { drawText, measure } from "../draw/text";
import { KIT } from "../draw/theme";
import { chipWidth } from "../widgets/misc";
import { RES, TABS, note, type DemoState } from "./state";

const speedLabel = (s: DemoState): string => (s.speed === 0 ? "暂停" : `×${s.speed}`);

/** 顶部资源条：原木 / 铁矿 / 农作物 / 人口 / 倍速 / 齿轮。资源格长按或点一下弹说明气泡 */
export function drawTopBar(ui: Ui, s: DemoState): void {
  const r = { x: ui.safe.x, y: ui.safe.y, w: ui.safe.w, h: KIT.topBar };
  ui.panel(r, { tone: "light" });
  const ctx = ui.ctx;
  const cy = centerY(r);
  const gearW = 44;
  let x = r.x + 4;
  const right = r.x + r.w - 4 - gearW;
  // 三档适配：标准 → 小字小图 → 人口只报人数
  let icon = 22;
  let size = 17;
  let gap = 8;
  let short = false;
  const value = (v: string): string => (short ? v.split("/")[0] : v);
  // 每格自然宽度；不足触控下限的补到 44
  const cellW = (v: string): number => Math.max(44, icon + 5 + measure(ctx, value(v), size, true));
  const need = (): number =>
    RES.reduce((a, c) => a + cellW(c.value), 0) + 18 + 4 + measure(ctx, speedLabel(s), size, true) + 20 + gap * RES.length;
  if (need() > right - x) {
    icon = 20;
    size = 15;
    gap = 4;
  }
  if (need() > right - x) short = true;
  if (need() > right - x) gap = 2;

  for (const c of RES) {
    const v = value(c.value);
    const cell = { x, y: r.y + 2, w: cellW(c.value), h: r.h - 4 };
    drawIcon(ctx, c.icon, { x, y: cy - icon / 2, w: icon, h: icon }, ui.seedOf(c.id));
    drawText(ctx, v, x + icon + 5, cy + 0.5, { size, color: COLOR.text, bold: true }, ui.dpr);
    ui.hit(c.id, hitRect44(cell), { hint: c.hint, onTap: () => ui.toggleBubble(c.id, c.hint, cell) });
    x += cell.w + gap;
  }
  const sw = 18 + 4 + measure(ctx, speedLabel(s), size, true) + 20;
  if (ui.button("hud.speed", { x, y: cy - 20, w: sw, h: 40 }, speedLabel(s), { glyph: s.speed === 0 ? "pause" : "fast", size, hint: "倍速是时间流速，不是产量乘数。点一下换挡：×1 → ×2 → ×3 → 暂停。" })) {
    s.speed = (s.speed + 1) % 4;
    note(s, `speed:${s.speed}`);
  }
  x += sw + gap;
  if (ui.iconButton("hud.gear", { x: right, y: cy - 22, w: 44, h: 44 }, "齿轮", { size: 0.62, hint: "设置：音乐、音效、震动、画质、账号与存档、健康忠告。" })) {
    s.sheet = true;
    note(s, "gear");
  }
}

/** 纵向不足 44 的命中区对称外扩到 44 */
function hitRect44(r: Rect): Rect {
  const pad = Math.max(0, (44 - r.h) / 2);
  return { x: r.x, y: r.y - pad, w: r.w, h: r.h + pad * 2 };
}

const CHIPS = [
  { id: "chip.forge", text: "锻造坊缺原料", icon: "铁砧", focus: 4, hint: "锻造坊的铁矿是 0，淬火件开不了工。点芯片直达锻造坊的组织卡。" },
  { id: "chip.carp", text: "木板快到库存线", icon: "木锯", focus: 3, hint: "木工房的木板快压过库存线，按需生产到线就歇。" },
];

/** 呈报芯片行：点芯片切到组织页并高亮出问题的那张卡。返回这一行的底边 y */
export function drawChips(ui: Ui, s: DemoState): number {
  const y = ui.safe.y + KIT.topBar + 8;
  let x = ui.safe.x;
  for (const d of CHIPS) {
    const w = chipWidth(ui, d.text, true);
    if (x + w > ui.safe.x + ui.safe.w) break;
    if (ui.chip(d.id, { x, y, w, h: 44 }, { text: d.text, icon: d.icon, hint: d.hint })) {
      s.tab = 1;
      s.focus = d.focus;
      s.flash = 2.2;
      note(s, d.id);
    }
    x += w + 8;
  }
  return y + 44;
}

/** 底部页签栏 */
export function drawTabBar(ui: Ui, s: DemoState): void {
  const r = { x: ui.safe.x, y: ui.safe.y + ui.safe.h - KIT.tabBar, w: ui.safe.w, h: KIT.tabBar };
  const next = ui.tabBar("tabs", r, TABS, s.tab);
  if (next !== s.tab) {
    note(s, `tab:${next}`);
    s.flash = 0;
  }
  s.tab = next;
}

/** 城镇页：街景之上只浮一条施工队列和一行操作提示，不压大面板 */
export function drawTownPage(ui: Ui, top: number, bottom: number): void {
  const ctx = ui.ctx;
  const q = { x: ui.safe.x, y: top + 8, w: ui.safe.w, h: 70 };
  ui.panel(q, { tone: "light", id: "queue" });
  const body = inset(q, 12, 8);
  // 第一行：当前单 + 排队数
  const l1 = body.y + 11;
  drawIcon(ctx, "房屋", { x: body.x, y: l1 - 11, w: 22, h: 22 }, ui.seedOf("queue.icon"));
  drawText(ctx, "施工队列 · 民居扩建", body.x + 28, l1, { size: KIT.text.section, color: COLOR.text, bold: true, maxWidth: body.w - 70 }, ui.dpr);
  drawText(ctx, "排队 2", body.x + body.w, l1, { size: KIT.text.tab, color: COLOR.textDim, align: "right" }, ui.dpr);
  // 第二行：在跑环节的进度 + 等料提醒（警告走语义黄，不占琥珀）
  const l2 = body.y + 39;
  let rx = body.x + body.w;
  drawText(ctx, "缺铁钉 4", rx, l2 + 0.5, { size: KIT.text.tab, color: COLOR.warn, align: "right" }, ui.dpr);
  rx -= measure(ctx, "缺铁钉 4", KIT.text.tab) + 6;
  drawGlyphIn(ctx, "warn", { x: rx - 15, y: l2 - 7.5, w: 15, h: 15 }, COLOR.warn, ui.seedOf("queue.warn"), 1);
  rx -= 15 + 10;
  drawText(ctx, "62%", rx, l2, { size: KIT.text.chip, color: COLOR.text, bold: true, align: "right" }, ui.dpr);
  rx -= measure(ctx, "62%", KIT.text.chip, true) + 10;
  ui.progressBar({ x: body.x, y: l2 - 7, w: Math.max(40, rx - body.x), h: KIT.barH }, 0.62, { id: "queue" });
  ui.hit("queue", q, {
    onTap: () => ui.toast("施工单：民居扩建 · 立架 62% · 等铁钉 4", "info"),
    hint: "施工是结构工作量制：每个环节有自己的料单与工作量，时长＝工作量÷作队出力。缺料就停工等料。",
  });

  const text = "点小人看个人卡 · 点建筑开详情 · 拖动平移 · 双指缩放";
  const hw = measure(ctx, text, KIT.text.tab) + 32;
  const pill = { x: centerX(ui.safe) - hw / 2, y: bottom - 34, w: hw, h: 34 };
  ui.panel(pill, { tone: "dark" });
  drawText(ctx, text, centerX(pill), centerY(pill) + 0.5, { size: KIT.text.tab, color: COLOR.textDim, align: "center" }, ui.dpr);
}
