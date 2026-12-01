/* 自动化规则槽长跑回归（开发工装）——照"下一步/提示"把城自动玩到有锯木坊、门口货堆出现，
   让 ruleTips 真的把一条规则搭进规则位；随后不再操作，挂机跑数千游戏时，每 100 时抽查：
   账目结构干净、资源无负、规则仍指向存在的工序、规则生效时产线没有长期停摆。
   打印：规则条数与动作、门口货堆峰值、铁剑/木材/木板产量、人口与组织数。
   用法：npx vitest run --config vitest.dev.config.ts tests/dev/rulesSoak.test.ts
   可设 RULES_SOAK_SEED（默认 7）、RULES_SOAK_HOURS（挂机时数，默认 4000）、
   RULES_SOAK_PLAY_CAP（自动玩上限，默认 1500 时）、RULES_SOAK_STUCK_FAIL（停摆报警阈值，默认 500 时）。 */

import { describe, expect, it } from 'vitest';
import {
  ITEM_IDS, TICK_H, WIP_CAP,
  advise, advisorSpare, applyAct, decidePetition, housingCap, liveOrgs, newGame, orgThroughput, outOfOrg,
  outTotal, resOf, rulesOf, ruleActive, ruleFx, ruleValid, sanityCheck, stepDefOf, tick, tips,
  type GameState, type ItemId, type Org, type OrgRule,
} from '@/core';

const SEED = Number(process.env.RULES_SOAK_SEED ?? 7);
const SOAK_HOURS = Number(process.env.RULES_SOAK_HOURS ?? 4000);
const PLAY_CAP = Number(process.env.RULES_SOAK_PLAY_CAP ?? 1500);
/** 规则把料卡在门口、仓里见底、下游缺料，连续这么久就判"把线饿死" */
const STUCK_FAIL = Number(process.env.RULES_SOAK_STUCK_FAIL ?? 500);
/** 抽查间隔（游戏时） */
const PROBE = 100;

/** 产量按"仓库流入"记：门口货堆进仓与直接入库都是正向 res 流。同一拍内被下游吃掉的会少记，
    但长跑窗口里足以区分"在产"与"整条线停着"。 */
const TRACK: readonly ItemId[] = ['sword', 'lumber', 'plank', 'beam', 'shingle', 'door', 'window'];

const fmt = (n: number): string => (Math.abs(n) >= 100 ? n.toFixed(0) : n.toFixed(1));
const EPS = 1e-9;

/** 全城门口货堆峰值（每座建筑一个坪） */
function doorPeak(s: GameState): number {
  let peak = 0;
  for (const list of Object.values(s.buildings)) {
    for (const inst of list) peak = Math.max(peak, outTotal(inst));
  }
  return peak;
}

interface Played {
  s: GameState;
  saw: Org | null;
  /** ruleTips 提出的提示（每条：出现时刻／组织／原文／是否落位） */
  tipsSeen: { id: string; at: number; org: string; text: string; appliedAt: number }[];
  /** 第一条规则落位的时刻（-1＝没落成） */
  appliedAt: number;
  /** 第一条规则落进哪株组织 */
  ruledOrg: Org | null;
  doorPeak: number;
  doorPeakAt: number;
  playLog: string[];
  /** 锻造坊门口第一次真的摆出铁剑的时刻（宫廷赠剑不算——只有门口货堆才是自己打出来的） */
  forgedAt: number;
  /** 自动玩到什么时候（第一条规则落位所在阶段的收尾：锻造坊自己打出铁剑） */
  playedTo: number;
}

/** 照"下一步/提示"自动玩：一路走到第一把铁剑，让 ruleTips 的门货堆规则真的落位。
    门口货堆提示出现在锯木坊开张后不久，铁剑要到锻造坊成立后才出——两件事都等齐再挂机。 */
function playToRules(): Played {
  const s = newGame(SEED);
  const out: Played = {
    s, saw: null, tipsSeen: [], appliedAt: -1, ruledOrg: null, doorPeak: 0, doorPeakAt: 0, playLog: [], forgedAt: 0, playedTo: 0,
  };
  for (let h = 0; h < PLAY_CAP; h++) {
    for (const p of [...s.court.pending]) {
      for (const ch of p.choices) if (decidePetition(s, p.id, ch.id).ok) break;
    }
    const step = advise(s);
    if (step?.act) applyAct(s, step.act);
    for (const t of tips(s)) {
      if (!t.act) continue;
      const isRule = t.id.startsWith('rule:');
      const r = applyAct(s, t.act, advisorSpare(s));
      if (!isRule) continue;
      let seen = out.tipsSeen.find(x => x.id === t.id);
      if (!seen) {
        seen = { id: t.id, at: s.hours, org: '', text: t.text, appliedAt: -1 };
        out.tipsSeen.push(seen);
        out.playLog.push(`${s.hours.toFixed(1)} 时规则提示「${t.text}」`);
      }
      if (r.ok && seen.appliedAt < 0 && t.act.kind === 'orgRule') {
        const org = s.orgs[t.act.org] ?? null;
        if (org && rulesOf(org).some(ruleActive)) {
          seen.appliedAt = s.hours;
          seen.org = `${org.name}#${org.id}`;
          out.playLog.push(`${s.hours.toFixed(1)} 时规则落位 ${seen.org}`);
          if (out.appliedAt < 0) {
            out.appliedAt = s.hours;
            out.ruledOrg = org;
          }
        }
      }
    }
    for (let i = 0; i < 10; i++) tick(s, TICK_H);
    const saw = liveOrgs(s).find(o => o.tpl === 'sawmill') ?? null;
    if (saw) out.saw = saw;
    const peak = doorPeak(s);
    if (peak > out.doorPeak) {
      out.doorPeak = peak;
      out.doorPeakAt = s.hours;
    }
    // 至少一条规则落位、锯木坊与门口货堆都见过，并且锻造坊真的自己打出了铁剑：经济整条线立起来再挂机
    if (!out.forgedAt && (s.buildings.forge[0]?.out?.sword ?? 0) > 0) {
      out.forgedAt = s.hours;
      out.playLog.push(`${s.hours.toFixed(1)} 时锻造坊门口摆出铁剑`);
    }
    if (out.appliedAt >= 0 && out.saw && s.buildings.sawmill.length && out.doorPeak > 0 && out.forgedAt > 0) {
      out.playedTo = s.hours;
      break;
    }
  }
  if (out.playedTo === 0) out.playedTo = s.hours;
  return out;
}

interface RuleRec {
  org: Org;
  index: number;
  /** 动作一句话（quota 10／停锯解／锻打增产） */
  act: string;
  when: string;
  /** 原始规则（校验与生效判定用） */
  rule: OrgRule;
}

/** 城内所有规则（含未激活的半截），给断言与报告用 */
function allRules(s: GameState): RuleRec[] {
  const out: RuleRec[] = [];
  for (const org of liveOrgs(s)) {
    rulesOf(org).forEach((r, i) => {
      if (!r) return;
      const when = r.when === null ? '（未选条件）' : r.when === 'always' ? '始终' : `${r.when.item}<${r.when.below}`;
      const act = r.act ? `${r.act.kind}${r.act.kind === 'quota' ? ` ${r.act.n}` : ''}:${r.act.step}` : '（未选动作）';
      out.push({ org, index: i, act, when, rule: r });
    });
  }
  return out;
}

/** 下游是否有人正饿着这道工序的产物：全城找 bind=input 且 inputs 含该料的工序 */
function hungryFor(s: GameState, org: Org, item: ItemId): string[] {
  const who: string[] = [];
  for (const o of liveOrgs(s)) {
    const rows = orgThroughput(s, o).steps;
    for (const r of rows) {
      if (r.bind !== 'input') continue;
      if (!r.inputs.some(l => l.id === item)) continue;
      who.push(`${o.name}#${o.id}/${r.name}`);
    }
  }
  return who;
}

describe('自动化规则槽长跑', () => {
  it('门口货堆的规则提示在真实自动局里落地', () => {
    const p = playToRules();
    console.log(p.playLog.join('\n'));
    console.log(
      `播种 ${SEED}：${p.saw ? `${p.saw.name}#${p.saw.id} 驻 ${p.saw.bldg ? `${p.saw.bldg.b}#${p.saw.bldg.idx}` : '无'}` : '没有锯木坊'}  ` +
        `规则提示 ${p.tipsSeen.length} 条  ${p.appliedAt >= 0 ? `首条落位 ${p.appliedAt.toFixed(1)} 时` : '未落位'}  ` +
        `门口货堆峰值 ${p.doorPeak.toFixed(1)}（${p.doorPeakAt.toFixed(1)} 时）  锻造坊出剑 ${p.forgedAt.toFixed(1)} 时`,
    );
    expect(p.saw, '自动玩到锯木坊成立').toBeTruthy();
    expect(p.s.buildings.sawmill.length, '锯木坊建成').toBeGreaterThan(0);
    expect(p.doorPeak, '门口货堆堆到过半坪，触发 ruleTips').toBeGreaterThanOrEqual(20);
    expect(p.appliedAt, 'ruleTips 给出的 orgRule 落进规则位').toBeGreaterThanOrEqual(0);
    expect(p.forgedAt, '自动玩到锻造坊真正出剑，挂机跑的是完整经济').toBeGreaterThan(0);
  }, 300000);

  it(`规则落位后挂机 ${SOAK_HOURS} 时：账目干净、规则不悬空、产线不被规则饿死`, () => {
    const p = playToRules();
    const s = p.s;
    const start = s.hours;
    const produced: Record<string, number> = {};
    for (const id of TRACK) produced[id] = 0;
    /** 吞吐仪表积分：每小时按 orgThroughput 的每时速率采一次，累加成"按仪表算的产量" */
    const gauged: Record<string, number> = {};
    for (const id of TRACK) gauged[id] = 0;
    const winProduced: Record<string, number> = {};
    for (const id of TRACK) winProduced[id] = 0;
    /** 各料最后一次有产出的时刻（全城静止的起点） */
    const lastProducedAt: Record<string, number> = {};
    for (const id of TRACK) lastProducedAt[id] = -1;
    const problems: string[] = [];
    const note = (msg: string): void => { problems.push(msg); };
    let peak = p.doorPeak;
    let peakAt = p.doorPeakAt;
    // 规则停摆追踪：规则配额把料卡住、仓里见底、下游正缺这料
    let stuckRun = 0;
    let stuckRunFrom = 0;
    let stuckMax = 0;
    let stuckMaxFrom = 0;
    let stuckMaxTo = 0;
    let stuckMaxSample = '';
    const probeLines: string[] = [];

    const checkInvariants = (where: string): void => {
      const bad = sanityCheck(s);
      if (bad.length) note(`${where} sanityCheck: ${bad.slice(0, 4).join('；')}`);
      for (const id of ITEM_IDS) {
        const n = resOf(s, id);
        if (!(n >= -1e-6)) note(`${where} 资源为负 ${id}=${n}`);
      }
      for (const [k, n] of Object.entries(s.piles)) if (!(n >= -1e-6)) note(`${where} 场地堆为负 ${k}=${n}`);
      for (const [orgId, wips] of Object.entries(s.wip)) {
        for (const [id, n] of Object.entries(wips)) {
          const v = n as number;
          if (!(v >= -1e-6) || v > WIP_CAP + 1e-6) note(`${where} 半成品越界 ${orgId}/${id}=${v}`);
        }
      }
      for (const r of allRules(s)) {
        if (!r.rule.act) continue;
        if (!stepDefOf(r.org, r.rule.act.step)) note(`${where} 规则悬空 ${r.org.name}#${r.org.id} → ${r.rule.act.step}`);
        if (!ruleValid(r.org, r.rule)) note(`${where} 规则不合法 ${r.org.name}#${r.org.id}`);
      }
    };

    checkInvariants('挂机起点');

    for (let i = 0; i < Math.round(SOAK_HOURS / TICK_H); i++) {
      const ctx = tick(s, TICK_H);
      // 产线在产（仓库流入，下界口径）与门口峰值：每拍采样
      for (const id of TRACK) {
        const v = ctx.flow[`res|${id}`] ?? 0;
        if (v > 0) {
          produced[id] += v * ctx.dt;
          winProduced[id] += v * ctx.dt;
          lastProducedAt[id] = s.hours;
        }
      }
      const peakNow = doorPeak(s);
      if (peakNow > peak) {
        peak = peakNow;
        peakAt = s.hours;
      }
      // 规则饿线追踪（每时一次）：quota 规则把某料顶在线上、仓里见底、又有下游工序缺这料
      if ((i + 1) % 10 === 0) {
        // 吞吐仪表积分：本小时各组织工序的每时产出
        for (const o of liveOrgs(s)) {
          const thru = orgThroughput(s, o).outPerHour;
          for (const [id, n] of Object.entries(thru)) gauged[id] = (gauged[id] ?? 0) + (n ?? 0);
        }
        let starving: string | null = null;
        for (const org of liveOrgs(s)) {
          if (!org.rules?.length || !ruleFx(s, org).fired.length) continue;
          for (const r of rulesOf(org)) {
            if (!r || !ruleActive(r) || r.act.kind !== 'quota') continue;
            const st = stepDefOf(org, r.act.step);
            if (!st?.outCity) continue;
            const item = Object.keys(st.outCity)[0] as ItemId;
            const total = resOf(s, item) + ((outOfOrg(s, org)[item] ?? 0) as number);
            // 顶在配额线上，仓库却见底——料都压在门口
            if (total + EPS < r.act.n || resOf(s, item) > 1) continue;
            const hungry = hungryFor(s, org, item);
            if (!hungry.length) continue;
            starving =
              `${s.hours.toFixed(0)}时 ${org.name}#${org.id} 规则「${r.act.kind} ${r.act.n}:${r.act.step}」` +
              ` 仓${fmt(resOf(s, item))}/门口${fmt((outOfOrg(s, org)[item] ?? 0) as number)}，${hungry.join('、')}缺${item}`;
          }
        }
        if (starving) {
          if (stuckRun === 0) stuckRunFrom = s.hours;
          stuckRun += 1;
          if (stuckRun > stuckMax) {
            stuckMax = stuckRun;
            stuckMaxFrom = stuckRunFrom;
            stuckMaxTo = s.hours;
            stuckMaxSample = starving;
          }
        } else {
          stuckRun = 0;
        }
      }
      // 每 100 时抽查
      if ((i + 1) % (PROBE * 10) === 0) {
        checkInvariants(`${s.hours.toFixed(0)}时`);
        const rules = allRules(s);
        const fired = rules.filter(r => r.rule.act && ruleValid(r.org, r.rule)).length;
        probeLines.push(
          `${s.hours.toFixed(0)}时 规则${rules.length}/生效${fired}  木${fmt(resOf(s, 'lumber'))} 板${fmt(resOf(s, 'plank'))} ` +
            `剑${fmt(resOf(s, 'sword'))}  门口峰值${fmt(peak)}  窗口产 木${fmt(winProduced.lumber)} 板${fmt(winProduced.plank)} 剑${fmt(winProduced.sword)} ` +
            `人口${Object.keys(s.people).length}/${housingCap(s)} 组织${s.orgOrder.length}`,
        );
        for (const id of TRACK) winProduced[id] = 0;
      }
    }

    checkInvariants('挂机终点');

    const rules = allRules(s);
    const lines: string[] = [];
    lines.push(`自动玩到 ${start.toFixed(0)} 时（锻造坊出剑），之后挂机 ${SOAK_HOURS} 时到 ${s.hours.toFixed(0)} 时`);
    lines.push(`规则提示 ${p.tipsSeen.length} 条；落位 ${p.tipsSeen.filter(x => x.appliedAt >= 0).length} 条`);
    for (const t of p.tipsSeen) lines.push(`  ${t.at.toFixed(1)} 时「${t.text}」→ ${t.appliedAt >= 0 ? `${t.org} @${t.appliedAt.toFixed(1)} 时` : '未落位'}`);
    lines.push(`现存规则 ${rules.length} 条：`);
    for (const r of rules) lines.push(`  ${r.org.name}#${r.org.id}(${r.org.tpl})  ${r.when} → ${r.act}${r.rule.act && ruleValid(r.org, r.rule) ? '' : '  [不合法]'}`);
    lines.push(`门口货堆峰值 ${peak.toFixed(1)}（${peakAt.toFixed(1)} 时）`);
    lines.push(
      `长跑产量（吞吐仪表积分／仓库流入下界）：铁剑 ${fmt(gauged.sword)}／${fmt(produced.sword)}  ` +
        `木材 ${fmt(gauged.lumber)}／${fmt(produced.lumber)}  木板 ${fmt(gauged.plank)}／${fmt(produced.plank)}  ` +
        `木梁 ${fmt(gauged.beam)}／${fmt(produced.beam)}  木瓦 ${fmt(gauged.shingle)}／${fmt(produced.shingle)}  ` +
        `门扇 ${fmt(gauged.door)}／${fmt(produced.door)}  窗扇 ${fmt(gauged.window)}／${fmt(produced.window)}`,
    );
    lines.push(
      `终点库存：铁剑 ${fmt(resOf(s, 'sword'))}  木材 ${fmt(resOf(s, 'lumber'))}  木板 ${fmt(resOf(s, 'plank'))}  ` +
        `人口 ${Object.keys(s.people).length}/${housingCap(s)}  组织 ${s.orgOrder.length}`,
    );
    lines.push(
      `最后一次有产出：木材 ${lastProducedAt.lumber.toFixed(0)} 时  木板 ${lastProducedAt.plank.toFixed(0)} 时  ` +
        `铁剑 ${lastProducedAt.sword.toFixed(0)} 时（之后库存都在目标/配额线上，无人消耗就歇着）`,
    );
    lines.push(`规则饿线（quota 顶线＋仓底＋下游缺料）最长连续 ${stuckMax} 时${stuckMax ? `（${stuckMaxFrom.toFixed(0)}~${stuckMaxTo.toFixed(0)} 时）` : ''}`);
    if (stuckMaxSample) lines.push(`  最长一段样例：${stuckMaxSample}`);
    for (const r of rules) {
      if (!r.rule.act) continue;
      const row = orgThroughput(s, r.org).steps.find(x => x.id === r.rule.act!.step);
      if (row) lines.push(`  ${r.org.name}·${row.name} 终点状态：${row.bind}${row.detail ? `（${row.detail}）` : ''}`);
    }
    lines.push('抽查（每 100 时）：');
    lines.push(...probeLines);
    console.log(lines.join('\n'));

    expect(p.appliedAt, '规则提示应在自动局里落到规则位').toBeGreaterThanOrEqual(0);
    expect(rules.length, '规则位应保住').toBeGreaterThanOrEqual(1);
    expect(problems.length, `长跑问题：\n${problems.slice(0, 12).join('\n')}`).toBe(0);
    expect(stuckMax, `规则把产线饿死 ${stuckMax} 时（${stuckMaxSample}）`).toBeLessThan(STUCK_FAIL);
    // 规则生效期间这条线确实还在出活（不是被规则永久按死）
    expect(produced.lumber, '规则落位后锯解线仍有产出').toBeGreaterThan(0);
    expect(produced.plank, '下游刨光线仍有产出').toBeGreaterThan(0);
    expect(produced.sword, '锻造线仍有产出').toBeGreaterThan(0);
    expect(Object.keys(s.people).length, '人口还活着').toBeGreaterThan(10);
  }, 600000);
});
