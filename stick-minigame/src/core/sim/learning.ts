/* 训练与科研——人是可互换的劳力，长进的是属性而不是个人手艺（与网页模拟器同口径）。
   训练营：教官带上级编制练一项属性；进度攒满，全编制该项 +1。
   科研院：实验岗自己找工法，进度攒满，实验人员各涨一点最弱的属性。
   两处都靠设备与在岗，不看个人技能表。 */

import { ATTR_KEYS, ATTR_NAMES, type AttrKey, type Org, type Person } from '../state/types';
import { activeMembers, onDuty, orgEquip, orgsOfTpl } from '../org/base';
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

export type TrainGoal = { kind: 'attr'; id: AttrKey };

export const encodeGoal = (g: TrainGoal): string => `attr:${g.id}`;

/** 训练面板的中文选项 → 属性键：面板存中文（玩家读得懂），模拟读属性 */
const GOAL_BY_NAME: Readonly<Record<string, AttrKey>> = {
  练力: 'str',
  练智: 'int',
  练敏: 'agi',
  练艺: 'cft',
  练指挥: 'cmd',
};

export function decodeGoal(v: unknown): TrainGoal | null {
  if (typeof v !== 'string') return null;
  const [kind, id] = v.split(':');
  if (kind === 'attr' && (ATTR_KEYS as readonly string[]).includes(id)) return { kind: 'attr', id: id as AttrKey };
  const named = GOAL_BY_NAME[v];
  return named ? { kind: 'attr', id: named } : null;
}

/** 涨一点最弱的属性（满 10 不涨） */
function raiseWeakest(p: Person): boolean {
  let low: AttrKey | null = null;
  for (const k of ATTR_KEYS) {
    if (p.attr[k] >= 10) continue;
    if (low === null || p.attr[k] < p.attr[low]) low = k;
  }
  if (!low) return false;
  p.attr[low] += 1;
  return true;
}

export function runTraining(ctx: TickCtx): void {
  const { s, mult, dt } = ctx;
  for (const camp of orgsOfTpl(s, 'training_camp')) {
    if (!orgEquip(s, camp).has('dummy')) continue;
    const goal = decodeGoal(camp.settings.goal);
    if (!goal) continue;
    const instructors = onDuty(s, camp, 'instructor');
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
      if (p.attr[goal.id] < 10) p.attr[goal.id] += 1;
    }
    report(s, `${host.name}·练成「${ATTR_NAMES[goal.id]}」`, 'good');
  }
}

export function runResearch(ctx: TickCtx): void {
  const { s, mult, dt } = ctx;
  for (const inst of orgsOfTpl(s, 'research')) {
    const equip = orgEquip(s, inst);
    if (!equip.has('bookshelf') || !equip.has('lab_bench')) continue;
    if (!onDuty(s, inst, 'topic').length) continue;
    const labs = onDuty(s, inst, 'lab');
    if (!labs.length) continue;
    inst.trainProg += s.knobs.research * labs.length * mult * dt;
    if (inst.trainProg < PROGRESS_MAX - EPS) continue;
    inst.trainProg = 0;
    inst.trainLv += 1;
    for (const p of labs) raiseWeakest(p);
    report(s, `${inst.name}·工法有进`, 'good');
  }
}

