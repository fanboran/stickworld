/* 供料接线巡检：组织卡的接线行 → 抽屉切料/选供货方 → 改预留档 → 关掉回卡面看摘要。
   node scripts/probe.mjs --demo app/game --file scripts/probes/wires.js --out temp/shots/wires
   判读：锯木坊卡上出现"供料接线 0/3"；点开抽屉列出进料与供货方；接上伐木队后
         出现"原木 ← 伐木队 · 留 20"、预留档可切；关掉后卡面摘要与 1/3 同步。 */

globalThis.__wires = [];
globalThis.mark = shot => {
  __game.advance(1);
  const s = __game.snapshot();
  globalThis.__wires.push({ shot, 时: s.hours, 料: __game.hits().filter(id => id.startsWith('wire.')).length });
};

//=> 01-org
__game.autoTo(120);
const saw = Object.values(__game.state().orgs).find(o => o.tpl === 'sawmill');
globalThis.__saw = saw;
__game.focus({ kind: 'org', id: __saw.id });
for (let i = 0; i < 14; i++) {
  const r = __game.rectOf(`wire.${__saw.id}`);
  if (r && r.y > 90 && r.y < 640) break;
  __game.drag(180, 640, 180, 320);
  await new Promise(r2 => setTimeout(r2, 220));
}
mark('01-org');

//=> 02-drawer
if (__game.rectOf(`wire.${__saw.id}`)) __game.tap(`wire.${__saw.id}`);
else __game.openWire(__saw.id);
await new Promise(r => setTimeout(r, 700));
mark('02-drawer');

//=> 03-wired
// 选第一个供货方（原木→伐木队/采集中心）；没有行就什么也不点，截图看空态
if (__game.rectOf(`wire.s.${__saw.id}.0`)) __game.tap(`wire.s.${__saw.id}.0`);
await new Promise(r => setTimeout(r, 700));
mark('03-wired');

//=> 04-keep40
// 预留档切到 40 件（出现"留 40"）
if (__game.rectOf('wire.k.2')) __game.tap('wire.k.2');
await new Promise(r => setTimeout(r, 600));
mark('04-keep40');

//=> 05-card
// 关掉回组织页：卡面摘要应写"原木 ← … · 留 40"，计数 1/3
__game.tap('sheet/close');
await new Promise(r => setTimeout(r, 700));
for (let i = 0; i < 14; i++) {
  const r = __game.rectOf(`wire.${__saw.id}`);
  if (r && r.y > 90 && r.y < 640) break;
  __game.drag(180, 640, 180, 320);
  await new Promise(r2 => setTimeout(r2, 220));
}
mark('05-card');

return globalThis.__wires;
