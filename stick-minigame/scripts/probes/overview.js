/* 总览巡检：跑到第 63 时 → 开总览看章程段与委托板。
   node scripts/probe.mjs --demo app/game --file scripts/probes/overview.js --out temp/shots/overview */

__game.autoTo(63);
__game.open('overview');
__game.advance(0.4);
//=> overview
return { charter: __game.hits().filter(id => id.startsWith('charter.')), court: __game.sheet()?.kind ?? null };
//=> flows
__game.drag(195, 1100, 195, 350);
__game.advance(0.3);
return { flows: __game.hits().filter(id => id.startsWith('flow.')) };
