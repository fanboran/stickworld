/* 图标对照——建筑、组织、产地、页签各用图标库里的哪个母题。
   物品图标不在这里：目录表每种物品自带 icon 键（ITEMS[id].icon），界面直接取。
   图标库是三渲二管线的成品；换图标只改这张表。管理类的组织没有专属母题，一律用"印章"。 */

import type { BuildingId, ItemId, OrgTplId, TabId, TerrainId } from '@/core';
import { ITEMS } from '@/core';

export const itemIcon = (id: ItemId): string => ITEMS[id].icon;

export const BUILDING_ICON: Record<BuildingId, string> = {
  hall: '旗帜',
  warehouse: '木桶',
  house: '房屋',
  lumber_camp: '斧头',
  sawmill: '木锯',
  charcoal_kiln: '篝火',
  smelter: '锻造锤',
  forge: '铁砧',
  woodshop: '木门',
  weavery: '布衣',
  pharmacy: '药瓶',
  training_ground: '哨子',
  barracks: '短剑',
  office: '账本',
  academy: '两本书',
};

const SEAL = '印章';

const ORG_ICON: Partial<Record<OrgTplId, string>> = {
  hall: '旗帜',
  prod_bureau: SEAL,
  gather_center: '放大镜',
  mfg_center: '科技树',
  engineers: '铁锹',
  carpenter_crew: '木锯',
  mason_crew: '石料',
  transport: '手推车',
  logging_crew: '斧头',
  mining_crew: '十字镐',
  farming_crew: '麦穗',
  sawmill: '木锯',
  forge: '铁砧',
  pharmacy: '药瓶',
  woodshop: '木门',
  smelter: '锻造锤',
  weaver: '布衣',
  kiln_crew: '篝火',
  forestry: SEAL,
  mine_office: SEAL,
  farm_office: SEAL,
  store_office: SEAL,
  hr: SEAL,
  intel: '信封',
  army: '战鼓',
  squad: '短剑',
  training_camp: '哨子',
  research: '两本书',
};

/** 总坊一类的中间层（模板 id 以 _group 结尾）与它统筹的坊同一个图标 */
export const orgIcon = (tpl: OrgTplId): string => {
  const base = tpl.replace(/_group$/, '') as OrgTplId;
  return ORG_ICON[tpl] ?? ORG_ICON[base] ?? ORG_ICON[`${base}_crew` as OrgTplId] ?? ORG_ICON[`${base}s` as OrgTplId] ?? SEAL;
};

export const SITE_ICON: Record<TerrainId, string> = { forest: '斧头', field: '麦穗', mine: '十字镐' };

export const TAB_ICON: Record<TabId, string> = {
  town: '房屋',
  org: '人口',
  personnel: '火柴人',
  warehouse: '木桶',
  army: '短剑',
  map: '卷地图',
  overview: '奖章',
};
