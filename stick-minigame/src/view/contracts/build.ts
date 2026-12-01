/* 建造与建筑面板的视图契约——从 view/contracts.ts 分出来的一支：
   建造菜单（街面/卡/工程队）与建筑详情（剖面/设备/门口货堆）的纯数据。
   只被 view/hud.ts 与 app/ui 的面板消费；从 contracts.ts 统一再导出，调用方不用改导入。 */

import type { BuildingId } from '../../core/catalog/buildings';
import type { ItemId } from '../../core/catalog/items';
import type { OrgCard, SpotStatus } from '../contracts';

export interface FoundOption {
  tpl: string;
  name: string;
  desc: string;
  /** 现在成立不了的原因；能成立是空串 */
  blocked: string;
}

export interface InteriorRow {
  id: string;
  name: string;
  installed: boolean;
  /** 占室内格宽 */
  w: number;
  /** 已装设备的落位：第几层、左缘第几格（未装为 undefined） */
  f?: number;
  c?: number;
  cost: { id: ItemId; name: string; need: number; have: number }[];
  canInstall: boolean;
  why: string;
  effect?: string;
  /** 这件设备解锁的工序（建筑目录里的 unlock 文案） */
  unlock?: string;
  /** 驻在这座建筑里的组织正缺这件设备：行标红、写"缺" */
  needFix: boolean;
}

/** 室内动线：当前折算系数、平均路程、默认布局的路程、改布局后的返工剩余 */
export interface TravelView {
  factor: number;
  avg: number;
  base: number;
  rework: number;
}

export interface BuildingSheet {
  key: string;
  name: string;
  desc: string;
  storeys: number;
  maxStoreys: number;
  status: SpotStatus;
  note: string;
  /** 在建时的进度 */
  build: { progress: number; phase: string; waiting: boolean } | null;
  /** 门口货堆与运距：产出先堆门口，运输队按到最近仓库的距离来收 */
  haul: { out: number; cap: number; distance: number; factor: number; items: { id: ItemId; name: string; amount: number }[] };
  org: OrgCard | null;
  /** 这座建筑归谁汇报：市政厅生产槽的占用者（人顶岗或机构入驻）；空岗为 null */
  steward: { kind: 'person' | 'org'; name: string; orgId: number } | null;
  /** 建筑空着时可以在这里成立的组织 */
  foundable: FoundOption[];
  interior: InteriorRow[];
  /** 室内动线：设备离门口越近，产出折算越高 */
  travel: TravelView;
  /** 加层：现在能不能下单、不能的原因 */
  floor: { can: boolean; why: string };
}

/** 建造菜单顶部的一翼：还剩多少街面、拓街要什么、下一座接在这里离仓库多远。
    矿场侧不占街面，只接仓库（卫星仓），所以 sat=true 时 used/cap/room 只作展示。 */
export interface BuildSideInfo {
  side: 'left' | 'right' | 'sat';
  /** 矿场侧：不占街面，只接仓库 */
  sat: boolean;
  used: number;
  cap: number;
  /** 扣掉在排单后的余量 */
  room: number;
  lv: number;
  extendOk: boolean;
  extendWhy: string;
  extendCost: { log: number; plank: number };
  /** 下一座建筑接在这一翼时，到最近仓库的距离（格）与运力折算 */
  distance: number;
  factor: number;
}

/** 建造菜单里的一张卡 */
export interface BuildCard {
  b: BuildingId;
  name: string;
  desc: string;
  /** 盖好之后能成立什么 */
  unlocks: string;
  cost: { id: ItemId; name: string; need: number; have: number }[];
  canBuild: boolean;
  why: string;
  owned: number;
  /** 当前选中的一翼；矿场侧只接仓库，其余卡由 sideOk 说明 */
  side: 'left' | 'right' | 'sat';
  /** 选中的一翼放不放得下这座 */
  sideOk: boolean;
  /** 两翼各剩多少格；负数表示这座放不下（矿场侧不占街面，不看这两项） */
  rooms: { left: number; right: number };
  /** 施工队列里已经排了几座 */
  queued: number;
  /** 队列里前面还排着几张单：新单要等这些先干完 */
  ahead: number;
  /** 从停摆提示点进来时，这张卡是推荐先盖的 */
  rec: boolean;
}

/** 施工队的现状：建造菜单把单子交给工程队，没成立/没大匠/没人时把原因说清 */
export interface BuildCrew {
  ok: boolean;
  /** 大匠名字；没大匠为空串 */
  leader: string;
  /** 木作/泥瓦/小工总人数 */
  total: number;
  why: string;
  /** 队头施工单的短名（"锻造坊·门窗"）；没单为空串 */
  head: string;
  /** 去组织页时优先打开哪支组织（工程队 → 生产局 → 聚落） */
  target: number | null;
  /** 卡在哪一层：prod＝市政厅生产岗空着（先去派人），crew＝工程队编制问题（工程队/大匠/匠人） */
  gate: 'prod' | 'crew';
}
