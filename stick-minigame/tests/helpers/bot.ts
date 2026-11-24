/* 测试机器人——只会发玩家指令的"脚本玩家"。
   黄金测试用它验证：从十个人的落脚点自举到第一把铁剑，全程只走玩家拿得到的指令，不碰内部状态。
   它的决策很笨（按岗位表轮流派待业者），所以测试通过＝普通玩家照着提示点也能走通。 */

import {
  BUILDINGS, ITEMS, ITEM_IDS, ORGS,
  advance, buildBlocked, catRoom, dispatch, housingCap, idlePeople, liveOrgs, onDuty, orgSlotDef, orgsOfTpl,
  personById, resOf, slotRoom,
  type BuildingId, type Command, type GameState, type ItemId, type Org, type OrgTplId, type SkillId,
} from '@/core';

export class BotFail extends Error {
  constructor(message: string, readonly dumpText: string) {
    super(`${message}\n${dumpText}`);
    this.name = 'BotFail';
  }
}

export interface Job {
  tpl: OrgTplId;
  slot: string;
  /** 这个岗需要会这门手艺的人（缺省时按目录查：工序带手艺门槛的岗都算） */
  art?: SkillId;
}

/** 里程碑时间线（测试输出用）：名字 → 时刻 */
export const TIMELINE: [string, number][] = [];

/** 岗位表：一条＝一个座位，表序即优先级。前半段是"从落脚点到第一把铁剑"的最小编制，
    后半段是产能扩充（同岗再写一条就要第二个人） */
export const DEFAULT_JOBS: readonly Job[] = [
  { tpl: 'transport', slot: 'keeper' },
  { tpl: 'logging_crew', slot: 'feller' },
  { tpl: 'engineers', slot: 'carpentry' },
  { tpl: 'engineers', slot: 'masonry' },
  { tpl: 'engineers', slot: 'labor' },
  { tpl: 'transport', slot: 'hauler' },
  { tpl: 'farming_crew', slot: 'tiller' },
  { tpl: 'mining_crew', slot: 'miner' },
  { tpl: 'sawmill', slot: 'saw' },
  { tpl: 'sawmill', slot: 'plane' },
  { tpl: 'kiln_crew', slot: 'burner' },
  { tpl: 'smelter', slot: 'smelt' },
  // 铁剑链四道工序——缺一道剑就出不来
  { tpl: 'forge', slot: 'melt' },
  { tpl: 'forge', slot: 'sharpen' },
  { tpl: 'forge', slot: 'punch' },
  { tpl: 'forge', slot: 'quench' },
  // 以下为扩充
  { tpl: 'sawmill', slot: 'beam' },
  { tpl: 'sawmill', slot: 'shingle' },
  { tpl: 'transport', slot: 'hauler' },
  { tpl: 'engineers', slot: 'carpentry' },
  { tpl: 'logging_crew', slot: 'feller' },
  { tpl: 'farming_crew', slot: 'tiller' },
  { tpl: 'sawmill', slot: 'plane' },
  { tpl: 'mining_crew', slot: 'miner' },
  { tpl: 'engineers', slot: 'carpentry' },
  { tpl: 'engineers', slot: 'masonry' },
  { tpl: 'smelter', slot: 'loader' },
  { tpl: 'sawmill', slot: 'door' },
  { tpl: 'sawmill', slot: 'window' },
];

export function describe(cmd: Command): string {
  return JSON.stringify(cmd);
}

export class Bot {
  s: GameState;
  jobs: readonly Job[];
  /** 留给后续筹建用的待业者数（派人不许动用） */
  reserve = 0;
  autoWarehouse = true;
  lastCmd = '';
  /** 盖房轮翼计数 */
  private sides = 0;

  constructor(s: GameState, jobs: readonly Job[] = DEFAULT_JOBS) {
    this.s = s;
    this.jobs = jobs;
    TIMELINE.length = 0;
    this.mark('落脚');
  }

  res(item: ItemId): number {
    return resOf(this.s, item);
  }

  get idleIds(): number[] {
    return idlePeople(this.s);
  }

  /** 根组织（市政厅）——开局第一个成立的就是它 */
  get hall(): Org {
    return this.s.orgs[this.s.orgOrder[0]];
  }

  orgOf(tpl: OrgTplId): Org | undefined {
    return orgsOfTpl(this.s, tpl)[0];
  }

  /** 发一条指令；被拒即抛，带上现场 */
  try(cmd: Command): void {
    this.lastCmd = describe(cmd);
    const r = dispatch(this.s, cmd);
    if (!r.ok) throw new BotFail(`${describe(cmd)} 被拒：${r.why}`, this.dump());
  }

  /** 记一笔里程碑时刻 */
  mark(name: string): void {
    TIMELINE.push([name, this.s.hours]);
  }

  run(hours: number): void {
    const steps = Math.ceil(hours);
    for (let i = 0; i < steps; i++) advance(this.s, 1);
  }

  /** 跑 n 时：每个整时点派一次人、看一眼库容 */
  hours(n: number): void {
    for (let i = 0; i < n; i++) {
      this.employ();
      this.keepWarehouseRoom();
      this.run(1);
    }
  }

  /** 每个整时点派一次人、看一眼库容，直到条件成立；超时抛现场 */
  until(pred: () => boolean, maxHours: number, what: string, spare = 0): void {
    let h = 0;
    while (!pred()) {
      if (h >= maxHours) throw new BotFail(`等不到「${what}」`, this.dump());
      this.employ(spare);
      this.keepWarehouseRoom();
      this.run(1);
      h += 1;
    }
  }

  /** 现场快照：人口床位、库存、场地堆、各组织在编、最近呈报 */
  dump(): string {
    const s = this.s;
    const stock = ITEM_IDS.filter(id => resOf(s, id) > 0.05).map(id => `${ITEMS[id].name}${resOf(s, id).toFixed(1)}`);
    const piles = Object.entries(s.piles)
      .filter(([, v]) => v > 0.05)
      .map(([k, v]) => `${k}=${v.toFixed(1)}`);
    const orgs = liveOrgs(s).map(o => {
      const slots = Object.entries(o.slots)
        .map(([k, sl]) => `${k}:${sl.persons.length}${sl.inst ? '+机构' : ''}`)
        .join(' ');
      return `  ${o.name}#${o.id}${o.bldg ? `@${o.bldg.b}${o.bldg.idx}` : ' 无驻'} ${slots}`;
    });
    return [
      `t=${s.hours.toFixed(1)}时 人口=${Object.keys(s.people).length} 床位=${housingCap(s)} 待业=${this.idleIds.length}`,
      `库存：${stock.join(' ')}`,
      `场地堆：${piles.join(' ')}`,
      `施工单：${s.buildOrders.map(o => `${o.kind}:${o.b}:${o.phases.filter(p => p.finished).length}/${o.phases.length}`).join(' ') || '无'}`,
      `筹建单：${s.orgTasks.length}张`,
      ...orgs,
      ...s.feed.slice(-12).map(f => `  [${f.t.toFixed(0)}时] ${f.text}`),
    ].join('\n');
  }

  /** 派人：要手艺的工序岗最要紧（没待业者就从普通岗上抽），其余按岗位表派待业者。
      岗位表里一条＝一个座位，表序即优先级：同一个岗写了几条，就要几个人；排在前面的人先补齐。
      没待业者时，排在后面的座位让位给排在前面的（把第三个木匠调去当搬运工）。 */
  employ(spare = 0): void {
    for (const job of this.jobs) this.placeArt(job);
    for (let guard = 0; guard < 60; guard++) {
      const { target, donor } = this.seats();
      if (target < 0) return;
      const job = this.jobs[target];
      const org = this.orgOf(job.tpl) as Org;
      if (this.idleIds.length > spare + this.reserve) {
        this.try({ type: 'slot.putBest', org: org.id, slot: job.slot });
        continue;
      }
      if (donor <= target) return;
      const from = this.jobs[donor];
      const src = this.orgOf(from.tpl) as Org;
      const list = src.slots[from.slot].persons;
      this.try({ type: 'slot.put', org: org.id, slot: job.slot, pid: list[list.length - 1] });
    }
  }

  /** 这个岗要是道要手艺的工序，返回手艺名（岗位表标了就以表为准，否则查目录） */
  private artOf(job: Job, org: Org): SkillId | undefined {
    if (job.art) return job.art;
    const index = ORGS[org.tpl].slots.find(sl => sl.id === job.slot)?.step;
    return index !== undefined ? ORGS[org.tpl].steps?.[index]?.art : undefined;
  }

  /** 岗位结算里不管要手艺的工序岗——它们由 placeArt 专人专管 */
  private isArtJob(job: Job): boolean {
    const org = this.orgOf(job.tpl);
    return job.art !== undefined || (org !== undefined && this.artOf(job, org) !== undefined);
  }

  /** 岗位表结算：第一条没补上的座位（target），与最后一条已补上的座位（donor，让出一个也不影响它前面的座位） */
  private seats(): { target: number; donor: number } {
    const count = new Map<string, number>();
    let target = -1;
    let donor = -1;
    this.jobs.forEach((job, i) => {
      if (this.isArtJob(job)) return;
      const key = `${job.tpl}|${job.slot}`;
      const nth = count.get(key) ?? 0;
      count.set(key, nth + 1);
      const org = this.orgOf(job.tpl);
      if (!org) return;
      const have = org.slots[job.slot].persons.length;
      if (have <= nth) {
        if (target < 0 && slotRoom(this.s, org, job.slot) > 0) target = i;
      } else if (nth >= 1) {
        donor = i;
      }
    });
    return { target, donor };
  }

  /** 要手艺的工序岗：岗上没人会这门手艺就补一个（待业里优先，没有就从普通岗抽） */
  private placeArt(job: Job): boolean {
    const org = this.orgOf(job.tpl);
    if (!org || slotRoom(this.s, org, job.slot) <= 0) return false;
    const art = this.artOf(job, org);
    if (!art) return false;
    if (onDuty(this.s, org, job.slot).some(p => p.skills.includes(art))) return false;
    const idleArtisan = this.idleIds.map(id => personById(this.s, id)).find(p => p && p.skills.includes(art));
    if (idleArtisan) {
      this.try({ type: 'slot.put', org: org.id, slot: job.slot, pid: idleArtisan.id });
      return true;
    }
    return this.pullArtisan(job, art);
  }

  /** 从普通岗上抽一个会这门手艺的人（不抽光必须岗，不拆别的要手艺的工序岗） */
  private pullArtisan(job: Job, art: SkillId): boolean {
    const target = this.orgOf(job.tpl);
    if (!target) return false;
    for (const org of liveOrgs(this.s)) {
      if (org.hall || org.id === target.id) continue;
      const steps = ORGS[org.tpl].steps ?? [];
      for (const [sid, slot] of Object.entries(org.slots)) {
        const def = orgSlotDef(org, sid);
        const stepArt = def.step !== undefined ? steps[def.step]?.art : undefined;
        for (const pid of [...slot.persons]) {
          const p = personById(this.s, pid);
          if (!p || !p.skills.includes(art)) continue;
          if (def.pos === 'must' && slot.persons.length < 2) continue;
          if (stepArt && onDuty(this.s, org, sid).filter(x => x.skills.includes(stepArt)).length < 2) continue;
          this.try({ type: 'slot.put', org: target.id, slot: job.slot, pid });
          return true;
        }
      }
    }
    return false;
  }

  /** 保证至少 n 个待业者：先歇手不派人；没床位就盖房，等移民来投 */
  idle(n: number): void {
    this.reserve = n;
    if (this.idleIds.length < n) {
      this.employ(n);
      if (this.idleIds.length < n && housingCap(this.s) - Object.keys(this.s.people).length <= 0) this.house();
      this.until(() => this.idleIds.length >= n, 400, `${n} 个待业者`, n);
    }
  }

  /** 盖一座民居（两翼轮着盖） */
  house(b: BuildingId = 'house'): void {
    this.sides += 1;
    this.build(b, this.sides % 2 ? 'left' : 'right');
  }

  /** 库容吃紧就排队再建一座仓库 */
  keepWarehouseRoom(): void {
    if (!this.autoWarehouse) return;
    const s = this.s;
    if (s.buildOrders.length) return;
    const tight = (['basic', 'mat', 'prod'] as const).some(c => catRoom(s, c) < 60);
    if (!tight) return;
    if (buildBlocked(s, 'shell', 'warehouse')) return;
    this.build('warehouse');
  }

  private waitBuildable(b: BuildingId): void {
    const queued = () => this.s.buildOrders.some(o => o.b === b);
    if (queued()) this.until(() => !queued(), 600, `${BUILDINGS[b].name}的旧施工单`);
    const why = buildBlocked(this.s, 'shell', b);
    if (why) throw new BotFail(`${BUILDINGS[b].name}排不了队：${why}`, this.dump());
  }

  /** 排队新建并等它落成 */
  build(b: BuildingId, side: 'left' | 'right' | 'sat' = 'right'): void {
    const before = this.s.buildings[b].length;
    this.waitBuildable(b);
    this.try({ type: 'build.queue', kind: 'shell', b, side });
    this.until(() => this.s.buildings[b].length > before, 600, `${BUILDINGS[b].name}落成`);
  }

  /** 给一座建筑装软装并等装好 */
  install(b: BuildingId, idx: number, item: string): void {
    const queued = () => this.s.buildOrders.some(o => o.b === b && o.idx === idx);
    if (queued()) this.until(() => !queued(), 600, `${BUILDINGS[b].name}的旧施工单`);
    this.try({ type: 'build.queue', kind: 'interior', b, item, idx });
    this.until(() => this.s.buildings[b][idx]?.interior[item] === true, 600, `${BUILDINGS[b].name}装上${item}`);
  }

  /** 筹建一个组织并等它成立（用一个待业者当经办人；用掉后预留解除） */
  found(host: Org, slot: string, tpl: OrgTplId): Org {
    if (this.idleIds.length < 1) this.idle(1);
    this.try({ type: 'org.found', host: host.id, slot, tpl });
    this.reserve = 0;
    this.until(() => host.slots[slot]?.inst !== 0, 48, `${ORGS[tpl].name}成立`);
    return this.s.orgs[host.slots[slot].inst];
  }
}
