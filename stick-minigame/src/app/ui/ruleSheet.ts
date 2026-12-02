/* 规则编辑器——从组织卡的规则位点进来的抽屉：先选"则"（停线/增产/配额落在哪道工序），
   再选"当"（仓里料低于/自家门口堆积/岗位缺员/下游缺料；缺省始终）。动作一选上规则就生效，条件可以之后再收紧。
   一切写状态都走 br.command({type:'org.rule'})；这里只摆可点的行与当前选中态。 */

import { QUOTA_LEVELS, type RuleWhen } from '@/core';
import { COLOR } from '@/render/tokens';
import type { Ui } from '@/ui/core/ui';
import type { Rect } from '@/ui/core/types';
import { drawText } from '@/ui/draw/text';
import { vflow } from '@/ui/layout/flow';
import type { RuleSheet } from '@/view/contracts';
import type { SheetModel } from '../ports';
import type { Bridge } from '../shell';

type RuleModel = Extract<SheetModel, { kind: 'rule' }>;

const sameWhen = (a: RuleWhen | null, b: RuleWhen): boolean => {
  if (a === b) return true;
  if (!a || typeof a !== 'object' || typeof b !== 'object' || a.kind !== b.kind) return false;
  if (a.kind === 'stock' && b.kind === 'stock') return a.item === b.item && a.below === b.below;
  if (a.kind === 'out' && b.kind === 'out') return a.above === b.above;
  if (a.kind === 'lack' && b.kind === 'lack') return a.org === b.org && a.item === b.item && a.below === b.below;
  if (a.kind === 'vacancy' && b.kind === 'vacancy') return a.slot === b.slot;
  return false;
};

/** 规则编辑器的正文。paint=false 时只推排版，不登记命中 */
export function ruleBody(ui: Ui, sheet: RuleModel, br: Bridge, body: Rect, paint: boolean): number {
  const f = vflow({ x: 0, y: 6, w: body.w, h: 1e5 }, 4);
  const sh: RuleSheet = sheet.sheet;

  const head = f.row(38);
  if (paint) {
    ui.label(head, sh.summary || '先选动作；选上即生效', {
      size: 13,
      color: sh.summary ? COLOR.text : COLOR.textDim,
      maxLines: 2,
    });
  }

  /* ── 则：动作 ── */
  const actHead = f.row(18);
  if (paint) drawText(ui.ctx, '则 · 对哪道工序', actHead.x, actHead.y + 14, { size: 12, color: COLOR.textDim, bold: true }, ui.dpr);
  const kr = f.row(34);
  if (paint) {
    const idx = sh.kinds.findIndex(k => k.id === sheet.kindSel);
    const picked = ui.segmented('rule.kind', kr, sh.kinds.map(k => k.label), Math.max(0, idx), {
      hint: '停线：这道工序不转；增产：分到更多工时；配额：产物到线就歇这道工序',
    });
    const k = sh.kinds[picked];
    if (k && k.id !== sheet.kindSel) br.ruleKind(k.id);
  }
  // 配额只管有仓产出的工序：给熔炼/淬火这类只产厂内半成品的工序定额，规则永远不会触发。
  // 已经存着的配额若正好落在这类工序上（旧档）仍然留一行，免得玩家看不到它在哪
  const quotaOnly = sheet.kindSel === 'quota';
  const steps = quotaOnly
    ? sh.steps.filter(st => st.out || (sh.act?.kind === 'quota' && sh.act.step === st.id))
    : sh.steps;
  for (let i = 0; i < steps.length; i++) {
    const st = steps[i];
    const r = f.row(36);
    if (!paint) continue;
    const sel = sh.act?.step === st.id && sh.act.kind === sheet.kindSel;
    if (ui.row(`rule.s.${sh.org}.${i}`, r, {
      title: st.name,
      selected: sel,
      value: sel ? '✓' : '',
      hint: sheet.kindSel === 'quota'
        ? `给${st.name}定产物配额：仓里产物到线就歇这道工序`
        : sheet.kindSel === 'boost'
          ? `${st.name}分到双倍工时（同株其它工序按原权重分）`
          : `${st.name}停线：省下的人手与料让给同株其它工序`,
    })) {
      const act = sheet.kindSel === 'quota'
        ? {
          kind: 'quota' as const,
          step: st.id,
          // 新落一档配额用标准档里最紧的 10；已在这道工序上的自定义档位沿用原值
          n: sh.act?.kind === 'quota' && sh.act.step === st.id ? sh.act.n : QUOTA_LEVELS[0],
        }
        : { kind: sheet.kindSel, step: st.id };
      br.command({ type: 'org.rule', org: sh.org, index: sh.index, act });
    }
  }
  if (sheet.kindSel === 'quota' && sh.act?.kind === 'quota') {
    const qr = f.row(34);
    if (paint) {
      const idx = sh.quotaLevels.indexOf(sh.act.n);
      const picked = ui.segmented('rule.q', qr, sh.quotaLevels.map(n => `${n}件`), idx < 0 ? 0 : idx, {
        hint: '只按仓里算：产物到线就歇，降下去自动复工（门口在途不算，由运输队收）',
      });
      // idx＜0＝自定义档位没列进候选（旧档/手改档）：显示回落第一档只是兜底，
      // 不能因此把存档里的配额静默改写成第一档；玩家真点了一档才派指令
      if (idx >= 0 && picked !== idx) {
        br.command({ type: 'org.rule', org: sh.org, index: sh.index, act: { kind: 'quota', step: sh.act.step, n: sh.quotaLevels[picked] } });
      }
    }
  }

  /* ── 当：条件 ── */
  const condHead = f.row(18);
  if (paint) drawText(ui.ctx, '当 · 触发条件', condHead.x, condHead.y + 14, { size: 12, color: COLOR.textDim, bold: true }, ui.dpr);
  for (let i = 0; i < sh.conds.length; i++) {
    const c = sh.conds[i];
    const r = f.row(34);
    if (!paint) continue;
    if (ui.row(`rule.c.${sh.org}.${i}`, r, {
      title: c.label,
      selected: sameWhen(sh.when, c.when),
      value: sameWhen(sh.when, c.when) ? '✓' : '',
      hint: c.when === 'always' ? '无条件：这条规则一直生效' : '这个条件成立时，动作才生效',
    })) {
      br.command({ type: 'org.rule', org: sh.org, index: sh.index, when: c.when });
    }
  }

  if (sh.when !== null || sh.act !== null) {
    f.space(4);
    const cr = f.row(44);
    if (paint && ui.button('rule.clear', cr, '清空这个规则位', { kind: 'danger', size: 13, hint: '这一位回到空位：条件与动作一并撤掉' })) {
      br.command({ type: 'org.rule', org: sh.org, index: sh.index, when: null, act: null });
    }
  }
  return f.cursor;
}
