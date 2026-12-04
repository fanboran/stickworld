/* 供料接线编辑器——从组织卡的「供料接线」行进来的抽屉：先选料，再选供货方与预留档。
   选上即生效（默认留 20）；「撤掉」清掉这样料的接线。一切写状态都走 br.command({type:'org.wire'})；
   切料只是面板本地状态（br.wireItem），不下指令。 */

import { WIRE_DEFAULT_KEEP } from '@/core';
import { COLOR } from '@/render/tokens';
import type { Ui } from '@/ui/core/ui';
import type { Rect } from '@/ui/core/types';
import { drawText } from '@/ui/draw/text';
import { vflow } from '@/ui/layout/flow';
import type { WireSheet } from '@/view/contracts';
import type { SheetModel } from '../ports';
import type { Bridge } from '../shell';

type WireModel = Extract<SheetModel, { kind: 'wire' }>;

/** 接线编辑器的正文。paint=false 时只推排版，不登记命中 */
export function wireBody(ui: Ui, sheet: WireModel, br: Bridge, body: Rect, paint: boolean): number {
  const f = vflow({ x: 0, y: 6, w: body.w, h: 1e5 }, 4);
  const sh: WireSheet = sheet.sheet;
  const row = sh.items.find(i => i.id === sh.item);
  const sup = sh.suppliers.find(x => x.id === sh.from);

  const head = f.row(38);
  if (paint) {
    ui.label(head, row?.summary || (sup ? `${row?.name} ← ${sup.name}` : '先选供货方；选上即生效'), {
      size: 13,
      color: row?.summary ? COLOR.text : COLOR.textDim,
      maxLines: 2,
    });
  }

  /* ── 料：这株吃什么 ── */
  const itemHead = f.row(18);
  if (paint) drawText(ui.ctx, '料 · 这株吃什么', itemHead.x, itemHead.y + 14, { size: 12, color: COLOR.textDim, bold: true }, ui.dpr);
  for (let i = 0; i < sh.items.length; i++) {
    const it = sh.items[i];
    const r = f.row(34);
    if (!paint) continue;
    if (ui.row(`wire.i.${sh.org}.${i}`, r, {
      title: it.name,
      selected: it.id === sh.item,
      value: it.id === sh.item ? '✓' : it.done ? '已接' : '',
      hint: it.done ? `改${it.name}的接线：现在${it.summary}` : `给${it.name}接供货方与预留`,
    })) {
      br.wireItem(it.id);
    }
  }

  /* ── 供：谁来供 ── */
  const supHead = f.row(18);
  if (paint) drawText(ui.ctx, '供 · 谁来供', supHead.x, supHead.y + 14, { size: 12, color: COLOR.textDim, bold: true }, ui.dpr);
  if (!sh.suppliers.length) {
    const r = f.row(30);
    if (paint) ui.label(r, '城里还没有能供这样料的组织', { size: 12, color: COLOR.textDim, maxLines: 1 });
  }
  for (let i = 0; i < sh.suppliers.length; i++) {
    const sp = sh.suppliers[i];
    const r = f.row(34);
    if (!paint) continue;
    if (ui.row(`wire.s.${sh.org}.${i}`, r, {
      title: sp.name,
      selected: sp.id === sh.from,
      value: sp.id === sh.from ? '✓' : '',
      hint: `让${sp.name}供${row?.name ?? ''}；点一下即接上并保留一份`,
    })) {
      br.command({ type: 'org.wire', org: sh.org, item: sh.item, from: sp.id, keep: sh.keep ?? WIRE_DEFAULT_KEEP });
    }
  }

  /* ── 留：预留给收货方的保底 ── */
  if (sh.from !== null) {
    const keepHead = f.row(18);
    if (paint) drawText(ui.ctx, '留 · 别家先别动', keepHead.x, keepHead.y + 14, { size: 12, color: COLOR.textDim, bold: true }, ui.dpr);
    const kr = f.row(34);
    if (paint) {
      const idx = sh.keep === null ? -1 : sh.keeps.indexOf(sh.keep);
      const picked = ui.segmented('wire.k', kr, sh.keeps.map(n => `${n}件`), idx < 0 ? 0 : idx, {
        hint: '预留件数：别的组织（含供货方）取料时先扣掉这份，这株自己不受限',
      });
      if (idx >= 0 && picked !== idx) {
        br.command({ type: 'org.wire', org: sh.org, item: sh.item, from: sh.from, keep: sh.keeps[picked] });
      }
    }
  }

  if (sh.from !== null) {
    f.space(4);
    const cr = f.row(44);
    if (paint && ui.button('wire.clear', cr, '撤掉这条接线', {
      kind: 'danger',
      size: 13,
      hint: `撤掉${row?.name ?? ''}的预留：别的组织照常取用`,
    })) {
      br.command({ type: 'org.wire', org: sh.org, item: sh.item, from: sh.from, keep: null });
    }
  }
  return f.cursor;
}
