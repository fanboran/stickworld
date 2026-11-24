/* 组织模板目录——组织树即构筑树（01-组织系统 §2.4/§2.6）。
   组织＝功能槽位的集合；槽由人激活（放人＝放机构同一效果，裁决49）。
   岗位三分类（裁决9）：必须（至少一人该组织才能开工，人数可弹性）／半必须（需人运行、可移调顶岗）／
   增益（无人也行，只是缺该功能）。命名口径（裁决5）：局/中心/队/坊/所/营；游戏内不出现"xx组织"称呼。 */

import type { Bill, ItemId, WipId } from './items';
import type { BuildingId } from './buildings';
import type { SkillId } from './skills';
import type { TerrainId } from './terrain';

export type SlotKind = 'must' | 'semi' | 'gain';

export interface SlotDef {
  id: string;
  name: string;
  /** 坑位数（同质化槽一个标签多坑位） */
  n?: number;
  homog?: boolean;
  pos: SlotKind;
  /** 主管岗（士官式：自己也干活，裁决50） */
  lead?: boolean;
  /** 职能标注——写实、逐槽各异，"负责XX"只限纯体力岗（裁决8） */
  role: string;
  /** 采集地形槽 */
  terrain?: TerrainId;
  /** 采集速率覆盖（采药副线慢于农垦正线） */
  gatherRate?: number;
  /** 对应工序下标（异质化槽：一槽一道工序） */
  step?: number;
  /** 设备前提：本组织所驻那座建筑实例须装某软装 */
  req?: { b: BuildingId; item: string };
  /** 信息岗：场地堆通报的收件岗 */
  info?: boolean;
  /** 该槽可放哪些子组织（缺省＝所有 host 等于本槽 id 的模板＋别名表） */
  hosts?: readonly OrgTplId[];
}

export interface StepDef {
  id: string;
  name: string;
  /** 所需设备（所驻建筑实例的软装） */
  equip: string;
  /** 吃仓库里的料 */
  inCity?: Bill;
  /** 吃厂内半成品 */
  wipIn?: WipId;
  /** 产厂内半成品 */
  wip?: WipId;
  /** 可替代吃仓库里的料（锻打可吃铁水也可吃铁锭） */
  altCity?: Bill;
  /** 产出入仓库 */
  outCity?: Bill;
  /** 末道手艺门槛（裁决27）：细活要会艺者把关，粗工序人人可上 */
  art?: SkillId;
}

export type OrgTplId =
  | 'hall' | 'prod_bureau' | 'gather_center' | 'mfg_center' | 'engineers'
  | 'carpenter_crew' | 'mason_crew' | 'transport'
  | 'logging_crew' | 'mining_crew' | 'farming_crew'
  | 'sawmill' | 'forge' | 'pharmacy' | 'woodshop' | 'smelter' | 'weaver' | 'kiln_crew'
  | 'forestry' | 'mine_office' | 'farm_office' | 'store_office'
  | 'hr' | 'intel' | 'army' | 'squad' | 'training_camp' | 'research'
  | 'sawmill_group' | 'forge_group' | 'pharmacy_group' | 'woodshop_group' | 'smelter_group'
  | 'logging_group' | 'mining_group' | 'farming_group' | 'engineer_group';

export interface OrgDef {
  id: OrgTplId;
  name: string;
  /** 可入驻的上级槽 id */
  host: string;
  /** 必须进驻的建筑类型（构筑需该建筑有空座实例，裁决19） */
  bldg?: BuildingId;
  slots: readonly SlotDef[];
  steps?: readonly StepDef[];
  /** 中间层管理层（总坊/总队：总管＋下辖三株同型，裁决25） */
  middle?: boolean;
  desc: string;
}

/* 小构造器：让目录读起来像一张表 */
const S = (id: string, name: string, pos: SlotKind, role: string, extra: Partial<SlotDef> = {}): SlotDef =>
  ({ id, name, pos, role, ...extra });

/** 工序槽：一槽一道工序；指定的那道工序岗即主管（士官式带班） */
const stepSlots = (steps: readonly StepDef[], leadId: string): SlotDef[] =>
  steps.map((st, i) => S(st.id, st.name, 'semi', `${st.name}工序`, { step: i, lead: st.id === leadId }));

const SAW_STEPS: readonly StepDef[] = [
  { id: 'saw', name: '锯解', equip: 'saw_horse', inCity: { log: 1 }, outCity: { lumber: 1 } },
  { id: 'beam', name: '制梁', equip: 'beam_bench', inCity: { log: 1 }, outCity: { beam: 1 } },
  { id: 'shingle', name: '制瓦', equip: 'shingle_knife', inCity: { plank: 1 }, outCity: { shingle: 1 }, art: 'carpentry' },
  { id: 'plane', name: '刨光', equip: 'planer', inCity: { lumber: 1 }, outCity: { plank: 1 }, art: 'carpentry' },
  { id: 'door', name: '制门', equip: 'door_bench', inCity: { plank: 2 }, outCity: { door: 1 }, art: 'carpentry' },
  { id: 'window', name: '制窗', equip: 'window_bench', inCity: { plank: 1 }, outCity: { window: 1 }, art: 'carpentry' },
];

/* 锻造坊工序链：熔炼→锻打→淬火 之后分岔出七种成品；半成品为厂内物品不可离厂 */
const FORGE_STEPS: readonly StepDef[] = [
  { id: 'melt', name: '熔炼', equip: 'furnace', inCity: { iron_ore: 1, lumber: 1 }, wip: 'molten' },
  { id: 'punch', name: '锻打', equip: 'anvil', wipIn: 'molten', altCity: { ingot: 1 }, wip: 'billet' },
  { id: 'quench', name: '淬火', equip: 'quench_tub', wipIn: 'billet', wip: 'quenched' },
  { id: 'sharpen', name: '开刃', equip: 'whetstone', wipIn: 'quenched', outCity: { sword: 1 }, art: 'smithing' },
  { id: 'nail', name: '制钉', equip: 'nail_die', inCity: { ingot: 1 }, outCity: { nail: 4 }, art: 'smithing' },
  { id: 'roll', name: '轧板', equip: 'roller', inCity: { ingot: 1 }, outCity: { plate: 1 }, art: 'smithing' },
  { id: 'cast_spear', name: '铸锋', equip: 'spear_mold', wipIn: 'quenched', outCity: { spearhead: 1 }, art: 'smithing' },
  { id: 'arrow_head', name: '制箭头', equip: 'arrow_die', inCity: { ingot: 1 }, outCity: { arrowhead: 6 }, art: 'smithing' },
  { id: 'helm', name: '冲盔', equip: 'helm_stake', inCity: { plate: 1 }, outCity: { helm: 1 }, art: 'smithing' },
  { id: 'scale', name: '裁片', equip: 'scale_anvil', inCity: { plate: 1 }, outCity: { scale: 3 }, art: 'smithing' },
];

const PHARMACY_STEPS: readonly StepDef[] = [
  { id: 'prep', name: '炮制', equip: 'herb_knife', inCity: { crop: 1 }, wip: 'herb' },
  { id: 'brew', name: '熬制', equip: 'brew_stove', wipIn: 'herb', outCity: { potion: 1 }, art: 'alchemy' },
];

const WOODSHOP_STEPS: readonly StepDef[] = [
  { id: 'prep', name: '备料', equip: 'workbench', inCity: { plank: 2, ingot: 1 }, wip: 'cart_parts' },
  { id: 'rope', name: '搓绳', equip: 'rope_rack', inCity: { crop: 2 }, outCity: { rope: 1 } },
  { id: 'assemble', name: '装配', equip: 'assembly_rack', wipIn: 'cart_parts', outCity: { cart: 1 }, art: 'carpentry' },
  { id: 'shaft', name: '车杆', equip: 'lathe', inCity: { lumber: 1 }, outCity: { pole: 1 } },
  { id: 'bow', name: '制弓', equip: 'bow_bench', inCity: { lumber: 1, rope: 1 }, outCity: { bow: 1 }, art: 'carpentry' },
  { id: 'spear', name: '装矛', equip: 'assembly_rack', inCity: { pole: 1, spearhead: 1 }, outCity: { spear: 1 } },
  { id: 'shield', name: '拼盾', equip: 'assembly_rack', inCity: { plank: 2, rope: 1 }, outCity: { shield: 1 }, art: 'carpentry' },
  { id: 'arrows', name: '制箭', equip: 'arrow_bench', inCity: { pole: 1, arrowhead: 6 }, outCity: { arrow: 6 }, art: 'carpentry' },
];

// 一炉炭炼双份矿——块炼炉批次配比（裁决53）
const SMELTER_STEPS: readonly StepDef[] = [
  { id: 'smelt', name: '冶炼', equip: 'smelting_furnace', inCity: { iron_ore: 2, charcoal: 1 }, outCity: { ingot: 2 }, art: 'smelting' },
];

const WEAVE_STEPS: readonly StepDef[] = [
  { id: 'spin', name: '纺线', equip: 'spinning_wheel', inCity: { crop: 2 }, outCity: { thread: 1 } },
  { id: 'weave', name: '织布', equip: 'loom', inCity: { thread: 3 }, outCity: { cloth: 1 } },
  { id: 'sew', name: '缝甲', equip: 'tailor_table', inCity: { cloth: 2, rope: 1 }, outCity: { padded_armor: 1 }, art: 'tailoring' },
  { id: 'lace', name: '缀甲', equip: 'tailor_table', inCity: { scale: 3, cloth: 1, rope: 1 }, outCity: { lamellar: 1 }, art: 'tailoring' },
];

/** 市政厅固定槽板（01 §2.6：市长是你；市政厅本身即行政） */
export const HALL_SLOTS: readonly SlotDef[] = [
  S('mayor', '市长', 'must', '统辖全城（你）', { lead: true }),
  S('military', '军事', 'gain', '掌军——放人即可动员，常备军入驻成建制'),
  S('admin', '行政', 'gain', '管理人事与组织；人事局入驻自动补员'),
  S('prod', '生产', 'gain', '辖采集、建造、制造三线'),
  S('transport', '运输', 'gain', '启用物流——运输队入驻调度搬运'),
  S('edu', '教育', 'gain', '主办教育与研究'),
  S('intel', '情报', 'gain', '汇总各线呈递，出一站式总览'),
];

export const ORG_TPL_IDS: OrgTplId[] = [
  'hall', 'prod_bureau', 'gather_center', 'mfg_center', 'engineers', 'carpenter_crew', 'mason_crew', 'transport',
  'logging_crew', 'mining_crew', 'farming_crew', 'sawmill', 'forge', 'pharmacy', 'woodshop', 'smelter', 'weaver', 'kiln_crew',
  'forestry', 'mine_office', 'farm_office', 'store_office', 'hr', 'intel', 'army', 'squad', 'training_camp', 'research',
];

const ORGS_BASE = {
  hall: { id: 'hall', name: '聚落', host: '', desc: '城市一切组织的根', slots: HALL_SLOTS },
  prod_bureau: { id: 'prod_bureau', name: '生产局', host: 'prod', desc: '统筹采集、建造、制造三线', slots: [
    S('gather', '采集', 'gain', '没专门队时自己动手泛采集；采集中心可入驻下辖三线'),
    S('build', '建造', 'gain', '督造；工程队可入驻成建制施工'),
    S('craft', '制造', 'gain', '跟单；制造中心可入驻统筹各坊') ] },
  gather_center: { id: 'gather_center', name: '采集中心', host: 'gather', desc: '下辖三条采集线', slots: [
    S('logging', '伐木', 'gain', '原木产出线'), S('mining', '采矿', 'gain', '铁矿产出线'), S('farming', '农垦', 'gain', '农作物产出线') ] },
  mfg_center: { id: 'mfg_center', name: '制造中心', host: 'craft', desc: '统筹各制造坊', slots: [
    S('sawing', '锯木', 'gain', '原木→木材→木板'), S('forging', '锻造', 'gain', '铁矿→铁剑、矛头、箭头'),
    S('pharmacy', '制药', 'gain', '农作物→药水'), S('woodwork', '木器', 'gain', '木板与铁锭→手推车、长矛、木盾'),
    S('smelting', '冶炼', 'gain', '铁矿与木炭→铁锭'), S('charkiln', '烧炭', 'gain', '燃料线——放烧炭队'),
    S('weaving', '织布', 'gain', '农作物→布→布甲、铁甲') ] },
  /* 工程队＝施工项目部（裁决52）：管理层大匠＋监工；劳务层木作班/泥瓦班入驻，或直派匠人；机动小工直属 */
  engineers: { id: 'engineers', name: '工程队', host: 'build', desc: '施工的项目部：大匠掌墨带班，木作班与泥瓦班干活', slots: [
    S('master', '大匠', 'must', '掌墨带班：放线派工验活一身兼——在编才看得懂建筑的内部结构', { lead: true }),
    S('supervisor', '监工', 'gain', '材料收发、工序核验、工账'),
    S('carpentry', '木作', 'gain', '木匠活——直派匠人或放木作班整班入驻（构架/铺椽/门窗）', { n: 4, homog: true }),
    S('masonry', '泥瓦', 'gain', '瓦匠活——直派匠人或放泥瓦班整班入驻（砌墙/屋面/抹灰）', { n: 4, homog: true }),
    S('labor', '小工', 'gain', '机动小工——跨班调度（备料/场地/夯地）', { n: 2, homog: true }) ] },
  carpenter_crew: { id: 'carpenter_crew', name: '木作班', host: 'carpentry', desc: '木匠带班的匠班', slots: [
    S('leader', '班组长', 'must', '木匠带班——自己也上构架', { lead: true }),
    S('carpenter', '木匠', 'must', '构架/铺椽/门窗', { n: 3, homog: true }),
    S('laborer', '小工', 'must', '配属小工——供料扶料', { n: 2, homog: true }) ] },
  mason_crew: { id: 'mason_crew', name: '泥瓦班', host: 'masonry', desc: '瓦匠带班的匠班', slots: [
    S('leader', '班组长', 'must', '瓦匠带班——自己也砌墙', { lead: true }),
    S('mason', '瓦匠', 'must', '砌墙/屋面/抹灰', { n: 3, homog: true }),
    S('laborer', '小工', 'must', '配属小工——和灰供砖', { n: 2, homog: true }) ] },
  transport: { id: 'transport', name: '运输队', host: 'transport', desc: '把各处场地的货搬回仓', slots: [
    S('dispatcher', '调度', 'gain', '排运输计划——在岗才按计划偏重运力，也减轻未通报场地的损耗', { lead: true }),
    S('keeper', '库管', 'must', '在岗搬运才运转；库务所入驻即履职'),
    S('hauler', '搬运', 'must', '负责搬运', { n: 5, homog: true }) ] },
  logging_crew: { id: 'logging_crew', name: '伐木队', host: 'logging', bldg: 'lumber_camp', desc: '原木产出线', slots: [
    S('leader', '伐木队长', 'must', '带班伐木——自己也伐木', { terrain: 'forest', lead: true }),
    S('feller', '伐木', 'must', '负责伐木', { n: 4, homog: true, terrain: 'forest' }),
    S('wood_info', '木材信息', 'semi', '收集木材线信息呈递给你', { info: true }),
    S('scout', '探测', 'gain', '收集林木资源情报呈递给你', { req: { b: 'lumber_camp', item: 'desk' } }),
    S('recorder', '记录', 'gain', '记录木材出入并呈递给你', { req: { b: 'lumber_camp', item: 'desk' } }) ] },
  mining_crew: { id: 'mining_crew', name: '采矿队', host: 'mining', desc: '铁矿产出线', slots: [
    S('leader', '挖矿队长', 'must', '带班挖矿——自己也下矿', { terrain: 'mine', lead: true }),
    S('miner', '挖矿', 'must', '负责挖矿', { n: 4, homog: true, terrain: 'mine' }),
    S('support', '支护', 'gain', '架坑木支撑坑道——矿场堆容 +20/人'),
    S('hoist', '提升', 'gain', '坑口吊运——矿石出坑快四分之一'),
    S('ore_info', '矿石信息', 'semi', '收集矿石线信息呈递给你', { info: true }) ] },
  farming_crew: { id: 'farming_crew', name: '农垦队', host: 'farming', desc: '农作物产出线', slots: [
    S('leader', '耕作队长', 'must', '带班耕作——自己也下地', { terrain: 'field', lead: true }),
    S('tiller', '耕作', 'must', '负责耕作', { n: 4, homog: true, terrain: 'field' }),
    S('seed', '选种', 'gain', '留优种作来年种籽'),
    S('field_info', '农情信息', 'semi', '收集农情信息呈递给你', { info: true }) ] },
  sawmill: { id: 'sawmill', name: '锯木坊', host: 'sawing', bldg: 'sawmill', desc: '原木出材', slots: stepSlots(SAW_STEPS, 'saw'), steps: SAW_STEPS },
  forge: { id: 'forge', name: '锻造坊', host: 'forging', bldg: 'forge', desc: '熔炼锻打出铁剑与各色铁件', slots: [
    S('bellows', '风箱', 'semi', '拉风箱助熔——鼓风提炉温', { lead: true }), ...stepSlots(FORGE_STEPS, 'melt') ], steps: FORGE_STEPS },
  pharmacy: { id: 'pharmacy', name: '药剂坊', host: 'pharmacy', bldg: 'pharmacy', desc: '农作物炮制熬成药水', slots: [
    S('herb_pick', '采药', 'must', '采野生药草（慢于农垦的副线）', { n: 2, homog: true, terrain: 'field', gatherRate: 0.4 }),
    ...stepSlots(PHARMACY_STEPS, 'prep') ], steps: PHARMACY_STEPS },
  woodshop: { id: 'woodshop', name: '木器坊', host: 'woodwork', bldg: 'woodshop', desc: '出手推车、绳索、长矛、木弓、箭矢与木盾', slots: stepSlots(WOODSHOP_STEPS, 'prep'), steps: WOODSHOP_STEPS },
  smelter: { id: 'smelter', name: '冶炼坊', host: 'smelting', bldg: 'smelter', desc: '大规模冶炼场：炉前分工，铁矿炼成铁锭', slots: [
    S('chief', '掌炉', 'must', '炉长——配料开炉看火候', { lead: true }),
    S('loader', '上料', 'must', '备矿配炭运至炉口——在编冶炼提速', { n: 2, homog: true }),
    S('blower', '鼓风', 'must', '轮班拉风箱提炉温——在编冶炼提速', { n: 3, homog: true }),
    S('tapper', '出铁', 'must', '出铁扒渣——炉前重活', { n: 2, homog: true }),
    S('mender', '修炉', 'gain', '筑炉修炉匠（炉役间隙检修）'),
    S('smelt', '冶炼', 'semi', '铁矿配炭入炉炼锭', { step: 0 }) ], steps: SMELTER_STEPS },
  weaver: { id: 'weaver', name: '织坊', host: 'weaving', bldg: 'weavery', desc: '纺线织布，缝甲缀甲', slots: stepSlots(WEAVE_STEPS, 'spin'), steps: WEAVE_STEPS },
  kiln_crew: { id: 'kiln_crew', name: '烧炭队', host: 'charkiln', bldg: 'charcoal_kiln', desc: '林边焖烧木炭', slots: [
    S('head', '窑头', 'must', '掌堆窑控气口——焖烧火候全凭手艺', { lead: true }),
    S('burner', '烧炭', 'must', '码柴覆土封口控氧', { n: 3, homog: true, step: 0 }),
    S('watch', '守窑', 'gain', '昼夜看守防明火（长班值守）') ],
    steps: [{ id: 'burn', name: '烧炭', equip: 'kiln', inCity: { lumber: 3 }, outCity: { charcoal: 1 } }] },
  /* 职能槽下辖的专门组织（任意槽可下辖，裁决10） */
  forestry: { id: 'forestry', name: '林务所', host: 'wood_info', desc: '照看林子', slots: [
    S('patrol', '巡看', 'must', '巡看林中堆存与路况', { n: 2, homog: true, lead: true }),
    S('guard', '护林', 'gain', '防火防盗巡护林场'), S('record', '记档', 'gain', '汇总木材台账') ] },
  mine_office: { id: 'mine_office', name: '矿务所', host: 'ore_info', desc: '照看矿场', slots: [
    S('patrol', '巡看', 'must', '巡看矿场堆存', { n: 2, homog: true, lead: true }),
    S('drain', '排水', 'gain', '矿洞排水清淤——矿场堆容 +10/人'), S('record', '记档', 'gain', '汇总矿石台账') ] },
  farm_office: { id: 'farm_office', name: '农务所', host: 'field_info', desc: '照看田场', slots: [
    S('patrol', '巡看', 'must', '巡看田场堆存', { n: 2, homog: true, lead: true }),
    S('compost', '积肥', 'gain', '堆肥养地'), S('record', '记档', 'gain', '汇总农情台账') ] },
  store_office: { id: 'store_office', name: '库务所', host: 'keeper', desc: '仓库的收发与盘点', slots: [
    S('dispatch', '收发', 'must', '出入库过秤记账', { lead: true }),
    S('inventory', '盘点', 'gain', '清点库房核对账实'), S('watch', '守仓', 'gain', '夜巡防火防盗') ] },
  hr: { id: 'hr', name: '人事局', host: 'admin', bldg: 'office', desc: '自动补员与组织编制管理', slots: [
    S('personnel', '人事', 'must', '自动补员：待业者补进缺员的必须岗——在编越多补得越勤', { lead: true, req: { b: 'office', item: 'cabinet' } }),
    S('appraisal', '考绩', 'gain', '编制考核与功过登记'),
    S('org_manage', '组织管理', 'gain', '组织编制管理：自适应扩建与改编') ] },
  intel: { id: 'intel', name: '情报局', host: 'intel', desc: '把各处文书运回市政厅汇总', slots: [
    S('chief', '汇总', 'must', '汇总各线呈递，生成一站式总览', { lead: true }),
    S('editor', '采编', 'must', '到各信息岗采编一线情报', { n: 4, homog: true }),
    S('copy', '抄送', 'gain', '把总览分发到各指令面板') ] },
  /* 常备军：班是有真分工的组织（班长带兵）；编制即阵形 */
  army: { id: 'army', name: '常备军', host: 'military', bldg: 'barracks', desc: '职业兵的编制：指挥、军需、下辖各班', slots: [
    S('command', '军事', 'must', '带兵出征、下号令——在编即可成军', { lead: true }),
    S('quartermaster', '军需', 'gain', '军械领用配发登记；有药水就发给伤员'),
    S('sentry', '哨卫', 'gain', '岗哨警备巡逻——来敌预警报得更早', { n: 2, homog: true }),
    S('training', '训练', 'gain', '放训练营成建制施训'),
    S('squad1', '一班', 'gain', '下辖的班——放一个班组织', { hosts: ['squad'] }),
    S('squad2', '二班', 'gain', '下辖的班', { hosts: ['squad'] }),
    S('squad3', '三班', 'gain', '下辖的班', { hosts: ['squad'] }) ] },
  squad: { id: 'squad', name: '班', host: 'squad', desc: '班长带兵的最小编制', slots: [
    S('leader', '班长', 'must', '带班——班长的指挥稳住全班的士气', { lead: true }),
    S('soldier', '兵', 'must', '听号令上阵', { n: 7, homog: true }) ] },
  training_camp: { id: 'training_camp', name: '训练营', host: 'training', bldg: 'training_ground', desc: '对整只编制施训', slots: [
    S('manager', '训练管理', 'gain', '排训练计划', { lead: true }),
    S('instructor', '教官', 'must', '施训教官——目标技能须教官自己会', { n: 4, homog: true, req: { b: 'training_ground', item: 'dummy' } }),
    S('equipment', '器材管理', 'gain', '维护训练器材') ] },
  research: { id: 'research', name: '科研院', host: 'edu', bldg: 'academy', desc: '研究城里还没有的技能——成果先长在研究员身上', slots: [
    S('topic', '课题管理', 'gain', '选题与立项', { lead: true, req: { b: 'academy', item: 'bookshelf' } }),
    S('lab', '实验', 'must', '做实验攒进度', { n: 3, homog: true, req: { b: 'academy', item: 'lab_bench' } }),
    S('docs', '文献记录', 'gain', '汇总技能台账并呈递给你') ] },
} satisfies Partial<Record<OrgTplId, OrgDef>>;

export const ORGS = { ...ORGS_BASE } as unknown as Record<OrgTplId, OrgDef>;

/* 中间层扩编（裁决25）：母槽除直接放单厂/单队外，可放总坊/总队——总管＋三株同型下辖；中间层不再嵌套 */
interface MiddleDef { id: OrgTplId; name: string; host: string; leaf: OrgTplId }
const MIDDLES: readonly MiddleDef[] = [
  { id: 'sawmill_group', name: '锯木总坊', host: 'sawing', leaf: 'sawmill' },
  { id: 'forge_group', name: '锻造总坊', host: 'forging', leaf: 'forge' },
  { id: 'pharmacy_group', name: '药剂总坊', host: 'pharmacy', leaf: 'pharmacy' },
  { id: 'woodshop_group', name: '木器总坊', host: 'woodwork', leaf: 'woodshop' },
  { id: 'smelter_group', name: '冶炼总坊', host: 'smelting', leaf: 'smelter' },
  { id: 'logging_group', name: '伐木总队', host: 'logging', leaf: 'logging_crew' },
  { id: 'mining_group', name: '采矿总队', host: 'mining', leaf: 'mining_crew' },
  { id: 'farming_group', name: '农垦总队', host: 'farming', leaf: 'farming_crew' },
  { id: 'engineer_group', name: '工程总队', host: 'build', leaf: 'engineers' },
];
for (const m of MIDDLES) {
  const leafName = ORGS[m.leaf].name;
  ORGS[m.id] = { id: m.id, name: m.name, host: m.host, middle: true, desc: `下辖三株${leafName}的管理层`,
    slots: [
      S('general', '总管', 'gain', `排产与统筹：下辖${leafName}的原料计划`, { lead: true }),
      S('leaf1', leafName, 'gain', `下辖${leafName}——放单株组织（各需自驻一座建筑）`, { hosts: [m.leaf] }),
      S('leaf2', leafName, 'gain', `下辖${leafName}`, { hosts: [m.leaf] }),
      S('leaf3', leafName, 'gain', `下辖${leafName}`, { hosts: [m.leaf] }) ] };
  ORG_TPL_IDS.push(m.id);
}

/* 班槽可随兵营座数增长（每多一座兵营多养两个班）：squadN 的显示名在这里解析 */
const CN_NUM = ['一', '二', '三', '四', '五', '六', '七', '八', '九', '十'];
export const isSquadSlot = (slotId: string): boolean => /^squad\d+$/.test(slotId);
export function squadSlotName(slotId: string): string {
  const n = Number(slotId.slice(5));
  return n >= 1 && n <= CN_NUM.length ? `${CN_NUM[n - 1]}班` : `${n}班`;
}

/** 增益岗并入哪道工序：这些岗的人自己也上手（算进该工序人手），且在编时该工序提速 */
export const HELPER_STEP: Readonly<Record<string, string>> = {
  bellows: 'melt',
  loader: 'smelt',
  blower: 'smelt',
};

/** 空槽的可构筑候选（按槽名匹配 host；别名＝放弃统筹层、直挂单线的路径偏好） */
export const SLOT_ALIAS: Record<string, readonly OrgTplId[]> = {
  gather: ['logging_crew', 'mining_crew', 'farming_crew'],
  craft: ['sawmill', 'forge', 'pharmacy', 'woodshop', 'smelter', 'weaver'],
};

export function slotCandidates(slot: SlotDef): readonly OrgTplId[] {
  if (slot.hosts) return slot.hosts;
  const base = ORG_TPL_IDS.filter(id => ORGS[id].host === slot.id);
  const alias = SLOT_ALIAS[slot.id] || [];
  return [...base, ...alias.filter(id => !base.includes(id))];
}

/** 构筑成军类的实物资费（衍生品须有真实消费端，裁决17）；prereqSkill＝明面前提 */
export interface OrgCost { res?: Bill; prereqSkill?: SkillId }
export const ORG_COST: Partial<Record<OrgTplId, OrgCost>> = {
  army: { res: { crop: 50, sword: 2 } },
  training_camp: { res: { lumber: 15 } },
  research: { res: { plank: 10 }, prereqSkill: 'literacy' },
};

/* ── 指令面板选项（01 §5.3：各组织专属的运行操作所在地） ── */
export interface PanelChoice { name: string; tip: string; need?: ItemId }
export interface PanelOption {
  key: string;
  label: string;
  choices: readonly PanelChoice[];
  /** 默认选项下标（缺省 0） */
  def?: number;
}

export const STOCK_TARGETS: readonly string[] = ['不限', '满20', '满40', '满80', '满160'];

/** 按需生产：产物库存到线就歇这道工序，降下去自动复工。默认线 20——前期不至于把工时耗在囤货上 */
const stockPanel = (): PanelOption => ({ key: 'stockTarget', label: '库存目标', def: 1, choices: STOCK_TARGETS.map(n => ({
  name: n, tip: n === '不限' ? '有原料就生产（不设停线）' : '产物库存到线就歇这道工序，降下去自动复工——按需生产' })) });

const orgPanels: Partial<Record<OrgTplId, PanelOption[]>> = {
  army: [{ key: 'conscription', label: '兵役制度', choices: [
    { name: '动员兵役', tip: '耕战一体：战时集结，动员期间全城产率减半' },
    { name: '常备兵役', tip: '职业兵常备，动员不减产率；军械操练有损耗，由军需岗办领用' } ] }],
  engineers: [{ key: 'autoExpand', label: '自动扩建', choices: [
    { name: '关', tip: '全部施工手动排队' },
    { name: '开', tip: '仓库近满且无在办建造单时，自动排队再建一座（保底不压主线）' } ] }],
  transport: [
    { key: 'vehicle', label: '载具', choices: [
      { name: '人力搬运', tip: '1.2/人时' },
      { name: '手推车', tip: '1.8/人时——一队一车按队占编，库中需有车（木工房出品）', need: 'cart' } ] },
    { key: 'loading', label: '装卸规则', choices: [
      { name: '均匀分运', tip: '各场地按堆量比例搬运' },
      { name: '大宗优先', tip: '先清最大堆——场地少的顶格停采，小堆排后' } ] },
    { key: 'plan', label: '运输计划', choices: [
      { name: '均匀', tip: '按堆量比例分运（无计划偏好）' },
      { name: '偏重原木', tip: '原木线运力加倍——调度在岗才生效' },
      { name: '偏重铁矿', tip: '铁矿线运力加倍——调度在岗才生效' },
      { name: '偏重农作物', tip: '农作物线运力加倍——调度在岗才生效' } ] } ],
  sawmill: [{ key: 'yieldPref', label: '出材偏好', choices: [
    { name: '优先木材', tip: '锯解多出力：木材供燃料与建材' },
    { name: '优先木板', tip: '刨光多出力：木板供下游制造' } ] }],
  forge: [{ key: 'punchInput', label: '锻打原料', choices: [
    { name: '铁水优先', tip: '以厂内自炼铁水为主' },
    { name: '铁锭优先', tip: '以库存铁锭为主，省下燃料' } ] }],
};

/** 有工序产出入库的坊都有库存目标 */
export const orgPanelsOf = (id: OrgTplId): PanelOption[] => {
  const list = [...(orgPanels[id] || [])];
  if (ORGS[id].steps?.some(st => st.outCity)) list.push(stockPanel());
  return list;
};
