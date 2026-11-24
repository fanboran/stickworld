/* 建筑目录（与组织独立：组织无建筑可基础运转；建筑解锁进阶槽位与设备工序——03-聚落与建筑 §一）。
   施工＝结构工作量制（裁决 37/39/40/41/42）：每环节挂「工作量」（结构量，非工时）与工种，
   人把劳动力折成工作量——时长＝工作量÷施工效率，效率因人（属性）因工种而异，时长是涌现值。
   形制决定工序链：棚（开敞，无墙无门窗）／屋（圆木围合，板皮顶）／架（梁柱：锯材梁椽＋板墙＋木瓦顶＋厂制门窗铁件）。 */

import type { Bill } from './items';

export type BuildingId =
  | 'hall' | 'warehouse' | 'house' | 'lumber_camp' | 'charcoal_kiln' | 'sawmill' | 'forge' | 'pharmacy'
  | 'woodshop' | 'smelter' | 'weavery' | 'training_ground' | 'barracks' | 'office' | 'academy';

/** 形制：棚／屋／架 */
export type Form = 'shed' | 'hut' | 'framed';

/** 工种（裁决52：木匠＝构架/铺椽/门窗，瓦匠＝砌墙/屋面/抹灰，小工＝备料/场地/夯地） */
export type TradeId = 'laborer' | 'carpenter' | 'roofer';

export const TRADE_NAMES: Record<TradeId, string> = { laborer: '小工', carpenter: '木匠', roofer: '瓦匠' };

/** 工种吃哪项属性：小工吃力气，匠人吃灵巧 */
export const TRADE_ATTR: Record<TradeId, 'str' | 'cft'> = { laborer: 'str', carpenter: 'cft', roofer: 'cft' };

export type PhaseId =
  | 'prep' | 'site' | 'foundation' | 'frame' | 'rafters' | 'roof' | 'walls' | 'openings' | 'plaster' | 'floorwork';

export interface PhaseDef {
  id: PhaseId;
  name: string;
  trade: TradeId;
  /** 工作量（结构量）——按建筑体量（宽/8 格）折算 */
  vol: number;
  cost: Bill;
  deps: PhaseId[];
}

export const PHASE_LIB: Record<PhaseId, Omit<PhaseDef, 'deps'>> = {
  prep:       { id: 'prep', name: '备料', trade: 'laborer', vol: 4, cost: {} },                 // 材料搬运到位
  site:       { id: 'site', name: '场地', trade: 'laborer', vol: 3, cost: {} },                 // 清表放线夯实
  foundation: { id: 'foundation', name: '地基', trade: 'carpenter', vol: 4, cost: { log: 2 } },  // 圆木地梁
  frame:      { id: 'frame', name: '立架', trade: 'carpenter', vol: 8, cost: { log: 6 } },      // 立柱架梁
  rafters:    { id: 'rafters', name: '铺椽', trade: 'carpenter', vol: 6, cost: { log: 2 } },     // 圆木椽
  roof:       { id: 'roof', name: '铺顶', trade: 'roofer', vol: 5, cost: { thatch: 4 } },        // 屋面归瓦匠线
  walls:      { id: 'walls', name: '筑墙', trade: 'roofer', vol: 6, cost: { log: 4 } },          // 砌墙归瓦匠线
  openings:   { id: 'openings', name: '门窗', trade: 'carpenter', vol: 4, cost: { plank: 2 } },  // 现制门窗
  plaster:    { id: 'plaster', name: '粉刷', trade: 'roofer', vol: 3, cost: {} },                // 抹灰归瓦匠线
  floorwork:  { id: 'floorwork', name: '夯地', trade: 'laborer', vol: 2, cost: {} },             // 夯土地面
};

/** 营造序＝先骨后皮、先顶后墙（裁决42）：屋面先于填墙，有顶无墙优先遮雨 */
export const PHASE_DEPS: Record<PhaseId, PhaseId[]> = {
  prep: [], site: [],
  foundation: ['site'],
  frame: ['foundation', 'prep'],
  rafters: ['frame'],
  roof: ['rafters'],
  walls: ['roof'],
  floorwork: ['frame'],
  openings: ['walls'],
  plaster: ['walls'],
};

/** 架级环节换料：锯材梁、板墙、木瓦顶、厂制门窗铁件 */
export const PHASE_FRAMED: Partial<Record<PhaseId, Partial<PhaseDef>>> = {
  frame:      { cost: { log: 2, beam: 4 } },
  rafters:    { cost: { beam: 2 } },
  roof:       { vol: 6, cost: { shingle: 4 } },
  walls:      { cost: { plank: 6 } },
  openings:   { cost: { door: 1, window: 1, nail: 2 } },
  floorwork:  { trade: 'carpenter', cost: { plank: 2 } },
};

/** 形制→环节集合 */
export const FORM_PHASES: Record<Form, PhaseId[]> = {
  shed: ['prep', 'site', 'foundation', 'frame', 'rafters', 'roof', 'floorwork'],
  hut: Object.keys(PHASE_LIB) as PhaseId[],
  framed: Object.keys(PHASE_LIB) as PhaseId[],
};

export const FORM_NAMES: Record<Form, string> = { shed: '棚', hut: '屋', framed: '架' };

export interface InteriorDef {
  id: string;
  name: string;
  cost: Bill;
  /** 安装工作量 */
  work: number;
  /** 占室内格宽 */
  w: number;
  /** 装上后解锁的工序/岗位 */
  unlock?: string;
  /** 物理效果说明（不是 buff 文案） */
  effect?: string;
}

export interface BuildingDef {
  id: BuildingId;
  name: string;
  /** 开局自带一座（市政厅居中；仓库随机落一翼）——与"能不能再建"是两回事 */
  prebuilt?: boolean;
  form: Form;
  /** 材质定层：层数上限（裁决38） */
  floors: number;
  /** 每层自带的居住位（市政厅大堂的通铺；民居每层基准 4 位） */
  housing?: number;
  desc: string;
  /** 建筑级环节料单覆盖（如训练场/书院的门窗用绳索替代窗扇） */
  patch?: Partial<Record<PhaseId, { cost: Bill }>>;
  interior: readonly InteriorDef[];
}

export const BUILDING_IDS: readonly BuildingId[] = [
  'hall', 'warehouse', 'house', 'lumber_camp', 'sawmill', 'charcoal_kiln', 'smelter', 'forge', 'woodshop',
  'weavery', 'pharmacy', 'training_ground', 'barracks', 'office', 'academy',
];

export const BUILDINGS: Record<BuildingId, BuildingDef> = {
  hall:     { id: 'hall', name: '市政厅', prebuilt: true, form: 'hut', floors: 3, housing: 12, desc: '城市根组织所在——你在这里；大堂的通铺能睡下开创的一伙人', interior: [] },
  warehouse:{ id: 'warehouse', name: '仓库', prebuilt: true, form: 'hut', floors: 3, desc: '资源与制品的集中存放；每座加容量，搬运坑位随座数增长', interior: [] },
  house:    { id: 'house', name: '民居', form: 'hut', floors: 3, housing: 4, desc: '村民的住处；有空位，移民才来投', interior: [
    { id: 'bed', name: '床铺', cost: { lumber: 4 }, work: 4, w: 1, effect: '居住位 +4（每层算一份）' } ] },
  lumber_camp: { id: 'lumber_camp', name: '伐木小屋', form: 'hut', floors: 3, desc: '伐木队放工具与记事的地方', interior: [
    { id: 'desk', name: '办公桌椅', cost: { lumber: 6 }, work: 6, w: 2, unlock: '探测/记录岗' },
    { id: 'tool_rack', name: '工具架', cost: { plank: 4 }, work: 6, w: 1, effect: '斧头磨得快，伐木快四分之一' },
    { id: 'extra_chair', name: '额外椅子', cost: { plank: 2 }, work: 3, w: 1, effect: '来报信的人有地方坐——通报来得更早' } ] },
  sawmill:  { id: 'sawmill', name: '锯木坊', form: 'shed', floors: 1, desc: '原木出材：锯解、制梁、制瓦、刨光、制门、制窗', interior: [
    { id: 'saw_horse', name: '锯架', cost: { lumber: 8 }, work: 8, w: 2, unlock: '锯解（原木→木材）' },
    { id: 'beam_bench', name: '制梁台', cost: { lumber: 6 }, work: 6, w: 2, unlock: '制梁（原木→木梁）' },
    { id: 'shingle_knife', name: '制瓦刀', cost: { plank: 3 }, work: 5, w: 1, unlock: '制瓦（木板→木瓦，需木工）' },
    { id: 'planer', name: '刨台', cost: { plank: 2 }, work: 5, w: 2, unlock: '刨光（木材→木板，需木工）' },
    { id: 'door_bench', name: '制门台', cost: { plank: 4 }, work: 5, w: 2, unlock: '制门（木板×2→门扇，需木工）' },
    { id: 'window_bench', name: '制窗台', cost: { plank: 2 }, work: 3, w: 1, unlock: '制窗（木板→窗扇，需木工）' } ] },
  charcoal_kiln: { id: 'charcoal_kiln', name: '炭窑', form: 'shed', floors: 1, desc: '林边焖烧木炭：三份柴出一份炭；炭易碎不宜远运，就地设窑', interior: [
    { id: 'kiln', name: '窑膛', cost: { log: 4, thatch: 2 }, work: 6, w: 2, unlock: '烧炭（木材×3→木炭）' },
    { id: 'kiln_hut', name: '守窑棚', cost: { log: 2, thatch: 2 }, work: 3, w: 1, effect: '烧炭的人有处歇脚守长班' },
    { id: 'coal_shed', name: '炭棚', cost: { plank: 3 }, work: 3, w: 1, effect: '贮炭防潮' } ] },
  smelter:  { id: 'smelter', name: '冶炼坊', form: 'framed', floors: 3, desc: '大规模冶炼场：铁矿配木炭入炉，出铁锭', patch: { openings: { cost: { door: 1, window: 1, iron_ore: 2 } } }, interior: [
    { id: 'smelting_furnace', name: '冶炼炉', cost: { iron_ore: 6, plank: 4 }, work: 12, w: 2, unlock: '冶炼（铁矿×2＋木炭→铁锭×2，需冶炼）' } ] },
  forge:    { id: 'forge', name: '锻造坊', form: 'framed', floors: 3, desc: '熔炼、锻打、淬火，开刃出铁剑，也打矛头、箭头、铁钉、铁板、甲片与铁盔', interior: [
    { id: 'furnace', name: '熔炉', cost: { lumber: 8, plank: 4, iron_ore: 2 }, work: 10, w: 2, unlock: '熔炼（铁矿＋木材→铁水）' },
    { id: 'anvil', name: '铁砧', cost: { iron_ore: 4 }, work: 8, w: 2, unlock: '锻打（铁水／铁锭→毛坯）' },
    { id: 'quench_tub', name: '水槽', cost: { lumber: 6 }, work: 5, w: 1, unlock: '淬火（毛坯→淬火件）' },
    { id: 'whetstone', name: '磨石', cost: { iron_ore: 2 }, work: 5, w: 1, unlock: '开刃（淬火件→铁剑，需锻造）' },
    { id: 'nail_die', name: '制钉模', cost: { ingot: 2, lumber: 2 }, work: 6, w: 1, unlock: '制钉（铁锭→铁钉×4，需锻造）' },
    { id: 'roller', name: '轧辊', cost: { ingot: 3 }, work: 6, w: 1, unlock: '轧板（铁锭→铁板，需锻造）' },
    { id: 'spear_mold', name: '铸锋模', cost: { iron_ore: 3 }, work: 6, w: 1, unlock: '铸锋（淬火件→铁矛头，需锻造）' },
    { id: 'arrow_die', name: '箭模', cost: { iron_ore: 2 }, work: 5, w: 1, unlock: '制箭头（铁锭→铁箭头×6，需锻造）' },
    { id: 'helm_stake', name: '盔砧', cost: { iron_ore: 3 }, work: 7, w: 1, unlock: '冲盔（铁板→铁盔，需锻造）' },
    { id: 'scale_anvil', name: '裁片砧', cost: { iron_ore: 3 }, work: 6, w: 1, unlock: '裁片（铁板→甲片×3，需锻造）' },
    { id: 'bellows', name: '风箱', cost: { lumber: 4, iron_ore: 1 }, work: 4, w: 1, unlock: '风箱岗：拉风箱助熔，熔炼提速' } ] },
  woodshop: { id: 'woodshop', name: '木工房', form: 'framed', floors: 3, desc: '车杆、搓绳、制弓、制箭，装出手推车、长矛与木盾', interior: [
    { id: 'workbench', name: '木工台', cost: { lumber: 8, iron_ore: 2 }, work: 8, w: 2, unlock: '备料（木板×2＋铁锭→车料）' },
    { id: 'rope_rack', name: '搓绳架', cost: { lumber: 4 }, work: 4, w: 2, unlock: '搓绳（农作物×2→绳索）' },
    { id: 'assembly_rack', name: '组装架', cost: { lumber: 4, iron_ore: 1 }, work: 5, w: 1, unlock: '装配（车料→手推车）、装矛、拼盾' },
    { id: 'lathe', name: '车木架', cost: { lumber: 6, iron_ore: 1 }, work: 6, w: 2, unlock: '车杆（木材→木杆）' },
    { id: 'bow_bench', name: '制弓台', cost: { lumber: 5, rope: 1 }, work: 5, w: 2, unlock: '制弓（木材＋绳索→木弓，需木工）' },
    { id: 'arrow_bench', name: '制箭台', cost: { plank: 3 }, work: 4, w: 1, unlock: '制箭（木杆＋铁箭头×6→箭矢×6，需木工）' } ] },
  weavery:  { id: 'weavery', name: '织坊', form: 'hut', floors: 3, desc: '纺线、织布，缝布甲、缀铁甲', interior: [
    { id: 'spinning_wheel', name: '纺车', cost: { lumber: 4 }, work: 4, w: 1, unlock: '纺线（农作物×2→线）' },
    { id: 'loom', name: '织机', cost: { lumber: 6, rope: 2 }, work: 6, w: 2, unlock: '织布（线×3→布）' },
    { id: 'tailor_table', name: '裁缝案', cost: { lumber: 4, nail: 2 }, work: 5, w: 1, unlock: '缝甲、缀甲（需裁缝）' } ] },
  pharmacy: { id: 'pharmacy', name: '药剂坊', form: 'hut', floors: 3, desc: '农作物炮制、熬制成药水', interior: [
    { id: 'herb_knife', name: '切药刀', cost: { iron_ore: 1 }, work: 4, w: 1, unlock: '炮制（农作物→净药材）' },
    { id: 'brew_stove', name: '药炉', cost: { lumber: 8 }, work: 6, w: 2, unlock: '熬制（净药材→药水，需制药）' } ] },
  training_ground: { id: 'training_ground', name: '训练场', form: 'framed', floors: 3, desc: '教官与受训编制的场地', patch: { openings: { cost: { door: 1, nail: 2, rope: 2 } } }, interior: [
    { id: 'dummy', name: '木人桩', cost: { lumber: 6 }, work: 6, w: 1, unlock: '教官岗' },
    { id: 'range', name: '靶场', cost: { plank: 2, rope: 2 }, work: 5, w: 2, effect: '演武：受训编制在这儿攒训练进度' } ] },
  barracks: { id: 'barracks', name: '兵营', form: 'framed', floors: 3, desc: '常备军的营房；每多一座多养两个班', interior: [] },
  office:   { id: 'office', name: '办公楼', form: 'hut', floors: 3, desc: '人事与组织的办公场所', interior: [
    { id: 'cabinet', name: '档案柜', cost: { lumber: 5 }, work: 5, w: 2, unlock: '人事岗' } ] },
  academy:  { id: 'academy', name: '书院', form: 'framed', floors: 3, desc: '研究与实验的场所', patch: { openings: { cost: { door: 1, nail: 2, rope: 2 } } }, interior: [
    { id: 'bookshelf', name: '书架', cost: { plank: 4 }, work: 5, w: 2, unlock: '课题管理岗' },
    { id: 'lab_bench', name: '实验台', cost: { iron_ore: 2, plank: 2 }, work: 6, w: 2, unlock: '实验岗' } ] },
};

/** 占格宽（8 格原子块口径：民居 4／设施类 8／市政厅 16） */
export const CITY_W: Record<BuildingId, number> = {
  hall: 16, warehouse: 8, house: 4, lumber_camp: 4, sawmill: 8, charcoal_kiln: 4, smelter: 8, forge: 8,
  woodshop: 8, weavery: 8, pharmacy: 8, training_ground: 8, barracks: 8, office: 8, academy: 8,
};

/** 体量系数：设施类 1、民居 0.5、市政厅 2 */
export const unitOf = (b: BuildingId): number => CITY_W[b] / 8;

/** 加层环节（裁决38：对既有建筑加建的六环节，拆顶期房屋无顶） */
export const FLOOR_PHASE_NAMES: readonly [string, string][] = [
  ['strip_roof', '拆旧顶'], ['raise_frame', '接柱立架'], ['lay_floor', '架楼板'],
  ['upper_walls', '上层墙'], ['stairs', '楼梯'], ['new_roof', '盖新顶'],
];
