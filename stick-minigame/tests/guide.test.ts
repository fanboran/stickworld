/* 开局引导——"下一步"的可玩性证明：一个只会照着"下一步"点、看到派工提示就一键照做的玩家，
   必须能从落脚点走到第一把铁剑。走不通就说明引导或经济链断了，带现场一起红。 */

import { describe, expect, it } from 'vitest';
import {
  advise, applyAct, advisorSpare, bus, chainOf, checkMilestones, GUIDE_LAST, housingCap, milestoneList, newGame, resOf, sanityCheck, tips, advance,
} from '@/core';

describe('开局引导：照着"下一步"点', () => {
  it('从落脚点到第一把铁剑', () => {
    const s = newGame(1);
    const seen: string[] = [];
    let done = 0;
    for (let h = 0; h < 1500 && resOf(s, 'sword') < 1; h++) {
      // 玩家每个整时点看一眼：下一步能照做就照做，有可以照做的提示也照做
      const step = advise(s);
      if (step && !seen.includes(step.id)) seen.push(step.id);
      if (step?.act && applyAct(s, step.act).ok) done++;
      for (const tip of tips(s)) {
        if (tip.act && applyAct(s, tip.act, advisorSpare(s)).ok) done++;
      }
      advance(s, 1);
    }
    const stock = Object.entries(s.res)
      .filter(([, v]) => (v ?? 0) > 0.05)
      .map(([k, v]) => `${k}${(v as number).toFixed(0)}`)
      .join(' ');
    console.log(
      `第一把铁剑 @${s.hours.toFixed(0)}时  照做 ${done} 次  人口=${Object.keys(s.people).length}/${housingCap(s)}  引导走了 ${seen.length} 步：${seen.join(' → ')}\n  库存：${stock}`,
    );
    expect(resOf(s, 'sword')).toBeGreaterThanOrEqual(1);
    expect(sanityCheck(s)).toEqual([]);
    // 剑之后还有建材线、军备与扩产：下一步不该在这里断掉
    expect(advise(s)).not.toBeNull();
  });

  it('成立链：子组织挂在哪条上级链上', () => {
    expect(chainOf('logging_crew')).toEqual(['prod_bureau', 'gather_center', 'logging_crew']);
    expect(chainOf('transport')).toEqual(['transport']);
    expect(chainOf('forge')).toEqual(['prod_bureau', 'mfg_center', 'forge']);
  });

  it('提示只会越用越少：每个提示都带着该去的地方或能照做的动作', () => {
    const s = newGame(3);
    const step = advise(s);
    expect(step?.act?.kind).toBe('ensureOrg');
    expect(applyAct(s, step!.act!)).toEqual({ ok: true });
    // 筹建单在跑：这一步变成等待，带进度
    const waiting = advise(s)!;
    expect(waiting.progress).toBeGreaterThanOrEqual(0);
    expect(waiting.act).toBeNull();
    for (const tip of tips(s)) expect(tip.act !== null || tip.focus !== null).toBe(true);
  });
});

describe('里程碑图章', () => {
  it('照着引导走，"第一次"们按顺序达成、各只一次', () => {
    const seen: string[] = [];
    const off = bus.on('milestone', m => seen.push(m.id));
    const s = newGame(1);
    expect(checkMilestones(s)).toEqual([]);
    for (let h = 0; h < 700 && resOf(s, 'sword') < 1; h++) {
      const step = advise(s);
      if (step?.act) applyAct(s, step.act);
      for (const tip of tips(s)) if (tip.act) applyAct(s, tip.act, advisorSpare(s));
      advance(s, 1);
      for (const m of checkMilestones(s)) expect(s.meta.stamps[m.id]).toBe(s.hours);
    }
    off();
    console.log(`里程碑：${seen.join(' → ')}`);
    expect(new Set(seen).size).toBe(seen.length);
    // 第一座自建的就是民居（伐木小屋不在第一把剑的主线上）；锯木坊装上锯架才算开工，
    // 三线齐了才见着铁，最后是剑（炭窑/冶炼坊是剑之后的建材线）。
    // log_in 不排进这条次第：每日任务的木料奖励可能在第一座房子之前就进仓。
    expect(seen).toContain('log_in');
    const order = ['first_org', 'first_build', 'first_house', 'first_lumber', 'three_lines', 'first_ore', 'first_sword'];
    const at = order.map(id => seen.indexOf(id));
    expect(at.every(i => i >= 0)).toBe(true);
    expect([...at].sort((a, b) => a - b)).toEqual(at);
    // 走到第一把铁剑时，引导篇的图章全部达成；还没达成的那一排都是引导之后的目标
    const all = milestoneList(s);
    const rank = all.map(m => m.id);
    const left = all.filter(m => m.at === null).map(m => m.id);
    expect(left.length).toBeGreaterThan(0);
    expect(left.every(id => rank.indexOf(id) > rank.indexOf(GUIDE_LAST))).toBe(true);
    // 引导之后的目标各有各的拿法
    for (const m of all) expect(m.how.length).toBeGreaterThan(4);
  });
});
