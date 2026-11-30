/* 设置二级页的数据——统计与图鉴从当前局面直接出数，界面只接这份纯数据，不碰 GameState。
   统计要的是"这一局走到哪"：人口/建筑/组织、扩岗、战事、政务、时间、资源峰值。
   图鉴要的是"见过什么货"：仓库里到过（peak 由 notePeak 在每次进料时记下），还是从没见过。
   两处都只读状态：这里不记账、不推进模拟。 */

import { BUILDING_IDS } from '../core/catalog/buildings';
import { ITEMS, ITEM_IDS } from '../core/catalog/items';
import { housingCap, liveOrgs, orgsOfTpl, resOf } from '../core/org/base';
import { idlePeople } from '../core/org/people';
import { ownedCities } from '../core/sim/world';
import { SITES } from '../core/sim/army';
import { PROGRESS_MAX } from '../core/sim/learning';
import type { GameState } from '../core/state/types';
import type { CodexEntry, SettingsData, StatGroup } from './contracts';

/** 资源峰值栏最多列几样——仓库里东西多，统计页只挑攒得最厚的几样 */
const PEAK_SHOWN = 6;
/** 一页统计最多几组、每组几格不设限：抽屉自带滚动，小组按主题分 */

/** 时长写成"几天几时"（与离线报告同口径） */
export const spanText = (h: number): string => {
  const d = Math.floor(h / 24);
  const rest = Math.floor(h % 24);
  return d > 0 ? `${d} 天 ${rest} 时` : `${rest} 时`;
};

const pct = (v: number): string => `${Math.floor(Math.max(0, Math.min(1, v)) * 100)}%`;

/** 某项库存的峰值：快照时顺手把当前值并进去（只在算显示数据时读，不写回状态） */
const peakOf = (s: GameState, id: (typeof ITEM_IDS)[number]): number =>
  Math.floor(Math.max(s.meta.stats[`peak.${id}`] ?? 0, resOf(s, id)));

/** 统计：一组小标题下的一格一格数字。空数据也要有格子（新局报 0），别让玩家以为没记上 */
export function buildSettingsData(s: GameState): SettingsData {
  const pop = Object.keys(s.people).length;
  const cap = housingCap(s);
  const idle = idlePeople(s).length;
  const buildings = BUILDING_IDS.reduce((n, b) => n + s.buildings[b].length, 0);
  const orgs = liveOrgs(s);
  const shifts = orgs.reduce((n, o) => n + (o.capLv ?? 0), 0);
  const camps = orgsOfTpl(s, 'training_camp');
  const labs = orgsOfTpl(s, 'research');
  const trainLv = camps.reduce((n, o) => n + (o.trainLv ?? 0), 0);
  const trainProg = camps.reduce((v, o) => Math.max(v, o.trainProg ?? 0), 0);
  const labLv = labs.reduce((n, o) => n + (o.trainLv ?? 0), 0);
  const labProg = labs.reduce((v, o) => Math.max(v, o.trainProg ?? 0), 0);
  const cleared = s.army.cleared ?? [];
  const round = s.army.round ?? 0;
  const cityCount = ownedCities(s).length;
  const region = (s.world.region ?? 0) + 1;
  const peaks = ITEM_IDS.map(id => ({ id, peak: peakOf(s, id) }))
    .filter(p => p.peak > 0)
    .sort((a, b) => b.peak - a.peak)
    .slice(0, PEAK_SHOWN);

  const groups: StatGroup[] = [
    {
      name: '城里',
      items: [
        { id: 'pop', label: '人口', value: String(pop), note: cap ? `床位 ${cap}` : '' },
        { id: 'idle', label: '待业', value: String(idle), note: idle ? '点组织页派工' : '都有活' },
        { id: 'buildings', label: '建筑', value: String(buildings), note: '' },
        { id: 'orgs', label: '组织', value: String(orgs.length), note: '' },
      ],
    },
    {
      name: '组织与产线',
      items: [
        { id: 'shifts', label: '扩岗', value: `${shifts} 层`, note: '' },
        { id: 'orders', label: '在建', value: `${s.buildOrders.length} 张`, note: '' },
        { id: 'train', label: '训练', value: camps.length ? `Lv.${trainLv}` : '未设', note: camps.length ? `进度 ${pct(trainProg / PROGRESS_MAX)}` : '盖训练场' },
        { id: 'lab', label: '科研', value: labs.length ? `Lv.${labLv}` : '未设', note: labs.length ? `进度 ${pct(labProg / PROGRESS_MAX)}` : '盖书院' },
      ],
    },
    {
      name: '战事',
      items: [
        { id: 'wins', label: '胜场', value: String(s.army.wins ?? 0), note: '' },
        { id: 'round', label: '复起', value: round ? `第 ${round} 轮` : '未起', note: '' },
        { id: 'sites', label: '已平据点', value: `${cleared.length}/${SITES.length}`, note: '' },
        { id: 'cities', label: '城邦', value: String(cityCount), note: `第 ${region} 片` },
      ],
    },
    {
      name: '市井',
      items: [
        { id: 'contracts', label: '委托交付', value: String(s.market.done ?? 0), note: s.market.missed ? `错过 ${s.market.missed}` : '' },
        { id: 'court', label: '议事拍板', value: String(s.court.decided ?? 0), note: s.court.ignored ? `搁置 ${s.court.ignored}` : '' },
      ],
    },
    {
      name: '时间',
      items: [
        { id: 'day', label: '城中时日', value: `第 ${Math.floor(s.hours / 24) + 1} 天`, note: '' },
        { id: 'play', label: '累计时长', value: spanText(s.hours), note: '' },
      ],
    },
    {
      name: '资源峰值',
      items: peaks.length
        ? peaks.map(p => ({ id: `peak.${p.id}`, label: ITEMS[p.id].name, value: String(p.peak), note: '' }))
        : [{ id: 'peak.none', label: '还没有进项', value: '0', note: '' }],
    },
  ];

  const codex: CodexEntry[] = ITEM_IDS.map(id => {
    const peak = peakOf(s, id);
    return {
      id,
      cat: ITEMS[id].cat,
      name: ITEMS[id].name,
      icon: ITEMS[id].icon,
      src: ITEMS[id].src,
      peak,
      seen: peak > 0,
    };
  });

  return { stats: groups, codex };
}

/** 图鉴里见过几种（设置入口的计数用） */
export const codexSeen = (data: SettingsData): number => data.codex.filter(e => e.seen).length;
