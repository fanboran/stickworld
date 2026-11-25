/* 里程碑图章——玩家一路走来的"第一次"：第一次有人替你分忧、第一座自己盖的房、木头第一次进仓、第一个移民、第一把铁剑……
   每个里程碑只达成一次，达成的时刻记进 meta.stamps（图鉴/收藏的素材），并对外的发一条事件供表现层庆祝。
   判定只读状态；"第一次进仓"这类要看库存的峰值，峰值由 checkMilestones 顺手记在 meta.stats 里。 */

import { BUILDING_IDS, type BuildingId } from '../catalog/buildings';
import type { ItemId } from '../catalog/items';
import type { OrgTplId } from '../catalog/orgs';
import type { GameState } from '../state/types';
import { bus } from '../state/events';
import { liveOrgs, resOf } from '../org/base';
import { startStock } from '../state/newGame';

export interface Milestone {
  id: string;
  title: string;
  blurb: string;
  done: (s: GameState) => boolean;
}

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

/** 第一次拿到某样东西：到过的最高值超过开局家底（开局没有的东西，有了一单位就算） */
const firstOf = (item: ItemId) => (s: GameState): boolean => peak(s, item) - (START[item] ?? 0) >= 1;

export const MILESTONES: readonly Milestone[] = [
  { id: 'first_org', title: '有人替你分忧', blurb: '成立了第一个下级组织', done: s => s.orgOrder.length > 1 },
  { id: 'first_build', title: '添砖加瓦', blurb: '第一座自己盖的房子落成', done: s => ownBuildings(s) >= 1 },
  { id: 'log_in', title: '木头进仓了', blurb: '砍下的原木第一次搬回仓库', done: firstOf('log') },
  { id: 'first_house', title: '有了民居', blurb: '空床位等着新移民', done: s => s.buildings.house.length >= 1 },
  { id: 'first_immigrant', title: '有人来投', blurb: '人口超过了开创的十个人', done: s => population(s) >= 11 },
  { id: 'three_lines', title: '三线并举', blurb: '伐木、采矿、农垦三条线都成立', done: s => hasOrgs(s, 'logging_crew', 'mining_crew', 'farming_crew') },
  // 锯木坊出的木材随即被软装吃掉，库存峰值靠不住：以坊里的组织成立为准
  { id: 'first_lumber', title: '出材了', blurb: '锯木坊有人开工了', done: s => hasOrgs(s, 'sawmill') },
  { id: 'first_charcoal', title: '窑火点起来了', blurb: '烧出第一窑木炭', done: firstOf('charcoal') },
  { id: 'first_ore', title: '见着铁了', blurb: '第一批铁矿搬回仓库', done: firstOf('iron_ore') },
  { id: 'first_ingot', title: '铁水出炉', blurb: '冶炼坊炼出第一块铁锭', done: firstOf('ingot') },
  { id: 'first_sword', title: '第一把铁剑', blurb: '从十个人和一片林子，到一柄开刃的铁剑', done: firstOf('sword') },
  { id: 'pop_20', title: '小有规模', blurb: '人口到了二十', done: s => population(s) >= 20 },
  { id: 'town_10', title: '成了一条街', blurb: '城里有了十座建筑', done: s => ownBuildings(s) + 2 >= 10 },
  { id: 'pop_30', title: '一座小镇', blurb: '人口到了三十', done: s => population(s) >= 30 },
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

/** 图鉴用：全部里程碑与各自达成的时刻（没达成为 null） */
export function milestoneList(s: GameState): { id: string; title: string; blurb: string; at: number | null }[] {
  return MILESTONES.map(m => ({ id: m.id, title: m.title, blurb: m.blurb, at: s.meta.stamps[m.id] ?? null }));
}
