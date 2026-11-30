/* 编制操作——把人放进槽、把组织放进槽、筹建与解散。
   玩家指令（api）与模拟内部（人事补员、施工落成）都走这里，保证"入岗/离岗"的账目只有一处会改。
   槽的占位口径：一个人占一个坑位，一个入驻机构也占一个坑位；两者可共存（如军事岗的动员官＋入驻的常备军）。 */

import { ORGS, ORG_COST, isSquadSlot, type OrgTplId, type SlotDef } from '../catalog/orgs';
import { orgPanelsOf } from '../catalog/panels';
import { BUILDINGS, type BuildingId } from '../catalog/buildings';
import type { AttrKey, FeedCls, GameState, Org, Person } from '../state/types';
import { feed } from '../state/feed';
import { bus } from '../state/events';
import { fail, ok, type Result } from '../util/result';
import { idlePeople, personById } from './people';
import {
  canPay, lacking, leadSlotId, liveOrgs, membersOf, orgSlotDef, pay, warehouseCount,
} from './base';

/** 筹建所需时数（一个人跑腿） */
export const ORG_TASK_H = 3;

/** 编制变动的一句话呈报（入岗/离岗/成立/解散） */
export const report = (s: GameState, text: string, cls: FeedCls = ''): void => {
  feed(s, text, cls);
};

export function slotCap(s: GameState, org: Org, slot: SlotDef): number {
  const shift = org.capLv ?? 0;
  // 搬运坑位随仓库座数长；班槽只放一个班；工序岗与班组岗随扩岗层数各加一人
  if (org.tpl === 'transport' && slot.id === 'hauler') return 5 * Math.max(1, warehouseCount(s)) + shift;
  if (isSquadSlot(slot.id)) return 1;
  // 班的兵位固定七人：班是军籍编制，不随扩岗涨
  if (org.tpl === 'squad') return slot.n ?? 1;
  const grow = slot.step !== undefined || slot.homog === true;
  return (slot.n ?? 1) + (grow ? shift : 0);
}

/** 槽的剩余坑位 */
export function slotRoom(s: GameState, org: Org, slotId: string): number {
  const sl = org.slots[slotId];
  if (!sl) return 0;
  return slotCap(s, org, orgSlotDef(org, slotId)) - sl.persons.length - (sl.inst !== 0 ? 1 : 0);
}

/** 设备前提：本组织所驻那座建筑须装某软装 */
export function reqMet(s: GameState, org: Org, def: SlotDef): string | null {
  const req = def.req;
  if (!req) return null;
  if (org.bldg?.b === req.b) {
    const inst = s.buildings[req.b]?.[org.bldg.idx];
    if (inst?.interior[req.item]) return null;
  }
  const bName = BUILDINGS[req.b].name;
  const iName = BUILDINGS[req.b].interior.find(i => i.id === req.item)?.name ?? req.item;
  return `需先在${bName}装上${iName}`;
}

function setMember(p: Person, orgId: number, slotId: string): void {
  p.org = orgId;
  p.slot = slotId;
  p.idleT = 0;
}

/** 经办人被调走 → 他手上的筹建单作废 */
function cancelTasksOf(s: GameState, pid: number): void {
  const dead = s.orgTasks.filter(t => t.pid === pid);
  if (!dead.length) return;
  s.orgTasks = s.orgTasks.filter(t => t.pid !== pid);
  for (const t of dead) report(s, `${ORGS[t.tpl].name}·筹建中止`, 'warn');
}

function detach(s: GameState, pid: number): void {
  const p = personById(s, pid);
  if (!p || p.org === 0) return;
  const slot = s.orgs[p.org]?.slots[p.slot];
  if (slot) slot.persons = slot.persons.filter(x => x !== pid);
  cancelTasksOf(s, pid);
  p.org = 0;
  p.slot = '';
}

export function removeMember(s: GameState, org: Org, slotId: string, pid: number): void {
  if (org.slots[slotId]) detach(s, pid);
}

/** 派一个人上岗（从原岗或待业调来）。quiet＝不呈报（自动补员用） */
export function putPerson(s: GameState, org: Org, slotId: string, pid: number, quiet = false): Result {
  const p = personById(s, pid);
  if (!p) return fail('没有这个人');
  const sl = org.slots[slotId];
  if (!sl) return fail('没有这个岗位');
  if (sl.persons.includes(pid)) return ok;
  const def = orgSlotDef(org, slotId);
  if (slotRoom(s, org, slotId) <= 0) return fail(sl.inst !== 0 ? '坑位被入驻的机构占着' : '坑位已满');
  const why = reqMet(s, org, def);
  if (why) return fail(why);
  detach(s, pid);
  sl.persons.push(pid);
  setMember(p, org.id, slotId);
  if (!quiet) report(s, `入${org.name}`);
  return ok;
}

/** 适配分：采集岗看力气、其余看工艺——人本身没有个人手艺门槛 */
function fitScore(p: Person, def: SlotDef): number {
  const key: AttrKey = def.terrain ? 'str' : 'cft';
  return p.attr[key] / 10;
}

/** 一键派人：从待业者里挑最合适的放进槽 */
export function putBest(s: GameState, org: Org, slotId: string): Result {
  const sl = org.slots[slotId];
  if (!sl) return fail('没有这个岗位');
  const def = orgSlotDef(org, slotId);
  if (sl.inst !== 0) return fail('该岗已有机构入驻');
  if (slotRoom(s, org, slotId) <= 0) return fail('这个岗已经有人了');
  const why = reqMet(s, org, def);
  if (why) return fail(why);
  const idle = idlePeople(s);
  if (!idle.length) return fail('无待业者可派');
  let best = idle[0];
  let bestScore = -Infinity;
  for (const pid of idle) {
    const p = personById(s, pid);
    if (!p) continue;
    const sc = fitScore(p, def);
    if (sc > bestScore) {
      bestScore = sc;
      best = pid;
    }
  }
  return putPerson(s, org, slotId, best);
}

function occupyBuilding(s: GameState, org: Org, b: BuildingId, idx: number): void {
  s.buildings[b][idx].org = org.id;
  org.bldg = { b, idx };
}

/** 建组织（不发呈报、不进驻上级槽）——开局布景、筹建落成、测试搭台共用 */
export function addOrgRaw(s: GameState, tpl: OrgTplId, isHall = false): Org {
  const def = ORGS[tpl];
  const org: Org = {
    id: s.seq.org++,
    tpl,
    hall: isHall,
    name: def.name,
    hostOrg: 0,
    hostSlot: '',
    slots: {},
    bldg: null,
    settings: {},
    capLv: 0,
    auto: false,
    trainLv: 0,
    trainProg: 0,
  };
  for (const sl of def.slots) org.slots[sl.id] = { persons: [], inst: 0 };
  // 常备军的班位随兵营座数长：每多一座兵营多两个班（先盖营后成军也认）
  if (tpl === 'army') {
    const extra = Math.max(0, s.buildings.barracks.length - 1) * 2;
    for (let i = 0; i < extra; i++) addOrgSlot(org, `squad${4 + i}`);
  }
  for (const opt of orgPanelsOf(tpl)) {
    if (opt.def !== undefined) org.settings[opt.key] = opt.choices[opt.def].name;
  }
  s.orgs[org.id] = org;
  s.orgOrder.push(org.id);
  // 有固定建筑的组织，见空座就进驻（没有就先"无驻"，建筑落成后由 seatHomelessOrg 补进）
  if (def.bldg) {
    const idx = s.buildings[def.bldg].findIndex(inst => inst.org === 0);
    if (idx >= 0) occupyBuilding(s, org, def.bldg, idx);
  }
  bus.emit('orgCreated', { id: org.id });
  return org;
}

/** 给组织加一个模板外的槽（兵营扩班用） */
export function addOrgSlot(org: Org, slotId: string): void {
  if (!org.slots[slotId]) org.slots[slotId] = { persons: [], inst: 0 };
}

/** 筹建被什么卡住：人 → 明面前提 → 资源；返回 null 即可筹建 */
export function createBlocked(s: GameState, hostOrg: Org, slotId: string, tpl: OrgTplId): string | null {
  const def = ORGS[tpl];
  if (!def) return '没有这种组织';
  const slot = hostOrg.slots[slotId];
  if (!slot) return '上级没有这个岗位';
  if (slot.inst !== 0) return '这个岗已有机构入驻';
  if (s.orgTasks.some(t => t.hostOrg === hostOrg.id && t.slot === slotId)) return '这里正在筹建';
  if (ORGS[hostOrg.tpl]?.middle && def.middle) return '总队下面不再套总队';
  // 槽里已经坐着人时，就由这个人升级成组织长官，不必再抓一个待业者
  if (!slot.persons.length && !idlePeople(s).length) return '缺人';
  // 建筑不是建组织的前置：组织可以无建筑在市政厅/上级槽里成立并基础运转；
  // 需要设备/场地的工序等建筑配齐后再开（无建筑 = 空转，不拒绝建立，见 01 §2.5）。
  const cost = ORG_COST[tpl];
  if (cost?.res && !canPay(s, cost.res)) return `缺少：${lacking(s, cost.res).join(' ')}`;
  return null;
}

/** 组织成立并入驻上级槽；经办人成为主管 */
export function createOrgAt(s: GameState, hostOrg: Org, slotId: string, tpl: OrgTplId, pid: number): Org {
  const org = addOrgRaw(s, tpl);
  org.hostOrg = hostOrg.id;
  org.hostSlot = slotId;
  const slot = hostOrg.slots[slotId];
  // 一个坑只留一个占用者：经办人进新组织当长官，槽里其余人回待业（之后可再派进子组织）
  const rest = slot.persons.filter(id => id !== pid);
  slot.persons = [];
  for (const id of rest) {
    const p = personById(s, id);
    if (p) {
      p.org = 0;
      p.slot = '';
    }
  }
  slot.inst = org.id;
  putPerson(s, org, leadSlotId(org), pid, true);
  report(s, `${org.name}·成立`, 'good');
  bus.emit('unlockChanged', undefined);
  return org;
}

export function startOrgTask(s: GameState, hostOrg: Org, slotId: string, tpl: OrgTplId): Result {
  const why = createBlocked(s, hostOrg, slotId, tpl);
  if (why) return fail(why);
  const cost = ORG_COST[tpl]?.res;
  if (cost) pay(s, cost);
  const slot = hostOrg.slots[slotId];
  // 优先用槽里已经顶着的人：这个人升级成组织长官；槽空才从待业里抓经办人
  const pid = slot.persons[0] ?? idlePeople(s)[0];
  if (pid === undefined) return fail('缺人');
  if (!slot.persons.includes(pid)) slot.persons.push(pid);
  const p = personById(s, pid);
  if (p) setMember(p, hostOrg.id, slotId);
  s.orgTasks.push({ hostOrg: hostOrg.id, slot: slotId, tpl, pid, prog: 0, need: ORG_TASK_H });
  report(s, `筹建${ORGS[tpl].name}`);
  return ok;
}

/** 取消筹建：经办人回待业 */
export function cancelOrgTask(s: GameState, taskIndex: number): Result {
  const t = s.orgTasks[taskIndex];
  if (!t) return fail('没有这张筹建单');
  s.orgTasks.splice(taskIndex, 1);
  detach(s, t.pid);
  return ok;
}

/** 解散组织（连带下辖机构）：成员回待业。返回释放的人数 */
export function delOrg(s: GameState, orgId: number): number {
  const org = s.orgs[orgId];
  if (!org || org.hall) return 0;
  let n = 0;
  for (const slot of Object.values(org.slots)) {
    if (slot.inst !== 0) n += delOrg(s, slot.inst);
  }
  const ids = membersOf(org);
  for (const pid of ids) {
    const p = personById(s, pid);
    if (p) {
      p.org = 0;
      p.slot = '';
      p.idleT = 0;
      n++;
    }
  }
  // 挂在本组织槽里的筹建单、本组织成员经办的筹建单一并作废
  s.orgTasks = s.orgTasks.filter(t => t.hostOrg !== orgId && !ids.includes(t.pid));
  if (org.hostOrg !== 0 && s.orgs[org.hostOrg]?.slots[org.hostSlot]?.inst === orgId) {
    s.orgs[org.hostOrg].slots[org.hostSlot].inst = 0;
  }
  if (org.bldg) {
    const inst = s.buildings[org.bldg.b][org.bldg.idx];
    if (inst?.org === orgId) inst.org = 0;
  }
  delete s.wip[orgId];
  delete s.orgs[orgId];
  s.orgOrder = s.orgOrder.filter(id => id !== orgId);
  report(s, `${org.name}解散`);
  bus.emit('orgRemoved', { id: orgId });
  return n;
}

/** 给"无驻"的组织补进驻空座建筑。返回进驻数 */
export function seatHomelessOrg(s: GameState): number {
  let n = 0;
  for (const org of liveOrgs(s)) {
    const need = ORGS[org.tpl].bldg;
    if (!need || org.bldg) continue;
    const idx = s.buildings[need].findIndex(inst => inst.org === 0);
    if (idx < 0) continue;
    occupyBuilding(s, org, need, idx);
    n++;
  }
  return n;
}
