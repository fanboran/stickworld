/* MVP 巡检：总览页只剩例外/签到/今日/产线/图章/呈报；签到能领、今日事能领。
   node scripts/probe.mjs --demo app/game --port 3000 --file scripts/probes/mvp.js --out temp/shots/mvp */

globalThis.__mvp = [];
globalThis.mark = shot => {
  __game.advance(1);
  const s = __game.snapshot();
  globalThis.__mvp.push({ shot, 时: s.hours, 例外: __game.hits().filter(id => id.startsWith('exf.')).length, 签到: __game.hits().includes('checkin.claim') });
};

//=> 01-overview
__game.autoTo(150);
__game.open('overview');
await new Promise(r => setTimeout(r, 700));
mark('01-overview');

//=> 02-checkin
// 滚到签到/今日区（总览一屏放不下）
__game.drag(180, 650, 180, 330);
await new Promise(r => setTimeout(r, 300));
if (__game.rectOf('checkin.claim')) __game.tap('checkin.claim');
await new Promise(r => setTimeout(r, 600));
mark('02-checkin');

//=> 03-daily
const claim = __game.hits().find(id => id.startsWith('daily.') && !id.includes(':'));
if (claim) __game.tap(claim);
await new Promise(r => setTimeout(r, 600));
mark('03-daily');

return globalThis.__mvp;
