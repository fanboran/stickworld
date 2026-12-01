/* 世界层——平原八城邦：地图上不止你一座城。
   每座城邦有一本账：人口、容量头寸、财富、守军、归属政权。世界日（24 游戏时）结一次账——
   人口按 logistic×活力长（薄土之地近乎停滞）、近满的城向最近的空城迁人、财富与守军跟着人口长；
   强邻吞并弱邻（碎→合的活地图，首都在哪、谁在崛起都看得见）。
   玩家用常备军逐城攻取：打赢易手、缴获一笔、此后按日纳贡；守军按城的规模档换装。
   口径取自正片世界模型分支的城市账本（CityState/WorldLedger），这里按小游戏裁剪成可离线补算的纯函数。 */

import { type BattleForm, type BattleResult, type BattleSpec, type FighterSpec, type SquadSpec, runBattle } from '../battle';
import type { ItemId } from '../catalog/items';
import { ITEMS } from '../catalog/items';
import { ATTR_KEYS, type ArmyLast, type AttrKey, type CityState, type GameState } from '../state/types';
import { deriveRng } from '../util/rng';
import { fail, type Result } from '../util/result';
import { housingCap } from '../org/base';
import { addImmigrant } from '../org/people';
import { report } from '../org/ops';
import { armySide, armyView } from './army';
import { applyOutcomes } from './outcomes';
import { addCappedRes } from './deposit';
import type { TickCtx } from './ctx';
import { LEVEL_BANDS, citiesOfRegion, regionName, regionOf, spawnRegion, PLAYER, FACTIONS, ensureWorld } from './worldGen';
import { EPS } from '../util/math';

/** 世界日：每 24 游戏时结一次账 */
export const WORLD_DAY = 24;

const clamp = (v: number, lo: number, hi: number): number => Math.max(lo, Math.min(hi, v));

export { PLAYER, FACTIONS, ensureWorld } from './worldGen';

export const cityById = (s: GameState, id: string): CityState | undefined =>
  (s.world.cities ?? []).find(c => c.id === id);

/** 玩家名下的城（所有版图） */
export const ownedCities = (s: GameState): CityState[] =>
  (s.world.cities ?? []).filter(c => c.owner === PLAYER);

/** 城邦守军：人数按 garrison，装备按规模档；头目更硬 */
export function cityDefenders(city: CityState): BattleSpec['defender'] {
  const gear = (chief: boolean, i: number): FighterSpec['gear'] => {
    if (city.level >= 3) return { weapon: 'sword', shield: true, armor: chief ? 'lamellar' : 'padded_armor', helm: chief, ammo: 0 };
    if (city.level === 2) return { weapon: 'sword', shield: chief || i % 2 === 0, armor: chief ? 'padded_armor' : null, helm: chief, ammo: 0 };
    return chief
      ? { weapon: 'sword', shield: true, armor: null, helm: false, ammo: 0 }
      : { weapon: 'spear', shield: false, armor: null, helm: false, ammo: 0 };
  };
  const squads: SquadSpec[] = [];
  for (let made = 0; made < city.garrison; made += 7) {
    const size = Math.min(7, city.garrison - made);
    const members: FighterSpec[] = [];
    for (let i = 0; i < size; i++) {
      const chief = made === 0 && i === 0;
      const base = 3 + city.level;
      const attr = {} as Record<AttrKey, number>;
      for (const k of ATTR_KEYS) attr[k] = base + (chief ? 2 : 0);
      members.push({ pid: 0, name: chief ? `${city.name}守将` : `${city.name}守军`, attr, gear: gear(chief, i), militia: false });
    }
    squads.push({ name: `${city.name}守军${squads.length + 1}队`, members, leader: 0 });
  }
  return { squads, personality: 'aggressive', defaultOrder: 'hold' };
}

const formOf = (city: CityState): BattleForm => (city.level >= 3 ? 'town' : city.level === 2 ? 'fortress' : 'camp');

/** 世界日：结一次账——迁人 → 逐城成长 → 强邻吞并。纯函数，离线补算逐位相同 */
export function worldDay(s: GameState): void {
  const cities = ensureWorld(s);
  s.world.day = (s.world.day ?? 0) + 1;
  // 这一片全归玩家：残部退守下一片，新版图八城（地名与底子随片号换）
  const region = regionOf(s);
  const here = citiesOfRegion(s, region);
  if (here.length && here.every(c => c.owner === PLAYER)) {
    const next = region + 1;
    s.world.region = next;
    spawnRegion(s, next);
    say(s, `${regionName(region)}已定，残部退守${regionName(next)}——新版图八城又起`);
  }
  migrate(s, cities);
  for (const c of cities) grow(c);
  war(s, cities);
  tribute(s, cities);
}

/** 政权的实力与城的归属变了，页签与图章都读它；这里只广播一条呈报 */
const say = (s: GameState, text: string): void => report(s, text, 'warn');

/** 迁人：近满的城向最近的空城移一人；玩家城有空床位且比别的空城更近，人就投到玩家这里 */
function migrate(s: GameState, cities: CityState[]): void {
  for (const src of cities) {
    if (src.owner === PLAYER) continue;
    if (src.pop < src.cap * 0.98) continue;
    // 最近的接收城：有头寸、压力低、未满
    let best: CityState | null = null;
    let bestD = Infinity;
    for (const c of cities) {
      if (c === src || c.region !== src.region || c.pop > c.cap * 0.6) continue;
      const d = Math.hypot(c.x - src.x, c.y - src.y);
      if (d < bestD - EPS || (Math.abs(d - bestD) <= EPS && c.id < (best?.id ?? ''))) {
        bestD = d;
        best = c;
      }
    }
    // 玩家城（正中）若更近且有床位，人往玩家这里走
    const dHome = Math.hypot(0.5 - src.x, 0.5 - src.y);
    const room = housingCap(s) - Object.keys(s.people).length;
    if (room >= 4 && dHome < bestD) {
      src.pop -= 1;
      addImmigrant(s);
      continue;
    }
    if (best) {
      src.pop -= 1;
      best.pop += 1;
    }
  }
}

/** 一城的一日成长：人口 logistic×活力、财富趋饱和、守军补员、人口跨档升级 */
function grow(c: CityState): void {
  if (c.cap <= 0) return;
  const headroom = c.cap / Math.max(1, c.pop) - 1;
  const vigor = clamp(headroom * 0.9, 0.2, 2.2);
  const dp = 0.008 * vigor * c.pop * (1 - c.pop / c.cap);
  c.pop = c.pop < c.cap ? Math.min(c.cap, c.pop + Math.max(0, dp)) : c.pop;
  c.level = c.pop >= LEVEL_BANDS[2] ? 3 : c.pop >= LEVEL_BANDS[1] ? 2 : 1;
  // 财富：日入随人口，饱和于人口×10（自限，不通胀）
  c.wealth = Math.min(c.pop * 10, c.wealth + Math.max(1, Math.round(c.pop * 0.05)));
  // 守军补员：只增不减（减员归攻防战）
  const target = clamp(Math.round(c.pop / 30), 3, 16);
  if (c.garrison < target) c.garrison += 1;
}

/** 强邻吞并弱邻：两倍守军的近邻才敢动手；概率低，地图慢慢碎→合 */
function war(s: GameState, cities: CityState[]): void {
  const r = deriveRng(s.seed, s.world.day ?? 0, 977);
  for (const a of cities) {
    if (a.owner === PLAYER) continue;
    let prey: CityState | null = null;
    let dMin = Infinity;
    for (const b of cities) {
      if (b === a || b.region !== a.region || b.owner === PLAYER || b.owner === a.owner) continue;
      const d = Math.hypot(b.x - a.x, b.y - a.y);
      if (d < dMin) {
        dMin = d;
        prey = b;
      }
    }
    if (!prey || a.garrison < prey.garrison * 2) continue;
    if (r() > 0.12) continue;
    prey.owner = a.owner;
    prey.pop = Math.max(20, Math.round(prey.pop * 0.92));
    a.wealth += Math.round(prey.wealth * 0.3);
    prey.wealth = Math.round(prey.wealth * 0.5);
    say(s, `${prey.name}归了${FACTIONS[a.owner] ?? a.owner}`);
  }
}

/** 纳贡：玩家名下的城按日把粮与铁送到仓库（不占搬运，账面直达） */
function tribute(s: GameState, cities: CityState[]): void {
  let crop = 0;
  let ore = 0;
  for (const c of cities) {
    if (c.owner !== PLAYER) continue;
    crop += Math.max(1, Math.round(c.pop / 40));
    ore += Math.max(1, Math.round(c.pop / 120));
  }
  if (crop) addCappedRes(s, 'crop', crop);
  if (ore) addCappedRes(s, 'iron_ore', ore);
}

/** 世界日累积：一拍一拍攒，交给固定步长主循环调 */
export function runWorld(ctx: TickCtx): void {
  const { s, mult, dt } = ctx;
  s.timers.world += mult * dt;
  while (s.timers.world >= WORLD_DAY) {
    s.timers.world -= WORLD_DAY;
    worldDay(s);
  }
}

/** 地图页的一行情报 */
export interface CityView {
  id: string;
  name: string;
  x: number;
  y: number;
  owner: string;
  ownerName: string;
  player: boolean;
  pop: number;
  garrison: number;
  wealth: number;
  level: number;
  canGo: boolean;
  why: string;
}

export interface WorldView {
  cities: CityView[];
  day: number;
  /** 当前版图号与称谓 */
  region: number;
  regionName: string;
  /** 当前版图已占/总城数 */
  owned: number;
  total: number;
  /** 全域（历次版图加起来）已占城数 */
  empire: number;
  /** 每天纳贡的总量（让玩家看得见占城的收益） */
  tribute: { crop: number; ore: number };
}

export function worldView(s: GameState): WorldView {
  const all = ensureWorld(s);
  const region = regionOf(s);
  const cities = citiesOfRegion(s, region);
  const army = armyView(s);
  const rest = army.rest;
  const rows: CityView[] = cities.map(c => {
    const player = c.owner === PLAYER;
    const why = player ? '已是你的城' : rest > 0 ? `队伍休整 ${rest} 时` : !army.canTrial ? '没人能上阵' : '';
    return {
      id: c.id,
      name: c.name,
      x: c.x,
      y: c.y,
      owner: c.owner,
      ownerName: FACTIONS[c.owner] ?? c.owner,
      player,
      pop: Math.round(c.pop),
      garrison: c.garrison,
      wealth: Math.round(c.wealth),
      level: c.level,
      canGo: !player && rest <= 0 && army.canTrial,
      why,
    };
  });
  const owned = rows.filter(r => r.player);
  const mine = all.filter(c => c.owner === PLAYER);
  return {
    cities: rows,
    day: s.world.day ?? 0,
    region,
    regionName: regionName(region),
    owned: owned.length,
    total: rows.length,
    empire: mine.length,
    tribute: {
      crop: mine.reduce((n, c) => n + Math.max(1, Math.round(c.pop / 40)), 0),
      ore: mine.reduce((n, c) => n + Math.max(1, Math.round(c.pop / 120)), 0),
    },
  };
}

/** 一场攻城的编排：验门槛、编队伍、定种子，但先不开打——表现层演完再由 settleAssault 回账 */
export interface AssaultPlan {
  city: CityState;
  spec: BattleSpec;
}

export type AssaultPlanResult = Result & { plan?: AssaultPlan };

export function planAssault(s: GameState, cityId: string): AssaultPlanResult {
  const cities = ensureWorld(s);
  const city = cities.find(c => c.id === cityId);
  if (!city) return fail('地图上没有这座城');
  if (city.owner === PLAYER) return fail('这已经是你的城');
  const rest = (s.army.readyAt ?? 0) - s.hours;
  if (rest > 0.5) return fail(`队伍在休整——还要约 ${Math.ceil(rest)} 时`);
  const ours = armySide(s);
  if (!ours) return fail('没有能上阵的兵——先编班');
  const seed = (Math.floor(s.hours * 131) + s.seed * 17 + city.id.length * 733 + (s.world.day ?? 0) * 9973) | 0;
  const spec: BattleSpec = { seed, form: formOf(city), attacker: ours.side, defender: cityDefenders(city), timeLimit: 120, auto: [true, true] };
  return { ok: true, plan: { city, spec } };
}

/** 攻城打完回账：易手、缴获、此后纳贡。战报与匪患远征同一张卡 */
export function settleAssault(s: GameState, plan: AssaultPlan, result: BattleResult): Result & { report?: ArmyLast } {
  const { city } = plan;
  const won = result.winner === 0;
  const loot: ArmyLast['loot'] = [];
  if (won) {
    city.owner = PLAYER;
    const drops: { id: ItemId; amount: number }[] = [
      { id: 'crop', amount: Math.max(3, Math.round(city.pop * 0.4)) },
      { id: 'iron_ore', amount: Math.max(2, Math.round(city.wealth * 0.02)) },
    ];
    if (city.level >= 2) drops.push({ id: 'plank', amount: city.level * 4 });
    if (city.level >= 3) drops.push({ id: 'ingot', amount: city.level * 2 });
    for (const l of drops) {
      // 战报只记真正入了库的件数：基础原料被 rawCap 挡下的部分不算缴获
      const got = Math.round(addCappedRes(s, l.id, l.amount));
      if (got > 0) loot.push({ id: l.id, name: ITEMS[l.id].name, amount: got });
    }
    s.army.wins = (s.army.wins ?? 0) + 1;
  } else {
    city.garrison = Math.max(2, city.garrison - 2);
  }
  applyOutcomes(s, result);
  const mine = result.outcomes.filter(o => o.side === 0).map(o => ({ name: o.name, outcome: o.outcome, kills: o.kills }));
  const theirs = result.outcomes.filter(o => o.side === 1).map(o => ({ name: o.name, outcome: o.outcome, kills: o.kills }));
  const notes = result.log.filter(e => e.kind !== 'start' && e.kind !== 'order').slice(-6).map(e => e.text);
  const last: ArmyLast = {
    won,
    title: `${won ? '克' : '攻'}·${city.name}`,
    at: s.hours,
    duration: result.duration,
    commander: plan.spec.attacker.commander?.name,
    ours: mine,
    theirs,
    loot,
    firstClear: false,
    notes,
  };
  s.army.last = last;
  s.army.readyAt = s.hours + 16 + city.level * 6;
  report(s, won ? `克·${city.name}` : `败·${city.name}`, won ? 'good' : 'bad');
  return { ok: true, report: last };
}

/** 攻取一座城邦：编排→无头打完→回账。终端与自动化用这一条；界面走 plan/settle 两段，中间插战斗演出 */
export function assaultCity(s: GameState, cityId: string): Result & { report?: ArmyLast } {
  const p = planAssault(s, cityId);
  if (!p.ok || !p.plan) return p;
  return settleAssault(s, p.plan, runBattle(p.plan.spec));
}
