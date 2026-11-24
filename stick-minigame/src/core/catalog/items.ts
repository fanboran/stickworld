/* 物品目录——机制与数值的单一真相源之一。
   口径（05-经济系统 §四）：原料窄、工序深——基础原料只有原木/铁矿/农作物三种（副产茅草），
   其余全是工序产物。进目录须有真实消费端（成本表/工序投入/机制实物前提）。
   键一律英文 id；显示名是玩家看到的中文，须守命名口径（通用描述性称谓）。 */

export type ItemId =
  // 基础原料（地形直出）
  | 'log' | 'iron_ore' | 'crop'
  // 材料（工序产物，另有消费端）
  | 'thatch' | 'lumber' | 'charcoal' | 'plank' | 'beam' | 'shingle' | 'door' | 'window'
  | 'ingot' | 'nail' | 'plate' | 'rope'
  | 'pole' | 'spearhead' | 'arrowhead' | 'thread' | 'cloth' | 'scale'
  // 制品
  | 'sword' | 'spear' | 'bow' | 'arrow' | 'shield' | 'padded_armor' | 'lamellar' | 'helm'
  | 'potion' | 'cart';

/** 厂内半成品：不可离厂，只在所属组织的 wip 账上流转 */
export type WipId = 'molten' | 'billet' | 'quenched' | 'herb' | 'cart_parts';

export type ItemCat = 'basic' | 'mat' | 'prod';

export interface ItemDef {
  id: ItemId;
  name: string;
  cat: ItemCat;
  /** 图标母题键（资产表里的键名；缺图时渲染层回退画矢量占位） */
  icon: string;
  /** 一句话来历/去向——仓库与图鉴用 */
  src: string;
}

/** 顺序即仓库默认排列顺序 */
export const ITEM_IDS: readonly ItemId[] = [
  'log', 'iron_ore', 'crop',
  'thatch', 'lumber', 'charcoal', 'plank', 'beam', 'shingle', 'door', 'window',
  'ingot', 'nail', 'plate', 'rope',
  'pole', 'spearhead', 'arrowhead', 'thread', 'cloth', 'scale',
  'sword', 'spear', 'bow', 'arrow', 'shield', 'padded_armor', 'lamellar', 'helm',
  'potion', 'cart',
];

export const ITEMS: Record<ItemId, ItemDef> = {
  log:          { id: 'log', name: '原木', cat: 'basic', icon: '原木', src: '伐木队采自树林——立架与椽的毛料，锯解的原料' },
  iron_ore:     { id: 'iron_ore', name: '铁矿', cat: 'basic', icon: '矿石', src: '采矿队挖自矿洞——熔炼与锻造的原料' },
  crop:         { id: 'crop', name: '农作物', cat: 'basic', icon: '麦穗', src: '耕地产出——入药与纤维的原料（不作口粮）' },
  thatch:       { id: 'thatch', name: '茅草', cat: 'mat', icon: '茅草', src: '收割的副产，与农作物同堆同运——铺顶的苫料' },
  lumber:       { id: 'lumber', name: '木材', cat: 'mat', icon: '木材', src: '锯木坊锯解原木所得——最通用的锯材' },
  charcoal:     { id: 'charcoal', name: '木炭', cat: 'mat', icon: '木炭', src: '炭窑焖烧木材所得，三份柴出一份炭——冶炼的燃料与还原剂' },
  plank:        { id: 'plank', name: '木板', cat: 'mat', icon: '木板', src: '锯木坊刨光木材所得——板墙、地板与门窗料' },
  beam:         { id: 'beam', name: '木梁', cat: 'mat', icon: '木梁', src: '锯木坊制梁所得——梁柱构建筑的承重梁与椽' },
  shingle:      { id: 'shingle', name: '木瓦', cat: 'mat', icon: '木瓦', src: '锯木坊把木板开片所得——屋面覆盖' },
  door:         { id: 'door', name: '门扇', cat: 'mat', icon: '木门', src: '锯木坊拼装板料所得——梁柱构建筑门窗环节的到场料' },
  window:       { id: 'window', name: '窗扇', cat: 'mat', icon: '窗扇', src: '锯木坊拼装板料所得——梁柱构建筑门窗环节的到场料' },
  ingot:        { id: 'ingot', name: '铁锭', cat: 'mat', icon: '铁锭', src: '冶炼坊炼出——锻造与木工的用料' },
  nail:         { id: 'nail', name: '铁钉', cat: 'mat', icon: '铁钉', src: '锻造坊冲打铁锭所得——连接紧固件' },
  plate:        { id: 'plate', name: '铁板', cat: 'mat', icon: '铁板', src: '锻造坊轧辊辗轧铁锭所得——冲盔与裁片的坯料' },
  rope:         { id: 'rope', name: '绳索', cat: 'mat', icon: '绳索', src: '木工房搓农作物纤维所得——绑扎与缀连' },
  pole:         { id: 'pole', name: '木杆', cat: 'mat', icon: '木杆', src: '木工房车木架车削木材所得——矛杆与箭杆' },
  spearhead:    { id: 'spearhead', name: '铁矛头', cat: 'mat', icon: '铁矛头', src: '锻造坊把淬火件铸锋所得' },
  arrowhead:    { id: 'arrowhead', name: '铁箭头', cat: 'mat', icon: '铁箭头', src: '锻造坊箭模冲打铁锭所得' },
  thread:       { id: 'thread', name: '线', cat: 'mat', icon: '线', src: '织坊纺车纺农作物纤维所得' },
  cloth:        { id: 'cloth', name: '布', cat: 'mat', icon: '布', src: '织坊织机织线所得——缝衣缀甲的料' },
  scale:        { id: 'scale', name: '甲片', cat: 'mat', icon: '甲片', src: '锻造坊裁片砧裁铁板所得' },
  sword:        { id: 'sword', name: '铁剑', cat: 'prod', icon: '短剑', src: '锻造坊开刃出品——近战兵器' },
  spear:        { id: 'spear', name: '长矛', cat: 'prod', icon: '长矛', src: '木工房把铁矛头装上木杆——长柄近战兵器' },
  bow:          { id: 'bow', name: '木弓', cat: 'prod', icon: '弓箭', src: '木工房制弓台所制——远程兵器，要用箭矢' },
  arrow:        { id: 'arrow', name: '箭矢', cat: 'prod', icon: '箭矢', src: '木工房制箭台所制——弓的弹药，射出去就是消耗' },
  shield:       { id: 'shield', name: '木盾', cat: 'prod', icon: '圆盾', src: '木工房拼板绑绳所得——近战的副手护具' },
  padded_armor: { id: 'padded_armor', name: '布甲', cat: 'prod', icon: '布衣', src: '织坊裁缝案缝成——多层布纳成的护身衣，轻便' },
  lamellar:     { id: 'lamellar', name: '铁甲', cat: 'prod', icon: '锁子甲', src: '织坊把甲片缀在衬布上——沉重的护身甲' },
  helm:         { id: 'helm', name: '铁盔', cat: 'prod', icon: '头盔', src: '锻造坊盔砧冲压铁板所得——护头' },
  potion:       { id: 'potion', name: '药水', cat: 'prod', icon: '药瓶', src: '药剂坊熬制——军需岗发给伤员，立刻恢复' },
  cart:         { id: 'cart', name: '手推车', cat: 'prod', icon: '手推车', src: '木工房装配——运输队的载具' },
};

export const WIP_NAMES: Record<WipId, string> = {
  molten: '铁水', billet: '毛坯', quenched: '淬火件', herb: '净药材', cart_parts: '车料',
};

export const ITEM_CATS: readonly (readonly [ItemCat, string])[] = [
  ['basic', '基础原料'], ['mat', '材料'], ['prod', '制品'],
];

export const BASIC_ITEMS: readonly ItemId[] = ITEM_IDS.filter(id => ITEMS[id].cat === 'basic');

export const itemName = (id: ItemId): string => ITEMS[id].name;

/** 料单：物品 → 件数 */
export type Bill = Partial<Record<ItemId, number>>;

export function billStr(bill: Bill): string {
  const parts: string[] = [];
  for (const id of ITEM_IDS) {
    const n = bill[id];
    if (n) parts.push(`${n}${ITEMS[id].name}`);
  }
  return parts.join(' ');
}
