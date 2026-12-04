/* 生产规则——玩家给一株组织搭的 if-then 管线。
   这是「组织即程序」阶梯的第一级：规则只作用于一株组织；再往上是跨组织接线（谁供谁/优先级/预留）、
   汇报与例外、自动化等级、蓝图整线（见 docs/设计/系统/01-组织系统.md §4.7）。
   batch 1 的条件只有"仓里某料低于 N"（'always'＝无条件常备规则），动作是停线／增产／配额。
   配额管的是**仓里的供货线**：只按仓库库存判，门口货堆（还没入库的在途）不算——否则仓里见底、
   门口压满时会被判成到线，下游反而断料。默认库存目标仍含门口，防囤积在门口。
   规则是玩家意图，不是故障：规则停线在停摆口径里算"歇着"，不亮黄条，也不进 rollup 的卡住数。
   口径与模拟同源：craft 的工序权重、queries 的 stepReady/stepAtTarget、throughput 的仪表都从这里求值，
   所以规则一落，产出、卡点文案与吞吐数字同时变——玩家在仪表上看得见自己搭的管线。 */

import { ITEMS, type ItemId } from '../catalog/items';
import { ORGS, type StepDef } from '../catalog/orgs';
import type { GameState, Org, OrgRule, RuleAct, RuleWhen } from '../state/types';
import { EPS } from '../util/math';
import { liveOrgs, orgSlotDef, resOf } from './base';
import { outTotalOfOrg } from './outbox';
import { slotCap } from './ops';

/** 每株组织的规则槽数。后续自动化等级再往上加；batch 1 先给两个，够搭"保料＋限产"一组 */
export const ORG_RULE_SLOTS = 2;
/** 增产规则把这道工序的产能权重乘上去：人手不变，份量翻倍 */
export const RULE_BOOST = 2;
/** 条件的阈值档：仓里少于 10／20／40 件时成立 */
export const COND_LEVELS: readonly number[] = [10, 20, 40];
/** 配额档：**仓里**产物到 10／20／40／80 件就歇这道工序（门口在途不算）。
    默认库存目标就是"满 20"，10 这一档是唯一能把线收紧的；其余档用来放宽 */
export const QUOTA_LEVELS: readonly number[] = [10, 20, 40, 80];

/** 规则位的原始数组（旧档没有＝空） */
export const rulesOf = (org: Org): (OrgRule | null)[] => org.rules ?? [];

/** 这一步在该组织的模板里吗（旧档/改目录后的悬空规则一律不生效） */
export function stepDefOf(org: Org, stepId: string): StepDef | undefined {
  return ORGS[org.tpl].steps?.find(st => st.id === stepId);
}

/** 规则是否完整到可以生效：条件和动作都选了 */
export const ruleActive = (r: OrgRule | null | undefined): r is OrgRule & { when: RuleWhen; act: RuleAct } =>
  !!r && r.when !== null && r.act !== null;

/** 条件此刻成不成立。仓料只算仓库：在途的门口货堆还没入账，规则要能预期地"缺料才触发"；
    门口堆积看自家出货口（还没被运输队收走的那一坪）；下游缺料看目标组织仓库；缺员看本株槽位。 */
export function condHolds(s: GameState, org: Org, when: RuleWhen): boolean {
  if (when === 'always') return true;
  if (when.kind === 'stock') return !!ITEMS[when.item] && resOf(s, when.item) + EPS < when.below;
  if (when.kind === 'out') return outTotalOfOrg(s, org) + EPS >= when.above;
  if (when.kind === 'lack') {
    const target = s.orgs[when.org];
    return !!target && !!ITEMS[when.item] && resOf(s, when.item) + EPS < when.below;
  }
  const def = orgSlotDef(org, when.slot);
  const seat = org.slots[when.slot];
  return !!def && !!seat && seat.persons.length < slotCap(s, org, def);
}

export interface RuleFx {
  /** 被规则停掉的工序 id */
  stop: Set<string>;
  /** 被规则增产的工序 id */
  boost: Set<string>;
  /** 按工序覆盖的产物配额（step id → 件数） */
  quota: Map<string, number>;
  /** 生效中的规则下标（组织卡与仪表可以标"这条在管事"） */
  fired: number[];
}

const EMPTY: RuleFx = { stop: new Set(), boost: new Set(), quota: new Map(), fired: [] };

/** 这株组织此刻的规则效果：条件成立的动作合在一起。
    同一步被多条规则写：停线最优先（停就是停），配额后写的盖前写的，增产只算一次。 */
export function ruleFx(s: GameState, org: Org): RuleFx {
  const rules = org.rules;
  if (!rules?.length) return EMPTY;
  let fx: RuleFx | null = null;
  for (let i = 0; i < rules.length; i++) {
    const r = rules[i];
    if (!ruleActive(r)) continue;
    if (!stepDefOf(org, r.act.step)) continue;
    if (!condHolds(s, org, r.when)) continue;
    if (!fx) fx = { stop: new Set(), boost: new Set(), quota: new Map(), fired: [] };
    fx.fired.push(i);
    if (r.act.kind === 'stop') fx.stop.add(r.act.step);
    else if (r.act.kind === 'boost') fx.boost.add(r.act.step);
    else fx.quota.set(r.act.step, r.act.n);
  }
  // 停线优先：同一步又被配额/增产写了也不转
  if (fx) for (const id of fx.stop) { fx.boost.delete(id); fx.quota.delete(id); }
  return fx ?? EMPTY;
}

/** 某工序的产物配额（规则里按工序覆盖组织统一库存目标）；没有返回 undefined */
export function ruleQuota(s: GameState, org: Org, stepId: string): number | undefined {
  if (!org.rules?.length) return undefined;
  return ruleFx(s, org).quota.get(stepId);
}

/** 规则里某道工序是否被停线（按当前条件求值） */
export const ruleStopped = (s: GameState, org: Org, stepId: string): boolean =>
  !!org.rules?.length && ruleFx(s, org).stop.has(stepId);

/** 条件文案："始终"／"铁锭 < 20"／"门口 ≥ 20"／"下游锯木坊 木材 < 10"／"缺员 · 锯匠" */
export function condText(s: GameState, org: Org, when: RuleWhen): string {
  if (when === 'always') return '始终';
  if (when.kind === 'stock') return `${ITEMS[when.item]?.name ?? when.item} < ${when.below}`;
  if (when.kind === 'out') return `门口 ≥ ${when.above}`;
  if (when.kind === 'lack') return `下游${s.orgs[when.org]?.name ?? '?'} ${ITEMS[when.item]?.name ?? when.item} < ${when.below}`;
  return `缺员 · ${orgSlotDef(org, when.slot)?.name ?? when.slot}`;
}

/** 动作文案："停制钉"／"锻打增产"／"刨光配额 40" */
export function actText(org: Org, act: RuleAct): string {
  const name = stepDefOf(org, act.step)?.name ?? act.step;
  if (act.kind === 'stop') return `停${name}`;
  if (act.kind === 'boost') return `${name}增产`;
  return `${name}配额 ${act.n}`;
}

/** 一条规则的一句话：条件没选／动作没选时直说还缺哪半 */
export function ruleText(s: GameState, org: Org, r: OrgRule): string {
  if (r.when === null) return '先选条件';
  if (r.act === null) return '再选动作';
  return `${condText(s, org, r.when)} → ${actText(org, r.act)}`;
}

/** 条件候选：输入料（仓料低于）、自家门口堆积、岗位缺员、下游组织缺料。
    只列这株真碰得到的料与真会消费它产物的组织——列一堆不相干的货只会把面板刷长。 */
export function condOptions(s: GameState, org: Org): RuleWhen[] {
  const out: RuleWhen[] = ['always'];
  const inputs = new Set<ItemId>();
  const produced = new Set<ItemId>();
  for (const st of ORGS[org.tpl].steps ?? []) {
    for (const bill of [st.inCity, st.altCity]) {
      if (!bill) continue;
      for (const id of Object.keys(bill) as ItemId[]) {
        if (inputs.has(id) || !ITEMS[id]) continue;
        inputs.add(id);
        for (const n of COND_LEVELS) out.push({ kind: 'stock', item: id, below: n });
      }
    }
    for (const id of Object.keys(st.outCity ?? {}) as ItemId[]) {
      if (ITEMS[id]) produced.add(id);
    }
  }
  // 门口堆积：自家出货口一坪（各品种合计）到档就成立
  for (const n of COND_LEVELS) out.push({ kind: 'out', above: n });
  // 岗位缺员：本株每个有坑位的槽各一条
  for (const sl of ORGS[org.tpl].slots) {
    if ((sl.n ?? 1) > 0) out.push({ kind: 'vacancy', slot: sl.id });
  }
  // 下游缺料：别的组织只要吃这株的产物，就给它三档
  for (const other of liveOrgs(s)) {
    if (other.id === org.id) continue;
    const eats = new Set<ItemId>();
    for (const st of ORGS[other.tpl].steps ?? []) {
      for (const bill of [st.inCity, st.altCity]) {
        if (!bill) continue;
        for (const id of Object.keys(bill) as ItemId[]) if (produced.has(id)) eats.add(id);
      }
    }
    for (const item of eats) for (const n of COND_LEVELS) out.push({ kind: 'lack', org: other.id, item, below: n });
  }
  return out;
}

/** 动作候选的工序：模板里的全部工序（停线/增产/配额都落在这里） */
export const ruleSteps = (org: Org): StepDef[] => [...(ORGS[org.tpl].steps ?? [])];

/** 校验一条规则是否还指得着当前目录（读档与下指令共用） */
export function ruleValid(org: Org, r: OrgRule | null | undefined): r is OrgRule {
  if (!r || (r.when === null && r.act === null)) return false;
  if (r.when !== null && r.when !== 'always') {
    const w = r.when;
    if (w.kind === 'stock') {
      if (!ITEMS[w.item] || !Number.isFinite(w.below) || w.below <= 0) return false;
    } else if (w.kind === 'out') {
      if (!Number.isFinite(w.above) || w.above <= 0) return false;
    } else if (w.kind === 'lack') {
      if (!Number.isInteger(w.org) || w.org <= 0 || !ITEMS[w.item] || !Number.isFinite(w.below) || w.below <= 0) return false;
    } else if (!ORGS[org.tpl].slots.some(sl => sl.id === w.slot)) return false;
  }
  if (r.act !== null) {
    if (!stepDefOf(org, r.act.step)) return false;
    if (r.act.kind === 'quota' && (!Number.isFinite(r.act.n) || r.act.n <= 0)) return false;
  }
  return true;
}
