/* 组织链——成立一个组织要沿着哪条上级链走，以及此刻链上最靠前的那一环是什么状态。 */

import { ORGS, type OrgTplId } from '../catalog/orgs';
import type { GameState, Org } from '../state/types';
import { orgsOfTpl } from '../org/base';
import { createBlocked } from '../org/ops';
import { PARENT } from './chain';

export interface Link {
  tpl: OrgTplId;
  state: 'ready' | 'running' | 'blocked';
  why: string;
  progress: number | null;
  host: Org | null;
}

/** 从最上层的待成立组织到它自己（聚落永远在，不算） */
export function chainOf(tpl: OrgTplId): OrgTplId[] {
  const out: OrgTplId[] = [];
  const seen = new Set<OrgTplId>();
  for (let t: OrgTplId | undefined = tpl; t && t !== 'hall' && !seen.has(t); t = PARENT[t]) {
    seen.add(t);
    out.unshift(t);
  }
  return out;
}

export function orgLink(s: GameState, tpl: OrgTplId): Link | null {
  for (const t of chainOf(tpl)) {
    if (orgsOfTpl(s, t).length) continue;
    const parent = PARENT[t] as OrgTplId;
    const host = orgsOfTpl(s, parent)[0] ?? null;
    if (!host) return { tpl: t, state: 'blocked', why: `先成立${ORGS[parent].name}`, progress: null, host };
    const slot = ORGS[t].host;
    const task = s.orgTasks.find(k => k.hostOrg === host.id && k.slot === slot);
    if (task) return { tpl: t, state: 'running', why: '', progress: task.prog / task.need, host };
    const why = createBlocked(s, host, slot, t);
    return { tpl: t, state: why ? 'blocked' : 'ready', why: why ?? '', progress: null, host };
  }
  return null;
}
