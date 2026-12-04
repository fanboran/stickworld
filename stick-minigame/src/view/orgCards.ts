/* 组织卡——一株组织在组织页上的样子：卡头、槽位、吞吐、策略、扩编/扩岗/托管。
   视图层只出纯数据，界面（app/ui/pages.ts）只画；组织页与建筑面板共用同一张卡。 */

import { ITEMS, type ItemId } from '../core/catalog/items';
import { ORGS } from '../core/catalog/orgs';
import { orgPanelsOf } from '../core/catalog/panels';
import { leadSlotId, liveOrgs, orgSlotDef, slotOrder } from '../core/org/base';
import { slotCap } from '../core/org/ops';
import { upgradePlan } from '../core/org/groups';
import { expandBlocked, shiftCost, SHIFT_MAX } from '../core/org/expand';
import { autoBlocked } from '../core/sim/autonomy';
import { orgThroughput } from '../core/org/throughput';
import { orgRollup } from '../core/org/rollup';
import { stallInfo } from '../core/org/queries';
import { personById } from '../core/org/people';
import type { GameState, Org } from '../core/state/types';
import type { OrgCard, PersonCard, SlotRow } from './contracts';
import { bill } from './bill';
import { ruleRows } from './rules';
import { wireRows } from './wires';

const card = (s: GameState, pid: number): PersonCard | null => {
  const p = personById(s, pid);
  if (!p) return null;
  return {
    id: p.id,
    name: p.name || '村民',
    injured: p.injured,
    attr: { ...p.attr },
    idle: p.org === 0,
  };
};

/** 吞吐一行：料名＋每时量，最多三样，多了省略 */
export const flowText = (bill: Partial<Record<ItemId, number>>): string =>
  Object.entries(bill)
    .filter(([, n]) => (n ?? 0) > 0.005)
    .slice(0, 3)
    .map(([id, n]) => `${ITEMS[id as ItemId]?.name ?? id} ${(n ?? 0).toFixed(1)}`)
    .join(' · ');

export const orgCard = (s: GameState, org: Org): OrgCard => {
  const roll = orgRollup(s, org);
  const tp = orgThroughput(s, org);
  const leadSeat = org.slots[leadSlotId(org)];
  const leadPid = leadSeat?.persons[0];
  return {
    id: org.id,
    name: org.name,
    tpl: org.tpl,
    tplName: ORGS[org.tpl]?.name ?? '',
    desc: ORGS[org.tpl]?.desc ?? '',
    parent: org.hostOrg,
    lead: leadPid ? (personById(s, leadPid)?.name ?? '') : '',
    homeless: !org.bldg && !!ORGS[org.tpl]?.bldg,
    home: org.bldg ? `${org.bldg.b}#${org.bldg.idx}` : '',
    flow: tp.steps.length
      ? {
        input: flowText(tp.inPerHour),
        output: flowText(tp.outPerHour),
        bind: tp.binding?.detail ?? '',
        // target（库存/配额到线）与 rule（规则停线）都是"歇着"，不是故障
        quiet: !tp.binding || tp.binding.bind === 'target' || tp.binding.bind === 'rule',
      }
      : null,
    slots: slotOrder(org).flatMap((id): SlotRow[] => {
      const seat = org.slots[id];
      const def = orgSlotDef(org, id);
      if (!seat || !def) return [];
      return [{
        id,
        name: def.name,
        desc: def.role,
        kind: def.pos,
        on: seat.persons.length,
        cap: slotCap(s, org, def),
        persons: seat.persons.flatMap(pid => {
          const c = card(s, pid);
          return c ? [c] : [];
        }),
        inst: seat.inst && s.orgs[seat.inst] ? { id: seat.inst, name: s.orgs[seat.inst].name } : null,
        lead: leadSlotId(org) === id,
      }];
    }),
    stalls: stallInfo(s, org),
    panels: orgPanelsOf(org.tpl).map(p => ({
      key: p.key,
      label: p.label,
      value: String(org.settings[p.key] ?? p.choices[0]?.name ?? ''),
      options: p.choices.map(c => c.name),
      hint: `${p.label}：${p.choices.map(c => `${c.name}（${c.tip}）`).join('；')}。点一下换下一项。`,
    })),
    rules: ruleRows(s, org),
    wires: wireRows(s, org),
    sub: { orgs: roll.orgs, on: roll.on, need: roll.need, stalled: roll.stalled },
    outputs: roll.outputs,
    upgrade: (() => {
      const up = upgradePlan(s, org);
      return up ? { tpl: up.tpl, name: up.name, why: up.why } : null;
    })(),
    expand: (() => {
      if (org.hall || ORGS[org.tpl]?.middle || !ORGS[org.tpl]?.slots.some(sl => sl.step !== undefined || sl.homog)) return null;
      return { lv: org.capLv ?? 0, max: SHIFT_MAX, cost: bill(s, shiftCost(org)), why: expandBlocked(s, org) ?? '' };
    })(),
    auto: org.hall ? null : { on: org.auto === true, can: autoBlocked(s, org) === null, why: autoBlocked(s, org) ?? '' },
  };
};

export function orgCards(s: GameState, first?: number): OrgCard[] {
  const cards = liveOrgs(s).map(o => orgCard(s, o));
  if (first !== undefined) {
    const i = cards.findIndex(c => c.id === first);
    if (i > 0) cards.unshift(cards.splice(i, 1)[0]);
  }
  return cards;
}
