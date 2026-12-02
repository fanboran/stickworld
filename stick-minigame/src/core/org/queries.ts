/* 派生查询——带判断的只读视图：工序能不能转、组织为什么停摆、页面开没开。
   UI 的置灰与提示文案直接取这里的字符串，保证"为什么不行"全游戏一个口径。 */

import type { Bill, ItemId, WipId } from '../catalog/items';
import { BUILDINGS, CITY_W, type BuildingId } from '../catalog/buildings';
import { TERRAIN, TERRAIN_IDS, pileKey, type TerrainId } from '../catalog/terrain';
import { HELPER_STEP, ORGS, type OrgTplId, type SlotDef, type StepDef } from '../catalog/orgs';
import type { BuildingInst, CityCell, GameState, Org, Person } from '../state/types';
import { EPS } from '../util/math';
import { personById } from './people';
import { outFullOfOrg, outOfOrg } from './outbox';
import { ruleQuota, ruleStopped } from './rules';
import {
  canPay, catRoom, itemCat, liveOrgs, mineCap, onDuty, orgEquip, orgsOfTpl, resOf,
} from './base';

export * from './base';

/* ── 场地 ── */

export const cityCells = (s: GameState, side: 'left' | 'right' | 'sat'): CityCell[] =>
  side === 'left' ? s.cityLeft : side === 'right' ? s.cityRight : s.citySat;

/** 室内格宽：每层按占格宽的两倍算（半格放得下一件小家具），中间两格留门/楼梯 */
export const interiorCap = (b: BuildingId, storeys: number): number => Math.max(0, CITY_W[b] * 2 - 2) * storeys;

export function interiorUsed(b: BuildingId, inst: BuildingInst): number {
  let n = 0;
  for (const d of BUILDINGS[b].interior) {
    if (inst.interior[d.id]) n += d.w;
  }
  return n;
}

export const interiorRoom = (b: BuildingId, inst: BuildingInst): number =>
  Math.max(0, interiorCap(b, inst.storeys) - interiorUsed(b, inst));

export interface InteriorCell {
  id: string;
  name: string;
  w: number;
  on: boolean;
}

export const interiorLayout = (b: BuildingId, inst: BuildingInst): InteriorCell[] =>
  BUILDINGS[b].interior.map(d => ({ id: d.id, name: d.name, w: d.w, on: !!inst.interior[d.id] }));

export const interiorName = (b: BuildingId, id: string): string =>
  BUILDINGS[b].interior.find(i => i.id === id)?.name ?? id;

/** 全部场地堆键（三类产地货＋耕地副产茅草），顺序稳定 */
export const ALL_PILES: readonly string[] = (() => {
  const keys: string[] = [];
  for (const t of TERRAIN_IDS) {
    for (const item of TERRAIN[t].products) keys.push(pileKey(t, item));
  }
  keys.push(pileKey('field', 'thatch'));
  return keys;
})();

/** 场地堆里某地形下正在采的货（耕地另有副产茅草，与农作物同堆同运） */
export const pileItemsOf = (t: TerrainId): ItemId[] => (t === 'field' ? ['crop', 'thatch'] : [...TERRAIN[t].products]);

/* ── 厂内半成品 ── */

/** 每种半成品的厂内容量——堆满了上游就该歇 */
export const WIP_CAP = 20;

export const wipOf = (s: GameState, org: Org, id: WipId): number => s.wip[org.id]?.[id] ?? 0;

/* ── 工序 ── */

/** 第 index 道工序对应的槽 id */
export const stepSlotId = (org: Org, index: number): string =>
  ORGS[org.tpl].slots.find(sl => sl.step === index)?.id ?? '';

/** 并入这道工序的增益岗在岗人数 */
export function helperCount(s: GameState, org: Org, stepId: string): number {
  let n = 0;
  for (const sl of ORGS[org.tpl].slots) {
    if (sl.step !== undefined || sl.terrain) continue;
    if (HELPER_STEP[sl.id] !== stepId) continue;
    n += onDuty(s, org, sl.id).length;
  }
  return n;
}

/** 库存目标：'不限' → 无穷；'满N' → N */
export function stockTargetOf(org: Org): number {
  const v = org.settings.stockTarget;
  if (typeof v !== 'string' || v === '不限') return Infinity;
  const n = Number(v.slice(1));
  return Number.isFinite(n) ? n : Infinity;
}

/** 产物全部压到库存线——这道工序该歇。
    默认库存目标把门口货堆算在途：不能因为还没运走就接着囤。
    规则配额只按仓库判：门口压着 9 件、仓里只剩 1 件时，下游其实拿不到料——把在途算进配额
    会让产线"看起来到线"而停，仓库见底。配额管的是仓里的供货线，在途由运输队自然收走。 */
export function stepAtTarget(s: GameState, org: Org, st: StepDef): boolean {
  if (!st.outCity) return false;
  const ids = Object.keys(st.outCity) as ItemId[];
  // 规则里的按工序配额优先于组织统一目标：一株多产物要分别设线，靠的就是这一层覆盖
  const quota = ruleQuota(s, org, st.id);
  if (quota !== undefined) return ids.every(id => resOf(s, id) + EPS >= quota);
  const target = stockTargetOf(org);
  if (!Number.isFinite(target)) return false;
  const out = outOfOrg(s, org);
  for (const id of ids) {
    if (resOf(s, id) + (out[id] ?? 0) + EPS < target) return false;
  }
  return true;
}

/* ── 施工预留 ── */

/** 队头施工单还没付的料，按品种合计。产线吃料只能动这份预留之外的余量（施工优先）：
    施工要是排在生产的队尾，一张只要两根原木的地基单，得等锯木坊把几种木料全攒到目标库存才轮得上 */
export function reservedOf(s: GameState): Partial<Record<ItemId, number>> {
  const out: Partial<Record<ItemId, number>> = {};
  const ord = s.buildOrders[0];
  if (!ord) return out;
  for (const p of ord.phases) {
    if (p.finished || p.paid) continue;
    for (const [id, n] of Object.entries(p.cost)) out[id as ItemId] = (out[id as ItemId] ?? 0) + (n ?? 0);
  }
  return out;
}

/** 这道工序吃料时要给施工留着的量。留量只是排队，不是断料：这道工序产的东西（坊内半成品链通向的东西也算）
    正是队头施工单还缺的料时，一份不留——不然施工等它的料、它等施工让料，互相等。
    现存够付的料不留情面：锯木坊产木梁，但施工要的木梁仓里都有，锯木坊照样得给地基让出原木 */
export function heldForConstruction(s: GameState, org: Org, st: StepDef): Partial<Record<ItemId, number>> {
  const reserved = reservedOf(s);
  if (Object.keys(reserved).length === 0) return {};
  const lacking = (id: ItemId): boolean => (reserved[id] ?? 0) > resOf(s, id) + EPS;
  if (st.outCity && Object.keys(st.outCity).some(id => lacking(id as ItemId))) return {};
  if (st.wip && (ORGS[org.tpl].steps ?? []).some(x => !!x.outCity && Object.keys(x.outCity).some(id => lacking(id as ItemId)))) return {};
  return reserved;
}

/** 仓库里某种料，这个组织此刻动得了多少 */
export const freeOf = (s: GameState, held: Partial<Record<ItemId, number>>, id: ItemId): number =>
  Math.max(0, resOf(s, id) - (held[id] ?? 0));

/** 别家供料接线订走、本株取料时要让出的量（按料合计）。供货方不在册的接线不算数；
    收货方自己不受自己预留的限制（本函数只统计别家）。 */
export function wireHeldOf(s: GameState, org: Org): Partial<Record<ItemId, number>> {
  const held: Partial<Record<ItemId, number>> = {};
  for (const other of liveOrgs(s)) {
    if (other.id === org.id) continue;
    for (const w of other.wires ?? []) {
      if (!s.orgs[w.from] || !(w.keep > 0)) continue;
      held[w.item] = (held[w.item] ?? 0) + w.keep;
    }
  }
  return held;
}

/** 工序取料前要扣掉的全部预留：施工队头那份 ＋ 别家接线订走的那份 */
export function heldFor(s: GameState, org: Org, st: StepDef): Partial<Record<ItemId, number>> {
  const held = { ...heldForConstruction(s, org, st) };
  for (const [id, n] of Object.entries(wireHeldOf(s, org))) {
    held[id as ItemId] = (held[id as ItemId] ?? 0) + (n ?? 0);
  }
  return held;
}

/** 这道工序眼下拿得到料：厂内半成品有货，或仓库付得起（锻打可吃铁水也可吃铁锭）——仓库料先扣掉给施工留的那份 */
export function hasInputs(s: GameState, org: Org, st: StepDef): boolean {
  const held = heldFor(s, org, st);
  const afford = (bill: Bill): boolean => Object.entries(bill).every(([id, n]) => freeOf(s, held, id as ItemId) + EPS >= (n ?? 0));
  if (st.inCity && !afford(st.inCity)) return false;
  if (st.wipIn) {
    const wip = wipOf(s, org, st.wipIn) >= 1 - EPS;
    const alt = st.altCity ? afford(st.altCity) : false;
    if (!wip && !alt) return false;
  }
  return true;
}

/** 设备、料、库容都到位，产物没压库（手艺单列——提示语不同） */
export function stepReady(s: GameState, org: Org, st: StepDef, equip?: Set<string>): boolean {
  const eq = equip ?? orgEquip(s, org);
  if (st.equip && !eq.has(st.equip)) return false;
  // 规则停线：玩家自己下的令，不是故障；后面对它按"歇着"处理
  if (ruleStopped(s, org, st.id)) return false;
  if (!hasInputs(s, org, st)) return false;
  if (st.wip && wipOf(s, org, st.wip) >= WIP_CAP - EPS) return false;
  if (st.outCity) {
    if (stepAtTarget(s, org, st)) return false;
    // 有驻址：产出先堆门口，门口满了才停；无驻址（少数工装搭台）仍按仓库容量算
    if (org.bldg) {
      if (outFullOfOrg(s, org)) return false;
    } else {
      for (const id of Object.keys(st.outCity)) {
        if (catRoom(s, itemCat(id as ItemId)) <= EPS) return false;
      }
    }
  }
  return true;
}

/** 工序能不能转：设备、料、库容都到位（人只要在岗就干，不设个人手艺门槛） */
export const stepCanRun = (s: GameState, org: Org, st: StepDef): boolean => stepReady(s, org, st);

/** 产线歇着，但不是毛病：产出够用了就停，等下游来取 */
export const RESTING = '库存达标·歇线';
/** 产线歇着，但不是毛病：玩家给它下了规则停线令 */
export const RULE_STOP = '规则停线·歇';
/** 产线歇着，但不是毛病：仓库里有料，不过是队头施工单留着的 */
export const HELD = '料先让给施工';
/** 歇着不算毛病的：提示里不报（无工作场所只是升级提示，不是卡死） */
export const QUIET = [RESTING, RULE_STOP, HELD, '无工作场所'];

/** 这个组织眼下为什么不产出——一句话一条，直接显示在组织卡上。
    无建筑不再是一票否决：组织照样在册/基础运转，建筑只是工作场所/进阶设备。 */
export function stallInfo(s: GameState, org: Org): string[] {
  const def = ORGS[org.tpl];
  const equip = orgEquip(s, org);
  const steps = def.steps ?? [];
  const out: string[] = [];
  if (steps.length) {
    const on = steps.filter((st, i) => onDuty(s, org, stepSlotId(org, i)).length > 0 || helperCount(s, org, st.id) > 0);
    if (!on.length) {
      out.push('没人上工');
    } else if (on.every(st => !equip.has(st.equip))) {
      out.push('缺设备');
    } else if (on.every(st => ruleStopped(s, org, st.id))) {
      // 在转的工序全被规则停了：这是玩家下的令，按歇线报，不亮黄条
      out.push(RULE_STOP);
    } else if (!on.some(st => stepReady(s, org, st, equip))) {
      // 出成品的工序全都到库存线了：上游半成品堆满只是"这条线歇着"，不是卡住
      const finals = on.filter(st => !!st.outCity);
      if (finals.length && finals.every(st => stepAtTarget(s, org, st))) {
        out.push(RESTING);
      } else if (outFullOfOrg(s, org)) {
        out.push('出货口堆满·等运输队');
      } else if (on.every(st => !!st.inCity && canPay(s, st.inCity))) {
        out.push(HELD);
      } else {
        out.push('缺原料');
      }
    }
  }
  for (const sl of def.slots) {
    if (!sl.terrain || !TERRAIN[sl.terrain].capped) continue;
    for (const item of TERRAIN[sl.terrain].products) {
      if ((s.piles[pileKey(sl.terrain, item)] ?? 0) >= mineCap(s) - EPS) out.push('卫星堆满·停采');
    }
  }
  // 有工序、却还没驻工作场所：排在真正的停工原因后面，只作升级提示
  if (steps.length && def.bldg && !org.bldg) out.push('无工作场所');
  return out;
}

/** 停摆的解法：把"为什么停工"翻成该点哪儿——加人 / 补设备 / 扩产 / 催运输 */
export interface StallFix {
  kind: 'staff' | 'equip' | 'produce' | 'haul';
  /** produce：缺的是哪样料 */
  item?: ItemId;
  /** equip：缺哪几件软装（建筑实例里的 id） */
  interior?: string[];
}

export function stallFix(s: GameState, org: Org): StallFix | null {
  const def = ORGS[org.tpl];
  const steps = def.steps ?? [];
  if (!steps.length) return null;
  const equip = orgEquip(s, org);
  const on = steps.filter((st, i) => onDuty(s, org, stepSlotId(org, i)).length > 0 || helperCount(s, org, st.id) > 0);
  if (!on.length) return { kind: 'staff' };
  if (on.every(st => !equip.has(st.equip))) return { kind: 'equip', interior: [...new Set(on.map(st => st.equip))] };
  // 规则停线是玩家的决定，没有"该点哪儿"可修
  if (on.every(st => ruleStopped(s, org, st.id))) return null;
  if (!on.some(st => stepReady(s, org, st, equip))) {
    // 库存已到线不算卡住；上游半成品堆满、门口堆满都不算（前者是歇线，后者是等运输）
    const finals = on.filter(st => !!st.outCity);
    if (finals.length && finals.every(st => stepAtTarget(s, org, st))) return null;
    if (outFullOfOrg(s, org)) return { kind: 'haul' };
    // 停摆：找出第一样不够的仓料，告诉玩家该扩哪条产线
    for (const st of on) {
      for (const bill of [st.inCity, st.altCity]) {
        if (!bill) continue;
        for (const [id, need] of Object.entries(bill)) {
          if (resOf(s, id as ItemId) + EPS < (need ?? 0)) return { kind: 'produce', item: id as ItemId };
        }
      }
    }
  }
  return null;
}

/** 哪座建筑能产这样料（按组织模板的产出工序反查）；采集类原料没有厂房，返回 null */
const PRODUCER: Partial<Record<ItemId, BuildingId>> = (() => {
  const m: Partial<Record<ItemId, BuildingId>> = {};
  for (const def of Object.values(ORGS)) {
    if (!def.bldg) continue;
    for (const st of def.steps ?? []) {
      for (const id of Object.keys(st.outCity ?? {})) {
        if (!m[id as ItemId]) m[id as ItemId] = def.bldg;
      }
    }
  }
  return m;
})();
export const producerOf = (item: ItemId): BuildingId | undefined => PRODUCER[item];

/** 采集类原料归哪支队伍（没有厂房，靠加人扩产） */
const RAW_ORG: Partial<Record<ItemId, OrgTplId>> = {
  log: 'logging_crew', iron_ore: 'mining_crew', crop: 'farming_crew', thatch: 'farming_crew',
};
export const rawOrgOf = (item: ItemId): OrgTplId | undefined => RAW_ORG[item];

/* ── 页面解锁 ── */

export type TabId = 'town' | 'org' | 'personnel' | 'warehouse' | 'army' | 'map' | 'overview';

/** 市政厅某槽有没有占用者（人顶岗，或机构入驻）。面板只在槽有占用者时可用。 */
export function hallSlotStaffed(s: GameState, slotId: string): boolean {
  const hall = orgsOfTpl(s, 'hall')[0];
  const slot = hall?.slots[slotId];
  if (!slot) return false;
  if (slot.inst !== 0 && s.orgs[slot.inst]) return true;
  return slot.persons.length > 0;
}

/** 军事岗有人在（直接派的动员官，或入驻的常备军） */
export function militaryStaffed(s: GameState): boolean {
  return hallSlotStaffed(s, 'military');
}

export const hasArmy = (s: GameState): boolean => orgsOfTpl(s, 'army').length > 0;

/** 大匠在编——才看得懂建筑的内部结构 */
export const hasDesigner = (s: GameState): boolean =>
  orgsOfTpl(s, 'engineers').some(o => onDuty(s, o, 'master').length > 0);

/** 页面解锁——信息有主人：谁替你管这件事，那页才开 */
export function tabUnlocked(s: GameState, tab: TabId): boolean {
  switch (tab) {
    case 'town':
      return true;
    // 信息有主人：谁替你管这件事，那页才开；空槽只给派人，不给功能面板
    case 'org':
    case 'personnel':
      return hallSlotStaffed(s, 'admin');
    case 'warehouse':
      return hallSlotStaffed(s, 'transport');
    case 'army':
    case 'map':
      return hallSlotStaffed(s, 'military');
    case 'overview':
      return hallSlotStaffed(s, 'intel');
  }
}

/* ── 施工队 ── */

export interface Crews {
  carpenter: Person[];
  roofer: Person[];
  laborer: Person[];
}

/** 工程队各槽对应的工种 */
export const TRADE_OF_SLOT: Readonly<Record<string, 'carpenter' | 'roofer' | 'laborer'>> = {
  carpentry: 'carpenter',
  masonry: 'roofer',
  labor: 'laborer',
};

/** 全城施工人手：工程队各槽直派的匠人，＋入驻的木作班/泥瓦班（班组长与匠人算本行，配属小工算小工） */
export function collectCrews(s: GameState): Crews {
  const crews: Crews = { carpenter: [], roofer: [], laborer: [] };
  const add = (p: Person | undefined, trade: 'carpenter' | 'roofer' | 'laborer'): void => {
    if (p && p.injured <= 0) crews[trade].push(p);
  };
  for (const org of orgsOfTpl(s, 'engineers')) {
    for (const sl of ORGS.engineers.slots) {
      const trade = TRADE_OF_SLOT[sl.id];
      if (!trade) continue;
      const slot = org.slots[sl.id];
      if (!slot) continue;
      for (const pid of slot.persons) add(personById(s, pid), trade);
      const sub = slot.inst !== 0 ? s.orgs[slot.inst] : undefined;
      if (!sub) continue;
      for (const [sid, subSlot] of Object.entries(sub.slots)) {
        const t = sid === 'laborer' ? 'laborer' : trade;
        for (const pid of subSlot.persons) add(personById(s, pid), t);
      }
    }
  }
  return crews;
}

/* ── 情报 ── */

/** 总览刷新间隔（时）：每名在岗采编把一天的工作摊薄 */
export function intelInterval(s: GameState): number {
  let editors = 0;
  for (const org of orgsOfTpl(s, 'intel')) editors += onDuty(s, org, 'editor').length;
  return editors ? Math.max(4, 24 / editors) : Infinity;
}

/** 各模板现有几株 */
export function staffingByTpl(s: GameState): Partial<Record<OrgTplId, number>> {
  const out: Partial<Record<OrgTplId, number>> = {};
  for (const org of liveOrgs(s)) out[org.tpl] = (out[org.tpl] ?? 0) + 1;
  return out;
}

export type { SlotDef };
