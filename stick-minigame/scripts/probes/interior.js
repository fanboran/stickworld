// 室内动线巡检：建筑剖面的设备落位、选中空格、挪到门口后的动线与产出。
//   node scripts/probe.mjs --demo app/game --file scripts/probes/interior.js --out temp/shots/interior
// 判读：剖面上设备按格落位、成员在设备间走；点设备后出现空格虚线；
//       挪到门口后动线系数上升，建筑面板写"动线 1.1x"。

globalThis.__interior = [];
globalThis.mark = shot => {
  __game.advance(1);
  const s = __game.snapshot();
  const b = __game.state().buildings.sawmill?.[0];
  __interior.push({ shot, 时: s.hours, 设备: b ? Object.keys(b.interior).join(',') : '—', 落位: b?.layout?.['saw_horse'], 返工: b?.rework ?? 0 });
};

//=> 01-open
__game.autoTo(120);
mark('01-open');

//=> 02-building
// 打开锯木坊；没有这座建筑就退到民居，至少验剖面能画
const s0 = __game.state();
let key = 'sawmill#0';
if (!s0.buildings.sawmill?.length) key = `house#${Math.max(0, s0.buildings.house.length - 1)}`;
__game.focus({ kind: 'building', b: key.slice(0, key.indexOf('#')), idx: Number(key.slice(key.indexOf('#') + 1)) });
await new Promise(r => setTimeout(r, 700));
mark('02-building');

//=> 03-pick
// 选中第一件已装设备（没有设备就只截剖面）
const b0 = __game.state().buildings.sawmill?.[0];
globalThis.__pickItem = b0 && Object.keys(b0.interior).find(id => b0.interior[id]);
if (__pickItem && __game.rectOf(`bs.dev.${__pickItem}`)) __game.tap(`bs.dev.${__pickItem}`);
await new Promise(r => setTimeout(r, 500));
mark('03-pick');

//=> 04-cells
// 往门口挪：挑离门最近的空位（格号在 id 尾段），验"挪近→动线升"
const hits = __game.hits();
globalThis.__pickCell = hits
  .filter(id => id.startsWith('bs.cell.'))
  .sort((a, b) => {
    const ca = Number(a.split('.')[3]);
    const cb = Number(b.split('.')[3]);
    return Math.abs(ca + 1 - 8) - Math.abs(cb + 1 - 8);
  })[0];
if (__pickItem && __pickCell) __game.tap(__pickCell);
await new Promise(r => setTimeout(r, 700));
mark('04-cells');

//=> 05-after
// 关掉再开，动线与新落位应当留住
__game.tap('sheet/close');
await new Promise(r => setTimeout(r, 600));
__game.focus({ kind: 'building', b: 'sawmill', idx: 0 });
await new Promise(r => setTimeout(r, 600));
mark('05-after');

return globalThis.__interior;
