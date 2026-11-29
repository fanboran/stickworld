/* 组织与库存的基础查询——零副作用，ops/queries/sim 共用。
   分层：people（人员索引）← base（查询原语）← ops（改编制的操作）← queries（带判断的派生查询）。 */

import { ITEMS, type Bill, type ItemId, type ItemCat } from '../catalog/items';
import { BUILDINGS, type BuildingId } from '../catalog/buildings';
import type { SkillId } from '../catalog/skills';
import { ORGS, isSquadSlot, squadSlotName, type OrgTplId, type SlotDef } from '../catalog/orgs';
import { EPS } from '../util/math';
import type { AttrKey, BuildingInst, GameState, Org, Person } from '../state/types';
import { ATTR_KEYS } from '../state/types';
import { personById } from './people';

/* ── 库存 ── */

export const resOf = (s: GameState, id: ItemId): number => s.res[id] ?? 0;

export function canPay(s: GameState, bill: Bill): boolean {
  for (const [id, n] of Object.entries(bill)) {
    if (resOf(s, id as ItemId) + EPS < (n ?? 0)) return false;
  }
  return true;
}

/** 扣料（调用方须先 canPay）；浮点残差归零，库存不出现 -0.0000001 */
export function pay(s: GameState, bill: Bill): void {
  for (const [id, n] of Object.entries(bill)) {
    const left = resOf(s, id as ItemId) - (n ?? 0);
    s.res[id as ItemId] = left > EPS ? left : 0;
  }
}

/** 记库存峰值（里程碑的"第一次"靠它）：每次进料都记，不靠每小时采样。
    铁锭这类中间品可能在一拍里被下游吃掉，采样会漏，"铁锭出炉"就永远不亮 */
export function notePeak(s: GameState, id: ItemId): void {
  const key = `peak.${id}`;
  const v = resOf(s, id);
  if (v > (s.meta.stats[key] ?? 0)) s.meta.stats[key] = v;
}

export function gain(s: GameState, bill: Bill, mult = 1): void {
  for (const [id, n] of Object.entries(bill)) {
    s.res[id as ItemId] = resOf(s, id as ItemId) + (n ?? 0) * mult;
    notePeak(s, id as ItemId);
  }
}

/** 缺什么：["原木×3", "铁钉×1"]——按钮置灰与提示共用 */
export function lacking(s: GameState, bill: Bill): string[] {
  const out: string[] = [];
  for (const [id, n] of Object.entries(bill)) {
    const short = (n ?? 0) - resOf(s, id as ItemId);
    if (short > EPS) out.push(`${ITEMS[id as ItemId].name}×${Math.ceil(short - EPS)}`);
  }
  return out;
}

export const warehouseCount = (s: GameState): number => s.buildings.warehouse.length;

/** 卫星仓：建在矿洞那侧的仓库——矿场堆容与运距都靠它 */
export const satWarehouses = (s: GameState): number => s.citySat.filter(c => c.b === 'warehouse').length;

/** 居住位：市政厅通铺＋民居（每层基准 4 位，装床再 +4） */
export function housingCap(s: GameState): number {
  let n = 0;
  for (const b of ['hall', 'house'] as BuildingId[]) {
    for (const inst of s.buildings[b]) {
      const bed = b === 'house' && inst.interior.bed ? 4 : 0;
      n += ((BUILDINGS[b].housing ?? 0) + bed) * inst.storeys;
    }
  }
  return n;
}

/** 矿场堆容：基准 40，卫星仓每座 +80；支护岗在编每人 +20，矿务所排水岗每人 +10（须机构开工才作数） */
export function mineCap(s: GameState): number {
  let support = 0;
  let drain = 0;
  for (const org of liveOrgs(s)) {
    if (org.tpl === 'mining_crew' && orgActive(s, org)) support += org.slots.support?.persons.length ?? 0;
    if (org.tpl === 'mine_office' && orgActive(s, org)) drain += org.slots.drain?.persons.length ?? 0;
  }
  return 40 + 80 * satWarehouses(s) + 20 * support + 10 * drain;
}

export const itemCat = (id: ItemId): ItemCat => ITEMS[id].cat;

/** 分类容量：每类基础容量 × 仓库座数 */
export function catCap(s: GameState, cat: ItemCat): number {
  return s.knobs.cap * Math.max(1, warehouseCount(s));
}

export function catTotal(s: GameState, cat: ItemCat): number {
  let n = 0;
  for (const id of Object.keys(ITEMS) as ItemId[]) {
    if (ITEMS[id].cat === cat) n += resOf(s, id);
  }
  return n;
}

export const catRoom = (s: GameState, cat: ItemCat): number => Math.max(0, catCap(s, cat) - catTotal(s, cat));

export function capTotal(s: GameState): number {
  return catCap(s, 'basic') + catCap(s, 'mat') + catCap(s, 'prod');
}

export function resTotal(s: GameState): number {
  let n = 0;
  for (const id of Object.keys(ITEMS) as ItemId[]) n += resOf(s, id);
  return n;
}

export const pileTotal = (s: GameState): number => {
  let n = 0;
  for (const v of Object.values(s.piles)) n += v;
  return n;
};

/* ── 属性 ── */

/** 队伍某项属性（缺省＝五项总平均）的均值 */
export function attrAvg(ps: readonly Person[], key?: AttrKey): number {
  if (!ps.length) return 0;
  let sum = 0;
  let n = 0;
  for (const p of ps) {
    if (key) {
      sum += p.attr[key];
      n++;
    } else {
      for (const k of ATTR_KEYS) {
        sum += p.attr[k];
        n++;
      }
    }
  }
  return n ? sum / n : 0;
}

/** 属性→效率：均值 5 为基准 1.0，每点 ±6% */
export const attrMult = (ps: readonly Person[], key?: AttrKey): number => (ps.length ? 0.7 + 0.06 * attrAvg(ps, key) : 0);

/* ── 组织 ── */

/** 全部组织，按成立顺序（遍历稳定＝确定性） */
export function liveOrgs(s: GameState): Org[] {
  const out: Org[] = [];
  for (const id of s.orgOrder) {
    const o = s.orgs[id];
    if (o) out.push(o);
  }
  return out;
}

export function orgsOfTpl(s: GameState, tpl: OrgTplId): Org[] {
  return liveOrgs(s).filter(o => o.tpl === tpl);
}

export const firstOrgOf = (s: GameState, tpl: OrgTplId): Org | undefined => s.orgs[s.orgOrder.find(id => s.orgs[id]?.tpl === tpl) ?? 0];

export function allMembers(s: GameState): Person[] {
  return Object.values(s.people);
}

/** 槽定义：模板里的，或随兵营扩出来的班槽（squadN） */
export function orgSlotDef(org: Org, slotId: string): SlotDef {
  const hit = ORGS[org.tpl]?.slots.find(sl => sl.id === slotId);
  if (hit) return hit;
  if (isSquadSlot(slotId)) return { id: slotId, name: squadSlotName(slotId), pos: 'gain', role: '下辖的班', hosts: ['squad'] };
  return { id: slotId, name: slotId, pos: 'gain', role: '' };
}

/** 主管岗：显式标 lead 的，否则第一个槽 */
export function leadSlotId(org: Org): string {
  const slots = ORGS[org.tpl]?.slots ?? [];
  return (slots.find(sl => sl.lead) ?? slots[0])?.id ?? '';
}

/** 本组织直接在编的人（不含下辖机构），按槽序 */
export function membersOf(org: Org): number[] {
  const out: number[] = [];
  for (const id of slotOrder(org)) out.push(...(org.slots[id]?.persons ?? []));
  return out;
}

/** 槽的遍历顺序：模板槽在前，扩出来的槽（squadN）按号在后 */
export function slotOrder(org: Org): string[] {
  const ids = (ORGS[org.tpl]?.slots ?? []).map(sl => sl.id);
  for (const key of Object.keys(org.slots)) {
    if (!ids.includes(key)) ids.push(key);
  }
  return ids;
}

/** 开工中的人（含下辖机构的人） */
export function activeMembers(s: GameState, org: Org): number[] {
  const out: number[] = [];
  const seen = new Set<number>();
  const walk = (o: Org): void => {
    if (seen.has(o.id)) return;
    seen.add(o.id);
    out.push(...membersOf(o));
    for (const slot of Object.values(o.slots)) {
      const sub = slot.inst !== 0 ? s.orgs[slot.inst] : undefined;
      if (sub) walk(sub);
    }
  };
  walk(org);
  return out;
}

/** 下辖组织（递归，按槽序；不含自己）。防坏档成环 */
export function subtreeOrgs(s: GameState, org: Org): Org[] {
  const out: Org[] = [];
  const seen = new Set<number>([org.id]);
  const walk = (o: Org): void => {
    for (const id of slotOrder(o)) {
      const inst = o.slots[id]?.inst ?? 0;
      if (inst === 0 || seen.has(inst)) continue;
      const sub = s.orgs[inst];
      if (!sub) continue;
      seen.add(inst);
      out.push(sub);
      walk(sub);
    }
  };
  walk(org);
  return out;
}

/** 槽位占用者：人（叶子）或机构（组合），同一个接口。空槽为 null。
    面板只看这个接口：人顶岗给这个人的汇报，机构入驻给这个组织（及其下级封装）的汇报。 */
export type SlotHolder = { kind: 'person'; persons: Person[] } | { kind: 'org'; org: Org };

export function slotHolder(s: GameState, org: Org, slotId: string): SlotHolder | null {
  const slot = org.slots[slotId];
  if (!slot) return null;
  if (slot.inst !== 0 && s.orgs[slot.inst]) return { kind: 'org', org: s.orgs[slot.inst] };
  const persons = slot.persons.map(pid => personById(s, pid)).filter((p): p is Person => !!p);
  return persons.length ? { kind: 'person', persons } : null;
}

/** 槽是否有人履职：直接派的人，或入驻的机构已开工 */
export function slotStaffed(s: GameState, org: Org, slotId: string): boolean {
  const slot = org.slots[slotId];
  if (!slot) return false;
  if (onDuty(s, org, slotId).length) return true;
  return slot.inst !== 0 && s.orgs[slot.inst] !== undefined && orgActive(s, s.orgs[slot.inst]);
}

/** 机构是否开工：所有"必须"岗都有人履职 */
export function orgActive(s: GameState, org: Org): boolean {
  for (const sl of ORGS[org.tpl]?.slots ?? []) {
    if (sl.pos !== 'must') continue;
    if (org.slots[sl.id] && !slotStaffed(s, org, sl.id)) return false;
  }
  return true;
}

/** 在岗且无伤的人 */
export function onDuty(s: GameState, org: Org, slotId: string): Person[] {
  const slot = org.slots[slotId];
  if (!slot?.persons.length) return [];
  const out: Person[] = [];
  for (const pid of slot.persons) {
    const p = personById(s, pid);
    if (p && p.injured <= 0) out.push(p);
  }
  return out;
}

/** 所驻建筑里已装的软装集合 */
export function orgEquip(s: GameState, org: Org): Set<string> {
  const out = new Set<string>();
  const at = org.bldg;
  if (!at) return out;
  const inst: BuildingInst | undefined = s.buildings[at.b]?.[at.idx];
  if (!inst) return out;
  for (const [k, on] of Object.entries(inst.interior)) {
    if (on) out.add(k);
  }
  return out;
}

export function membersHave(ps: readonly Person[], skill: SkillId): boolean {
  return ps.some(p => p.skills.includes(skill));
}
