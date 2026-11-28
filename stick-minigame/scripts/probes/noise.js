// 乱点扰动巡检——照着"下一步"之外乱开面板、乱点街面，再回到引导：引导还接得上。
//   node scripts/probe.mjs --demo app/game --file scripts/probes/noise.js --out temp/shots/noise
// 判读：最后一站的图章里要有第一座民居/第一把铁剑这条线；「下一步」不空、不卡在某个打不开的面板。
// （随机数用固定种子，跑出来可复现；只点面板与街面，不点照做/建造卡这类真会改状态的按钮。）

globalThis.__seed = 7;
globalThis.rnd = () => {
  __seed = (__seed * 1664525 + 1013904223) >>> 0;
  return __seed / 4294967296;
};

//=> 01-before
__game.autoTo(20);
__game.advance(3);
return { hours: __game.snapshot().hours, stamps: __game.snapshot().stamps };

//=> 02-noise
const opened = [];
for (let i = 0; i < 30; i++) {
  const r = rnd();
  if (r < 0.3) {
    __game.tapAt(24 + rnd() * 330, 420 + rnd() * 250);
    opened.push('scene');
  } else if (r < 0.42) {
    __game.open('build');
    opened.push('build');
  } else if (r < 0.54) {
    __game.open('hall');
    opened.push('hall');
  } else if (r < 0.66) {
    __game.open('org');
    opened.push('org');
  } else if (r < 0.76) {
    __game.open('settings');
    opened.push('settings');
  } else if (r < 0.86) {
    __game.open('wh');
    opened.push('wh');
  } else {
    __game.open('house');
    opened.push('house');
  }
  __game.advance(0.5);
  // 收拾现场：设置用「完成」，抽屉用叉，页签回城镇
  __game.tap('set.done');
  if (__game.sheet()) __game.tap('sheet/close');
  __game.tap('tabs.0');
  __game.advance(0.4);
}
return { opened: [...new Set(opened)], sheet: __game.sheet()?.kind ?? null, tab: __game.snapshot().tab };

//=> 03-after
__game.autoTo(150);
__game.advance(4.5);
const s = __game.snapshot();
return { hours: s.hours, stamps: s.stamps, step: s.step?.goal ?? null, sheet: __game.sheet()?.kind ?? null };
