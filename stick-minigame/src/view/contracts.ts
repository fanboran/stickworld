/* 视图模型契约——核心状态派生出来、给表现层用的纯数据。表现层只读这些，不直接碰 GameState。
   两份：TownView（城镇场景里有什么、在哪、谁在干什么）给渲染；界面模型见 hud.ts。
   坐标：x 沿街向右，y 是离墙脚线往街面方向的前后位置（0＝墙脚；越大越靠前，画得越靠下、略大），单位都是火柴人身高 H。 */

import type { BuildingId, Form } from '../core/catalog/buildings';
import type { ItemCat, ItemId } from '../core/catalog/items';
import type { TerrainId } from '../core/catalog/terrain';
import type { Side } from '../core/api/types';
import type { OrgTplId } from '../core/catalog/orgs';
import type { TabId } from '../core/org/queries';
import type { AttrKey } from '../core/state/types';

export type Pose = 'idle' | 'walk' | 'carry' | 'chop' | 'mine' | 'hoe' | 'hammer' | 'saw' | 'forge' | 'lie';

export type SpotStatus = 'ok' | 'stalled' | 'empty' | 'building';

/** 街上的一格：落成的建筑、在建的工地、或空着的扩建位 */
export interface TownBuilding {
  /** `${建筑}#${下标}`；工地与扩建位是 `plot:${side}` */
  key: string;
  kind: BuildingId | 'plot';
  /** 左边缘与占地宽 */
  x: number;
  w: number;
  /** 建筑名；扩建位是"扩建位" */
  name: string;
  form: Form;
  storeys: number;
  maxStoreys: number;
  /** 在建：总体进度与当前环节；落成为 null。扩建位也是 null */
  build: { progress: number; phase: string; waiting: boolean } | null;
  interiorCount: number;
  interiorTotal: number;
  /** 入驻的组织名；没有为空串 */
  orgName: string;
  /** 在岗人数／开工需要的最少人数 */
  staffed: number;
  staffNeed: number;
  status: SpotStatus;
  /** 一句话状态：卡住的原因、"空着——点这里成立组织"…… */
  note: string;
  /** 有人上工：亮灯、冒烟、出声 */
  lit: boolean;
  /** 刚落成或刚装好：让镜头和特效找得到 */
  fresh: boolean;
}

/** 产地：树林、矿洞、耕地 */
export interface TownSite {
  kind: TerrainId;
  name: string;
  x: number;
  w: number;
  /** 场地堆里躺着的数量（各类之和） */
  pile: number;
  /** 堆有上限时的上限；没有上限为 null */
  pileCap: number | null;
  workers: number;
  /** 最近一刻有人在这儿干活（斧声、镐声） */
  active: boolean;
}

export interface TownAgent {
  /** 人的 id */
  id: number;
  name: string;
  x: number;
  y: number;
  facing: 1 | -1;
  pose: Pose;
  /** 这个姿态已经持续了几秒（动画相位用） */
  poseT: number;
  /** 走路相位 0~1 */
  stride: number;
  carrying: ItemId | null;
  /** 待业 */
  idle: boolean;
  injured: boolean;
  /** 所属组织名（头顶名字用）；待业为空串 */
  orgName: string;
  /** 衣服色相 0~360 */
  hue: number;
}

export type FxKind = 'text' | 'burst' | 'dust' | 'spark' | 'puff';

export interface TownFx {
  id: number;
  kind: FxKind;
  x: number;
  y: number;
  text?: string;
  /** 文字与光效的色调 */
  cls: 'good' | 'warn' | 'bad' | 'plain';
  /** 已存活秒数与寿命 */
  age: number;
  life: number;
}

export interface TownView {
  /** 游戏内时数 */
  t: number;
  buildings: TownBuilding[];
  sites: TownSite[];
  agents: TownAgent[];
  fx: TownFx[];
  /** 街的两端（含产地）：镜头自动取景用 */
  bounds: { x0: number; x1: number };
}

/** 离线结算报告：给"你不在的时候"弹窗用 */
export interface OfflineReport {
  /** 真实离开折成的游戏时数、实际结算到的时数 */
  away: number;
  hours: number;
  gains: { id: ItemId; name: string; amount: number }[];
  people: number;
  built: string[];
  notes: string[];
}

/* ── 界面模型 ── */

export interface ResChip {
  id: ItemId;
  name: string;
  /** 图标母题名与一句来历（长按气泡用） */
  icon: string;
  src: string;
  amount: number;
  /** 每时的净增减（采样估计；看不出方向为 0） */
  rate: number;
  /** 这一项的库存上限；没有上限为 null */
  cap: number | null;
  full: boolean;
}

export interface TabChip {
  id: TabId;
  name: string;
  unlocked: boolean;
  /** 没解锁时：缺哪个槽的占用者（短因，如"行政岗空岗"） */
  why: string;
  /** 角标：有待处理的事 */
  badge: number;
}

export interface QueueChip {
  /** 在建的那一格（点开它的面板） */
  key: string;
  name: string;
  phase: string;
  progress: number;
  waiting: boolean;
  /** 后面还排着几张 */
  queued: number;
  /** 还要等多久（"还要约 5 时"一类）；说不好为空串 */
  eta: string;
  /** 这张单的总结构工作量（搭把手跳字算百分比用） */
  vol: number;
  /** 搭把手：还能搭几下、此刻能不能点、不能点的原因 */
  help: { left: number; ready: boolean; why: string };
}

/** 仓库页的一类：基础原料／材料／制品 */
export interface WarehouseRow {
  cat: string;
  items: { id: ItemId; name: string; amount: number; room: number }[];
}

export interface PersonCard {
  id: number;
  name: string;
  injured: number;
  attr: Record<AttrKey, number>;
  /** 待业 */
  idle: boolean;
}

export interface SlotRow {
  id: string;
  name: string;
  desc: string;
  kind: 'must' | 'semi' | 'gain';
  on: number;
  cap: number;
  persons: PersonCard[];
  /** 入驻的机构（槽里坐着的组织；与 persons 可以共存） */
  inst: { id: number; name: string } | null;
  /** 这个槽是不是主管岗 */
  lead: boolean;
}

/** 人员页的一行：一个人的归属与现状。待业的人 orgId 为 0 */
export interface PersonRow {
  id: number;
  name: string;
  /** 所属组织名；待业为空串 */
  orgName: string;
  /** 岗位名；待业为空串 */
  slotName: string;
  /** 所属组织 id；待业为 0 */
  orgId: number;
  /** 顶的是主管岗（该组织的主官） */
  leader: boolean;
  /** 伤（时）；0＝没伤 */
  injured: number;
  /** 待业 */
  idle: boolean;
}

export interface OrgCard {
  id: number;
  name: string;
  /** 组织模板（取图标用） */
  tpl: OrgTplId;
  tplName: string;
  desc: string;
  parent: number; // 上级组织（根组织为 0）：编制图接线
  lead: string; // 主管的名字（没有为空串）
  /** 没驻建筑（挂在上级的槽里） */
  homeless: boolean;
  /** 驻在街上哪一格（`建筑#下标`）；没驻建筑为空串 */
  home: string;
  slots: SlotRow[];
  /** 卡住的原因；空数组＝正常 */
  stalls: string[];
  /** 这个组织的运行策略：库存目标、运输计划、兵役制度……点一下换下一项 */
  panels: { key: string; label: string; value: string; options: string[]; hint: string }[];
  /** 下辖组织的汇总（不含自己）——父组织的功能是子槽功能的并集，卡头报整摊 */
  sub: { orgs: number; on: number; need: number; stalled: number };
  /** 这条线产什么（自己＋下辖的工序仓产出与采集地形产出）——组织页上看一眼就知道这条线通向哪 */
  outputs: ItemId[];
  /** 可扩编成的总坊/总队：没满足条件时 why 写原因；null＝这株没有扩编路径 */
  upgrade: { tpl: string; name: string; why: string } | null;
  /** 扩岗：下一层班组要的料与能不能加；null＝这株没有可扩的班组岗 */
  expand: { lv: number; max: number; cost: { id: string; name: string; need: number; have: number }[]; why: string } | null;
  /** 托管：自己补必须岗。can=false 时 why 写差什么（主管/编制） */
  auto: { on: boolean; can: boolean; why: string } | null;
  /** 稳态吞吐（只读快照）：每时进/出的仓料与最要紧卡点；没有采制岗为 null */
  flow: { input: string; output: string; bind: string } | null;
}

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
  cost: { id: ItemId; name: string; need: number; have: number }[];
  canInstall: boolean;
  why: string;
  effect?: string;
  /** 这件设备解锁的工序（建筑目录里的 unlock 文案） */
  unlock?: string;
  /** 驻在这座建筑里的组织正缺这件设备：行标红、写"缺" */
  needFix: boolean;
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
  org: OrgCard | null;
  /** 这座建筑归谁汇报：市政厅生产槽的占用者（人顶岗或机构入驻）；空岗为 null */
  steward: { kind: 'person' | 'org'; name: string; orgId: number } | null;
  /** 建筑空着时可以在这里成立的组织 */
  foundable: FoundOption[];
  interior: InteriorRow[];
  /** 加层：现在能不能下单、不能的原因 */
  floor: { can: boolean; why: string };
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
  /** 下单后落在哪一侧的扩建位；两边的位子都占着为 null */
  side: Side | null;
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

export interface HudModel {
  resources: ResChip[];
  pop: { now: number; cap: number; idle: number };
  speed: number;
  speeds: readonly number[];
  /** 下一步（开局引导）；走完引导后为 null */
  step: import('../core/guide/advisor').Step | null;
  tips: import('../core/guide/advisor').Tip[];
  /** 最近的呈报，新的在前 */
  feed: { t: number; text: string; cls: '' | 'good' | 'warn' | 'bad' }[];
  tabs: TabChip[];
  queue: QueueChip | null;
  /** 第几天第几时 */
  clock: { day: number; hour: number };
  /** 上一次照做/点击的结果文案；没有为 null（界面弹出后回 null） */
  toast: { text: string; cls: 'good' | 'bad' } | null;
  /** 加速：看完一段激励视频后一段时间里城镇运转加倍 */
  boost: { active: boolean; /** 还剩几秒 */ left: number };
  /** 开局到现在过了多少时 */
  hours: number;
  /** 此刻"一键派工"派得动人（有闲人、也有缺人的座位） */
  canStaff: boolean;
  /** 里程碑图章：全部里程碑与各自达成的时刻（没达成为 null） */
  stamps: Stamp[];
  /** 商会委托板：总览页的"接哪单、交哪单" */
  market: import('../core/sim/market').MarketView;
  /** 议事厅：待玩家拍板的事 */
  court: import('../core/sim/court').CourtView;
  charter: { shift: string; creed: string }; daily: import('../core/sim/daily').DailyView; flows: { id: number; name: string; input: string; output: string; bind: string }[]; // 章程、今日任务与产线吞吐
  /** 收货政策：三种基础原料是否从场地回运入库（仓库页开关） */
  intake: { id: ItemId; name: string; on: boolean }[];
}

export interface Stamp {
  id: string;
  title: string;
  blurb: string;
  /** 怎么拿 */
  how: string;
  /** 进度 0~1；数不出来的为 null */
  progress: number | null;
  /** 达成的时刻；没达成为 null */
  at: number | null;
}

/** 设置二级页「统计」的一格：一个数＋它量的是什么。id 稳定，给自动化验收找格子 */
export interface StatItem {
  id: string;
  label: string;
  value: string;
  /** 值旁边的补充（上限、分母、进度），没有为空串 */
  note: string;
}

export interface StatGroup {
  name: string;
  items: StatItem[];
}

/** 设置二级页「图鉴」的一条：见过的货给名称、来历与峰值；没见过的只留目录信息 */
export interface CodexEntry {
  id: ItemId;
  cat: ItemCat;
  name: string;
  icon: string;
  /** 一句话来历/去向（物品目录的 src） */
  src: string;
  /** 仓库里到过的最高值；从没见过为 0 */
  peak: number;
  seen: boolean;
}

/** 设置二级页要的汇总：统计与图鉴都由当前局面直接出数 */
export interface SettingsData {
  stats: StatGroup[];
  codex: CodexEntry[];
}
