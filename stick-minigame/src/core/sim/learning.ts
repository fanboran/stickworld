/* 训练与科研——知识长在人身上（04-科技系统）。
   训练营：教官教上级编制（入驻在谁的"训练"槽里就教谁）——目标技能须教官自己会；进度攒满，全编制习得。
   科研院：研究城里还没有的技能——实验岗攒进度，成功后先长在一位研究员身上，再靠训练/移民扩散。 */

import { SKILLS, SKILL_IDS, type SkillId } from '../catalog/skills';
import { ATTR_KEYS, ATTR_NAMES, type AttrKey, type GameState, type Org, type Person } from '../state/types';
import { allMembers, activeMembers, onDuty, orgEquip, orgsOfTpl } from '../org/base';
import { report } from '../org/ops';
import { personById } from '../org/people';
import type { TickCtx } from './ctx';
import { EPS } from '../util/math';

/** 训练进度：每名教官每时攒的点数（按受训人数摊薄——一名教官带得动一个班） */
export const TRAIN_RATE = 4;
/** 攒满这么多点，训练/研究出一次成果 */
export const PROGRESS_MAX = 100;
/** 一名教官带得动的人数 */
const CLASS_SIZE = 8;

export type TrainGoal = { kind: 'skill'; id: SkillId } | { kind: 'attr'; id: AttrKey };

export const encodeGoal = (g: TrainGoal): string => (g.kind === 'skill' ? `skill:${g.id}` : `attr:${g.id}`);

export function decodeGoal(v: unknown): TrainGoal | null {
  if (typeof v !== 'string') return null;
  const i = v.indexOf(':');
  if (i < 0) return null;
  const kind = v.slice(0, i);
  const id = v.slice(i + 1);
  if (kind === 'skill' && Object.prototype.hasOwnProperty.call(SKILLS, id)) return { kind, id: id as SkillId };
  if (kind === 'attr' && (ATTR_KEYS as readonly string[]).includes(id)) return { kind, id: id as AttrKey };
  return null;
}

/** 城里还没人有过的下一项技能（按技能表顺序）；都有了返回空串 */
export function nextTopic(s: GameState): SkillId | '' {
  const people = allMembers(s);
  for (const id of SKILL_IDS) {
    if (!people.some(p => p.skills.includes(id))) return id;
  }
  return '';
}

export function runTraining(ctx: TickCtx): void {
  const { s, mult, dt } = ctx;
  for (const camp of orgsOfTpl(s, 'training_camp')) {
    if (!orgEquip(s, camp).has('dummy')) continue;
    const goal = decodeGoal(camp.settings.goal);
    if (!goal) continue;
    // 目标技能须教官自己会
    const instructors = onDuty(s, camp, 'instructor').filter(p => goal.kind !== 'skill' || p.skills.includes(goal.id));
    if (!instructors.length) continue;
    const host: Org | undefined = camp.hostOrg !== 0 ? s.orgs[camp.hostOrg] : undefined;
    if (!host) continue;
    const trainees: Person[] = [];
    for (const pid of activeMembers(s, host)) {
      const p = personById(s, pid);
      if (p && p.injured <= 0) trainees.push(p);
    }
    if (!trainees.length) continue;
    camp.trainProg += ((TRAIN_RATE * instructors.length) / Math.max(1, trainees.length / CLASS_SIZE)) * mult * dt;
    if (camp.trainProg < PROGRESS_MAX - EPS) continue;
    camp.trainProg -= PROGRESS_MAX;
    camp.trainLv += 1;
    for (const p of trainees) {
      if (goal.kind === 'skill') {
        if (!p.skills.includes(goal.id)) p.skills.push(goal.id);
      } else if (p.attr[goal.id] < 10) {
        p.attr[goal.id] += 1;
      }
    }
    report(s, `${host.name}整编制练完了${goalName(goal)}`, 'good');
  }
}

function goalName(goal: TrainGoal): string {
  return goal.kind === 'skill' ? `「${SKILLS[goal.id].name}」` : `「${ATTR_NAMES[goal.id]}」`;
}

export function runResearch(ctx: TickCtx): void {
  const { s, mult, dt } = ctx;
  for (const inst of orgsOfTpl(s, 'research')) {
    const equip = orgEquip(s, inst);
    if (!equip.has('bookshelf') || !equip.has('lab_bench')) continue;
    // 课题管理岗在岗才立得住项
    if (!onDuty(s, inst, 'topic').length) continue;
    const labs = onDuty(s, inst, 'lab');
    if (!labs.length) continue;
    // 选题：设置里的课题若是城里已有人会的，自动换下一项
    const wanted = String(inst.settings.topic);
    let topic: SkillId | '' = Object.prototype.hasOwnProperty.call(SKILLS, wanted) ? (wanted as SkillId) : '';
    if (topic) {
      const cur: SkillId = topic;
      if (allMembers(s).some(p => p.skills.includes(cur))) topic = nextTopic(s);
    } else {
      topic = nextTopic(s);
    }
    if (topic !== wanted) inst.settings.topic = topic;
    if (!topic) continue;
    inst.trainProg += s.knobs.research * labs.length * mult * dt;
    if (inst.trainProg < PROGRESS_MAX - EPS) continue;
    inst.trainProg = 0;
    inst.trainLv += 1;
    const learner = labs.find(p => !p.skills.includes(topic));
    if (!learner) continue;
    learner.skills.push(topic);
    report(s, `研究成功：${learner.name}掌握了「${SKILLS[topic].name}」`, 'good');
  }
}
