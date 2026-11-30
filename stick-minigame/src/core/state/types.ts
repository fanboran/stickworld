/* 游戏状态类型——可 JSON 序列化的纯数据，逻辑层只读写这里。
   口径：id 一律数字，0 表示"无"；对象用 id 做键、另备一张顺序表保证遍历稳定（确定性）。 */

import type { ItemId, WipId } from '../catalog/items';
import type { BuildingId } from '../catalog/buildings';
import type { OrgTplId } from '../catalog/orgs';

export type AttrKey = 'str' | 'int' | 'agi' | 'cft' | 'cmd';
export const ATTR_KEYS: readonly AttrKey[] = ['str', 'int', 'agi', 'cft', 'cmd'];
export const ATTR_NAMES: Record<AttrKey, string> = { str: '力量', int: '智力', agi: '敏捷', cft: '工艺', cmd: '指挥' };

export interface Gear {
  weapon: ItemId | null;
  shield: boolean;
  armor: ItemId | null;
  helm: boolean;
  /** 携带弹药（箭矢） */
  ammo: number;
}

export interface Person {
  id: number;
  name: string;
  /** 所在组织（0＝待业） */
  org: number;
  slot: string;
  attr: Record<AttrKey, number>;
  gear: Gear;
  /** 伤病：剩余恢复时数 */
  injured: number;
  /** 待业累计时数（离城判定用） */
  idleT: number;
  /** 开创班底：不会因待业离城 */
  founder?: boolean;
  /** 天赋名（有名有姓的人才） */
  talent?: string;
  /** 动员前的原岗（复员时归建） */
  prev?: { org: number; slot: string };
}

/** 槽：直接派的人 ＋ 入驻的机构（机构占一个坑位） */
export interface Slot {
  persons: number[];
  inst: number;
}

export interface Org {
  id: number;
  tpl: OrgTplId;
  /** 城市根组织（市政厅）——不可解散 */
  hall: boolean;
  name: string;
  /** 上级组织与所在的槽（根组织为 0/''） */
  hostOrg: number;
  hostSlot: string;
  slots: Record<string, Slot>;
  /** 所驻建筑实例（无建筑的组织为 null） */
  bldg: { b: BuildingId; idx: number } | null;
  /** 指令面板当前选项（选项名）与训练/科研设置 */
  settings: Record<string, string | number>;
  /** 扩岗层数：每加一层，本组织所有班组岗（homog）各多一个坑位 */
  capLv: number;
  /** 托管：这株组织自己补必须岗（要主管在岗、编制够大才开得起来） */
  auto: boolean;
  trainLv: number;
  trainProg: number;
}

export interface BuildingInst {
  /** 已装软装 */
  interior: Record<string, boolean>;
  /** 入驻的组织（0＝空座） */
  org: number;
  /** 已建层数 */
  storeys: number;
  /** 专收某类货（预留） */
  accepts?: string;
}

export interface CityCell {
  b: BuildingId;
  idx: number;
}

export type OrderKind = 'shell' | 'floor' | 'interior';

export interface OrderPhase {
  id: string;
  name: string;
  trade: 'laborer' | 'carpenter' | 'roofer';
  /** 工作量（结构量） */
  vol: number;
  cost: Partial<Record<ItemId, number>>;
  deps: string[];
  /** 已完成的工作量 */
  done: number;
  finished: boolean;
  /** 料款已付 */
  paid: boolean;
  /** 上拍因缺料停工 */
  waiting: boolean;
}

export interface BuildOrder {
  kind: OrderKind;
  b: BuildingId;
  /** 加装/在建的软装 id（其余单为空串） */
  item: string;
  /** 目标建筑实例下标（新建单为 -1） */
  idx: number;
  side: 'left' | 'right' | 'sat';
  vol: number;
  /** 软装安装进度 */
  done: number;
  /** 已经搭把手垫进去的工作量（每张单有上限，见 sim/construct.ts） */
  helped: number;
  phases: OrderPhase[];
}

/** 筹建单：经办人坐在上级槽里跑腿，跑满 need 时组织成立 */
export interface OrgTask {
  hostOrg: number;
  slot: string;
  tpl: OrgTplId;
  pid: number;
  prog: number;
  need: number;
}

export type FeedCls = '' | 'good' | 'warn' | 'bad';
export interface FeedItem {
  t: number;
  text: string;
  cls: FeedCls;
}

export interface ArmyState {
  /** 已动员的人员 */
  mobilized: number[];
  /** 累计打赢的场数——兵营面板报"这支队伍打过几仗" */
  wins?: number;
  /** 已经第一次打下来的据点 id：首胜缴获与图章用，永久记录；据点按本轮已平处数逐处开放 */
  cleared?: string[];
  /** 当前复起轮次：0＝初次清剿；每轮六处重开，守军随轮次增强 */
  round?: number;
  /** 本轮已平的据点 id：六处全平即开下一轮 */
  waveCleared?: string[];
  /** 最近一场仗的战报（打的是哪处看 ArmyLast.title）；没打过为 null */
  last?: ArmyLast | null;
  /** 队伍休整到哪个游戏时才能再出征（防止无成本刷战利品） */
  readyAt?: number;
}

/** 一个兵在这一仗里的去向与战绩 */
export interface ArmyOutcome {
  name: string;
  outcome: 'alive' | 'dead' | 'departed';
  kills: number;
}

/** 战后战报——给界面看的一张小卡 */
export interface ArmyLast {
  won: boolean;
  title: string;
  /** 开打的游戏时 */
  at: number;
  /** 打了多少秒（战斗内部时间） */
  duration: number;
  /** 带队的指挥官（在编的军事岗；没有为 undefined） */
  commander?: string;
  ours: ArmyOutcome[];
  theirs: ArmyOutcome[];
  loot: { id: ItemId; name: string; amount: number }[];
  /** 这一仗是这处据点的第一次胜利：额外缴获已并入 loot，界面据此多报一句 */
  firstClear?: boolean;
  notes: string[];
}

/** 一张商会委托：要什么、给什么、几时前交 */
export interface MarketOffer {
  id: number;
  want: ItemId;
  n: number;
  get: ItemId;
  getN: number;
  /** 到期时刻（游戏时）：过了就撤单 */
  until: number;
  /** 已接单（占一个承接位）——没接的单不能交 */
  taken?: boolean;
}

/** 商会委托板：城外的商队递来的单子。接单要占承接位，交货从仓库现货里扣 */
export interface MarketState {
  offers: MarketOffer[];
  /** 下一张单什么时候来 */
  nextAt: number;
  nextId: number;
  /** 已交付的单数 */
  done: number;
  /** 到期没交的单数 */
  missed: number;
}

/** 一件待决的民情/军情：城里递上来等玩家拍板的事。选项与代价在生成时就定下来，存档只存结果 */
export interface Petition {
  id: number;
  /** 模板 id（图章/图鉴用） */
  def: string;
  title: string;
  text: string;
  choices: {
    id: string;
    label: string;
    hint: string;
    cost?: Partial<Record<ItemId, number>>;
    gain?: Partial<Record<ItemId, number>>;
    pop?: number;
  }[];
  /** 过了这个时刻没拍板，就按第一项（通常是"不办"）自动了结 */
  until: number;
}

/** 议事厅：每隔一阵递上来一件事，等玩家选；案上最多压两件 */
export interface CourtState {
  pending: Petition[];
  nextAt: number;
  nextId: number;
  /** 已拍板的件数 */
  decided: number;
  /** 拖过期自动了结的件数 */
  ignored: number;
}

/** 世界层（势力版图/节点/远征）自由结构——由 world 模块自己解释 */
export interface WorldState {
  [k: string]: unknown;
}

export interface MetaState {
  stats: Record<string, number>;
  stamps: Record<string, number>;
  tutorial: { step: number; done: boolean };
}

/** 旋钮：节奏与容量的集中调节处（调参只改这里） */
export interface Knobs {
  /** 采集：人时产量 */
  gather: number;
  /** 生产局泛采集（没专门队时的兜底） */
  deptGather: number;
  /** 搬运：人时运量 */
  haul: number;
  /** 制造：人时批次 */
  craft: number;
  /** 未通报场地的搬运折损（调度在岗免） */
  uninfo: number;
  /** 通报线：场地堆过线才派信使 */
  notify: number;
  /** 仓库每类容量（按座数叠乘） */
  cap: number;
  /** 研究进度：人时 */
  research: number;
  /** 场地货单品入库上限 */
  rawCap: number;
}

export const DEFAULT_KNOBS: Knobs = {
  gather: 0.8,
  deptGather: 0.4,
  haul: 1.2,
  craft: 0.6,
  uninfo: 0.5,
  notify: 40,
  cap: 600,
  research: 0.5,
  rawCap: 200,
};

export interface GameState {
  ver: number;
  seed: number;
  /** 游戏内经过的时数（1 时 = 1 秒 ×1 速） */
  hours: number;
  seq: { person: number; org: number };
  knobs: Knobs;
  /** 仓库库存 */
  res: Partial<Record<ItemId, number>>;
  /** 场地堆："地形|物品" → 数量 */
  piles: Record<string, number>;
  /** 厂内半成品：orgId → 各半成品数量 */
  wip: Record<number, Partial<Record<WipId, number>>>;
  /** 各路流速（每时），表现层画 +/- 用 */
  rates: Record<string, number>;
  people: Record<number, Person>;
  orgs: Record<number, Org>;
  orgOrder: number[];
  buildings: Record<BuildingId, BuildingInst[]>;
  cityLeft: CityCell[];
  cityRight: CityCell[];
  citySat: CityCell[];
  buildOrders: BuildOrder[];
  orgTasks: OrgTask[];
  /** 收货开关：某场地货是否搬回仓 */
  intake: Partial<Record<ItemId, boolean>>;
  /** 军械损耗累计（手推车/铁剑） */
  wear: { cart: number; sword: number };
  timers: { hr: number; pop: number; satHint: number; auto: number };
  upgraded: boolean;
  feed: FeedItem[];
  army: ArmyState;
  market: MarketState;
  court: CourtState;
  world: WorldState;
  meta: MetaState;
}
