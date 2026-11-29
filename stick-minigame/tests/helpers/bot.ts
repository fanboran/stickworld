/* 测试机器人——只会发玩家指令的"脚本玩家"。
   黄金测试用它验证：从十个人的落脚点自举到第一把铁剑，全程只走玩家拿得到的指令，不碰内部状态。
   它的决策很笨（按岗位表轮流派待业者），所以测试通过＝普通玩家照着提示点也能走通。 */

import {
  BUILDINGS, ITEMS, ITEM_IDS, ORGS,
  advance, buildBlocked, catRoom, dispatch, housingCap, idlePeople, liveOrgs, orgsOfTpl,
  resOf,
  type BuildingId, type Command, type GameState, type ItemId, type Org, type OrgTplId,
} from '@/core';

export class BotFail extends Error {
  constructor(message: string, readonly dumpText: string) {
    super(`${message}\n${dumpText}`);
    this.name = 'BotFail';
  }
}

export { RECOMMENDED_JOBS as DEFAULT_JOBS, type Job } from '@/core/guide/jobs';
import { RECOMMENDED_JOBS, type Job } from '@/core/guide/jobs';
import { Staffer } from '@/core/guide/staffing';

/** 里程碑时间线（测试输出用）：名字 → 时刻 */
export const TIMELINE: [string, number][] = [];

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

  constructor(s: GameState, jobs: readonly Job[] = RECOMMENDED_JOBS) {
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

  /** 派人：按推荐编制（规则见 core/guide/staffing）。每个整时点调一次 */
  employ(spare = 0): void {
    const staffer = new Staffer(this.jobs, this.reserve);
    for (let guard = 0; guard < 200; guard++) {
      const cmd = staffer.step(this.s, spare);
      if (!cmd) return;
      this.try(cmd);
    }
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

  /** 备一座民居（两翼轮着盖）；已有空床位就不再盖——脚本玩家不会为空房白耗茅草 */
  house(b: BuildingId = 'house'): void {
    if (b === 'house' && housingCap(this.s) - Object.keys(this.s.people).length > 0) return;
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
