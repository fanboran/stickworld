/* 规则与接线的数据契约——从 state/types 分出的一小块：条件/动作/供料订量。
   求值在 core/org/rules.ts 与 core/org/wires.ts；这里只定字段形状。 */

import type { ItemId } from '../catalog/items';

/* 规则条件：仓料低于／自家门口堆到／下游某组织某料低于／某岗缺员；'always'＝无条件。 */
export type RuleWhen =
  | { kind: 'stock'; item: ItemId; below: number }
  | { kind: 'out'; above: number }
  | { kind: 'lack'; org: number; item: ItemId; below: number }
  | { kind: 'vacancy'; slot: string }
  | 'always';
export type RuleAct = { kind: 'stop'; step: string } | { kind: 'boost'; step: string } | { kind: 'quota'; step: string; n: number };
export interface OrgRule { when: RuleWhen | null; act: RuleAct | null }

/** 供料接线：收货方给某样料向供货方订的保底预留（件）。仓库全城共用，接线保证的是「这份先别动」。 */
export interface OrgWire { item: ItemId; from: number; keep: number }
