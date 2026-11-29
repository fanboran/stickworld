/* 父组织门面——下辖子树的在岗/编制/停摆/产出汇总。
   组织是组合：父组织自己不另算一套，把各子槽占用者的数并起来是门面唯一的来源。
   这一层只读 queries（停摆判定）与 base（子树遍历），不反向被 queries 引用。 */

import type { ItemId } from '../catalog/items';
import { ORGS } from '../catalog/orgs';
import { TERRAIN } from '../catalog/terrain';
import type { GameState, Org } from '../state/types';
import { subtreeOrgs } from './base';
import { slotCap } from './ops';
import { QUIET, stallInfo } from './queries';

/** 父组织的汇报门面：下级组织的在岗/编制/停摆/产出一句话汇总。不含自己。 */
export interface OrgRollup {
  /** 下辖组织数（递归） */
  orgs: number;
  /** 下辖在岗人数 */
  on: number;
  /** 下辖编制坑位 */
  need: number;
  /** 下辖里卡住的组织数（歇线/等料让路/未驻建筑这类正常状态不算） */
  stalled: number;
  /** 自己＋下辖产什么（工序仓产出＋采集岗地形产出） */
  outputs: ItemId[];
}

/** 组织（含下辖）的产出并集——父组织的功能是子槽功能的并集，卡面要看得见。 */
export function orgOutputs(s: GameState, org: Org): ItemId[] {
  const out: ItemId[] = [];
  const add = (id: ItemId): void => {
    if (!out.includes(id)) out.push(id);
  };
  for (const o of [org, ...subtreeOrgs(s, org)]) {
    const def = ORGS[o.tpl];
    for (const st of def.steps ?? []) {
      for (const id of Object.keys(st.outCity ?? {})) add(id as ItemId);
    }
    for (const sl of def.slots) {
      if (!sl.terrain) continue;
      for (const id of TERRAIN[sl.terrain].products) add(id);
    }
  }
  return out;
}

export function orgRollup(s: GameState, org: Org): OrgRollup {
  const subs = subtreeOrgs(s, org);
  let on = 0;
  let need = 0;
  let stalled = 0;
  for (const o of subs) {
    for (const sl of ORGS[o.tpl]?.slots ?? []) {
      const seat = o.slots[sl.id];
      if (!seat) continue;
      on += seat.persons.length;
      need += slotCap(s, o, sl);
    }
    const info = stallInfo(s, o);
    if (info.some(i => !QUIET.includes(i))) stalled++;
  }
  return { orgs: subs.length, on, need, stalled, outputs: orgOutputs(s, org) };
}
