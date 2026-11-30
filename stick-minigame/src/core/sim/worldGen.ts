/* 世界生成——平原八城邦与后续版图：地图、政权、每片新地的确定性生成。
   城邦的账本推进与攻取在 world.ts；这里只管"地图长什么样、有哪些城、归谁"。
   一片打完（全归玩家）残部退守下一片：同样的四家、新的地名、更高的底子，版图无尽。 */

import type { CityState, GameState } from '../state/types';
import { deriveRng, type Rng } from '../util/rng';

/** 玩家政权的 id（与 AI 政权同构，只是它的城就是脚下这座真实城镇） */
export const PLAYER = 'player';

/** 政权名（地图与情报列表用） */
export const FACTIONS: Readonly<Record<string, string>> = {
  player: '你的城',
  hedong: '河东',
  beiling: '北岭',
  nanwu: '南坞',
  pingyuan: '平原',
};

/** 规模档：1 村 / 2 镇 / 3 城（人口跨档自然升，不配置抬升） */
export const LEVEL_BANDS = [0, 150, 260];

/** 每片地的八座城：名字池按片轮换；坐标沿用同一张示意图的骨架 */
const PLACE_NAMES: readonly (readonly string[])[] = [
  ['河东村', '石桥镇', '北岭寨', '铁岭寨', '南坞', '柳林庄', '河湾城', '平原城'],
  ['山道口', '松岭寨', '石矿镇', '岔路口', '鹰嘴崖', '北坡村', '深谷驿', '岭上城'],
  ['河滩村', '渡口镇', '柳湾', '水车坊', '南岸驿', '芦苇荡', '沙洲寨', '河湾镇'],
  ['荒井', '沙岗', '驼道驿', '黑石寨', '盐池', '枯河床', '风蚀镇', '旱码头'],
];

/** 片的称谓（地图页与呈报用） */
export const REGION_NAMES: readonly string[] = ['平原', '山地', '河谷', '荒漠', '远地'];

const SEEDS: readonly { x: number; y: number; owner: string }[] = [
  { x: 0.17, y: 0.38, owner: 'hedong' },
  { x: 0.28, y: 0.70, owner: 'hedong' },
  { x: 0.24, y: 0.14, owner: 'beiling' },
  { x: 0.47, y: 0.08, owner: 'beiling' },
  { x: 0.76, y: 0.76, owner: 'nanwu' },
  { x: 0.62, y: 0.88, owner: 'nanwu' },
  { x: 0.84, y: 0.42, owner: 'pingyuan' },
  { x: 0.82, y: 0.14, owner: 'pingyuan' },
];

export const regionName = (region: number): string =>
  REGION_NAMES[Math.min(region, REGION_NAMES.length - 1)] ?? `第 ${region + 1} 片`;

export const citiesOfRegion = (s: GameState, region: number): CityState[] =>
  (s.world.cities ?? []).filter(c => c.region === region);

/** 当前版图（最后一片）的号 */
export const regionOf = (s: GameState): number => s.world.region ?? 0;

/** 由主 seed 生成（或补齐）世界：确定性生成，读档缺世界时也能复原 */
export function ensureWorld(s: GameState): CityState[] {
  if (typeof s.world.region !== 'number' || !Number.isFinite(s.world.region) || s.world.region < 0) s.world.region = 0;
  s.world.region = Math.floor(s.world.region);
  const cities = Array.isArray(s.world.cities) ? s.world.cities : [];
  // 旧档：城没有 region 字段，它们就是平原那八城——认下来，别按新 id 再生成一遍
  const legacy = cities.length > 0 && cities.every(c => typeof c.region !== 'number');
  if (legacy) {
    for (const c of cities) c.region = 0;
    s.world.region = 0;
    s.world.cities = cities;
  } else if (!cities.length) {
    s.world.cities = [];
    spawnRegion(s, regionOf(s));
  } else {
    s.world.cities = cities;
    // 半截世界（手改/中断）：当前片缺的城按同一 seed 补回来
    for (const c of genRegion(s.seed, s.world.region)) {
      if (!cities.some(x => x.id === c.id)) cities.push(c);
    }
  }
  for (const c of s.world.cities) {
    if (typeof c.region !== 'number' || !Number.isFinite(c.region)) c.region = 0;
    c.region = Math.floor(c.region);
    c.pop = Number.isFinite(c.pop) ? Math.max(1, c.pop) : 40;
    c.cap = Number.isFinite(c.cap) && c.cap > c.pop ? c.cap : Math.ceil(c.pop * 2);
    c.wealth = Number.isFinite(c.wealth) ? Math.max(0, c.wealth) : 0;
    c.garrison = Number.isFinite(c.garrison) ? Math.max(1, Math.round(c.garrison)) : 4;
    c.level = c.level >= 1 && c.level <= 3 ? Math.round(c.level) : 1;
    if (typeof c.owner !== 'string') c.owner = 'hedong';
  }
  if (typeof s.world.day !== 'number' || !Number.isFinite(s.world.day)) s.world.day = 0;
  return s.world.cities;
}

/** 开一片新版图：四家残部各据两城，地名与底子随片号换 */
export function spawnRegion(s: GameState, region: number): CityState[] {
  const fresh = genRegion(s.seed, region);
  s.world.cities = [...(s.world.cities ?? []), ...fresh];
  return fresh;
}

/** 一片地生成八城：片号越高人口与守军底子越厚，名字取对应池 */
function genRegion(seed: number, region: number): CityState[] {
  const pool = PLACE_NAMES[region === 0 ? 0 : 1 + ((region - 1) % (PLACE_NAMES.length - 1))];
  return SEEDS.map((t, i) => genCity(seed, region, i, pool[i], t));
}

/** 一城的初始账：离中心越远越富庶；片号抬底子。同 seed 同结果 */
function genCity(seed: number, region: number, i: number, name: string, t: (typeof SEEDS)[number]): CityState {
  const r: Rng = deriveRng(seed, 9000 + region * 17 + i, 41);
  const d = Math.hypot(t.x - 0.5, t.y - 0.5);
  const scale = 1 + region * 0.35;
  const pop = Math.round((40 + d * 300 + r() * 45) * scale);
  const cap = Math.round(pop * (1.5 + r() * 1.6));
  const level = pop >= LEVEL_BANDS[2] ? 3 : pop >= LEVEL_BANDS[1] ? 2 : 1;
  return {
    id: region === 0 ? `r0_${i}` : `r${region}_${i}`,
    name,
    region,
    x: t.x + (r() - 0.5) * 0.04,
    y: t.y + (r() - 0.5) * 0.04,
    owner: t.owner,
    pop,
    cap,
    wealth: Math.round(pop * (4 + r() * 5)),
    garrison: Math.min(24, Math.round((pop / 30) * (1 + region * 0.12))),
    level,
  };
}
