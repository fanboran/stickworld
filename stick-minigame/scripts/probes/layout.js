// 基地布局巡检——建造菜单的两翼、街面余量、拓街、到仓距离，以及建筑面板的门口货堆。
//   node scripts/probe.mjs --demo app/game --file scripts/probes/layout.js --out temp/shots/layout
// 判读：两翼的"余 N 格"是否不同、切翼后卡片状态是否跟着变；拓街后余量是否 +16；
//       建筑面板是否写出"门口 X/40 · 到仓 N 格 · 运力 X×"，门口堆货是否在街景里看得见。

globalThis.__layout = [];
globalThis.mark = shot => {
  __game.advance(3.5);
  const s = __game.snapshot();
  globalThis.__layout.push({ shot, 时: s.hours, 人口: s.pop, 施工单: s.orders, 下一步: s.step?.goal ?? '—' });
};
//=> 01-open
mark('01-open');

//=> 02-at90
__game.autoTo(90);
mark('02-at90');

//=> 03-build
__game.open('build');
await new Promise(r => setTimeout(r, 800));

//=> 04-switch-wing
__game.tap('bm.side.1');
await new Promise(r => setTimeout(r, 500));

//=> 04b-mine
// 截图工装给足料：重点是看清街面余量与矿石侧落位，不是验证资源门槛（门槛有单测）
const s = __game.state();
s.res.log = 100;
s.res.plank = 50;
__game.tap('bm.side.2');
await new Promise(r => setTimeout(r, 500));

//=> 05-extend
__game.tap('bm.side.1');
await new Promise(r => setTimeout(r, 300));
__game.tap('bm.extend');
await new Promise(r => setTimeout(r, 700));

//=> 06-sawmill
__game.tap('sheet/close');
__game.advance(0.8);
// 门口堆一批货，看建筑面板的货堆/运距一行与街景箱子
const st = __game.state();
if (st.buildings.sawmill[0]) st.buildings.sawmill[0].out = { lumber: 30 };
__game.focus({ kind: 'building', b: 'sawmill', idx: 0 });
await new Promise(r => setTimeout(r, 900));

//=> 07-house
__game.tap('sheet/close');
__game.advance(0.8);
__game.focus({ kind: 'building', b: 'house', idx: 0 });
await new Promise(r => setTimeout(r, 900));

//=> 08-street
__game.focus({ kind: 'building', b: 'sawmill', idx: 0 });
await new Promise(r => setTimeout(r, 500));
__game.tap('sheet/close');
__game.advance(0.4);
const st2 = __game.state();
if (st2.buildings.sawmill[0]) st2.buildings.sawmill[0].out = { lumber: 40 };
await new Promise(r => setTimeout(r, 700));

return globalThis.__layout;
