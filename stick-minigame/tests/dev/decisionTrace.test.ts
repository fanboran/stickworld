/* 决策轨迹（开发工装）——把“下一步 + 提示 + 议事”按真实玩家节奏跑，记录每一次决策：
   类型（act.kind / court / tips）与实例（建哪座、打哪处、扩哪株、接哪单）。
   用途：验收“10 小时可玩”时，看新决策类型出现的真实时刻，以及之后是不是只剩同一类型的实例重复。
   用法：npx vitest run --config vitest.dev.config.ts tests/dev/decisionTrace.test.ts
   可设 DECISION_HOURS、DECISION_SEED。×1 下 1 游戏时 = 1 真实秒，10 小时 = 36000 游戏时。 */

import { describe, it } from 'vitest';
import { advise, applyAct, decidePetition, dispatch, newGame, orgExceptions, tips, advance, type Act } from '@/core';

const HOURS = Number(process.env.DECISION_HOURS ?? 10000);
const SEED = Number(process.env.DECISION_SEED ?? 7);

/** 决策类型：同一类操作算一种决策 */
const kindOf = (a: Act): string => a.kind;
/** 决策实例：同类操作落在不同目标上（换皮指标——实例再多，类型还是一种） */
function instanceOf(a: Act): string {
  switch (a.kind) {
    case 'build':
      return `build:${a.b}`;
    case 'streetExtend':
      return `streetExtend:${a.side}`;
    case 'install':
      return `install:${a.b}:${a.item}`;
    case 'ensureOrg':
      return `ensureOrg:${a.tpl}`;
    case 'armyTrial':
      return `armyTrial:${a.site ?? 'head'}`;
    case 'worldAssault':
      return `worldAssault:${a.city}`;
    case 'orgUpgrade':
    case 'orgExpand':
      return `${a.kind}:${a.org}`;
    case 'orgRule':
      return `orgRule:${a.org}:${a.rule.act?.kind ?? ''}:${a.rule.act?.step ?? ''}`;
    case 'marketTake':
    case 'marketDeliver':
      return `${a.kind}:${a.id}`;
    default:
      return a.kind;
  }
}

interface Hit {
  at: number;
  kind: string;
  inst: string;
}

describe('决策轨迹', () => {
  it(`跑 ${HOURS} 时，统计新决策类型出现的真实时刻与重复`, () => {
    const s = newGame(SEED);
    const hits: Hit[] = [];
    const decide = (a: Act | null | undefined): void => {
      if (!a) return;
      if (applyAct(s, a).ok) hits.push({ at: s.hours, kind: kindOf(a), inst: instanceOf(a) });
    };
    for (let h = 0; h < HOURS; h++) {
      for (const p of [...s.court.pending]) {
        for (const ch of p.choices) {
          if (decidePetition(s, p.id, ch.id).ok) {
            hits.push({ at: s.hours, kind: 'court', inst: `court:${p.title}` });
            break;
          }
        }
      }
      decide(advise(s)?.act);
      for (const t of tips(s)) decide(t.act);
      // 例外：按案上的第一个"真处置"选项办（先停线是退路，自动玩家不主动选）
      for (const ex of orgExceptions(s)) {
        for (const ch of ex.choices) {
          if (ch.id.startsWith('stop:')) continue;
          if (dispatch(s, ch.cmd).ok) {
            hits.push({ at: s.hours, kind: 'orgFix', inst: `orgFix:${ex.org}:${ch.id}` });
            break;
          }
        }
      }
      for (let f = 0; f < 10; f++) advance(s, 0.1);
    }

    // 类型首次出现：真实分钟（×1 下 1 游戏时 = 1 真实秒）
    const firstKind = new Map<string, number>();
    const kindCount = new Map<string, number>();
    const instCount = new Map<string, number>();
    for (const x of hits) {
      if (!firstKind.has(x.kind)) firstKind.set(x.kind, x.at);
      kindCount.set(x.kind, (kindCount.get(x.kind) ?? 0) + 1);
      instCount.set(x.inst, (instCount.get(x.inst) ?? 0) + 1);
    }
    const debut = [...firstKind.entries()].sort((a, b) => a[1] - b[1]);
    let maxGap = 0;
    let gapAt = 0;
    for (let i = 1; i < debut.length; i++) {
      const gap = debut[i][1] - debut[i - 1][1];
      if (gap > maxGap) {
        maxGap = gap;
        gapAt = debut[i - 1][1];
      }
    }
    const mins = (h: number): string => `${(h / 60).toFixed(1)} 分`;
    const lines: string[] = [];
    lines.push(`决策 ${hits.length} 次；类型 ${firstKind.size} 种；实例 ${instCount.size} 种；跑 ${HOURS} 游戏时（×1 ≈ ${(HOURS / 3600).toFixed(2)} 真实小时）`);
    lines.push('类型首现（真实分钟）：');
    for (const [k, at] of debut) lines.push(`  ${mins(at).padStart(8)}  ${k}（${kindCount.get(k)} 次）`);
    lines.push(`最长“无新类型”间隔：${mins(maxGap)}（从 ${mins(gapAt)} 起）`);
    // 实例重复前几名：同一决策类型换目标重复，就是换皮
    const top = [...instCount.entries()].sort((a, b) => b[1] - a[1]).slice(0, 12);
    lines.push('高频实例（同一决策反复做）：');
    for (const [k, n] of top) lines.push(`  ${String(n).padStart(4)} 次  ${k}`);
    const lastDebut = debut.length ? debut[debut.length - 1][1] : 0;
    lines.push(`最后一次新类型出现在 ${mins(lastDebut)}；之后到 ${mins(HOURS)} 全是重复。`);
    console.log(lines.join('\n'));
  }, 300000);
});
