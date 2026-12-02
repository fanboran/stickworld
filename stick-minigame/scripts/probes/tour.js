// 核心循环巡检——在真界面上一路"照做"：每到一站截一张图、记一笔现状，最后打印时间线。
// 一条命令出整组验收图：
//   node scripts/probe.mjs --demo app/game --file scripts/probes/tour.js --out temp/shots/tour
//   node scripts/probe.mjs --demo app/game --file scripts/probes/tour.js --out temp/shots/tour-360 --size 360x780
// 判读：相邻两站隔多久出一枚新图章；"下一步"有没有长时间只能等、等的是什么；待业人数有没有堆着；
//       每张图上"下一步"读不读得懂、该点的东西在不在线；提示条里有没有挂着解决不了的警告。
// （标记行之后的代码是这一步，各是一次独立的调用；跨步要留的东西挂到 globalThis 上。
//   每站先推几秒把提示条、横幅这些一闪而过的东西放完，再记现状、截图。）

globalThis.__tour = [];
globalThis.mark = shot => {
  // 一闪而过的东西（提示条约 2.5 秒、横幅约 4 秒）放完再截，图上只剩常驻件
  __game.advance(4.5);
  const s = __game.snapshot();
  globalThis.__tour.push({ shot, 时: s.hours, 人口: s.pop, 待业: s.idle, 组织: s.orgs, 施工单: s.orders, 下一步: s.step?.goal ?? '—', 能照做: !!s.step?.act, 提示: s.tips.join(','), 图章: s.stamps.length });
};
//=> 01-open
mark('01-open');

//=> 02-at20
__game.autoTo(20);
mark('02-at20');

//=> 03-at60
__game.autoTo(60);
mark('03-at60');

//=> 04-at120
__game.autoTo(120);
mark('04-at120');

//=> 05-build
__game.open('build');
await new Promise(r => setTimeout(r, 700));

//=> 06-hall
__game.tap('sheet/close');
__game.advance(0.8);
__game.open('hall');
await new Promise(r => setTimeout(r, 900));

//=> 07-house
__game.tap('sheet/close');
__game.advance(0.8);
__game.open('house');
await new Promise(r => setTimeout(r, 900));

//=> 08-org
__game.tap('sheet/close');
__game.advance(0.8);
__game.open('org');
await new Promise(r => setTimeout(r, 900));

//=> 09-wh
__game.tap('tabs.2');
await new Promise(r => setTimeout(r, 900));

//=> 10-settings
__game.tap('tabs.0');
__game.advance(0.3);
__game.open('settings');
await new Promise(r => setTimeout(r, 700));
__game.tap('set.done');
__game.advance(0.8);

//=> 11-at180
__game.autoTo(180);
mark('11-at180');

//=> 12-at300
__game.autoTo(300);
mark('12-at300');

//=> 13-at420
__game.autoTo(420);
mark('13-at420');

//=> 14-at540
__game.autoTo(540);
mark('14-at540');

//=> 15-map
__game.tap('tabs.5');
await new Promise(r => setTimeout(r, 900));

//=> 16-overview
__game.tap('hud.overview');
await new Promise(r => setTimeout(r, 900));

return globalThis.__tour;
