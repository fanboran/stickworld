/* 例外——机器状态自己冒出来的待办：等料、门口堵、缺设备、没人上工。
   这是"当领导"的那张案头：每株同时最多一条、全城最多两条，每条给 2~3 个能落地的处理选项，
   选项直接是可下发的指令（补人/开托管/给上游增产/先停线/装设备）。
   口径与 stallInfo/stallFix 同源：规则停线、库存达标、刚成立没人这些正常或玩家已知的状态不报；
   选项现算现用——情况变了，旧选项自然消失，点了也会被指令校验拒掉。 */

import { BUILDINGS } from '../catalog/buildings';
import { ITEMS, type ItemId } from '../catalog/items';
import { ORGS, type SlotDef, type StepDef } from '../catalog/orgs';
import type { BuildingId } from '../catalog/buildings';
import type { Command } from '../api/types';
import type { GameState, Org } from '../state/types';
import { liveOrgs, membersOf } from '../org/base';
import { ORG_RULE_SLOTS } from '../org/rules';
import { onDuty, rawOrgOf, stallFix, stallInfo, stepSlotId, type StallFix } from '../org/queries';
import { slotRoom } from '../org/ops';
import { autoBlocked } from '../sim/autonomy';

/** 全城同时最多摆几条例外：多了就成告警墙，玩家会学会无视 */
export const EXCEPTION_MAX = 2;

export interface ExceptionChoice {
  /** 稳定 id（同一株同一处理方式一段时间内不变），决策轨迹按它记实例 */
  id: string;
  label: string;
  /** 一句话后果与代价 */
  hint: string;
  /** 要花什么："1 人"／"建材"／"—" */
  cost: string;
  cmd: Command;
}

export interface OrgException {
  id: string;
  org: number;
  /** 组织名 · 一句话卡点："锯木坊 · 等原木" */
  title: string;
  text: string;
  choices: ExceptionChoice[];
}

/** 还能接活的工位（工序岗或班组岗，且有坑位） */
function workSlotWithRoom(s: GameState, org: Org): SlotDef | null {
  for (const sl of ORGS[org.tpl].slots) {
    if (sl.step === undefined && sl.homog !== true) continue;
    if (slotRoom(s, org, sl.id) > 0) return sl;
  }
  return null;
}

/** 空规则位（半截规则不动——那是玩家自己搭到一半的） */
function freeRuleSlot(org: Org): number {
  const rules = org.rules ?? [];
  for (let i = 0; i < ORG_RULE_SLOTS; i++) {
    const r = rules[i];
    if (!r || (r.when === null && r.act === null)) return i;
  }
  return -1;
}

/** 某株组织里正在上工的一道工序；给了 item 就只找吃这样料的工序（停线要停对地方） */
function runningStep(s: GameState, org: Org, item?: ItemId): StepDef | null {
  const steps = ORGS[org.tpl].steps ?? [];
  for (let i = 0; i < steps.length; i++) {
    if (!onDuty(s, org, stepSlotId(org, i)).length) continue;
    const st = steps[i];
    if (!item) return st;
    const eats = [st.inCity, st.altCity].some(b => !!b && Object.prototype.hasOwnProperty.call(b, item));
    if (eats) return st;
  }
  return null;
}

/** 补人：这株自己的空工位 */
function staffChoice(s: GameState, org: Org): ExceptionChoice | null {
  const sl = workSlotWithRoom(s, org);
  if (!sl) return null;
  return {
    id: `staff:${sl.id}`,
    label: `补一个人到「${sl.name}」`,
    hint: `待业优先，不够从富余岗抽；${sl.name}有人，这条线就转起来`,
    cost: '1 人',
    cmd: { type: 'slot.putBest', org: org.id, slot: sl.id },
  };
}

/** 开托管：以后必须岗缺人自己补 */
function autoChoice(s: GameState, org: Org): ExceptionChoice | null {
  if (org.auto || autoBlocked(s, org) !== null) return null;
  return {
    id: 'auto',
    label: '开托管',
    hint: '以后必须岗缺人自己补，不用每小时盯；主管在岗才开得起来',
    cost: '—',
    cmd: { type: 'org.auto', org: org.id, on: true },
  };
}

/** 先停线：把这道工序停掉，人手与料让给同株其它工序 */
function stopChoice(s: GameState, org: Org, item?: ItemId): ExceptionChoice | null {
  const st = runningStep(s, org, item);
  const index = freeRuleSlot(org);
  if (!st || index < 0) return null;
  return {
    id: `stop:${st.id}`,
    label: `先停${st.name}`,
    hint: `把「${st.name}」停线，人手与料让给同株其它工序；过一阵再解`,
    cost: '—',
    cmd: { type: 'org.rule', org: org.id, index, when: 'always', act: { kind: 'stop', step: st.id } },
  };
}

/** 缺料：让上游增产（有产房）或给采集队补人（原料） */
function supplyChoice(s: GameState, org: Org, item: ItemId): ExceptionChoice | null {
  // 有产房：给真产这样料的组织落一条增产规则（自己产这样料时也给自己增产）
  for (const o of liveOrgs(s)) {
    const st = (ORGS[o.tpl].steps ?? []).find(x => !!x.outCity && (x.outCity[item] ?? 0) > 0);
    if (!st) continue;
    const index = freeRuleSlot(o);
    if (index < 0) continue;
    return {
      id: `boost:${o.id}:${st.id}`,
      label: `让${o.name}增产${st.name}`,
      hint: `给${o.name}的「${st.name}」落一条增产规则（空规则位 ${index + 1}）；它多出料，这条线就能转`,
      cost: '—',
      cmd: { type: 'org.rule', org: o.id, index, when: 'always', act: { kind: 'boost', step: st.id } },
    };
  }
  // 采集类原料：给采集队补人
  const tpl = rawOrgOf(item);
  const crew = tpl ? liveOrgs(s).find(o => o.tpl === tpl) : undefined;
  const sl = crew ? workSlotWithRoom(s, crew) : null;
  if (crew && sl) {
    return {
      id: `raw:${crew.id}:${sl.id}`,
      label: `给${crew.name}补一个人`,
      hint: `${ITEMS[item]?.name ?? item}靠${crew.name}出；「${sl.name}」加一个人，来料就多一份`,
      cost: '1 人',
      cmd: { type: 'slot.putBest', org: crew.id, slot: sl.id },
    };
  }
  return null;
}

/** 缺设备：下一张软装建造单（料齐就开工） */
function installChoice(s: GameState, org: Org, devices: string[]): ExceptionChoice | null {
  if (!org.bldg) return null;
  const inst = s.buildings[org.bldg.b]?.[org.bldg.idx];
  if (!inst) return null;
  for (const id of devices) {
    if (inst.interior[id]) continue;
    const dev = BUILDINGS[org.bldg.b as BuildingId]?.interior.find(d => d.id === id);
    if (!dev) continue;
    return {
      id: `install:${id}`,
      label: `装${dev.name}`,
      hint: `给${org.name}下一张${dev.name}的建造单；料齐就开工，装好后这道工序才开得了`,
      cost: '建材',
      cmd: { type: 'build.queue', kind: 'interior', b: org.bldg.b, item: id, idx: org.bldg.idx },
    };
  }
  return null;
}

/** 门口堵：给运输队补一个搬运工 */
function haulChoice(s: GameState): ExceptionChoice | null {
  const team = liveOrgs(s).find(o => o.tpl === 'transport');
  const sl = team ? workSlotWithRoom(s, team) : null;
  if (!team || !sl) return null;
  return {
    id: `haul:${sl.id}`,
    label: `给运输队补一个人`,
    hint: `「${sl.name}」加一个人，门口货堆先清；堆一清，产线就复工`,
    cost: '1 人',
    cmd: { type: 'slot.putBest', org: team.id, slot: sl.id },
  };
}

const RANK: Record<StallFix['kind'], number> = { produce: 0, equip: 1, haul: 2, staff: 3 };

function build(s: GameState, org: Org, fix: StallFix): OrgException | null {
  const choices: ExceptionChoice[] = [];
  let title = '';
  let text = '';
  if (fix.kind === 'produce') {
    const name = ITEMS[fix.item ?? 'log']?.name ?? fix.item;
    title = `${org.name} · 等${name}`;
    text = '这条线停着，产出为零。';
    const sup = fix.item ? supplyChoice(s, org, fix.item) : null;
    if (sup) choices.push(sup);
  } else if (fix.kind === 'equip') {
    title = `${org.name} · 缺设备`;
    text = '设备不全，有岗也开不了工。';
    const ins = installChoice(s, org, fix.interior ?? []);
    if (ins) choices.push(ins);
  } else if (fix.kind === 'haul') {
    title = `${org.name} · 门口堆满`;
    text = '门口放不下，产线停了。';
    const haul = haulChoice(s);
    if (haul) choices.push(haul);
  } else {
    title = `${org.name} · 没人上工`;
    text = '工序岗空着，整株停着。';
    const seat = staffChoice(s, org);
    if (seat) choices.push(seat);
    const auto = autoChoice(s, org);
    if (auto) choices.push(auto);
  }
  const stop = stopChoice(s, org, fix.kind === 'produce' ? fix.item : undefined);
  if (stop) choices.push(stop);
  if (!choices.length) return null;
  return { id: `ex:${org.id}`, org: org.id, title, text, choices };
}

/** 此刻案上的例外：每株最多一条、全城最多 EXCEPTION_MAX 条 */
export function orgExceptions(s: GameState): OrgException[] {
  const found: { rank: number; ex: OrgException }[] = [];
  for (const org of liveOrgs(s)) {
    if (org.hall) continue;
    if (!ORGS[org.tpl].steps?.length) continue;
    // 刚成立、一个人都还没派进去：交给"一键派工/下一步"，不占例外
    if (membersOf(org).length === 0) continue;
    const info = stallInfo(s, org);
    if (info.includes('无工作场所')) continue;
    const fix = stallFix(s, org);
    if (!fix) continue;
    const ex = build(s, org, fix);
    if (ex) found.push({ rank: RANK[fix.kind], ex });
  }
  return found
    .sort((a, b) => a.rank - b.rank || a.ex.org - b.ex.org)
    .slice(0, EXCEPTION_MAX)
    .map(x => x.ex);
}
