/* 全城生产总览——把各株的只读吞吐快照汇总成一张账：
   仓料每时投入/产出、采集直接进场堆的部分、真正卡住的工序清单与待业人数。
   只是聚合，不推进时间；逐株的细节仍在 throughput.ts 的 orgThroughput。 */

import type { Bill, ItemId } from '../catalog/items';
import type { GameState } from '../state/types';
import { EPS } from '../util/math';
import { liveOrgs } from './base';
import { idlePeople } from './people';
import { orgThroughput, type OrgBinding, type OrgThroughput } from './throughput';

export interface OverviewBottleneck extends OrgBinding {
  org: number;
  orgName: string;
}

export interface ProductionOverview {
  /** 有采制岗的组织（按成立顺序，遍历稳定） */
  orgs: OrgThroughput[];
  /** 仓料每时投入合计 */
  inPerHour: Bill;
  /** 每时产出合计（含采集进场堆） */
  outPerHour: Bill;
  /** 其中采集直接进场堆的部分——还没过搬运这一关 */
  pilePerHour: Bill;
  /** 各组织真正卡住的工序（库存目标歇线不列） */
  bottlenecks: OverviewBottleneck[];
  /** 待业人数：缺人的第一手解法 */
  idle: number;
}

function addBill(bill: Bill, id: ItemId, n: number): void {
  if (n <= EPS) return;
  bill[id] = (bill[id] ?? 0) + n;
}

export function productionOverview(s: GameState): ProductionOverview {
  const orgs = liveOrgs(s).map(o => orgThroughput(s, o)).filter(o => o.steps.length > 0);
  const inPerHour: Bill = {};
  const outPerHour: Bill = {};
  const pilePerHour: Bill = {};
  const bottlenecks: OverviewBottleneck[] = [];
  for (const o of orgs) {
    for (const [id, n] of Object.entries(o.inPerHour)) addBill(inPerHour, id as ItemId, n ?? 0);
    for (const [id, n] of Object.entries(o.outPerHour)) addBill(outPerHour, id as ItemId, n ?? 0);
    for (const r of o.steps) {
      if (r.kind === 'craft') continue;
      for (const l of r.outputs) if (!l.wip) addBill(pilePerHour, l.id as ItemId, l.perHour);
    }
    for (const b of o.blocked) {
      // 全株没人上工时各工序都是同一个"缺人"，只报一条；有人在转时只报有人的卡点
      if (o.staff === 0) {
        if (b !== o.blocked[0]) continue;
      } else if (b.staff === 0) continue;
      bottlenecks.push({ org: o.id, orgName: o.name, step: b.id, name: b.name, bind: b.bind, detail: b.detail });
    }
  }
  return { orgs, inPerHour, outPerHour, pilePerHour, bottlenecks, idle: idlePeople(s).length };
}
