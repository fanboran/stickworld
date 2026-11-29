/* 节奏追踪（开发工装）——照着"下一步"一路走到第一把铁剑，把每一时花在哪种状态上报出来：
   可照做、施工中、筹建中、等料、等人、攒料、别的卡住。另列最长的一段段空等，和每一步出现的时刻。
   回答的问题是"玩家这段时间在等什么、最长要等多久"——调节奏前后各跑一遍对比。

   用法:
     npx vitest run --config vitest.dev.config.ts tests/dev/pacingTrace.test.ts
     PACE_DETAIL=1 npx vitest run --config vitest.dev.config.ts tests/dev/pacingTrace.test.ts    另列每一步出现的时刻
   可用 PACE_SEED 换一局。 */

import { describe, expect, it } from 'vitest';
import { advise, advisorSpare, applyAct, armyView, checkMilestones, idlePeople, newGame, tips, advance, type GameState } from '@/core';

const HOURS = Number(process.env.PACE_HOURS ?? 540);
const SEED = Number(process.env.PACE_SEED ?? 7);

/** 一步"下一步"此刻算哪种状态 */
function kindOf(s: GameState): string {
  const step = advise(s);
  if (!step) return '引导走完';
  if (step.act) return '可照做';
  if (step.blocked) return step.blocked === '等料' ? '等料' : `卡住：${step.blocked}`;
  if (step.id === 'logs') return '攒料';
  if (step.id.startsWith('staff:')) return '派工';
  if (step.text.startsWith('盖') || step.text.startsWith('装')) return '施工中';
  if (step.text.startsWith('筹建')) return '筹建中';
  if (step.text.includes('等移民')) return '等人';
  return `别的：${step.text}`;
}

describe('节奏追踪', () => {
  it('照着引导走到第一把铁剑：每一时花在什么上', () => {
    const s = newGame(SEED);
    const spent = new Map<string, number>();
    /** 连续同一种状态的一段：[状态, 起, 止] */
    const runs: [string, number, number][] = [];
    const steps: [number, string, string][] = [];
    let lastStep = '';
    for (let h = 0; h < HOURS; h++) {
      const step = advise(s);
      if (step?.act) applyAct(s, step.act);
      for (const t of tips(s)) if (t.act) applyAct(s, t.act, advisorSpare(s));
      const kind = kindOf(s);
      spent.set(kind, (spent.get(kind) ?? 0) + 1);
      const last = runs[runs.length - 1];
      if (last && last[0] === kind) last[2] = h + 1;
      else runs.push([kind, h, h + 1]);
      const key = `${step?.id ?? '—'}｜${step?.text ?? ''}`;
      if (key !== lastStep) {
        lastStep = key;
        steps.push([h, step?.id ?? '—', `${step?.goal ?? ''}｜${step?.text ?? ''}${step?.blocked ? `｜${step.blocked}` : ''}`]);
      }
      for (let f = 0; f < 10; f++) advance(s, 0.1);
      checkMilestones(s);
    }
    const sword = s.feed.findIndex(() => false);
    void sword;
    const lines: string[] = [];
    const shifts = Object.values(s.orgs).reduce((n, o) => n + (o.capLv ?? 0), 0);
    const av = armyView(s);
    lines.push(`种子 ${SEED}，走到第 ${HOURS} 时：人口 ${Object.keys(s.people).length}（待业 ${idlePeople(s).length}），组织 ${s.orgOrder.length - 1}（扩岗 ${shifts} 层），委托 ${s.market?.done ?? 0} 单，远征 ${s.army.wins ?? 0} 胜（${av.squads.length} 班 ${av.total} 人，有兵器 ${av.armed}，伤 ${av.injured}），图章 ${Object.keys(s.meta.stamps).length}`);
    lines.push(`目标切换 ${steps.length} 次，平均每 ${(HOURS / Math.max(1, steps.length)).toFixed(1)} 时换一件事`);
    lines.push('— 每一时花在什么上 —');
    for (const [k, v] of [...spent].sort((a, b) => b[1] - a[1])) lines.push(`  ${String(v).padStart(4)} 时  ${k}`);
    lines.push('— 最长的六段空等（同一种状态连着） —');
    for (const [k, a, b] of runs.filter(r => r[0] !== '可照做').sort((x, y) => y[2] - y[1] - (x[2] - x[1])).slice(0, 6)) {
      lines.push(`  ${String(b - a).padStart(4)} 时  第 ${a}→${b} 时  ${k}`);
    }
    if (process.env.PACE_DETAIL) {
      lines.push('— 每一步出现的时刻 —');
      for (const [h, id, text] of steps) lines.push(`  @${String(h).padStart(3)}  ${id.padEnd(14)} ${text}`);
    }
    console.log(lines.join('\n'));
    // 这件工装自己得跑得动：引导至少走到了采矿
    expect(s.orgOrder.length).toBeGreaterThan(5);
  });
});
