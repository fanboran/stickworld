/* 组织与建筑巡检：跑到第 63 时 → 开组织页（编制图）→ 点一个节点换下面那张卡 → 开一座民居看剖面。
   node scripts/probe.mjs --demo app/game --file scripts/probes/org.js --out temp/shots/org */

__game.autoTo(63);
__game.open('org');
__game.advance(0.4);
//=> org
return { orgs: __game.hits().filter(id => id.startsWith('tree.')).length };
//=> node
const ids = __game.hits().filter(id => id.startsWith('tree.'));
__game.tap(ids[Math.min(6, ids.length - 1)]);
__game.advance(0.3);
return { picked: ids[Math.min(6, ids.length - 1)], slots: __game.hits().filter(id => id.startsWith('slot.')).length };
//=> building
__game.open('house');
__game.advance(0.5);
return { sheet: __game.sheet()?.kind ?? null };
//=> workshop
__game.focus({ kind: 'building', b: 'sawmill', idx: 0 });
__game.advance(0.5);
return { sheet: __game.sheet()?.kind ?? null };
