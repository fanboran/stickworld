/* 开局——十个人的落脚点：一座市政厅（大堂通铺）、一翼的一座仓库、够搭起第一条产线的家底。
   开局库存的铁钉是死扣的解法：梁柱构建筑的门窗环节要铁钉，而铁钉只有锻造坊出——先给几颗，链子才转得起来。 */

import { ITEM_IDS, type ItemId } from '../catalog/items';
import { BUILDINGS, BUILDING_IDS, type BuildingId } from '../catalog/buildings';
import { TERRAIN, TERRAIN_IDS, pileKey } from '../catalog/terrain';
import { DEFAULT_KNOBS, type AttrKey, type BuildingInst, type GameState } from './types';
import { STREET_BASE } from '../street';
import { feed } from './feed';
import { SAVE_VERSION } from './save';
import { addOrgRaw } from '../org/ops';
import { newPerson } from '../org/people';
import { mulberry32 } from '../util/rng';

export const START_POP = 10;

/** 开局家底：两天的木料、够铺一间屋顶的茅草、几颗铁钉 */
export function startStock(): Partial<Record<ItemId, number>> {
  const res: Partial<Record<ItemId, number>> = {};
  for (const id of ITEM_IDS) res[id] = 0;
  return Object.assign(res, { log: 30, crop: 30, thatch: 10, lumber: 20, plank: 10, nail: 4 });
}

export function newGame(seed: number): GameState {
  const s: GameState = {
    ver: SAVE_VERSION,
    seed,
    hours: 0,
    seq: { person: 1, org: 1 },
    knobs: { ...DEFAULT_KNOBS },
    res: startStock(),
    piles: {},
    wip: {},
    rates: {},
    people: {},
    orgs: {},
    orgOrder: [],
    buildings: {} as Record<BuildingId, BuildingInst[]>,
    cityLeft: [],
    cityRight: [],
    citySat: [],
    street: { left: STREET_BASE, right: STREET_BASE, lv: { left: 0, right: 0 } },
    buildOrders: [],
    orgTasks: [],
    intake: { log: false, iron_ore: false, crop: false },
    wear: { cart: 0, sword: 0 },
    timers: { hr: 0, pop: 0, satHint: 0, auto: 0, world: 0 },
    upgraded: false,
    feed: [],
    army: { mobilized: [], wins: 0, cleared: [], round: 0, waveCleared: [], last: null, readyAt: 0 },
    market: { offers: [], nextAt: 6, nextId: 1, done: 0, missed: 0 },
    court: { pending: [], nextAt: 10, nextId: 1, decided: 0, ignored: 0 },
    daily: { day: 1, goals: [], base: { built: 0, contracts: 0, wins: 0, decided: 0, staffed: 0 }, done: 0 },
    charter: { shift: 'normal', creed: 'open' },
    world: {},
    meta: { stats: {}, stamps: {}, tutorial: { step: 0, done: false } },
  };
  for (const id of BUILDING_IDS) s.buildings[id] = [];
  // 自带建筑各一座；仓库落在哪一翼由 seed 定
  for (const id of BUILDING_IDS) {
    if (BUILDINGS[id].prebuilt) s.buildings[id].push({ interior: {}, org: 0, storeys: 1 });
  }
  const wing = mulberry32(seed)() < 0.5 ? s.cityLeft : s.cityRight;
  wing.push({ b: 'warehouse', idx: 0 });
  // 三类产地的场地堆先立账（开局空堆，采了才有）
  for (const t of TERRAIN_IDS) {
    for (const item of TERRAIN[t].products) s.piles[pileKey(t, item)] = 0;
  }
  s.piles[pileKey('field', 'thatch')] = 0;

  const hall = addOrgRaw(s, 'hall', true);
  s.buildings.hall[0].org = hall.id;
  hall.bldg = { b: 'hall', idx: 0 };
  const seat = (name: string, slot: string, attr?: Record<AttrKey, number>): void => {
    const p = newPerson(s, name, { attr, founder: true });
    hall.slots[slot].persons.push(p.id);
    p.org = hall.id;
    p.slot = slot;
  };
  // 开创班底：市政厅六槽皆有人顶岗（市长/军事/行政/生产/运输/情报），余人待业。
  // 槽里先坐的是人，不是一人组织；生产局一类机构是之后在槽里构筑的升级。
  seat('你', 'mayor', { str: 5, int: 6, agi: 5, cft: 5, cmd: 7 });
  seat('动员官', 'military', { str: 6, int: 4, agi: 5, cft: 4, cmd: 6 });
  for (const slot of ['admin', 'prod', 'transport', 'intel'] as const) {
    seat('', slot);
  }
  for (let i = 0; i < START_POP - 6; i++) newPerson(s, '');

  feed(s, '十个人落脚林边', 'good');
  return s;
}
