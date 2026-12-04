/* 制造——坊内工序链（05 §四：原料窄、工序深）。一槽一道工序，人在哪道工序哪道就有人手。
   坊内总产能＝在岗人手 × 工艺，按各可转工序的（人手 × 权重）分摊——不能转的工序，人手不闲着，帮可转的工序。
   增益岗（风箱/上料/鼓风）并入对应工序：自己也上手，且在编时该工序提速两成。
   半成品只在厂内流转（铁水→毛坯→淬火件），堆满上游歇；产物入库受分类容量与库存目标约束。 */

import { HELPER_STEP, ORGS, type StepDef } from '../catalog/orgs';
import type { ItemId } from '../catalog/items';
import type { Org, Person } from '../state/types';
import { attrMult, liveOrgs, onDuty } from '../org/base';
import { WIP_CAP, catRoom, heldFor, itemCat, stepCanRun, stepSlotId, wipOf } from '../org/queries';
import { freeOf } from '../org/wires';
import { outAdd, outRoom } from '../org/outbox';
import { RULE_BOOST, ruleFx } from '../org/rules';
import { orgInteriorFactor } from '../interior/layout';
import { EPS } from '../util/math';
import { TickCtx, addRes, addWip, borrow, present } from './ctx';

/** 增益岗在编时，所并入工序的提速 */
export const HELPER_BOOST = 1.2;

/** 工序在坊内的产能权重：锯木坊按出材偏好偏重主料 */
function stepWeight(org: Org, st: StepDef): number {
  if (org.tpl === 'sawmill') {
    if (org.settings.yieldPref === '优先木材' && st.id === 'saw') return 2;
    if (org.settings.yieldPref === '优先木板' && st.id === 'plane') return 2;
  }
  return 1;
}

/** 跑一批：入料（仓库料／厂内半成品／替代料）与出料（半成品／入库产物） */
function craftStep(ctx: TickCtx, org: Org, st: StepDef, budget: number): void {
  const { s } = ctx;
  if (budget <= EPS) return;
  // 产出先落自家门口货堆；没有驻址的（工装搭台）仍直接入库
  const inst = org.bldg ? s.buildings[org.bldg.b]?.[org.bldg.idx] : undefined;
  let runs = budget;
  if (st.wip) runs = Math.min(runs, Math.max(0, WIP_CAP - wipOf(s, org, st.wip)));
  // 仓库料先扣掉队头施工单留的那份：施工优先，产线只动余量
  const held = heldFor(s, org, st);
  if (st.inCity) {
    for (const [id, n] of Object.entries(st.inCity)) runs = Math.min(runs, freeOf(s, held, id as ItemId) / (n ?? 0));
  }
  // 有替代料时（锻打可吃铁水也可吃铁锭），按面板设置决定先吃哪种
  let fromWip = 0;
  let fromCity = 0;
  if (st.wipIn) {
    const wipAvail = wipOf(s, org, st.wipIn);
    if (st.altCity) {
      const cityAvail = Math.min(
        ...Object.entries(st.altCity).map(([id, n]) => freeOf(s, held, id as ItemId) / (n ?? 0)),
      );
      const cityFirst = org.settings.punchInput === '铁锭优先';
      const first = Math.min(runs, cityFirst ? cityAvail : wipAvail);
      const rest = Math.min(runs - first, cityFirst ? wipAvail : cityAvail);
      fromCity = cityFirst ? first : rest;
      fromWip = cityFirst ? rest : first;
    } else {
      fromWip = Math.min(runs, wipAvail);
    }
    runs = Math.min(runs, fromWip + fromCity);
  }
  if (st.outCity) {
    if (inst) {
      // 门口货堆是共用一个坪：一批几种产物按总件数占地方
      const batch = Object.values(st.outCity).reduce((a, n) => a + (n ?? 0), 0);
      runs = Math.min(runs, outRoom(inst) / Math.max(EPS, batch));
    } else {
      for (const [id, n] of Object.entries(st.outCity)) runs = Math.min(runs, catRoom(s, itemCat(id as ItemId)) / (n ?? 0));
    }
  }
  if (runs <= EPS) return;
  if (st.inCity) {
    for (const [id, n] of Object.entries(st.inCity)) addRes(ctx, id as ItemId, -(n ?? 0) * runs);
  }
  if (st.altCity && fromCity > 0) {
    for (const [id, n] of Object.entries(st.altCity)) addRes(ctx, id as ItemId, -(n ?? 0) * fromCity);
  }
  if (st.wipIn && fromWip > 0) addWip(ctx, org.id, st.wipIn, -fromWip);
  if (st.wip) addWip(ctx, org.id, st.wip, runs);
  if (st.outCity) {
    if (inst) {
      for (const [id, n] of Object.entries(st.outCity)) outAdd(inst, id as ItemId, (n ?? 0) * runs);
    } else {
      for (const [id, n] of Object.entries(st.outCity)) addRes(ctx, id as ItemId, (n ?? 0) * runs);
    }
  }
}

export function runCraft(ctx: TickCtx): void {
  const { s, mult, dt } = ctx;
  for (const org of liveOrgs(s)) {
    const def = ORGS[org.tpl];
    const steps = def.steps;
    if (!steps?.length) continue;
    // 无建筑的组织照样在册、照样有人汇报；工序能不能转由设备/料决定（无建筑 = 缺设备空转），
    // 不在这里整支跳过——否则“组织与建筑独立”就成了空话。
    // 各工序人手：工序岗在岗的人＋并入的增益岗
    const workers: Person[][] = steps.map((_, i) => present(ctx, org, stepSlotId(org, i)));
    const boost: number[] = steps.map(() => 1);
    for (const sl of def.slots) {
      const target = HELPER_STEP[sl.id];
      if (!target) continue;
      const i = steps.findIndex(st => st.id === target);
      if (i < 0) continue;
      const helpers = present(ctx, org, sl.id);
      if (!helpers.length) continue;
      workers[i].push(...helpers);
      boost[i] *= HELPER_BOOST;
    }
    const everyone = workers.flat();
    if (!everyone.length) continue;
    const pool = s.knobs.craft * attrMult(everyone, 'cft') * everyone.length * mult * orgInteriorFactor(s, org) * dt;
    // 规则求值一次管这一拍全部工序：停产在 stepCanRun 里已经挡掉，增产在这里加权
    const fx = ruleFx(s, org);
    const weights: number[] = [];
    let wSum = 0;
    for (let i = 0; i < steps.length; i++) {
      const run = workers[i].length > 0 && stepCanRun(s, org, steps[i]);
      const boostByRule = fx.boost.has(steps[i].id) ? RULE_BOOST : 1;
      const w = run ? workers[i].length * stepWeight(org, steps[i]) * boostByRule : 0;
      weights.push(w);
      wSum += w;
    }
    if (wSum <= EPS) continue;
    for (let i = 0; i < steps.length; i++) {
      if (weights[i] <= 0) continue;
      // 工序岗空着、全靠增益岗帮衬：画一个帮工跑过去
      const slotId = stepSlotId(org, i);
      if (!onDuty(s, org, slotId).length) {
        const helper = workers[i][0];
        borrow(ctx, { org: org.id, slot: helper.slot, pid: helper.id, to: steps[i].id });
      }
      craftStep(ctx, org, steps[i], ((pool * weights[i]) / wSum) * boost[i]);
    }
  }
}
