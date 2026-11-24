/* 政策类指令——收货开关、训练目标、科研课题。 */

import { ITEMS, type ItemId } from '../catalog/items';
import { SKILLS, type SkillId } from '../catalog/skills';
import type { GameState } from '../state/types';
import { fail, ok, type Result } from '../util/result';
import { decodeGoal } from '../sim/learning';
import type { Command } from './types';

export type PolicyCmd = Extract<Command, { type: 'policy.intake' | 'policy.accepts' | 'train.set' | 'research.topic' }>;

/** 收货开关：某种场地货搬不搬回仓（茅草缺省跟农作物走） */
export function setIntake(s: GameState, item: ItemId, on: boolean): Result {
  if (!ITEMS[item]) return fail('没有这种货');
  s.intake[item] = on;
  return ok;
}

export function policyCmd(s: GameState, c: PolicyCmd): Result {
  switch (c.type) {
    case 'policy.intake':
    case 'policy.accepts':
      return setIntake(s, c.item, c.on);
    case 'train.set': {
      const camp = s.orgs[c.org];
      if (!camp || camp.tpl !== 'training_camp') return fail('这不是训练营');
      if (!decodeGoal(c.goal)) return fail('没有这个训练目标');
      camp.settings.goal = c.goal;
      return ok;
    }
    case 'research.topic': {
      const org = s.orgs[c.org];
      if (!org || org.tpl !== 'research') return fail('这不是科研院');
      if (!Object.prototype.hasOwnProperty.call(SKILLS, c.topic)) return fail('没有这门技能');
      org.settings.topic = c.topic as SkillId;
      return ok;
    }
  }
}
