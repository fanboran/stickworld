/* 里程碑图章——玩家一路走来的"第一次"：第一次有人替你分忧、第一座自己盖的房、木头第一次进仓、第一个移民、第一把铁剑……
   每个里程碑只达成一次，达成的时刻记进 meta.stamps（图鉴/收藏的素材），并对外的发一条事件供表现层庆祝。
   判定只读状态；"第一次进仓"这类要看库存的峰值，峰值由 checkMilestones 顺手记在 meta.stats 里。
   引导篇（到第一把铁剑）走完之后，"下一枚图章"卡片接着拿后面的图章当目标：所以每个都带一句"怎么拿"，
   数得出来的带进度。表序即目标顺序。 */

import { BUILDING_IDS, type BuildingId } from '../catalog/buildings';
import type { ItemId } from '../catalog/items';
import type { OrgTplId } from '../catalog/orgs';
import type { GameState } from '../state/types';
import { bus } from '../state/events';
import { liveOrgs, resOf } from '../org/base';
import { startStock } from '../state/newGame';
import { SITES } from '../sim/army';
import { ownedCities } from '../sim/world';

export interface Milestone {
  id: string;
  title: string;
  blurb: string;
  /** 怎么拿：引导走完之后，"下一枚图章"卡片靠这句话告诉玩家往哪使劲 */
  how: string;
  done: (s: GameState) => boolean;
  /** 离达成还有多远（0~1）：数得出来的才给，卡片上画成进度条。只读 */
  progress?: (s: GameState) => number;
}

/** 引导篇的最后一张图章：走到它，"下一步"功成身退，换成"下一枚图章"指路 */
export const GUIDE_LAST = 'first_sword';

/** 逐处平定的图章：第一处山贼营地由 first_victory 代表，后面每处各占一枚。
    怎么拿写的是上一处的名字——远征是一环扣一环的，不能靠反复刷同一处解锁。 */
const SITE_STAMPS: Milestone[] = SITES.slice(1).map((site, i) => {
  const prev = SITES[i];
  return {
    id: `site_${site.id}`,
    title: `平定${site.name}`,
    blurb: site.desc,
    how: `先平${prev.name}，再带上更强的队伍打这里（${site.enemies} 人）`,
    done: s => (s.army.cleared ?? []).includes(site.id),
  };
});

/** 开局自带的建筑（不算"自己盖的"） */
const PREBUILT: Partial<Record<BuildingId, number>> = { hall: 1, warehouse: 1 };
/** 开局自带的库存 */
const START = startStock();

const ownBuildings = (s: GameState): number =>
  BUILDING_IDS.reduce((a, b) => a + Math.max(0, s.buildings[b].length - (PREBUILT[b] ?? 0)), 0);

const population = (s: GameState): number => Object.keys(s.people).length;

const hasOrgs = (s: GameState, ...tpls: OrgTplId[]): boolean => {
  const have = new Set(liveOrgs(s).map(o => o.tpl));
  return tpls.every(t => have.has(t));
};

/** 这项库存到过的最高值（顺手把峰值记下来） */
const peak = (s: GameState, item: ItemId): number => {
  const key = `peak.${item}`;
  const v = Math.max(s.meta.stats[key] ?? 0, resOf(s, item));
  s.meta.stats[key] = v;
  return v;
};

/** 只读版峰值（画进度条用，不写状态） */
const peakOf = (s: GameState, item: ItemId): number => Math.max(s.meta.stats[`peak.${item}`] ?? 0, resOf(s, item));

/** 第一次拿到某样东西：到过的最高值超过开局家底（开局没有的东西，有了一单位就算） */
const firstOf = (item: ItemId) => (s: GameState): boolean => peak(s, item) - (START[item] ?? 0) >= 1;

const MORE_HOUSES = '多盖几座民居：有空床位，移民才来投';
const BUILD_MORE = '民居、作坊、仓库，想要什么盖什么';

export const MILESTONES: readonly Milestone[] = [
  { id: 'first_org', title: '有人替你分忧', blurb: '成立了第一个下级组织', how: '照着"下一步"点"照做"', done: s => s.orgOrder.length > 1 },
  { id: 'first_build', title: '添砖加瓦', blurb: '第一座自己盖的房子落成', how: '照着"下一步"点"照做"', done: s => ownBuildings(s) >= 1 },
  { id: 'log_in', title: '木头进仓了', blurb: '砍下的原木第一次搬回仓库', how: '成立伐木队与运输队，打开原木收货', done: firstOf('log') },
  { id: 'first_house', title: '有了民居', blurb: '空床位等着新移民', how: '攒够原木，盖一座民居', done: s => s.buildings.house.length >= 1 },
  { id: 'first_immigrant', title: '有人来投', blurb: '人口超过了开创的十个人', how: '有空床位，移民就会来投', done: s => population(s) >= 11 },
  // 先立组织、后建场所：锯木坊成立时还没作坊，开工按锯架装上看（木材随即被软装吃掉，库存峰值靠不住）
  { id: 'first_lumber', title: '出材了', blurb: '锯木坊装上锯架，有人开工了', how: '先成立锯木坊，再盖作坊装上锯架', done: s => hasOrgs(s, 'sawmill') && s.buildings.sawmill.some(inst => inst.interior.saw_horse) },
  { id: 'pop_20', title: '小有规模', blurb: '人口到了二十', how: MORE_HOUSES, done: s => population(s) >= 20, progress: s => population(s) / 20 },
  { id: 'three_lines', title: '三线并举', blurb: '伐木、采矿、农垦三条线都成立', how: '采集中心底下再成立采矿队与农垦队', done: s => hasOrgs(s, 'logging_crew', 'mining_crew', 'farming_crew') },
  { id: 'first_ore', title: '见着铁了', blurb: '第一批铁矿搬回仓库', how: '成立采矿队，打开铁矿收货', done: firstOf('iron_ore') },
  { id: GUIDE_LAST, title: '第一把铁剑', blurb: '从十个人和一片林子，到一柄开刃的铁剑', how: '先成立锻造坊，再装齐熔炉、铁砧、水槽、磨石', done: firstOf('sword') },
  // 引导篇之后：图章墙上还有一排，"下一枚图章"卡片接着指路。
  // 城镇规模是软目标，可以过了剑再补；炭窑与冶炼坊不在第一把剑的链上（剑由锻造坊直接化铁矿打出），
  // 放在四坊齐鸣这一段作为建材线目标
  { id: 'town_10', title: '成了一条街', blurb: '城里有了十座建筑', how: BUILD_MORE, done: s => ownBuildings(s) + 2 >= 10, progress: s => (ownBuildings(s) + 2) / 10 },
  { id: 'pop_30', title: '一座小镇', blurb: '人口到了三十', how: MORE_HOUSES, done: s => population(s) >= 30, progress: s => population(s) / 30 },
  { id: 'full_works', title: '四坊齐鸣', blurb: '锯木、烧炭、冶炼、锻造都有人开工', how: '四座坊各配齐人手与设备', done: s => hasOrgs(s, 'sawmill', 'kiln_crew', 'smelter', 'forge') },
  { id: 'first_charcoal', title: '窑火点起来了', blurb: '烧出第一窑木炭', how: '盖炭窑、装窑膛，成立烧炭队', done: firstOf('charcoal') },
  { id: 'first_ingot', title: '铁锭出炉', blurb: '冶炼坊炼出第一块铁锭', how: '冶炼坊配齐掌炉与炉前，铁矿配木炭入炉', done: firstOf('ingot') },
  { id: 'sword_5', title: '武装起来', blurb: '锻造坊打出五把铁剑', how: '铁矿和木炭管够，锻造坊就不停锤', done: s => peak(s, 'sword') >= 5, progress: s => peakOf(s, 'sword') / 5 },
  { id: 'second_camp', title: '双林场', blurb: '两座伐木小屋同时出木', how: '木头不够用：再盖一座伐木小屋，在里面再成立一支伐木队', done: s => s.buildings.lumber_camp.length >= 2 },
  { id: 'first_army', title: '常备军成军', blurb: '兵营里有了第一支常备军', how: '攒下五十农作物、备两把铁剑，盖一座兵营，在里面成立常备军', done: s => hasOrgs(s, 'army') },
  { id: 'first_victory', title: '第一场胜仗', blurb: '带着常备军打下第一处山贼营地', how: '在军备页编班、配装，点「出征」打赢山贼', done: s => !!s.army.last?.won },
  ...SITE_STAMPS,
  { id: 'all_sites', title: '六处皆平', blurb: '城外的匪患清了个遍', how: '从山贼营地一路打到铁矿山口，每处都平一遍', done: s => (s.army.cleared ?? []).length >= SITES.length },
  // 六处全平后匪患按轮复起：老地方、新匪帮，一轮比一轮凶——远征不断线，图章墙也接着长
  {
    id: 'wave_1', title: '匪患复起', blurb: '六处皆平之后，匪帮卷土重来，又被逐个按了回去', how: '平完六处，远征表会按轮重开——再打一遍',
    done: s => (s.army.round ?? 0) >= 2, progress: s => Math.min(1, Math.max(0, (s.army.round ?? 0) - 1) / 1),
  },
  {
    id: 'wave_3', title: '三平复起', blurb: '匪患三度复起，三度被平', how: '每轮复起的守军都更强；兵营、训练与兵装要跟着长',
    done: s => (s.army.round ?? 0) >= 4, progress: s => Math.min(1, Math.max(0, (s.army.round ?? 0) - 1) / 3),
  },
  {
    id: 'wave_5', title: '五平复起', blurb: '五轮匪患，五轮绥靖', how: '远征成了常例：编班、配装、出征，一轮接一轮',
    done: s => (s.army.round ?? 0) >= 6, progress: s => Math.min(1, Math.max(0, (s.army.round ?? 0) - 1) / 5),
  },
  {
    id: 'wave_10', title: '十平复起', blurb: '十轮匪患压下去，城外的路真正通了', how: '复起没有尽头，能打多远看军队养得多大',
    done: s => (s.army.round ?? 0) >= 11, progress: s => Math.min(1, Math.max(0, (s.army.round ?? 0) - 1) / 10),
  },
  // 平原八城邦：地图上的世界自己会长、会互相吞并；能占下多少看军队与时机
  {
    id: 'first_city', title: '城主', blurb: '平原上第一座城邦挂上了你的旗', how: '地图页挑一座守军少的城，带常备军出征',
    done: s => ownedCities(s).length >= 1, progress: s => Math.min(1, ownedCities(s).length),
  },
  {
    id: 'cities_4', title: '半壁平原', blurb: '平原八城邦已有一半在你名下', how: '守军随城邦成长，兵营、训练与兵装都要跟上',
    done: s => ownedCities(s).length >= 4, progress: s => Math.min(1, ownedCities(s).length / 4),
  },
  {
    id: 'plain_all', title: '平原之王', blurb: '八城皆归，平原只剩一个声音', how: '把地图上剩下的城一座座打下来——挑弱邻先动手',
    done: s => ownedCities(s).length >= 8, progress: s => Math.min(1, ownedCities(s).length / 8),
  },
  // 一片全占之后残部退守下一片：版图无尽，图章墙跟着疆土长
  {
    id: 'region_3', title: '三片疆土', blurb: '平原、山地、河谷，三片八城都挂上了你的旗', how: '每片八城全占，残部就会退守下一片——兵与粮要跟得上',
    done: s => (s.world.region ?? 0) >= 3, progress: s => Math.min(1, (s.world.region ?? 0) / 3),
  },
  {
    id: 'region_6', title: '六片疆土', blurb: '远地也传你的号令', how: '版图越往后守军底子越厚：扩军、训练、兵装缺一不可',
    done: s => (s.world.region ?? 0) >= 6, progress: s => Math.min(1, (s.world.region ?? 0) / 6),
  },
  {
    id: 'region_10', title: '十片疆土', blurb: '十片版图，纳贡的车队排成了线', how: '把攻城、纳贡、扩军滚成常例，地图就没有尽头',
    done: s => (s.world.region ?? 0) >= 10, progress: s => Math.min(1, (s.world.region ?? 0) / 10),
  },
  { id: 'first_contract', title: '头一笔买卖', blurb: '交付了第一张商会委托', how: '在总览页接一张单，凑齐货再点交货', done: s => (s.market?.done ?? 0) >= 1 },
  { id: 'contracts_10', title: '商路通了', blurb: '交付十张商会委托', how: '总览页的委托板一直有单来——接单、交货', done: s => (s.market?.done ?? 0) >= 10, progress: s => (s.market?.done ?? 0) / 10 },
  { id: 'contracts_50', title: '老主顾', blurb: '交付五十张商会委托', how: '商队认你的货：接单交货，攒到五十张', done: s => (s.market?.done ?? 0) >= 50, progress: s => (s.market?.done ?? 0) / 50 },
  { id: 'first_petition', title: '第一次拍板', blurb: '议事厅案上第一件事办妥了', how: '总览页的待决卡片：读一读，选一项', done: s => (s.court?.decided ?? 0) >= 1 },
  { id: 'petitions_25', title: '当家人', blurb: '议事厅办妥二十五件事', how: '案上来了事就拍板，别让它搁置', done: s => (s.court?.decided ?? 0) >= 25, progress: s => (s.court?.decided ?? 0) / 25 },
  {
    id: 'shift_5', title: '加开班次', blurb: '全城组织一共加了五层班组', how: '组织页每株组织都能「扩岗 +1」，料够了就加',
    done: s => Object.values(s.orgs).reduce((n, o) => n + (o.capLv ?? 0), 0) >= 5,
    progress: s => Object.values(s.orgs).reduce((n, o) => n + (o.capLv ?? 0), 0) / 5,
  },
  {
    id: 'shift_20', title: '昼夜不停', blurb: '全城组织一共加了二十层班组', how: '把主要产线一株株扩到多班，人手与料都要跟上',
    done: s => Object.values(s.orgs).reduce((n, o) => n + (o.capLv ?? 0), 0) >= 20,
    progress: s => Object.values(s.orgs).reduce((n, o) => n + (o.capLv ?? 0), 0) / 20,
  },
  { id: 'pop_40', title: '人丁兴旺', blurb: '人口到了四十', how: MORE_HOUSES, done: s => population(s) >= 40, progress: s => population(s) / 40 },
  { id: 'town_15', title: '两条街', blurb: '城里有了十五座建筑', how: BUILD_MORE, done: s => ownBuildings(s) + 2 >= 15, progress: s => (ownBuildings(s) + 2) / 15 },
  { id: 'wood_shop', title: '木器坊开张', blurb: '长矛、木弓、木盾从这里出来', how: '盖一座木工房，在里面成立木器坊', done: s => hasOrgs(s, 'woodshop') },
  { id: 'weaver', title: '织机声响', blurb: '纺线织布，缝甲缀甲', how: '盖一座织坊，在里面成立织坊', done: s => hasOrgs(s, 'weaver') },
  { id: 'pop_50', title: '半百小镇', blurb: '人口到了五十', how: MORE_HOUSES, done: s => population(s) >= 50, progress: s => population(s) / 50 },
  { id: 'town_20', title: '有模有样', blurb: '城里有了二十座建筑', how: BUILD_MORE, done: s => ownBuildings(s) + 2 >= 20, progress: s => (ownBuildings(s) + 2) / 20 },
];

/** 检查一遍：把刚达成的记下来并广播，返回这次新达成的（按表序） */
export function checkMilestones(s: GameState): Milestone[] {
  const fresh: Milestone[] = [];
  for (const m of MILESTONES) {
    if (s.meta.stamps[m.id] !== undefined) continue;
    if (!m.done(s)) continue;
    s.meta.stamps[m.id] = s.hours;
    fresh.push(m);
    bus.emit('milestone', { id: m.id, title: m.title, blurb: m.blurb });
  }
  return fresh;
}

export interface StampInfo {
  id: string;
  title: string;
  blurb: string;
  how: string;
  /** 进度 0~1；数不出来的为 null */
  progress: number | null;
  /** 达成的时刻；没达成为 null */
  at: number | null;
}

/** 图鉴用：全部里程碑与各自达成的时刻（没达成为 null） */
export function milestoneList(s: GameState): StampInfo[] {
  return MILESTONES.map(m => ({
    id: m.id,
    title: m.title,
    blurb: m.blurb,
    how: m.how,
    progress: m.progress ? Math.min(1, m.progress(s)) : null,
    at: s.meta.stamps[m.id] ?? null,
  }));
}
