/* 组织托管——编制够大、主管在岗的组织可以自己补必须岗：待业优先，没有待业就从本组织的富余岗抽人。
   这是"组织越复杂，自己处理得越多"的第一级：玩家不用每小时盯着每个必须岗，托管替他把人补上；
   扩岗、换设备、接单这些还是要玩家拍板。 */

import { ORGS } from '../catalog/orgs';
import type { GameState, Org } from '../state/types';
import { leadSlotId, liveOrgs, membersOf } from '../org/base';
import { idlePeople } from '../org/people';
import { putPerson, report, reqMet, slotRoom } from '../org/ops';
import type { TickCtx } from './ctx';

/** 托管每隔多少游戏时补一次人 */
export const AUTO_EVERY = 4;
/** 编制至少几人才能托管（太小连主管都养不起） */
export const AUTO_MIN_MEMBERS = 4;

/** 这株能不能开托管；不能时给原因。null＝能开 */
export function autoBlocked(s: GameState, org: Org): string | null {
  void s;
  if (org.hall) return '市政厅不托管';
  const lead = leadSlotId(org);
  if (!org.slots[lead]?.persons.length) return '主管岗空着';
  if (membersOf(org).length < AUTO_MIN_MEMBERS) return `编制太小：至少 ${AUTO_MIN_MEMBERS} 人`;
  return null;
}

/** 给一株托管组织补一个必须岗：待业者优先，其次从本组织的增益岗抽一个富余的人 */
function fillOne(s: GameState, org: Org): boolean {
  for (const sl of ORGS[org.tpl].slots) {
    if (sl.pos !== 'must') continue;
    const seat = org.slots[sl.id];
    if (!seat || seat.inst !== 0 || slotRoom(s, org, sl.id) <= 0) continue;
    if (reqMet(s, org, sl)) continue;
    const idle = idlePeople(s)[0];
    if (idle !== undefined) {
      if (putPerson(s, org, sl.id, idle, true).ok) {
        report(s, `${org.name}·托管补${sl.name}`, 'good');
        return true;
      }
      continue;
    }
    // 没有待业：从本组织的增益岗抽一个多余的人（有两个人以上才抽，别把增益岗抽空）
    for (const other of ORGS[org.tpl].slots) {
      if (other.pos !== 'gain') continue;
      const from = org.slots[other.id];
      if (!from || from.persons.length < 2) continue;
      const pid = from.persons[from.persons.length - 1];
      if (putPerson(s, org, sl.id, pid, true).ok) {
        report(s, `${org.name}·托管调${sl.name}`, 'good');
        return true;
      }
    }
  }
  return false;
}

/** 一拍：托管组织每 4 时自己补一个必须岗。离线补算与快进走同一条路 */
export function runAutonomy(ctx: TickCtx): void {
  const { s, mult, dt } = ctx;
  s.timers.auto += mult * dt;
  while (s.timers.auto >= AUTO_EVERY) {
    s.timers.auto -= AUTO_EVERY;
    for (const org of liveOrgs(s)) {
      if (!org.auto || autoBlocked(s, org)) continue;
      fillOne(s, org);
    }
  }
}
