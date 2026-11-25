/* 按推荐编制派人——只读状态、给出下一条该发的指令，不自己改状态。
   规则：岗位表一条＝一个座位，表序即优先级；同一个岗写了几条就要几个人，排在前面的先补齐。
   没待业者时，排在后面的座位让位给排在前面的（把第三个木匠调去当搬运工）。
   要手艺的工序岗专人专管：岗上没人会这门手艺就补一个（待业里优先，没有就从普通岗抽，但不抽光必须岗）。
   用它的有三处：测试机器人（黄金路径的证明）、界面上的"一键派工"、开局引导的"下一步"。 */

import { ORGS } from '../catalog';
import type { SkillId } from '../catalog';
import type { GameState, Org } from '../state/types';
import type { Command } from '../api/types';
import { orgSlotDef, onDuty, liveOrgs, orgsOfTpl } from '../org/base';
import { slotRoom } from '../org/ops';
import { idlePeople, personById } from '../org/people';
import type { Job } from './jobs';

/** 这个岗要是道要手艺的工序，返回手艺名（岗位表标了就以表为准，否则查目录） */
const artOf = (job: Job, org: Org): SkillId | undefined => {
  if (job.art) return job.art;
  const index = ORGS[org.tpl].slots.find(sl => sl.id === job.slot)?.step;
  return index !== undefined ? ORGS[org.tpl].steps?.[index]?.art : undefined;
};

/** 岗位结算里不管要手艺的工序岗——它们由 artCommand 专人专管 */
const isArtJob = (s: GameState, job: Job): boolean => {
  const org = orgsOfTpl(s, job.tpl)[0];
  return job.art !== undefined || (org !== undefined && artOf(job, org) !== undefined);
};

/** 给一个要手艺的工序岗补一个会这门手艺的人；不缺人就返回 null */
function artCommand(s: GameState, job: Job, idle: number[]): Command | null {
  const org = orgsOfTpl(s, job.tpl)[0];
  if (!org || slotRoom(s, org, job.slot) <= 0) return null;
  const art = artOf(job, org);
  if (!art) return null;
  if (onDuty(s, org, job.slot).some(p => p.skills.includes(art))) return null;
  const idleArtisan = idle.map(id => personById(s, id)).find(p => p && p.skills.includes(art));
  if (idleArtisan) return { type: 'slot.put', org: org.id, slot: job.slot, pid: idleArtisan.id };
  return pullArtisan(s, org, job.slot, art);
}

/** 从普通岗上抽一个会这门手艺的人（不抽光必须岗，不拆别的要手艺的工序岗） */
function pullArtisan(s: GameState, target: Org, slot: string, art: SkillId): Command | null {
  for (const org of liveOrgs(s)) {
    if (org.hall || org.id === target.id) continue;
    const steps = ORGS[org.tpl].steps ?? [];
    for (const [sid, seat] of Object.entries(org.slots)) {
      const def = orgSlotDef(org, sid);
      const stepArt = def.step !== undefined ? steps[def.step]?.art : undefined;
      for (const pid of [...seat.persons]) {
        const p = personById(s, pid);
        if (!p || !p.skills.includes(art)) continue;
        if (def.pos === 'must' && seat.persons.length < 2) continue;
        if (stepArt && onDuty(s, org, sid).filter(x => x.skills.includes(stepArt)).length < 2) continue;
        return { type: 'slot.put', org: target.id, slot, pid };
      }
    }
  }
  return null;
}

/** 岗位表结算：第一条没补上的座位（target），与最后一条已补上的座位（donor，让出一个也不影响它前面的座位） */
function seats(s: GameState, jobs: readonly Job[]): { target: number; donor: number } {
  const count = new Map<string, number>();
  let target = -1;
  let donor = -1;
  jobs.forEach((job, i) => {
    if (isArtJob(s, job)) return;
    const key = `${job.tpl}|${job.slot}`;
    const nth = count.get(key) ?? 0;
    count.set(key, nth + 1);
    const org = orgsOfTpl(s, job.tpl)[0];
    if (!org) return;
    const have = org.slots[job.slot].persons.length;
    if (have <= nth) {
      if (target < 0 && slotRoom(s, org, job.slot) > 0) target = i;
    } else if (nth >= 1) {
      donor = i;
    }
  });
  return { target, donor };
}

/** 一轮派工：每次 step 给出下一条指令，这一轮派完了返回 null。
    reserve＝留给筹建经办人的待业者数（派人不许动用）；step 的 spare＝这一轮额外要留住的待业者数 */
export class Staffer {
  private artQueue: number[];
  private guard = 0;

  constructor(
    readonly jobs: readonly Job[],
    private reserve = 0,
  ) {
    this.artQueue = jobs.map((_, i) => i);
  }

  step(s: GameState, spare = 0): Command | null {
    const idle = idlePeople(s);
    // 先把要手艺的工序岗过一遍
    while (this.artQueue.length) {
      const cmd = artCommand(s, this.jobs[this.artQueue.shift() as number], idle);
      if (cmd) return cmd;
    }
    while (this.guard++ < 60) {
      const { target, donor } = seats(s, this.jobs);
      if (target < 0) return null;
      const job = this.jobs[target];
      const org = orgsOfTpl(s, job.tpl)[0] as Org;
      if (idle.length > spare + this.reserve) return { type: 'slot.putBest', org: org.id, slot: job.slot };
      if (donor <= target) return null;
      const from = this.jobs[donor];
      const src = orgsOfTpl(s, from.tpl)[0] as Org;
      const list = src.slots[from.slot].persons;
      return { type: 'slot.put', org: org.id, slot: job.slot, pid: list[list.length - 1] };
    }
    return null;
  }
}
