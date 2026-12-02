/* 抽屉里的小节标题——正文各段共用：左端标题、右端一句补充。 */

import { COLOR } from '@/render/tokens';
import type { Ui } from '@/ui/core/ui';
import { drawText } from '@/ui/draw/text';
import { KIT } from '@/ui/draw/theme';
import type { VFlow } from '@/ui/layout/flow';

export function section(ui: Ui, f: VFlow, title: string, note: string, paint: boolean): void {
  const r = f.row(28);
  if (!paint) return;
  ui.label(r, title, { size: KIT.text.section, color: COLOR.textDim, bold: true });
  if (note) drawText(ui.ctx, note, r.x + r.w, r.y + r.h / 2, { size: 12, color: COLOR.textDim, align: 'right', maxWidth: r.w * 0.55 }, ui.dpr);
}
