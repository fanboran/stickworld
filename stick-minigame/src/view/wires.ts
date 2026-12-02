/* 供料接线的表现层模型——组织卡上一行汇总，以及接线抽屉里"料 → 供货方 → 预留档"的候选。
   预留语义与校验全在 core/org/wires.ts；这里只把"谁供谁、留多少"翻成可点的行。 */

import { ITEMS, type ItemId } from '../core/catalog/items';
import { WIRE_KEEPS, inputItemsOf, suppliersOf, wiresOf } from '../core/org/wires';
import type { GameState, Org } from '../core/state/types';
import type { WireRow, WireSheet } from './contracts';

const wireOf = (s: GameState, org: Org, item: ItemId) => wiresOf(org).find(w => w.item === item);

const wireText = (s: GameState, item: ItemId, from: number, keep: number): string =>
  `${ITEMS[item]?.name ?? item} ← ${s.orgs[from]?.name ?? '?'} · 留 ${keep}`;

/** 这株组织每样进料接没接（没有工序的组织返回空） */
export function wireRows(s: GameState, org: Org): WireRow[] {
  return inputItemsOf(org).map(item => {
    const w = wireOf(s, org, item);
    return {
      item,
      label: ITEMS[item]?.name ?? item,
      summary: w ? wireText(s, item, w.from, w.keep) : '',
      done: !!w,
    };
  });
}

/** 接线抽屉的数据；组织不在或没有进料返回 null */
export function wireSheet(s: GameState, orgId: number, item?: ItemId): WireSheet | null {
  const org = s.orgs[orgId];
  if (!org) return null;
  const rows = wireRows(s, org);
  if (!rows.length) return null;
  const pick = rows.find(r => r.item === item) ?? rows[0];
  const w = wireOf(s, org, pick.item);
  return {
    org: orgId,
    tpl: org.tpl,
    title: `${org.name} · 供料接线`,
    item: pick.item,
    items: rows.map(r => ({ id: r.item, name: r.label, summary: r.summary, done: r.done })),
    suppliers: suppliersOf(s, org, pick.item).map(o => ({ id: o.id, name: o.name })),
    from: w?.from ?? null,
    keep: w?.keep ?? null,
    // 自定义档（旧档/手改档）不在标准档里时补进候选，免得选中态落到第一档看起来像被改过
    keeps: w && !WIRE_KEEPS.includes(w.keep) ? [...WIRE_KEEPS, w.keep].sort((a, b) => a - b) : WIRE_KEEPS,
  };
}
