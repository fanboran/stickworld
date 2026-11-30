/* 长跑切片（开发工装）——每 250 时打印一行人口/组织/建筑/库存/委托/远征，看看哪一段开始塌。
   用法：npx vitest run --config vitest.dev.config.ts tests/dev/soakTrace.test.ts
   可设 SOAK_HOURS、SOAK_SEED。 */

import { describe, it } from 'vitest';
import { advise, advisorSpare, applyAct, armyView, decidePetition, idlePeople, newGame, tips, advance, worldView } from '@/core';

const HOURS = Number(process.env.SOAK_HOURS ?? 10000);
const SEED = Number(process.env.SOAK_SEED ?? 7);
const STEP = 250;

describe('长跑切片', () => {
  it('每 250 时一行', () => {
    const s = newGame(SEED);
    const lines: string[] = [];
    for (let h = 0; h < HOURS; h++) {
      // 模拟玩家拍板：能办就选第一个办得成的选项，办不成再退到不要料的
      for (const p of [...s.court.pending]) {
        for (const ch of p.choices) if (decidePetition(s, p.id, ch.id).ok) break;
      }
      const step = advise(s);
      if (step?.act) applyAct(s, step.act);
      for (const t of tips(s)) if (t.act) applyAct(s, t.act, advisorSpare(s));
      for (let f = 0; f < 10; f++) advance(s, 0.1);
      if ((h + 1) % STEP !== 0) continue;
      const built = Object.values(s.buildings).reduce((a, list) => a + list.length, 0);
      const fitted = Object.values(s.buildings).reduce((a, list) => a + list.reduce((n, i) => n + Object.keys(i.interior).length, 0), 0);
      const av = armyView(s);
      const st = advise(s);
      const head = s.buildOrders[0];
      const headTxt = head
        ? `${head.b}:${head.kind}${head.phases.filter(p => p.waiting && !p.finished).map(p => p.name).join(',') || '-'}`
        : '-';
      lines.push(
        `@${String(h + 1).padStart(6)} 人 ${String(Object.keys(s.people).length).padStart(4)}（闲 ${idlePeople(s).length}）` +
        ` 组织 ${String(s.orgOrder.length - 1).padStart(3)} 房 ${String(built).padStart(3)} 装 ${String(fitted).padStart(3)} 扩岗 ${Object.values(s.orgs).reduce((n, o) => n + (o.capLv ?? 0), 0)}` +
        ` 仓 log ${Math.floor(s.res.log ?? 0)} lum ${Math.floor(s.res.lumber ?? 0)} plank ${Math.floor(s.res.plank ?? 0)} beam ${Math.floor(s.res.beam ?? 0)} ore ${Math.floor(s.res.iron_ore ?? 0)} ingot ${Math.floor(s.res.ingot ?? 0)} nail ${Math.floor(s.res.nail ?? 0)} crop ${Math.floor(s.res.crop ?? 0)}` +
        ` 队头 ${headTxt} 委托 ${s.market?.done ?? 0} 议事 ${s.court?.decided ?? 0} 胜 ${s.army.wins ?? 0}（${av.total} 人/${av.armed} 械）` +
        ` 城 ${worldView(s).empire}（${s.world.region ?? 0}片定）` +
        ` 下一步 ${st?.id ?? '-'}「${st?.text ?? ''}」${st?.act ? `act=${st.act.kind}` : ''}${st?.blocked ? ` 卡:${st.blocked}` : ''}`,
      );
    }
    console.log(lines.join('\n'));
  }, 240000);
});
