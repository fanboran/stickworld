/* 人事与城镇节律——没人盯着也该自己转的事：
   人事局自动补员、工程队自动扩建、移民来投与待业离城、军械损耗、采线饱和提醒、聚落升格。 */

import { ITEMS, type ItemCat } from '../catalog/items';
import { ORGS } from '../catalog/orgs';
import { TERRAIN, parsePileKey } from '../catalog/terrain';
import { ATTR_KEYS, type GameState, type Org } from '../state/types';
import { bus } from '../state/events';
import { EPS } from '../util/math';
import { addImmigrant, idlePeople, personById, removePerson } from '../org/people';
import {
  catCap, catRoom, housingCap, liveOrgs, mineCap, onDuty, orgEquip, orgsOfTpl, resOf,
} from '../org/base';
import { ALL_PILES } from '../org/queries';
import { putPerson, report, reqMet, slotCap } from '../org/ops';
import type { TickCtx } from './ctx';
import { enqueue } from './construct';
import { buildBlocked } from './plan';
import { intakeOn } from './notify';
import { pickBuildSide } from '../street';

/** 待业多久离城 */
export const IDLE_LEAVE = 72;
/** 移民波次间隔（时） */
export const IMMIGRANT_EVERY = 8;
/** 一波最多来几人 */
export const IMMIGRANT_MAX = 3;
/** 一把铁剑的寿命（持剑时数） */
export const SWORD_LIFE = 150;
/** 人口到这个数，聚落升格为市政厅 */
export const UPGRADE_POP = 30;
/** 人事岗每几时补一次员（在岗越多越勤） */
const HR_EVERY = 8;

const CATS: readonly ItemCat[] = ['basic', 'mat', 'prod'];

export const hasHr = (s: GameState): boolean => orgsOfTpl(s, 'hr').some(o => orgEquip(s, o).has('cabinet'));

/** 军籍组织（常备军及其下辖的班）——人事抽调不动 */
export function isMilitaryOrg(s: GameState, org: Org): boolean {
  let cur: Org | undefined = org;
  // 沿上级链上溯；上限跳数防坏档成环
  for (let i = 0; cur && i < 32; i++) {
    if (cur.tpl === 'army' || cur.tpl === 'squad') return true;
    cur = cur.hostOrg !== 0 ? s.orgs[cur.hostOrg] : undefined;
  }
  return false;
}

/** 挑一个最缺人的必须岗（人最少的优先；无建筑的组织也补——它照样能基础运转，建筑只是升级） */
function pickTarget(s: GameState): { org: Org; slotId: string } | null {
  const cap = mineCap(s);
  const full: string[] = [];
  for (const key of ALL_PILES) {
    const { terrain } = parsePileKey(key);
    if (TERRAIN[terrain].capped && (s.piles[key] ?? 0) >= cap - EPS) full.push(terrain);
  }
  let target: { org: Org; slotId: string } | null = null;
  let best = Infinity;
  for (const org of liveOrgs(s)) {
    for (const sl of ORGS[org.tpl].slots) {
      if (sl.pos !== 'must' || (sl.terrain && full.includes(sl.terrain))) continue;
      const slot = org.slots[sl.id];
      if (!slot || slot.inst !== 0 || reqMet(s, org, sl)) continue;
      const cap2 = slotCap(s, org, sl);
      const have = onDuty(s, org, sl.id).length;
      if (have >= cap2) continue;
      const score = have / cap2;
      if (score < best) {
        best = score;
        target = { org, slotId: sl.id };
      }
    }
  }
  return target;
}

/** 从人手富余的非必须岗抽一个人（军籍不动，入驻机构的槽不动） */
function pullSpare(s: GameState): number | undefined {
  for (const org of liveOrgs(s)) {
    if (isMilitaryOrg(s, org)) continue;
    for (const sl of ORGS[org.tpl].slots) {
      if (sl.pos === 'must') continue;
      const slot = org.slots[sl.id];
      if (!slot || slot.inst !== 0 || slot.persons.length < 2) continue;
      const pid = slot.persons[slot.persons.length - 1];
      if ((personById(s, pid)?.injured ?? 1) <= 0) return pid;
    }
  }
  return undefined;
}

/** 补一次员：待业者优先，没人就把富余岗的人挪过去。返回是否补上了 */
export function staffOnce(s: GameState): boolean {
  const target = pickTarget(s);
  if (!target) return false;
  const pid = idlePeople(s)[0] ?? pullSpare(s);
  if (pid === undefined) return false;
  return putPerson(s, target.org, target.slotId, pid, true).ok;
}

/** 工程队自动扩建：库房快满且手头没活，就排队再建一座仓库（保底不压主线） */
function autoExpand(ctx: TickCtx): void {
  const { s } = ctx;
  if (s.buildOrders.length) return;
  const tight = CATS.some(c => catRoom(s, c) < catCap(s, c) * 0.1);
  if (!tight) return;
  const side = pickBuildSide(s, 8);
  // 两翼街面都放不下就先不排——自动扩建不能把城市塞爆
  if (buildBlocked(s, 'shell', 'warehouse', '', -1, side)) return;
  enqueue(s, 'shell', 'warehouse', '', -1, side);
  report(s, '仓库·自动加建');
}

/** 有没有空着的岗位：必须/增益岗都算，前提已满足且还没坐满。
    移民先看岗位再看床位——没有活干，来的人只会蹲在城里 */
function hasVacancy(s: GameState): boolean {
  for (const org of liveOrgs(s)) {
    for (const sl of ORGS[org.tpl].slots) {
      const slot = org.slots[sl.id];
      if (!slot || slot.inst !== 0) continue;
      if (reqMet(s, org, sl)) continue;
      if (slot.persons.length < slotCap(s, org, sl)) return true;
    }
  }
  return false;
}

/** 移民一波：有房、有空岗才来；岗位满了先消化现有人手。没有空床位更没人来 */
function immigration(ctx: TickCtx): void {
  const { s } = ctx;
  const free = housingCap(s) - Object.keys(s.people).length;
  if (free <= 0) return;
  // 留两三个闲人当筹建/从军的机动，别让移民把城塞成一片待业
  if (!hasVacancy(s) && idlePeople(s).length >= 3) return;
  const selective = s.charter?.creed === 'selective';
  const base = Math.min(IMMIGRANT_MAX, 1 + Math.floor(free / 4));
  // 精选章程：来的人少一半，但每人底子高一档——人口慢、成色好
  const n = selective ? Math.max(1, Math.floor(base / 2)) : base;
  if (n >= 2) report(s, `来投 ${n}`, 'good');
  for (let i = 0; i < n; i++) {
    const p = addImmigrant(s);
    if (selective) {
      const key = ATTR_KEYS[p.id % ATTR_KEYS.length];
      p.attr[key] = Math.min(10, p.attr[key] + 1);
    }
    if (n < 2) report(s, `${p.name} 来投`, 'good');
  }
}

/** 采线饱和提醒：场地货堆到通报线的四倍还运不动，一天至多提醒一次。
    仓库里这种货已堆到入库上限的不提醒——那不是运不动，是货没去处 */
function gatherSaturated(ctx: TickCtx): void {
  const { s, mult, dt } = ctx;
  s.timers.satHint += mult * dt;
  if (s.timers.satHint < 24) return;
  for (const key of ALL_PILES) {
    const { item } = parsePileKey(key);
    if (!intakeOn(s, item)) continue;
    if (resOf(s, item) >= s.knobs.rawCap - EPS) continue;
    if ((s.piles[key] ?? 0) > s.knobs.notify * 4) {
      s.timers.satHint = 0;
      report(s, `${ITEMS[item].name}堆积`, 'warn');
      return;
    }
  }
}

/** 军械损耗：持剑时数累计到一把剑的寿命，就报废一把；军需岗在岗且库里有剑就当场补发 */
function swordWear(ctx: TickCtx): void {
  const { s, mult, dt } = ctx;
  const armed = Object.values(s.people).filter(p => p.gear.weapon === 'sword');
  if (!armed.length) return;
  s.wear.sword += armed.length * mult * dt;
  const quartermaster = orgsOfTpl(s, 'army').some(org => onDuty(s, org, 'quartermaster').length > 0);
  while (s.wear.sword >= SWORD_LIFE) {
    s.wear.sword -= SWORD_LIFE;
    const victim = armed.shift();
    if (!victim) break;
    victim.gear.weapon = null;
    if (quartermaster && resOf(s, 'sword') >= 1) {
      s.res.sword = resOf(s, 'sword') - 1;
      victim.gear.weapon = 'sword';
    } else {
      report(s, `${victim.name}·剑报废`, 'warn');
    }
  }
}

/** 聚落升格：人口过线，根组织更名市政厅 */
function upgrade(ctx: TickCtx): void {
  const { s } = ctx;
  if (s.upgraded || Object.keys(s.people).length < UPGRADE_POP) return;
  s.upgraded = true;
  for (const org of liveOrgs(s)) {
    if (org.hall) org.name = '市政厅';
  }
  report(s, '聚落升格市政厅', 'good');
  bus.emit('upgraded', undefined);
}

/** 养伤：伤兵按游戏时自己恢复；伤重的先用药水（军需岗发药，立刻归队）。
    以前伤只在战斗里记、从不回落，打伤一个人就等于永久减员。 */
function recover(ctx: TickCtx): void {
  const { s, dt } = ctx;
  // 养伤按实时间回落：工班章程管休养——长班伤好得慢，短班好得快
  const heal = s.charter?.shift === 'long' ? 0.6 : s.charter?.shift === 'short' ? 1.4 : 1;
  let used = 0;
  for (const p of Object.values(s.people)) {
    if (p.injured <= 0) continue;
    if (p.injured >= 12 && resOf(s, 'potion') >= 1) {
      s.res.potion = resOf(s, 'potion') - 1;
      p.injured = 0;
      used++;
      continue;
    }
    p.injured = Math.max(0, p.injured - dt * heal);
  }
  if (used) report(s, `军需发药 ${used}`, 'good');
}

export function runHr(ctx: TickCtx): void {
  const { s, mult, dt } = ctx;
  recover(ctx);
  // 人事局：有档案柜且人事岗在岗才自动补员
  let staff = 0;
  for (const org of orgsOfTpl(s, 'hr')) {
    if (orgEquip(s, org).has('cabinet')) staff += onDuty(s, org, 'personnel').length;
  }
  if (staff > 0) {
    s.timers.hr += mult * dt;
    const every = HR_EVERY / staff;
    while (s.timers.hr >= every) {
      s.timers.hr -= every;
      staffOnce(s);
    }
  }
  for (const org of orgsOfTpl(s, 'engineers')) {
    if (org.settings.autoExpand === '开') autoExpand(ctx);
  }
  s.timers.pop += mult * dt;
  while (s.timers.pop >= IMMIGRANT_EVERY) {
    s.timers.pop -= IMMIGRANT_EVERY;
    immigration(ctx);
  }
  // 待业离城：开创班底与人才不走
  const leaving: number[] = [];
  for (const p of Object.values(s.people)) {
    if (p.org !== 0) {
      p.idleT = 0;
      continue;
    }
    p.idleT += mult * dt;
    if (p.idleT >= IDLE_LEAVE && !p.founder && !p.talent) leaving.push(p.id);
  }
  for (const id of leaving) {
    report(s, `${s.people[id]?.name ?? '有人'} 离城`, 'warn');
    removePerson(s, id, 'left');
  }
  swordWear(ctx);
  gatherSaturated(ctx);
  upgrade(ctx);
}
