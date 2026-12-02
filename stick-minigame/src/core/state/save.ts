/* 存档——JSON 序列化＋版本迁移链＋读档对齐目录。
   目录（物品/建筑/组织模板）会随版本长，旧档读进来先对齐：缺的槽、缺的默认设置、缺的状态字段补齐。 */

import { BUILDING_IDS } from '../catalog/buildings';
import { ITEM_IDS, type ItemId } from '../catalog/items';
import { ORGS, ORG_TPL_IDS } from '../catalog/orgs';
import { orgPanelsOf } from '../catalog/panels';
import {
  ATTR_KEYS, DAILY_KINDS, DEFAULT_KNOBS, type DailyBase, type DailyKind, type GameState, type Knobs,
  type OrgRule, type RuleAct, type RuleWhen,
} from './types';
import { reindexPeople } from '../org/people';
import { ensureWorld } from '../sim/world';
import { STREET_BASE, STREET_MAX_LV, streetUsed } from '../street';
import { ORG_RULE_SLOTS } from '../org/rules';
import { wireValid } from '../org/wires';

export const SAVE_VERSION = 1;

/** 存档里保留的最近呈报条数（完整流水只活在内存里） */
export const FEED_IN_SAVE = 60;

type Raw = Record<string, unknown>;
type Migration = (raw: Raw) => void;

/** 迁移链：键＝旧版本号，值＝把该版本升到下一版的函数。
    加新迁移：MIGRATIONS[SAVE_VERSION] = raw => {...}，再把 SAVE_VERSION 加一——旧档逐级升上来。 */
export const MIGRATIONS: Record<number, Migration> = {};

export function serialize(s: GameState): string {
  const copy = { ...s, feed: s.feed.slice(-FEED_IN_SAVE) };
  return JSON.stringify(copy);
}

const isObj = (v: unknown): v is Raw => typeof v === 'object' && v !== null && !Array.isArray(v);

/** 把（可能来自旧版本的）状态对齐到当前目录——只补缺、不改动已有数值 */
export function alignToCatalog(s: GameState): void {
  const raw = s as unknown as Raw;
  // 旋钮：新旋钮取默认值
  const knobs = isObj(raw.knobs) ? raw.knobs : {};
  s.knobs = { ...DEFAULT_KNOBS };
  for (const k of Object.keys(DEFAULT_KNOBS) as (keyof Knobs)[]) {
    if (typeof knobs[k] === 'number' && Number.isFinite(knobs[k] as number)) s.knobs[k] = knobs[k] as number;
  }
  if (!isObj(raw.res)) raw.res = {};
  for (const id of ITEM_IDS) {
    const v = s.res[id];
    if (typeof v !== 'number' || !Number.isFinite(v)) s.res[id] = 0;
  }
  if (!isObj(raw.piles)) raw.piles = {};
  for (const [k, v] of Object.entries(s.piles)) {
    if (typeof v !== 'number' || !Number.isFinite(v)) delete s.piles[k];
  }
  if (!isObj(raw.wip)) raw.wip = {};
  if (!isObj(raw.rates)) raw.rates = {};
  if (!isObj(raw.intake)) raw.intake = {};
  for (const key of ['cityLeft', 'cityRight', 'citySat', 'buildOrders', 'orgTasks', 'feed'] as const) {
    if (!Array.isArray(raw[key])) raw[key] = [];
  }
  // 搭把手是后加的字段：旧档里的单子从零算
  for (const o of s.buildOrders) {
    if (typeof o.helped !== 'number' || !Number.isFinite(o.helped) || o.helped < 0) o.helped = 0;
  }
  // 街面：旧档没有就按已占宽度补齐，并留一次拓街的余量；旧的超长档也不会被卡成负数
  const street = isObj(raw.street) ? raw.street : undefined;
  const lv = street && isObj(street.lv) ? street.lv : {};
  const wingCap = (side: 'left' | 'right'): number => {
    const n = street?.[side];
    const base = typeof n === 'number' && Number.isFinite(n) ? n : STREET_BASE;
    return Math.max(base, streetUsed(s, side) + 8);
  };
  const wingLv = (side: 'left' | 'right'): number => {
    const n = lv[side];
    if (typeof n !== 'number' || !Number.isFinite(n) || n < 0) return 0;
    return Math.min(STREET_MAX_LV, Math.floor(n));
  };
  s.street = { left: wingCap('left'), right: wingCap('right'), lv: { left: wingLv('left'), right: wingLv('right') } };
  if (!isObj(raw.buildings)) raw.buildings = {};
  for (const id of BUILDING_IDS) {
    if (!Array.isArray(s.buildings[id])) s.buildings[id] = [];
    for (const inst of s.buildings[id]) {
      if (!isObj(inst.interior)) inst.interior = {};
      if (typeof inst.org !== 'number') inst.org = 0;
      if (!(inst.storeys >= 1)) inst.storeys = 1;
      // 室内落位：只留 [层, 左格] 两个有限数；越界/重叠由 layoutOf 读时退回默认
      if (inst.layout !== undefined) {
        if (!isObj(inst.layout)) delete inst.layout;
        else {
          for (const [item, p] of Object.entries(inst.layout)) {
            if (!Array.isArray(p) || p.length !== 2 || !Number.isFinite(p[0]) || !Number.isFinite(p[1])) delete inst.layout[item];
          }
        }
      }
      if (typeof inst.rework !== 'number' || !Number.isFinite(inst.rework) || inst.rework < 0) delete inst.rework;
      // 门口货堆：只留目录里还有的、非负的数量；旧档没有就是空
      if (inst.out !== undefined) {
        if (!isObj(inst.out)) inst.out = {};
        else {
          for (const [item, n] of Object.entries(inst.out)) {
            if (!ITEM_IDS.includes(item as ItemId) || typeof n !== 'number' || !Number.isFinite(n) || n <= 0) delete inst.out[item as ItemId];
          }
        }
      }
    }
  }
  if (!isObj(raw.wear)) raw.wear = {};
  s.wear.cart = typeof s.wear.cart === 'number' ? s.wear.cart : 0;
  s.wear.sword = typeof s.wear.sword === 'number' ? s.wear.sword : 0;
  if (!isObj(raw.timers)) raw.timers = {};
  for (const key of ['hr', 'pop', 'satHint', 'auto', 'world'] as const) {
    if (typeof s.timers[key] !== 'number' || !Number.isFinite(s.timers[key])) s.timers[key] = 0;
  }
  s.upgraded = s.upgraded === true;
  if (!isObj(raw.army) || !Array.isArray(s.army.mobilized)) s.army = { mobilized: [] };
  // 远征战绩是后加的字段：旧档从零算；已清剿表只留字符串 id
  if (typeof s.army.wins !== 'number' || !Number.isFinite(s.army.wins) || s.army.wins < 0) s.army.wins = 0;
  if (!Array.isArray(s.army.cleared)) s.army.cleared = [];
  else s.army.cleared = s.army.cleared.filter((id): id is string => typeof id === 'string');
  // 复起轮次与轮内战绩：旧档没有轮次时按初次清剿在读；六处全平的旧档直接进入第一轮复起
  if (typeof s.army.round !== 'number' || !Number.isFinite(s.army.round) || s.army.round < 0) s.army.round = 0;
  s.army.round = Math.floor(s.army.round);
  if (!Array.isArray(s.army.waveCleared)) s.army.waveCleared = [...s.army.cleared];
  else s.army.waveCleared = s.army.waveCleared.filter((id): id is string => typeof id === 'string');
  if (s.army.round === 0 && s.army.cleared.length >= 6) {
    s.army.round = 1;
    s.army.waveCleared = [];
  }
  // 委托板：旧档没有就从空板起；单子里的物品必须还在目录里
  if (!isObj(raw.market)) s.market = { offers: [], nextAt: 6, nextId: 1, done: 0, missed: 0 };
  if (!Array.isArray(s.market.offers)) s.market.offers = [];
  s.market.offers = s.market.offers.filter(o => {
    if (!isObj(o)) return false;
    return ITEM_IDS.includes(o.want as ItemId) && ITEM_IDS.includes(o.get as ItemId) && typeof o.n === 'number' && typeof o.getN === 'number' && typeof o.until === 'number';
  });
  for (const k of ['nextAt', 'nextId', 'done', 'missed'] as const) {
    if (typeof s.market[k] !== 'number' || !Number.isFinite(s.market[k] as number)) {
      s.market[k] = k === 'nextAt' ? 6 : k === 'nextId' ? 1 : 0;
    }
  }
  // 议事厅：旧档没有就从空案起；缺字段的事直接撤掉（不拿半截选项去考玩家）
  if (!isObj(raw.court)) s.court = { pending: [], nextAt: 14, nextId: 1, decided: 0, ignored: 0 };
  if (!Array.isArray(s.court.pending)) s.court.pending = [];
  s.court.pending = s.court.pending.filter(p => isObj(p) && typeof p.id === 'number' && typeof p.until === 'number' && Array.isArray(p.choices) && p.choices.length > 0);
  for (const k of ['nextAt', 'nextId', 'decided', 'ignored'] as const) {
    if (typeof s.court[k] !== 'number' || !Number.isFinite(s.court[k] as number)) {
      s.court[k] = k === 'nextAt' ? 14 : k === 'nextId' ? 1 : 0;
    }
  }
  // 每日任务：旧档没有就从当天起挂空任务——下一拍按当时的基线生成三个；
  // 已有的任务清洗非法 kind/target/done（半截任务不拿去考玩家）
  const hoursNow = typeof s.hours === 'number' && Number.isFinite(s.hours) && s.hours >= 0 ? s.hours : 0;
  const dayNow = Math.floor(hoursNow / 24) + 1;
  if (!isObj(raw.daily)) {
    s.daily = { day: dayNow, goals: [], base: { built: 0, contracts: 0, wins: 0, decided: 0, staffed: 0 }, done: 0 };
  }
  const daily = s.daily as unknown as Raw;
  if (typeof daily.day !== 'number' || !Number.isFinite(daily.day) || daily.day < 1) daily.day = dayNow;
  else daily.day = Math.floor(daily.day);
  const baseRaw = isObj(daily.base) ? daily.base : {};
  const base: DailyBase = { built: 0, contracts: 0, wins: 0, decided: 0, staffed: 0 };
  for (const k of Object.keys(base) as (keyof DailyBase)[]) {
    const v = baseRaw[k];
    if (typeof v === 'number' && Number.isFinite(v) && v >= 0) base[k] = v;
  }
  daily.base = base;
  if (typeof daily.done !== 'number' || !Number.isFinite(daily.done) || daily.done < 0) daily.done = 0;
  else daily.done = Math.floor(daily.done);
  const goals = Array.isArray(daily.goals) ? (daily.goals as unknown[]) : [];
  daily.goals = goals
    .filter((g): g is Raw => {
      if (!isObj(g)) return false;
      return DAILY_KINDS.includes(g.kind as DailyKind)
        && typeof g.target === 'number' && Number.isFinite(g.target) && g.target > 0;
    })
    .map(g => ({
      id: typeof g.id === 'string' && g.id ? g.id : (g.kind as DailyKind),
      kind: g.kind as DailyKind,
      target: Math.max(1, Math.floor(g.target as number)),
      done: g.done === true,
    }));
  if (!isObj(raw.charter)) raw.charter = { shift: 'normal', creed: 'open' };
  const charter = raw.charter as { shift?: unknown; creed?: unknown };
  if (charter.shift !== 'long' && charter.shift !== 'short') charter.shift = 'normal';
  if (charter.creed !== 'selective') charter.creed = 'open';
  if (!isObj(raw.world)) s.world = {};
  // 世界层：旧档没有城邦，按 seed 复原平原八城邦（确定性生成，接得上）
  ensureWorld(s);
  if (!isObj(raw.meta)) s.meta = { stats: {}, stamps: {}, tutorial: { step: 0, done: false } };
  if (!isObj(s.meta.stats as unknown)) s.meta.stats = {};
  if (!isObj(s.meta.stamps as unknown)) s.meta.stamps = {};
  if (!isObj(s.meta.tutorial as unknown)) s.meta.tutorial = { step: 0, done: false };
  if (!Array.isArray(s.orgOrder)) s.orgOrder = [];
  s.hours = typeof s.hours === 'number' && Number.isFinite(s.hours) && s.hours >= 0 ? s.hours : 0;
  s.seed = typeof s.seed === 'number' && Number.isFinite(s.seed) ? s.seed : 1;
  if (!isObj(raw.seq)) raw.seq = { person: 1, org: 1 };

  // 组织：模板已删的连人带组织清掉；在册的补齐模板新槽与默认设置
  for (const [key, org] of Object.entries(s.orgs)) {
    const def = ORGS[org?.tpl as keyof typeof ORGS];
    if (!def || !isObj(org.slots)) {
      delete s.orgs[Number(key)];
      continue;
    }
    for (const sl of def.slots) {
      const slot = org.slots[sl.id];
      if (!isObj(slot)) org.slots[sl.id] = { persons: [], inst: 0 };
      else if (!Array.isArray(slot.persons)) slot.persons = [];
    }
    if (!isObj(org.settings)) org.settings = {};
    for (const opt of orgPanelsOf(def.id)) {
      if (opt.def !== undefined && org.settings[opt.key] === undefined) org.settings[opt.key] = opt.choices[opt.def].name;
    }
    if (typeof org.trainLv !== 'number') org.trainLv = 0;
    if (typeof org.trainProg !== 'number') org.trainProg = 0;
    if (typeof org.capLv !== 'number' || !Number.isFinite(org.capLv) || org.capLv < 0) org.capLv = 0;
    if (typeof org.auto !== 'boolean') org.auto = false;
    // 规则：只留能指回当前目录的；半截规则（只选了条件或只选了动作）保留，等玩家补完。
    // 悬空的半截（料/工序已不在目录里）各自清掉，别让旧档把模拟带进无效动作。
    const rawRules = Array.isArray(org.rules) ? (org.rules as unknown[]) : [];
    org.rules = rawRules.slice(0, ORG_RULE_SLOTS).map(r => {
      if (!isObj(r)) return null;
      const w = r.when;
      const a = r.act;
      let when: RuleWhen | null = null;
      if (w === 'always') when = 'always';
      else if (isObj(w)) {
        // 旧档的仓料条件是 { item, below }，没有 kind——读时补成 stock
        if ((w.kind === 'stock' || w.kind === undefined)
          && ITEM_IDS.includes(w.item as ItemId)
          && typeof w.below === 'number' && Number.isFinite(w.below) && w.below > 0) {
          when = { kind: 'stock', item: w.item as ItemId, below: w.below };
        } else if (w.kind === 'out'
          && typeof w.above === 'number' && Number.isFinite(w.above) && w.above > 0) {
          when = { kind: 'out', above: w.above };
        } else if (w.kind === 'lack'
          && typeof w.org === 'number' && w.org !== org.id && s.orgs[w.org]
          && ITEM_IDS.includes(w.item as ItemId)
          && typeof w.below === 'number' && Number.isFinite(w.below) && w.below > 0) {
          when = { kind: 'lack', org: w.org, item: w.item as ItemId, below: w.below };
        } else if (w.kind === 'vacancy'
          && typeof w.slot === 'string' && def.slots.some(sl => sl.id === w.slot)) {
          when = { kind: 'vacancy', slot: w.slot };
        }
      }
      let act: RuleAct | null = null;
      if (isObj(a) && (a.kind === 'stop' || a.kind === 'boost' || a.kind === 'quota')
        && typeof a.step === 'string' && def.steps?.some(st => st.id === a.step)) {
        if (a.kind === 'quota') {
          if (typeof a.n === 'number' && Number.isFinite(a.n) && a.n > 0) act = { kind: 'quota', step: a.step, n: a.n };
        } else {
          act = { kind: a.kind, step: a.step };
        }
      }
      if (when === null && act === null) return null;
      // 有动作没条件的档同样按"始终"读（旧档/手改档都收口到同一条语义）
      if (act !== null && when === null) when = 'always';
      return { when, act } satisfies OrgRule;
    });
    while (org.rules.length && org.rules[org.rules.length - 1] === null) org.rules.pop();
  }
  // 供料接线：只留指得回目录的（收货方真吃、供货方真产）；悬空的整条丢，旧档没有＝没接
  for (const org of Object.values(s.orgs)) {
    if (!Array.isArray(org.wires)) {
      org.wires = undefined;
      continue;
    }
    org.wires = org.wires.filter(w => wireValid(s, org, w));
    if (!org.wires.length) org.wires = undefined;
  }
  s.orgOrder = s.orgOrder.filter(id => s.orgs[id] !== undefined);
  for (const id of Object.keys(s.orgs).map(Number)) {
    if (!s.orgOrder.includes(id)) s.orgOrder.push(id);
  }
  // 人的悬空引用归位：属性补全、指向已不存在的组织/槽的回待业
  for (const p of Object.values(s.people)) {
    if (!isObj(p.attr)) p.attr = { str: 5, int: 5, agi: 5, cft: 5, cmd: 5 };
    for (const k of ATTR_KEYS) {
      if (typeof p.attr[k] !== 'number' || !Number.isFinite(p.attr[k])) p.attr[k] = 5;
    }
    if (!isObj(p.gear)) p.gear = { weapon: null, shield: false, armor: null, helm: false, ammo: 0 };
    if (typeof p.injured !== 'number' || p.injured < 0) p.injured = 0;
    if (typeof p.idleT !== 'number' || p.idleT < 0) p.idleT = 0;
    const org = p.org !== 0 ? s.orgs[p.org] : undefined;
    if (p.org !== 0 && (!org || !org.slots[p.slot])) {
      p.org = 0;
      p.slot = '';
    }
  }
}

/** 读档：坏档/缺关键字段/版本超前一律返回 null（调用方按"没有存档"处理） */
export function deserialize(json: string): GameState | null {
  if (typeof json !== 'string' || !json) return null;
  let raw: Raw;
  try {
    raw = JSON.parse(json) as Raw;
  } catch {
    return null;
  }
  if (!isObj(raw) || !isObj(raw.people) || !isObj(raw.orgs)) return null;
  const ver = raw.ver;
  if (typeof ver !== 'number' || !Number.isInteger(ver) || ver < 1) return null;
  if (ver > SAVE_VERSION) return null;
  let v = ver;
  while (v < SAVE_VERSION) {
    const m = MIGRATIONS[v];
    if (!m) return null;
    m(raw);
    v += 1;
  }
  const s = raw as unknown as GameState;
  alignToCatalog(s);
  s.ver = SAVE_VERSION;
  reindexPeople(s);
  return s;
}

/** 结构自检：引用悬空、库存为负、进度越界——测试与开发期每拍抽查用。返回问题描述，空数组即健康 */
export function sanityCheck(s: GameState): string[] {
  const bad: string[] = [];
  for (const p of Object.values(s.people)) {
    if (p.org !== 0) {
      const org = s.orgs[p.org];
      const slot = org?.slots[p.slot];
      if (!org) bad.push(`person ${p.id} → missing org ${p.org}`);
      else if (!slot) bad.push(`person ${p.id} → missing slot ${p.slot} in org ${p.org}`);
      else if (!slot.persons.includes(p.id)) bad.push(`person ${p.id} not listed in ${p.org}/${p.slot}`);
    } else if (p.slot !== '') {
      bad.push(`person ${p.id} idle but slot=${p.slot}`);
    }
    if (typeof p.idleT !== 'number' || p.idleT < 0) bad.push(`person ${p.id} idleT=${p.idleT}`);
    if (typeof p.injured !== 'number' || p.injured < 0) bad.push(`person ${p.id} injured=${p.injured}`);
    for (const k of ATTR_KEYS) {
      if (!(p.attr[k] >= 1 && p.attr[k] <= 10)) bad.push(`person ${p.id} attr ${k}=${p.attr[k]}`);
    }
  }
  for (const org of Object.values(s.orgs)) {
    for (const [sid, slot] of Object.entries(org.slots)) {
      for (const pid of slot.persons) {
        const p = s.people[pid];
        if (!p) bad.push(`org ${org.id} slot ${sid} → missing person ${pid}`);
        else if (p.org !== org.id || p.slot !== sid) bad.push(`person ${pid} listed in ${org.id}/${sid} but is at ${p.org}/${p.slot}`);
      }
      if (slot.inst !== 0) {
        const sub = s.orgs[slot.inst];
        if (!sub) bad.push(`org ${org.id} slot ${sid} → missing inst ${slot.inst}`);
        else if (sub.hostOrg !== org.id || sub.hostSlot !== sid) bad.push(`org ${sub.id} inst at ${org.id}/${sid} but host is ${sub.hostOrg}/${sub.hostSlot}`);
      }
    }
    if (!ORG_TPL_IDS.includes(org.tpl)) bad.push(`org ${org.id} has unknown tpl ${org.tpl}`);
    if (org.hostOrg !== 0 && !s.orgs[org.hostOrg]) bad.push(`org ${org.id} → missing host ${org.hostOrg}`);
    if (org.hostOrg !== 0 && !s.orgs[org.hostOrg]?.slots[org.hostSlot]) bad.push(`org ${org.id} → missing host slot ${org.hostSlot}`);
    if (org.bldg) {
      const inst = s.buildings[org.bldg.b]?.[org.bldg.idx];
      if (!inst) bad.push(`org ${org.id} → missing building ${org.bldg.b}[${org.bldg.idx}]`);
      else if (inst.org !== org.id) bad.push(`building ${org.bldg.b}[${org.bldg.idx}].org=${inst.org} but claimed by ${org.id}`);
    }
    for (const w of org.wires ?? []) {
      if (!ITEM_IDS.includes(w.item)) bad.push(`org ${org.id} wire → unknown item ${w.item}`);
      if (!s.orgs[w.from] || w.from === org.id) bad.push(`org ${org.id} wire → bad supplier ${w.from}`);
      if (!(w.keep > 0)) bad.push(`org ${org.id} wire ${w.item} keep=${w.keep}`);
    }
    for (const r of org.rules ?? []) {
      if (!r) continue;
      const w = r.when;
      if (w !== null && w !== 'always') {
        if ((w.kind === 'stock' || w.kind === 'lack') && !ITEM_IDS.includes(w.item)) {
          bad.push(`org ${org.id} rule → unknown item ${w.item}`);
        }
        if (w.kind === 'lack' && !s.orgs[w.org]) bad.push(`org ${org.id} rule → unknown org ${w.org}`);
        if (w.kind === 'vacancy' && !ORGS[org.tpl]?.slots.some(sl => sl.id === w.slot)) {
          bad.push(`org ${org.id} rule → unknown slot ${w.slot}`);
        }
      }
      if (r.act !== null) {
        if (!ORGS[org.tpl]?.steps?.some(st => st.id === r.act!.step)) bad.push(`org ${org.id} rule → unknown step ${r.act.step}`);
        if (r.act.kind === 'quota' && !(r.act.n > 0)) bad.push(`org ${org.id} rule quota=${r.act.n}`);
      }
    }
  }
  for (const [id, n] of Object.entries(s.res)) {
    if (typeof n !== 'number' || !Number.isFinite(n) || n < -1e-6) bad.push(`res ${id}=${n}`);
  }
  for (const [k, n] of Object.entries(s.piles)) {
    if (typeof n !== 'number' || !Number.isFinite(n) || n < -1e-6) bad.push(`pile ${k}=${n}`);
  }
  for (const [k, wips] of Object.entries(s.wip)) {
    if (!s.orgs[Number(k)]) bad.push(`wip of missing org ${k}`);
    for (const [id, n] of Object.entries(wips)) {
      if (typeof n !== 'number' || !Number.isFinite(n) || n < -1e-6) bad.push(`wip ${id}=${n}`);
    }
  }
  for (const [b, list] of Object.entries(s.buildings)) {
    list.forEach((inst, i) => {
      if (inst.storeys < 1) bad.push(`building ${b}[${i}] storeys=${inst.storeys}`);
      for (const [id, n] of Object.entries(inst.out ?? {})) {
        if (typeof n !== 'number' || !Number.isFinite(n) || n < -1e-6) bad.push(`out ${b}[${i}].${id}=${n}`);
      }
      if (inst.org !== 0) {
        const org = s.orgs[inst.org];
        if (!org) bad.push(`building ${b}[${i}] → missing org ${inst.org}`);
        else if (org.bldg?.b !== b || org.bldg.idx !== i) bad.push(`building ${b}[${i}].org=${inst.org} not pointing back`);
      }
    });
  }
  for (const [name, cells] of [['left', s.cityLeft], ['right', s.cityRight], ['sat', s.citySat]] as const) {
    for (const c of cells) {
      if (!s.buildings[c.b]?.[c.idx]) bad.push(`city ${name} → missing building ${c.b}[${c.idx}]`);
    }
  }
  for (const side of ['left', 'right'] as const) {
    if (!(s.street[side] >= streetUsed(s, side))) bad.push(`street ${side} ${s.street[side]} < used ${streetUsed(s, side)}`);
  }
  if (!Number.isFinite(s.hours) || s.hours < 0) bad.push(`hours=${s.hours}`);
  return bad;
}
