/* 编制类指令——派人/撤人、筹建/解散、指令面板设置。校验失败一律返回一句玩家读得懂的原因。 */

import { ORG_COST, ORGS, type OrgTplId } from '../catalog/orgs';
import { orgPanelsOf } from '../catalog/panels';
import { ITEMS, type ItemId } from '../catalog/items';
import type { GameState, Org } from '../state/types';
import { fail, ok, type Result } from '../util/result';
import { pay, resOf } from '../org/base';
import { idlePeople, personById } from '../org/people';
import {
  cancelOrgTask, createBlocked, createOrgAt, delOrg, putBest, putPerson, removeMember, startOrgTask,
} from '../org/ops';
import { upgradeOrg } from '../org/groups';
import { expandOrg } from '../org/expand';
import { autoBlocked } from '../sim/autonomy';
import type { Command } from './types';

export type OrgCmd = Extract<
  Command,
  { type: 'slot.putBest' | 'slot.put' | 'slot.pull' | 'person.pull' | 'org.found' | 'org.foundNow' | 'org.cancelTask' | 'org.dissolve' | 'org.upgrade' | 'org.expand' | 'org.auto' | 'org.setting' }
>;

const orgOf = (s: GameState, id: number): Org | null => s.orgs[id] ?? null;

function pullOff(s: GameState, pid: number): Result {
  const p = personById(s, pid);
  if (!p) return fail('没有这个人');
  if (p.org === 0) return ok;
  const org = s.orgs[p.org];
  if (!org) {
    p.org = 0;
    p.slot = '';
    return ok;
  }
  removeMember(s, org, p.slot, pid);
  return ok;
}

export function orgCmd(s: GameState, c: OrgCmd): Result {
  switch (c.type) {
    case 'slot.putBest': {
      const org = orgOf(s, c.org);
      return org ? putBest(s, org, c.slot) : fail('没有这个组织');
    }
    case 'slot.put': {
      const org = orgOf(s, c.org);
      return org ? putPerson(s, org, c.slot, c.pid) : fail('没有这个组织');
    }
    case 'slot.pull': {
      const org = orgOf(s, c.org);
      const p = personById(s, c.pid);
      if (!org || !org.slots[c.slot]) return fail('没有这个岗位');
      if (!p || p.org !== c.org || p.slot !== c.slot) return fail('这个人不在这个岗上');
      removeMember(s, org, c.slot, c.pid);
      return ok;
    }
    case 'person.pull':
      return pullOff(s, c.pid);
    case 'org.found':
    case 'org.foundNow': {
      const host = orgOf(s, c.host);
      if (!host) return fail('没有这个上级组织');
      if (!host.slots[c.slot]) return fail('上级没有这个岗位');
      if (c.type === 'org.found') return startOrgTask(s, host, c.slot, c.tpl);
      const why = createBlocked(s, host, c.slot, c.tpl);
      if (why) return fail(why);
      const cost: Partial<Record<ItemId, number>> | undefined = ORG_COST[c.tpl]?.res;
      if (cost) pay(s, cost);
      createOrgAt(s, host, c.slot, c.tpl, idlePeople(s)[0]);
      return ok;
    }
    case 'org.cancelTask': {
      const i = s.orgTasks.findIndex(t => t.hostOrg === c.host && t.slot === c.slot);
      return i < 0 ? fail('这里没有筹建单') : cancelOrgTask(s, i);
    }
    case 'org.dissolve': {
      const org = orgOf(s, c.org);
      if (!org) return fail('没有这个组织');
      if (org.hall) return fail('市政厅不能解散');
      delOrg(s, c.org);
      return ok;
    }
    case 'org.upgrade':
      return upgradeOrg(s, c.org);
    case 'org.expand':
      return expandOrg(s, c.org);
    case 'org.auto': {
      const org = orgOf(s, c.org);
      if (!org) return fail('没有这个组织');
      if (c.on) {
        const why = autoBlocked(s, org);
        if (why) return fail(why);
      }
      org.auto = c.on;
      return ok;
    }
    case 'org.setting': {
      const org = orgOf(s, c.org);
      if (!org) return fail('没有这个组织');
      const opt = orgPanelsOf(org.tpl as OrgTplId).find(o => o.key === c.key);
      if (!opt) return fail(`${ORGS[org.tpl].name}没有这项设置`);
      const choice = opt.choices.find(ch => ch.name === c.value);
      if (!choice) return fail('没有这个选项');
      if (choice.need && resOf(s, choice.need) < 1) return fail(`库里得先有${ITEMS[choice.need].name}`);
      org.settings[c.key] = c.value;
      return ok;
    }
  }
}
