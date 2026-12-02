/* 长跑诊断（开发工装）——跑到指定时数，把场地堆、门口货堆、运输队设置与各组织停摆原因摊开。
   用法：SOAK_HOURS=3000 npx vitest run --config vitest.dev.config.ts tests/dev/soakDiag.test.ts */

import { describe, it } from 'vitest';
import {
  advise, advisorSpare, applyAct, catCap, catTotal, decidePetition, newGame, tips, advance, liveOrgs, stallInfo, outTotal, orgThroughput, streetCap, streetUsed, warehouseCount,
} from '@/core';

const HOURS = Number(process.env.SOAK_HOURS ?? 3000);
const SEED = Number(process.env.SOAK_SEED ?? 7);

describe('长跑诊断', () => {
  it('摊开卡点', () => {
    const s = newGame(SEED);
    for (let h = 0; h < HOURS; h++) {
      for (const p of [...s.court.pending]) {
        for (const ch of p.choices) if (decidePetition(s, p.id, ch.id).ok) break;
      }
      const step = advise(s);
      if (step?.act) applyAct(s, step.act);
      for (const t of tips(s)) if (t.act) applyAct(s, t.act, advisorSpare(s));
      for (let f = 0; f < 10; f++) advance(s, 0.1);
    }
    console.log('=== piles ===', s.piles);
    console.log('=== intake ===', s.intake);
    console.log('=== warehouse ===', { count: warehouseCount(s), basic: [catTotal(s, 'basic'), catCap(s, 'basic')], mat: [catTotal(s, 'mat'), catCap(s, 'mat')], prod: [catTotal(s, 'prod'), catCap(s, 'prod')] });
    console.log('=== street ===', { left: [streetUsed(s, 'left'), streetCap(s, 'left')], right: [streetUsed(s, 'right'), streetCap(s, 'right')] });
    console.log('=== res ===', Object.fromEntries(Object.entries(s.res).filter(([, n]) => (n ?? 0) > 1)));
    console.log('=== orders ===', s.buildOrders.map(o => `${o.b}:${o.kind}${o.phases.some(p => p.waiting) ? ' wait' : ''}`));
    console.log('=== outbox ===', Object.entries(s.buildings).flatMap(([b, list]) =>
      list.map((inst, i) => [`${b}#${i}`, inst.org, outTotal(inst), inst.out] as const)
        .filter(([, , n]) => n > 0)));
    for (const org of liveOrgs(s)) {
      if (!org.bldg) continue;
      const inst = s.buildings[org.bldg.b]?.[org.bldg.idx];
      console.log(`${org.name}#${org.id}@${org.bldg.b}#${org.bldg.idx} out=${outTotal(inst)} stalls=${stallInfo(s, org).join('/')} flow=${JSON.stringify(orgThroughput(s, org).binding)}`);
    }
    const transport = liveOrgs(s).find(o => o.tpl === 'transport');
    console.log('=== transport ===', transport && { slots: Object.fromEntries(Object.entries(transport.slots).map(([k, v]) => [k, v.persons.length])), settings: transport.settings });
    const forge = liveOrgs(s).find(o => o.tpl === 'forge');
    console.log('=== forge slots ===', forge && Object.fromEntries(Object.entries(forge.slots).map(([k, v]) => [
      k, v.persons.map(pid => `${s.people[pid]?.name ?? '?'}:${s.people[pid]?.injured ?? '?'}`),
    ])));
  }, 240000);
});
