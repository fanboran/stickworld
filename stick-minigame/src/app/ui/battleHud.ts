/* 战斗演出的界面层——只画顶上一条战况（标题、双方兵力）与右下角跳过；不画城镇 HUD。
   文字只留名称、数字与操作后果：怎么打交给画面，打完看战报。 */

import { COLOR } from '@/render/tokens';
import type { Ui } from '@/ui/core/ui';
import { drawText } from '@/ui/draw/text';
import { KIT } from '@/ui/draw/theme';
import { sketchBox } from '@/ui/draw/sketch';
import type { BattleHud } from '../ports';

export function drawBattleHud(ui: Ui, hud: BattleHud, skip: () => void): void {
  const safe = ui.safe;
  const w = Math.min(300, safe.w - 48);
  const cx = safe.x + safe.w / 2;
  const plate = { x: cx - w / 2, y: safe.y + 8, w, h: 60 };
  sketchBox(ui, plate, 0x51ed3f2b, {
    fill: COLOR.windowBg,
    outline: COLOR.border,
    lineWidth: 1.1,
    radius: KIT.radius,
  });
  drawText(ui.ctx, hud.title, cx, plate.y + 26, { size: 17, color: COLOR.text, bold: true, align: 'center' }, ui.dpr);
  drawText(ui.ctx, `我方 ${hud.ours} · 敌方 ${hud.theirs}`, cx, plate.y + 46, { size: 12, color: COLOR.textDim, align: 'center' }, ui.dpr);

  const r = { x: safe.x + safe.w - 24 - 96, y: safe.y + safe.h - 24 - 40, w: 96, h: 40 };
  if (ui.button('battle.skip', r, '跳过', { hint: '直接看这一仗的结果' })) skip();
}
