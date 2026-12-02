/* Ui——界面上下文，游戏代码唯一需要握住的入口。继承内核（帧、裁剪栈、命中表、种子、状态表），
   在上面接四样东西：
   - 指针语义（core/input.ts）：按下、点击、长按、拖动、滚动接管；
   - 层（beginLayer/endLayer）：遮罩/抽屉/模态的命中层级；
   - 动效（core/anim.ts）：按 id 记进度的过渡与趋近；
   - 控件（widgets/）：这里只是一行行转发，实现各在各的文件。

   一帧的写法：
     ui.begin(t);                       // 世界画面已画在同一张画布上
     ui.panel(r, { title: "锻造坊" });
     if (ui.button("forge", b, "筹建", { kind: "primary" })) …;
     ui.end();                          // 配平栈，画 Toast/气泡
   不认识 DOM：Web 端的画布与 Pointer Events 在 dom.ts 里适配，小游戏端由平台层适配。 */

import { FrameOptions, PointerState, UiFrame, type PointerKind } from "./frame";
import { approachKey, transition } from "./anim";
import { isDown, isHeld, pointerCancel, pointerDown, pointerMove, pointerUp, tickPointers, type LongPress } from "./input";
import { Pt, Rect, contains } from "./types";
import { ScrollState } from "./scroll";
import { wrapLines, measure } from "../draw/text";
import { drawGlyphIn, drawIcon, pendingIcons } from "../draw/icons";
import type { GlyphName } from "../draw/glyphs";
import { button, iconButton, type ButtonOpts, type IconButtonOpts } from "../widgets/button";
import { segmented, tabBar, toggle, type SegOpts, type TabSpec, type ToggleOpts } from "../widgets/selects";
import { beginModal, beginSheet, endModal, endSheet, panel, type ModalOpts, type PanelOpts, type SheetOpts } from "../widgets/panel";
import { beginScroll, endScroll } from "../widgets/scroll";
import { row, type RowOpts } from "../widgets/row";
import { badge, chip, label, progressBar, separator, type BarOpts, type ChipOpts, type LabelOpts } from "../widgets/misc";
import {
  attachOverlays,
  bubbleOpen,
  hideToast,
  closeBubble,
  hint,
  showBubble,
  toast,
  toastText,
  toggleBubble,
  type HintOpts,
  type ToastKind,
} from "../widgets/overlay";
import { joystick, stepper, type JoyOpts, type JoyOut, type StepperOpts } from "../widgets/inputs";

export class Ui extends UiFrame {
  /** 活动指针：触屏每根手指一个 id，鼠标恒为同一个 id */
  readonly pointers = new Map<number, PointerState>();
  /** 本帧待领取的点击：pointerup 判定成立后入列，控件调用时领走，收帧清空 */
  readonly clicks = new Set<string>();
  /** 本帧成立的长按（开帧时登记，说明气泡在这里接走） */
  readonly longPresses: LongPress[] = [];
  /** 长按判定时长（秒） */
  longPressTime = 0.5;
  /** 鼠标位置；触屏不产生悬停 */
  mouse: Pt | null = null;
  mouseInside = false;
  hoverId: string | null = null;
  /** 提示条中心的屏幕 y；null＝屏幕上方约三分之一处。画面上方另有横幅、说明胶囊时由使用方挪开 */
  toastAnchorY: number | null = null;
  /** 本帧的顶层覆盖件（收帧时最后画） */
  readonly overlays: Array<() => void> = [];
  /** 常驻的收尾回调（Toast 与气泡挂在这里） */
  readonly hooks: Array<() => void> = [];
  /** 长按说明的出口：由 overlay 模块接上（弹气泡） */
  onHint: ((id: string, text: string, anchor: Rect) => void) | null = null;
  private depth = 0;

  constructor(o: FrameOptions) {
    super(o);
    attachOverlays(this);
  }

  /** 开帧。t＝绝对秒（由平台层的帧回调给出；冻结时间即可复现画面） */
  begin(t: number): void {
    super.begin(t);
    this.overlays.length = 0;
    tickPointers(this);
    for (const lp of this.longPresses) this.onHint?.(lp.id, lp.text, lp.anchor);
    this.hoverId = this.mouse && this.mouseInside ? (this.pick(this.mouse.x, this.mouse.y)?.id ?? null) : null;
  }

  /** 收帧：先配平栈（覆盖件画在屏幕坐标上），再画覆盖件，最后清点击 */
  end(): void {
    super.end();
    for (const f of this.overlays) f();
    for (const f of this.hooks) f();
    this.overlays.length = 0;
    this.clicks.clear();
    this.longPresses.length = 0;
  }

  // ───────────── 输入 ─────────────

  /** 指针按下。返回 true＝界面接住了，平台层别再交给游戏世界 */
  pointerDown(id: number, x: number, y: number, kind: PointerKind = "touch"): boolean {
    if (kind === "mouse") this.mouseInside = true;
    return pointerDown(this, id, x, y, kind);
  }

  pointerMove(id: number, x: number, y: number, kind?: PointerKind): boolean {
    return pointerMove(this, id, x, y, kind);
  }

  pointerUp(id: number, x: number, y: number): void {
    pointerUp(this, id, x, y);
  }

  pointerCancel(id: number): void {
    pointerCancel(this, id);
  }

  /** 诊断：当前按着的指针各自压着谁（测试与调试用） */
  debugPointers(): Array<{ id: number; kind: string; target: string | null; moved: boolean }> {
    return [...this.pointers.values()].map(p => ({ id: p.id, kind: p.kind, target: p.target?.id ?? null, moved: p.moved }));
  }

  /** 诊断：某屏幕点此刻压着哪些登记项（从上层到下层） */
  debugHitsAt(x: number, y: number): string[] {
    return this.prevHits.filter(e => contains(e.rect, x, y) && (!e.clip || contains(e.clip, x, y))).map(e => e.id);
  }

  /** 钉住/放开沸腾：钉住后手绘扰动不再重掷，时间只驱动动效（自检冻结模式用） */
  pinBoil(pinned: boolean): void {
    this.boilPinned = pinned;
  }

  /** 鼠标离开了画布 */
  pointerLeave(): void {
    this.mouseInside = false;
    this.hoverId = null;
  }

  /** 该控件此刻被按着 */
  isDown(id: string): boolean {
    return isDown(this, id);
  }

  /** 该控件正被手指拖着 */
  isHeld(id: string): boolean {
    return isHeld(this, id);
  }

  /** 鼠标悬停（仅桌面端） */
  isHovered(id: string): boolean {
    return this.hoverId === id;
  }

  /** 领走一次点击：这一帧该控件被点中则返回 true（每帧至多一次） */
  takeClick(id: string): boolean {
    return this.clicks.delete(id);
  }

  /** 领走一次长按（控件要自定义长按行为时用；说明气泡不经过这里） */
  takeLongPress(id: string): LongPress | null {
    const i = this.longPresses.findIndex(l => l.id === id);
    return i < 0 ? null : this.longPresses.splice(i, 1)[0];
  }

  // ───────────── 层 ─────────────

  /** 开一层（抽屉/模态）：先登记一块整屏遮罩——下面的控件从此点不到；点在遮罩上回调 onOutside */
  beginLayer(onOutside?: (p: PointerState) => void): void {
    this.hit(`#layer${this.depth}`, this.root, { onTap: onOutside });
    this.depth++;
  }

  endLayer(): void {
    this.depth = Math.max(0, this.depth - 1);
  }

  /** 收掉正在显示的 Toast（整页结算压上来时别让旧提示浮在上面） */
  clearToast(): void {
    hideToast(this);
  }

  // ───────────── 动效 ─────────────

  /** 定时过渡到 target（0..1），时长 dur 秒 */
  tween(id: string, target: number, dur: number): number {
    return transition(this, id, target, dur);
  }

  /** 指数趋近 */
  approach(id: string, target: number, rate: number): number {
    return approachKey(this, id, target, rate);
  }

  // ───────────── 绘制原语 ─────────────

  /** 画图标（PNG 成品，缺图回退矢量占位） */
  icon(name: string, r: Rect, alpha = 1): void {
    drawIcon(this.ctx, name, r, this.seedOf(`icon:${name}:${r.x | 0},${r.y | 0}`), alpha);
  }

  /** 画矢量字形（占矩形的 fill 比例） */
  glyph(g: GlyphName, r: Rect, color: string, fill = 1): void {
    drawGlyphIn(this.ctx, g, r, color, this.seedOf(`glyph:${g}:${r.x | 0},${r.y | 0}`), fill);
  }

  /** 还在加载中的图标个数 */
  pendingIcons(): number {
    return pendingIcons();
  }

  /** 测宽（缓存） */
  measure(text: string, size: number, bold = false): number {
    return measure(this.ctx, text, size, bold);
  }

  /** 折行 */
  wrap(text: string, size: number, maxWidth: number, bold = false, maxLines = 99): string[] {
    return wrapLines(this.ctx, text, size, maxWidth, bold, maxLines);
  }

  // ───────────── 控件（转发，实现在 widgets/） ─────────────

  /** 按钮：返回这一帧是否被点中 */
  button(id: string, r: Rect, text: string, o: ButtonOpts = {}): boolean {
    return button(this, id, r, text, o);
  }

  /** 纯图标方钮；face 是字形名或图标母题名 */
  iconButton(id: string, r: Rect, face: string, o: IconButtonOpts = {}): boolean {
    return iconButton(this, id, r, face, o);
  }

  /** 开关：返回这一帧之后的取值 */
  toggle(id: string, r: Rect, value?: boolean, o: ToggleOpts = {}): boolean {
    return toggle(this, id, r, value, o);
  }

  /** 单选段：返回选中的下标 */
  segmented(id: string, r: Rect, options: readonly string[], value?: number, o: SegOpts = {}): number {
    return segmented(this, id, r, options, value, o);
  }

  /** 页签栏：返回选中的下标 */
  tabBar(id: string, r: Rect, tabs: readonly TabSpec[], value?: number): number {
    return tabBar(this, id, r, tabs, value);
  }

  /** 面板：返回内容区 */
  panel(r: Rect, o: PanelOpts = {}): Rect {
    return panel(this, r, o);
  }

  /** 底部抽屉：返回内容区，完全关闭时为 null */
  beginSheet(id: string, o: SheetOpts): Rect | null {
    return beginSheet(this, id, o);
  }

  endSheet(): void {
    endSheet(this);
  }

  /** 模态对话框：返回内容区，完全关闭时为 null */
  beginModal(id: string, o: ModalOpts): Rect | null {
    return beginModal(this, id, o);
  }

  endModal(): void {
    endModal(this);
  }

  /** 滚动视图：子项按内容坐标画（y 从 0 起）；contentH 先给 0 则在 endScroll 报实数 */
  beginScroll(id: string, r: Rect, contentH = 0): ScrollState {
    return beginScroll(this, id, r, contentH);
  }

  endScroll(contentH?: number): void {
    endScroll(this, contentH);
  }

  /** 列表行：可点的行返回这一帧是否被点中 */
  row(id: string, r: Rect, o: RowOpts): boolean {
    return row(this, id, r, o);
  }

  progressBar(r: Rect, ratio: number, o: BarOpts = {}): void {
    progressBar(this, r, ratio, o);
  }

  /** 呈报芯片：返回这一帧是否被点中 */
  chip(id: string, r: Rect, o: ChipOpts): boolean {
    return chip(this, id, r, o);
  }

  badge(anchor: Rect, n?: number | true, color?: string): void {
    badge(this, anchor, n, color);
  }

  separator(r: Rect, color?: string): void {
    separator(this, r, color);
  }

  /** 标签：文字放进矩形（竖直居中，可多行，无交互） */
  label(r: Rect, text: string, o: LabelOpts = {}): void {
    label(this, r, text, o);
  }

  toast(text: string, kind: ToastKind = "info"): void {
    toast(this, text, kind);
  }

  /** 正在显示的 Toast 文案；没有返回 null */
  toastText(): string | null {
    return toastText(this);
  }

  /** 给一块区域挂说明（长按 / 右上角「i」），点击照常穿透 */
  hint(id: string, anchor: Rect, text: string, o: HintOpts = {}): boolean {
    return hint(this, id, anchor, text, o);
  }

  showBubble(id: string, text: string, anchor: Rect): void {
    showBubble(this, id, text, anchor);
  }

  closeBubble(): void {
    closeBubble(this);
  }

  toggleBubble(id: string, text: string, anchor: Rect): void {
    toggleBubble(this, id, text, anchor);
  }

  bubbleOpen(id?: string): boolean {
    return bubbleOpen(this, id);
  }

  /** 步进器：返回这一帧之后的取值 */
  stepper(id: string, r: Rect, value: number, o: StepperOpts = {}): number {
    return stepper(this, id, r, value, o);
  }

  /** 浮动摇杆：返回归一化向量 */
  joystick(id: string, zone: Rect, o: JoyOpts = {}): JoyOut {
    return joystick(this, id, zone, o);
  }
}
