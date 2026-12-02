/* 战斗演出巡检：立一支常备军 → 走界面出征路径开演 → 中场两张 → 跳过 → 战报。
   node scripts/probe.mjs --demo app/game --file scripts/probes/battle-flow.js --out temp/shots/battle
   工位钩子见 src/app/game.demo.ts 的 setupArmy / trial。 */

globalThis.__bf = { army: __game.setupArmy(), r: __game.trial('camp') };
__game.advance(2.0);
//=> fighting
return { army: __bf.army.total, ok: __bf.r.ok, sheet: __game.sheet()?.kind ?? null, battleIds: __game.hits().filter(id => id.startsWith('battle')) };
//=> fighting2
__game.advance(2.4);
return { tab: __game.snapshot().tab, sheet: __game.sheet()?.kind ?? null };
//=> report
__game.tap('battle.skip');
__game.advance(0.8);
return { sheet: __game.sheet()?.kind ?? null, wins: __game.state().army.wins };
