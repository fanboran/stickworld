/* 指令面板目录——各组织专属的运行操作所在地（01-组织系统 §5.3）。
   面板上的选项存进组织的 settings（存选项名），各系统按选项名分支。
   need＝选这项的实物前提（库里得有这件东西）；def＝默认选项下标。 */

import type { ItemId } from './items';
import { ORGS, type OrgTplId } from './orgs';

export interface PanelChoice {
  name: string;
  tip: string;
  need?: ItemId;
}

export interface PanelOption {
  key: string;
  label: string;
  choices: readonly PanelChoice[];
  /** 默认选项下标（缺省 0） */
  def?: number;
}

export const STOCK_TARGETS: readonly string[] = ['不限', '满20', '满40', '满80', '满160'];

/** 按需生产：产物库存到线就歇这道工序，降下去自动复工。默认线 20——前期不至于把工时耗在囤货上 */
const stockPanel = (): PanelOption => ({
  key: 'stockTarget',
  label: '库存目标',
  def: 1,
  choices: STOCK_TARGETS.map(n => ({
    name: n,
    tip: n === '不限' ? '有原料就生产（不设停线）' : '产物库存到线就歇这道工序，降下去自动复工——按需生产',
  })),
});

const orgPanels: Partial<Record<OrgTplId, PanelOption[]>> = {
  army: [{
    key: 'conscription',
    label: '兵役制度',
    choices: [
      { name: '动员兵役', tip: '耕战一体：战时集结，动员期间全城产率减半' },
      { name: '常备兵役', tip: '职业兵常备，动员不减产率；军械操练有损耗，由军需岗办领用' },
    ],
  }],
  // 训练目标：训练营得先选一项属性才会开操；不训就歇着
  training_camp: [{
    key: 'goal',
    label: '训练目标',
    choices: [
      { name: '不训', tip: '训练营歇着；选一项属性才开始操练' },
      { name: '练力', tip: '全编制力量 +1（攒满 100 点进度）' },
      { name: '练智', tip: '全编制智谋 +1' },
      { name: '练敏', tip: '全编制敏捷 +1' },
      { name: '练艺', tip: '全编制工艺 +1' },
      { name: '练指挥', tip: '全编制指挥 +1' },
    ],
  }],
  engineers: [{
    key: 'autoExpand',
    label: '自动扩建',
    choices: [
      { name: '关', tip: '全部施工手动排队' },
      { name: '开', tip: '仓库近满且无在办建造单时，自动排队再建一座（保底不压主线）' },
    ],
  }],
  transport: [
    {
      key: 'vehicle',
      label: '载具',
      choices: [
        { name: '人力搬运', tip: '1.2/人时' },
        { name: '手推车', tip: '1.8/人时——一队一车按队占编，库中需有车（木工房出品）', need: 'cart' },
      ],
    },
    {
      key: 'loading',
      label: '装卸规则',
      choices: [
        { name: '均匀分运', tip: '各场地按堆量比例搬运' },
        { name: '大宗优先', tip: '先清最大堆——场地少的顶格停采，小堆排后' },
      ],
    },
    {
      key: 'plan',
      label: '运输计划',
      choices: [
        { name: '均匀', tip: '按堆量比例分运（无计划偏好）' },
        { name: '偏重原木', tip: '原木线运力加倍——调度在岗才生效' },
        { name: '偏重铁矿', tip: '铁矿线运力加倍——调度在岗才生效' },
        { name: '偏重农作物', tip: '农作物线运力加倍——调度在岗才生效' },
      ],
    },
  ],
  sawmill: [{
    key: 'yieldPref',
    label: '出材偏好',
    choices: [
      { name: '优先木材', tip: '锯解多出力：木材供燃料与建材' },
      { name: '优先木板', tip: '刨光多出力：木板供下游制造' },
    ],
  }],
  forge: [{
    key: 'punchInput',
    label: '锻打原料',
    choices: [
      { name: '铁水优先', tip: '以厂内自炼铁水为主' },
      { name: '铁锭优先', tip: '以库存铁锭为主，省下燃料' },
    ],
  }],
};

/** 一个组织的全部面板：专属面板＋（有工序产出入库的坊）库存目标 */
export const orgPanelsOf = (id: OrgTplId): PanelOption[] => {
  const list = [...(orgPanels[id] || [])];
  if (ORGS[id].steps?.some(st => st.outCity)) list.push(stockPanel());
  return list;
};
