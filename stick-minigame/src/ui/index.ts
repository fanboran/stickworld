/* Canvas 2D 自研 UI 框架——统一出口。竖屏触屏优先，为微信/抖音小游戏（没有 DOM）而生，
   全部界面画在 Canvas 上，Web 端同源验证。

   用法速览：
     const view = mountUi(root, { w, h });              // Web 端：建画布 + 接 Pointer Events
     const ui = view.ui;
     opts.onFrame((_dt, t) => {
       drawWorld(ui.ctx);                                 // 世界画面与界面共用一张画布
       ui.begin(t);
       …ui.panel / ui.button / ui.row / ui.beginScroll …   // 声明式：每帧照常调用，返回值即交互结果
       ui.end();
     });
   小游戏平台：不用 mountUi，自己建 Ui({ ctx, w, h, dpr, safe }) 并用 wx.onTouchStart 接 ui.pointerDown。

   分层：core（内核/输入/滚动物理/动效）→ draw（手绘/文字/图标/字形）→ widgets（控件）→ layout。
   依赖只许自上而下；内核不认识 DOM。 */

import { Ui } from "./core/ui";
import { ScrollState } from "./core/scroll";
import { mountUi, type DomMountOpts, type DomView } from "./core/dom";
import { type Align, type Pt, type Rect, rect, inset, offsetRect, contains, intersect, shrinkY, clamp, lerp } from "./core/types";
import { type SafeInsets, type PointerState, type PointerKind, type HitEntry } from "./core/frame";
import { SLOP, type LongPress } from "./core/input";
import { GAP, KIT, fontForHeight, hitRect, type Gap } from "./draw/theme";
import { iconStatus, registerVectorIcon, setIconLoader, type IconImage, type IconLoader, type VectorIcon } from "./draw/icons";
import { drawGlyph, type GlyphName } from "./draw/glyphs";
import { sketchBox, wavyLine, sketchCircle } from "./draw/sketch";
import { drawText, drawLines, measure, wrapLines, clipText, type TextStyle } from "./draw/text";
import { type ButtonKind, type ButtonOpts, type IconButtonOpts } from "./widgets/button";
import { type ToggleOpts, type SegOpts, type TabSpec } from "./widgets/selects";
import { type PanelOpts, type SheetOpts, type ModalOpts } from "./widgets/panel";
import { type RowOpts, type Tone } from "./widgets/row";
import { type BarOpts, type ChipOpts, type LabelOpts } from "./widgets/misc";
import { type ToastKind, type HintOpts } from "./widgets/overlay";
import { type StepperOpts, type JoyOpts, type JoyOut } from "./widgets/inputs";
import { VFlow, columns, splitCol, splitRow, stackHeight, vflow } from "./layout/flow";

export {
  Ui,
  ScrollState,
  mountUi,
  rect,
  inset,
  offsetRect,
  contains,
  intersect,
  shrinkY,
  clamp,
  lerp,
  SLOP,
  GAP,
  KIT,
  fontForHeight,
  hitRect,
  iconStatus,
  registerVectorIcon,
  setIconLoader,
  drawGlyph,
  sketchBox,
  wavyLine,
  sketchCircle,
  drawText,
  drawLines,
  measure,
  wrapLines,
  clipText,
  VFlow,
  columns,
  splitCol,
  splitRow,
  stackHeight,
  vflow,
};

export type {
  Align,
  Pt,
  Rect,
  SafeInsets,
  PointerState,
  PointerKind,
  HitEntry,
  LongPress,
  Gap,
  IconImage,
  IconLoader,
  VectorIcon,
  GlyphName,
  TextStyle,
  ButtonKind,
  ButtonOpts,
  IconButtonOpts,
  ToggleOpts,
  SegOpts,
  TabSpec,
  PanelOpts,
  SheetOpts,
  ModalOpts,
  RowOpts,
  Tone,
  BarOpts,
  ChipOpts,
  LabelOpts,
  ToastKind,
  HintOpts,
  StepperOpts,
  JoyOpts,
  JoyOut,
  DomMountOpts,
  DomView,
};
