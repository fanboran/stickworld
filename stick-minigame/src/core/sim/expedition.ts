/* 出征的编排与回账——把军备页/地图页的一次出征拆成"验门槛出 spec"与"拿结算落账"两段。
   界面在中间插真实战斗演出：演完把这一场的 BattleResult 交回 settleTrial，玩家看到的就是回账的那一仗；
   无头终端与自动化走 runTrial，两段连着跑。战斗规则本身在 core/battle（冻结），这里只做两头的活。 */

import { ITEMS } from '../catalog/items';
import { runBattle, type BattleResult, type BattleSpec } from '../battle';
import type { ArmyLast, GameState } from '../state/types';
import { fail, type Result } from '../util/result';
import { report } from '../org/ops';
import { armySide } from './army';
import { SITES, defenders, siteOf, waveSite, type SiteDef } from './sites';
import { applyOutcomes } from './outcomes';
import { addCappedRes } from './deposit';

export type TrialOutcome = Result & { report?: ArmyLast };

/** 一场远征的编排：验门槛、编队伍、定种子，但先不开打。
    表现层拿这份 plan 逐帧演同一场确定性战斗，演完把结算交回 settleTrial 回账。 */
export interface TrialPlan {
  base: SiteDef;
  /** 按复起轮次缩放后的守军与缴获 */
  site: SiteDef;
  round: number;
  title: string;
  spec: BattleSpec;
}

export type TrialPlanResult = Result & { plan?: TrialPlan };

/** 出征前的编排。siteId 缺省表头那处（山贼营地）；
    门槛按"本轮已平处数"算，不是按某处刷了多少遍。 */
export function planTrial(s: GameState, siteId?: string): TrialPlanResult {
  const base = siteOf(siteId);
  const round = s.army.round ?? 0;
  const wc = s.army.waveCleared ?? [];
  if (wc.length < base.unlock) return fail(`先清剿前 ${base.unlock} 处据点`);
  const rest = (s.army.readyAt ?? 0) - s.hours;
  if (rest > 0.5) return fail(`队伍在休整——还要约 ${Math.ceil(rest)} 时`);
  const ours = armySide(s);
  if (!ours) return fail('没有能上阵的兵——先编班');
  const site = waveSite(base, round);
  const seed = (Math.floor(s.hours * 131) + s.seed * 17 + base.id.length * 733 + round * 9973) | 0;
  const spec: BattleSpec = { seed, form: site.form, attacker: ours.side, defender: defenders(site), timeLimit: 120, auto: [true, true] };
  return { ok: true, plan: { base, site, round, title: round > 0 ? `第 ${round} 轮·${base.name}` : base.name, spec } };
}

/** 打完回账：把伤亡、装备损耗、缴获与复起轮次落回城里，出战报。
    六处全平即开下一轮复起：守军更凶、缴获更厚，原先的据点表重新逐处解锁。 */
export function settleTrial(s: GameState, plan: TrialPlan, result: BattleResult): TrialOutcome {
  const { base, site, round } = plan;
  const wc = s.army.waveCleared ?? [];
  const won = result.winner === 0;
  const cleared = s.army.cleared ?? [];
  const firstClear = won && !cleared.includes(base.id);
  const loot: ArmyLast['loot'] = [];
  if (won) {
    const drops = [...site.loot, ...(firstClear ? base.first ?? [] : [])];
    for (const l of drops) {
      // 战报只记真正入了库的件数：基础原料被 rawCap 挡下的部分不算缴获
      const got = Math.round(addCappedRes(s, l.id, l.amount));
      if (got > 0) loot.push({ id: l.id, name: ITEMS[l.id].name, amount: got });
    }
    s.army.wins = (s.army.wins ?? 0) + 1;
    if (firstClear) s.army.cleared = [...cleared, base.id];
    const now = wc.includes(base.id) ? wc : [...wc, base.id];
    s.army.waveCleared = now;
    // 本轮六处全平：匪患按轮复起，赏一笔军资，下一轮从头再打
    if (now.length >= SITES.length) {
      const next = round + 1;
      s.army.round = next;
      s.army.waveCleared = [];
      const bonus = 2 + next;
      addCappedRes(s, 'ingot', bonus);
      addCappedRes(s, 'cloth', bonus);
      report(s, `第 ${next} 轮匪患复起·赏铁锭×${bonus}、布×${bonus}`, 'good');
    }
  }
  // 回账：阵亡的从城里删掉；活下来的带伤，打没的盾/甲跟着掉
  applyOutcomes(s, result);
  const mine = result.outcomes.filter(o => o.side === 0).map(o => ({ name: o.name, outcome: o.outcome, kills: o.kills }));
  const theirs = result.outcomes.filter(o => o.side === 1).map(o => ({ name: o.name, outcome: o.outcome, kills: o.kills }));
  const notes = result.log.filter(e => e.kind !== 'start' && e.kind !== 'order').slice(-6).map(e => e.text);
  const last: ArmyLast = { won, title: plan.title, at: s.hours, duration: result.duration, commander: plan.spec.attacker.commander?.name, ours: mine, theirs, loot, firstClear, notes };
  s.army.last = last;
  s.army.readyAt = s.hours + base.rest;
  report(s, won ? `胜·${base.name}` : `败·${base.name}`, won ? 'good' : 'bad');
  return { ok: true, report: last };
}

/** 出征一处据点：编排→无头打完→回账。终端与自动化用这一条；界面走 plan/settle 两段，中间插战斗演出。 */
export function runTrial(s: GameState, siteId?: string): TrialOutcome {
  const p = planTrial(s, siteId);
  if (!p.ok || !p.plan) return p;
  return settleTrial(s, p.plan, runBattle(p.plan.spec));
}
