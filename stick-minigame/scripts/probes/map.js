/* 地图巡检：立军开地图 → 点一座敌城摊开城情纸牌 → 再点一座自己的城。
   node scripts/probe.mjs --demo app/game --file scripts/probes/map.js --out temp/shots/map */

globalThis.__map = { army: __game.setupArmy() };
__game.open('map');
__game.advance(0.2);
//=> map
return { ids: __game.hits().filter(id => id.startsWith('map.')), army: __map.army.total };
//=> city
__game.tap('map.city.r0_2');
__game.advance(0.2);
return { sheet: __game.sheet()?.kind ?? null, ids: __game.hits().filter(id => id.startsWith('map.')) };
//=> attack
__game.tap('map.go.r0_2');
__game.advance(2.0);
return { sheet: __game.sheet()?.kind ?? null, battle: __game.hits().filter(id => id.startsWith('battle')) };
//=> skip
__game.tap('battle.skip');
__game.advance(0.6);
return { sheet: __game.sheet()?.kind ?? null };
//=> after
__game.advance(1.2);
__game.tap('sheet/close');
__game.advance(0.8);
return { sheet: __game.sheet()?.kind ?? null, owned: __game.state().world.cities.filter(c => c.owner === 'player').map(c => c.id) };
//=> owned
__game.tap('map.city.r0_2');
__game.advance(0.2);
return { ids: __game.hits().filter(id => id.startsWith('map.go.')) };
