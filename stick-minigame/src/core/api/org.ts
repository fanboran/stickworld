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
import { ORG_RULE_SLOTS } from '../org/rules';
import { eatsItem, ownOutputsOf } from '../org/wires';
import type { Command } from './types';

export type OrgCmd = Extract<
  Command,
  { type: 'slot.putBest' | 'slot.put' | 'slot.pull' | 'person.pull' | 'org.found' | 'org.foundNow' | 'org.cancelTask' | 'org.dissolve' | 'org.upgrade' | 'org.expand' | 'org.auto' | 'org.setting' | 'org.rule' | 'org.wire' }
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
    case 'org.wire': {
      const org = orgOf(s, c.org);
      if (!org) return fail('没有这个组织');
      if (!eatsItem(org, c.item)) return fail(`这株组织不吃${ITEMS[c.item]?.name ?? c.item}`);
      const wires = org.wires ?? (org.wires = []);
      const at = wires.findIndex(w => w.item === c.item);
      if (c.keep === null) {
        if (at >= 0) wires.splice(at, 1);
        if (!wires.length) org.wires = undefined;
        return ok;
      }
      if (!Number.isFinite(c.keep) || c.keep <= 0) return fail('预留数不对');
      const from = s.orgs[c.from];
      if (!from) return fail('没有这个供货组织');
      if (from.id === org.id) return fail('自己不能给自己供货');
      if (!ownOutputsOf(from).has(c.item)) return fail(`${from.name}不产${ITEMS[c.item]?.name ?? c.item}`);
      if (at >= 0) wires[at] = { item: c.item, from: c.from, keep: c.keep };
      else wires.push({ item: c.item, from: c.from, keep: c.keep });
      return ok;
    }
    case 'org.rule': {
      const org = orgOf(s, c.org);
      if (!org) return fail('没有这个组织');
      const steps = ORGS[org.tpl].steps;
      if (!steps?.length) return fail('这株组织没有可编排的工序');
      if (!Number.isInteger(c.index) || c.index < 0 || c.index >= ORG_RULE_SLOTS) return fail('没有这个规则位');
      // 只改给出的那半：先选条件、再选动作是两个独立动作，中途不逼玩家一次选完
      const rules = org.rules ?? (org.rules = []);
      const cur = rules[c.index] ?? { when: null, act: null };
      if (c.when !== undefined && c.when !== null && c.when !== 'always') {
        const w = c.when;
        if (w.kind === 'stock') {
          if (!ITEMS[w.item]) return fail('没有这种料');
          if (!Number.isFinite(w.below) || w.below <= 0) return fail('阈值不对');
        } else if (w.kind === 'out') {
          if (!Number.isFinite(w.above) || w.above <= 0) return fail('阈值不对');
        } else if (w.kind === 'lack') {
          if (!s.orgs[w.org] || w.org === org.id) return fail('没有这个下游组织');
          if (!ITEMS[w.item]) return fail('没有这种料');
          if (!Number.isFinite(w.below) || w.below <= 0) return fail('阈值不对');
        } else if (w.kind === 'vacancy') {
          if (!ORGS[org.tpl].slots.some(sl => sl.id === w.slot)) return fail('这株组织没有这个岗位');
        } else return fail('条件格式不对');
      }
      if (c.act !== undefined && c.act !== null) {
        const act = c.act;
        if (act.kind !== 'stop' && act.kind !== 'boost' && act.kind !== 'quota') return fail('没有这种规则动作');
        if (!steps.some(st => st.id === act.step)) return fail('这株组织没有这道工序');
        if (act.kind === 'quota' && (!Number.isFinite(act.n) || act.n <= 0)) return fail('配额不对');
      }
      const next = {
        when: c.when !== undefined ? c.when : cur.when,
        act: c.act !== undefined ? c.act : cur.act,
      };
      // 先选动作时条件缺省"始终"：规则要立刻能生效，条件可以之后再收紧
      if (next.act !== null && next.when === null) next.when = 'always';
      rules[c.index] = next.when === null && next.act === null ? null : next;
      // 尾部的空位收掉，存档里不留一串 null
      while (rules.length && rules[rules.length - 1] === null) rules.pop();
      return ok;
    }
  }
}
