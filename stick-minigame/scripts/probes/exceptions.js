/* 例外队列巡检：跑到有产线卡住 → 开总览页看「例外」 → 点第一个处置选项 → 回看卡点是否变化。
   node scripts/probe.mjs --demo app/game --port 3000 --file scripts/probes/exceptions.js --out temp/shots/exceptions
   判读：总览顶部出现"例外 N 件"，每条写组织·卡点与 2~3 个处置选项（补人/增产/补采集队/停线…）；
         点处置后按钮消失或卡点改写，呈报里出现对应结果。 */

globalThis.__ex = [];
globalThis.mark = shot => {
  __game.advance(1);
  const s = __game.snapshot();
  globalThis.__ex.push({ shot, 时: s.hours, 例外: __game.hits().filter(id => id.startsWith('ex.')).length, 选项: __game.hits().filter(id => id.startsWith('exf.')).length });
};

//=> 01-overview
__game.autoTo(150);
__game.open('overview');
await new Promise(r => setTimeout(r, 700));
mark('01-overview');

//=> 02-fix
// 点第一个"真处置"选项（先停线是退路，留到最后）
const choices = __game.hits().filter(id => id.startsWith('exf.'));
const pick = choices.find(id => !id.includes('.stop:')) ?? choices[0];
globalThis.__pick = pick;
if (pick) __game.tap(pick);
await new Promise(r => setTimeout(r, 700));
mark('02-fix');

//=> 03-after
await new Promise(r => setTimeout(r, 400));
mark('03-after');

return { pick: globalThis.__pick ?? null, ...globalThis.__ex };
