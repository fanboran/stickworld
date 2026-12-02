/* 供料接线（组织间保底预留）的视图契约。
   面板只负责把"哪样料 ← 谁供 · 留多少"摆成可点的行；预留怎么落进模拟全在 core/org/wires.ts。 */

import type { ItemId } from '../../core/catalog/items';
import type { OrgTplId } from '../../core/catalog/orgs';

/** 组织卡上的一条进料（未接时 summary 为空串） */
export interface WireRow {
  item: ItemId;
  /** 料名 */
  label: string;
  /** "木材 ← 锯木坊 · 留 20"；未接为空串 */
  summary: string;
  done: boolean;
}

export interface WireSheet {
  org: number;
  tpl: OrgTplId;
  /** 抽屉标题："锯木坊 · 供料接线" */
  title: string;
  /** 正在编辑的料 */
  item: ItemId;
  /** 这株吃得到的料，各带现状（切料用） */
  items: { id: ItemId; name: string; summary: string; done: boolean }[];
  /** 这样料的候选供货方：子树产物含这样料的在册组织 */
  suppliers: { id: number; name: string }[];
  /** 当前接线的供货方与预留；没接为空 */
  from: number | null;
  keep: number | null;
  keeps: readonly number[];
}
