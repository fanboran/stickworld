/* 主界面模型——顶部资源条、人口、下一步、提示、呈报、页签、施工浮条、时钟，以及各张抽屉面板的内容。
   全部由核心状态派生；只有"跨帧才看得出"的东西（流速、见过哪些资源、当前倍速、弹出的结果）记在 Tracker 里。
   流速是采样估的：每隔一时记一次库存，拿十来时前的账和现在比。 */

import { BUILDINGS, BUILDING_IDS, type BuildingId } from '../core/catalog/buildings';
import { ITEMS, ITEM_IDS, type ItemId } from '../core/catalog/items';
import { ORGS, ORG_TPL_IDS, type OrgTplId } from '../core/catalog/orgs';
import { orgPanelsOf } from '../core/catalog/panels';
import { planTotal, buildBlocked } from '../core/sim/plan';
import { etaText, orderEta } from '../core/sim/eta';
import { handStatus } from '../core/sim/construct';
import { advise, tips, orgLink, pickSide, advisorSpare } from '../core/guide/advisor';
import { catRoom, housingCap, leadSlotId, liveOrgs, orgsOfTpl, resOf, slotHolder } from '../core/org/base';
import { idlePeople, personById } from '../core/org/people';
import { orgSlotDef, slotOrder } from '../core/org/base';
import { slotCap } from '../core/org/ops';
import { milestoneList } from '../core/guide/milestones';
import { RECOMMENDED_JOBS } from '../core/guide/jobs';
import { Staffer } from '../core/guide/staffing';
import { collectCrews, hallSlotStaffed, stallFix, stallInfo, tabUnlocked, type TabId } from '../core/org/queries';
import { orgRollup } from '../core/org/rollup';
import { upgradePlan } from '../core/org/groups';
import { expandBlocked, shiftCost, SHIFT_MAX } from '../core/org/expand';
import { autoBlocked } from '../core/sim/autonomy';
import { marketView } from '../core/sim/market';
import { courtView } from '../core/sim/court';
import type { Side } from '../core/api/types';
import type { AttrKey, GameState, Org } from '../core/state/types';
import type { BuildingSheet, BuildCard, BuildCrew, FoundOption, HudModel, OrgCard, PersonCard, PersonRow, SlotRow, TabChip, WarehouseRow } from './contracts';
import { orderPhase, orderProgress, orderWaiting } from './spots';

/** 顶部资源条一直显示的基础原料；其余的见过才出现 */
const ALWAYS: ItemId[] = ['log', 'iron_ore', 'crop'];
/** 流速回看多少时 */
const RATE_WINDOW = 12;
/** 估"还要等多久"回看多少时：比流速的长一倍，料是成批到的 */
const ETA_WINDOW = 24;
const SPEEDS: readonly number[] = [1, 2, 3];
/** 页签与它背后的槽位占用者：页面的信息有主人，空槽只给派人，不给功能面板 */
const TABS: { id: TabId; name: string; why: string }[] = [
  { id: 'town', name: '城镇', why: '' },
  { id: 'org', name: '组织', why: '行政岗空岗' },
  { id: 'personnel', name: '人员', why: '行政岗空岗' },
  { id: 'warehouse', name: '仓库', why: '运输岗空岗' },
  { id: 'army', name: '军备', why: '军事岗空岗' },
  { id: 'map', name: '地图', why: '军事岗空岗' },
  // 总览不上底部页签：它是顶栏图标（设计文档「总览走顶栏」），这里保留模型供顶栏门控与角标
  { id: 'overview', name: '总览', why: '情报岗空岗' },
];

export interface Tracker {
  speed: number;
  /** 见过的资源（顶部条只列见过的） */
  seen: Set<ItemId>;
  samples: { t: number; res: Record<string, number> }[];
  toast: { text: string; cls: 'good' | 'bad' } | null;
  toastUntil: number;
  /** 加速到什么时候（秒，与 now 同一时钟） */
  boostUntil: number;
}

export function newTracker(): Tracker {
  return { speed: 1, seen: new Set(), samples: [], toast: null, toastUntil: 0, boostUntil: 0 };
}

const capOf = (s: GameState, id: ItemId): number | null => {
  const raw = ITEMS[id].cat === 'basic' || id === 'thatch';
  return raw ? s.knobs.rawCap : null;
};

const card = (s: GameState, pid: number): PersonCard | null => {
  const p = personById(s, pid);
  if (!p) return null;
  return {
    id: p.id,
    name: p.name || '村民',
    injured: p.injured,
    attr: { ...p.attr },
    idle: p.org === 0,
  };
};

const orgCard = (s: GameState, org: Org): OrgCard => {
  const roll = orgRollup(s, org);
  return {
    id: org.id,
    name: org.name,
    tpl: org.tpl,
    tplName: ORGS[org.tpl]?.name ?? '',
    desc: ORGS[org.tpl]?.desc ?? '',
    homeless: !org.bldg && !!ORGS[org.tpl]?.bldg,
    home: org.bldg ? `${org.bldg.b}#${org.bldg.idx}` : '',
    slots: slotOrder(org).flatMap((id): SlotRow[] => {
      const seat = org.slots[id];
      const def = orgSlotDef(org, id);
      if (!seat || !def) return [];
      return [{
        id,
        name: def.name,
        desc: def.role,
        kind: def.pos,
        on: seat.persons.length,
        cap: slotCap(s, org, def),
        persons: seat.persons.flatMap(pid => {
          const c = card(s, pid);
          return c ? [c] : [];
        }),
        inst: seat.inst && s.orgs[seat.inst] ? { id: seat.inst, name: s.orgs[seat.inst].name } : null,
        lead: leadSlotId(org) === id,
      }];
    }),
    stalls: stallInfo(s, org),
    panels: orgPanelsOf(org.tpl).map(p => ({
      key: p.key,
      label: p.label,
      value: String(org.settings[p.key] ?? p.choices[0]?.name ?? ''),
      options: p.choices.map(c => c.name),
      hint: `${p.label}：${p.choices.map(c => `${c.name}（${c.tip}）`).join('；')}。点一下换下一项。`,
    })),
    sub: { orgs: roll.orgs, on: roll.on, need: roll.need, stalled: roll.stalled },
    outputs: roll.outputs,
    upgrade: (() => {
      const up = upgradePlan(s, org);
      return up ? { tpl: up.tpl, name: up.name, why: up.why } : null;
    })(),
    expand: (() => {
      if (org.hall || ORGS[org.tpl]?.middle || !ORGS[org.tpl]?.slots.some(sl => sl.step !== undefined || sl.homog)) return null;
      return { lv: org.capLv ?? 0, max: SHIFT_MAX, cost: bill(s, shiftCost(org)), why: expandBlocked(s, org) ?? '' };
    })(),
    auto: org.hall ? null : { on: org.auto === true, can: autoBlocked(s, org) === null, why: autoBlocked(s, org) ?? '' },
  };
};

const bill = (s: GameState, cost: Partial<Record<ItemId, number>>) =>
  Object.entries(cost).map(([id, need]) => ({
    id: id as ItemId,
    name: ITEMS[id as ItemId].name,
    need: need ?? 0,
    have: Math.floor(resOf(s, id as ItemId)),
  }));

export function buildHud(s: GameState, tr: Tracker, now: number): HudModel {
  const last = tr.samples[tr.samples.length - 1];
  if (!last || s.hours - last.t >= 1) {
    const snap: Record<string, number> = {};
    for (const id of ITEM_IDS) snap[id] = resOf(s, id);
    tr.samples.push({ t: s.hours, res: snap });
    while (tr.samples.length > ETA_WINDOW + 2) tr.samples.shift();
  }
  const resources = ITEM_IDS.filter(id => ALWAYS.includes(id) || tr.seen.has(id)).map(id => {
    const amount = resOf(s, id);
    if (amount > 0.05) tr.seen.add(id);
    const cap = capOf(s, id);
    const old = tr.samples.find(x => s.hours - x.t <= RATE_WINDOW) ?? tr.samples[0];
    const span = old ? s.hours - old.t : 0;
    return { id, name: ITEMS[id].name, amount, rate: old && span > 0.5 ? (amount - (old.res[id] ?? 0)) / span : 0, cap, full: cap !== null && amount >= cap - 0.5 };
  });
  const order = s.buildOrders[0];
  // 各料每时的库存涨落，回看 ETA_WINDOW：估"还要等多久"时把等料算进去。料是成批到的，窗口短了估计乱跳
  const base = tr.samples[0];
  const span = base ? s.hours - base.t : 0;
  const drift: Partial<Record<ItemId, number>> = {};
  if (base && span > 0.5) for (const id of ITEM_IDS) drift[id] = (resOf(s, id) - (base.res[id] ?? 0)) / span;
  // 队头这张单还要等多久（施工浮条上写）
  const headEta = order ? orderEta(s, o => o === order, drift) : null;
  const hand = order ? handStatus(s) : null;
  const warnTips = tips(s).filter(t => t.cls === 'warn').length;
  const market = marketView(s);
  const court = courtView(s);
  // 总览角标：警告类提示 + 委托板上还没接的单 + 案上待决的事
  const deals = market.rows.filter(r => !r.taken).length + court.cards.length;
  const tabs: TabChip[] = TABS.map(t => {
    const unlocked = tabUnlocked(s, t.id);
    return { id: t.id, name: t.name, unlocked, why: unlocked ? '' : t.why, badge: t.id === 'overview' ? warnTips + deals : 0 };
  });
  return {
    resources: resources.map(c => ({ ...c, icon: ITEMS[c.id].icon, src: ITEMS[c.id].src })),
    pop: { now: Object.keys(s.people).length, cap: housingCap(s), idle: idlePeople(s).length },
    speed: tr.speed,
    speeds: SPEEDS,
    step: advise(s, drift),
    tips: tips(s),
    feed: s.feed.slice(-6).reverse(),
    tabs,
    queue: order
      ? {
          key: order.idx < 0 ? `plot:${order.side}` : `${order.b}#${order.idx}`,
          name: order.kind === 'shell' ? BUILDINGS[order.b].name : order.kind === 'floor' ? `${BUILDINGS[order.b].name}加层` : `${BUILDINGS[order.b].name}的${BUILDINGS[order.b].interior.find(i => i.id === order.item)?.name ?? '软装'}`,
          phase: orderPhase(order),
          progress: orderProgress(order),
          waiting: orderWaiting(order),
          queued: s.buildOrders.length - 1,
          eta: headEta ? etaText(headEta) : '',
          vol: order.vol,
          help: hand ? { left: hand.left, ready: hand.ok, why: hand.why } : { left: 0, ready: false, why: '' },
        }
      : null,
    clock: { day: Math.floor(s.hours / 24) + 1, hour: (7 + Math.floor(s.hours)) % 24 },
    toast: now < tr.toastUntil ? tr.toast : null,
    boost: { active: now < tr.boostUntil, left: Math.max(0, tr.boostUntil - now) },
    hours: s.hours,
    canStaff: new Staffer(RECOMMENDED_JOBS).step(s, advisorSpare(s)) !== null,
    stamps: milestoneList(s),
    market,
    court,
  };
}

/** 点街上的建筑：这座是什么、谁在这儿、卡没卡、能装什么、空着时能成立什么 */
export function buildingSheet(s: GameState, key: string): BuildingSheet | null {
  if (key.startsWith('plot:')) {
    const side = key.slice(5) as 'left' | 'right';
    const order = s.buildOrders.find(o => o.idx < 0 && o.side === side);
    const name = order ? BUILDINGS[order.b].name : '';
    return {
      key, name: '扩建位', desc: '在这里盖新房。街两头各有一个扩建位。', storeys: 0, maxStoreys: 0,
      status: order ? 'building' : 'empty', note: name ? `正在盖${name}` : '',
      build: order ? { progress: orderProgress(order), phase: orderPhase(order), waiting: orderWaiting(order) } : null,
      org: null, steward: null, foundable: [], interior: [],
      floor: { can: false, why: '扩建位上加不了层' },
    };
  }
  const at = key.indexOf('#');
  const b = key.slice(0, at) as BuildingId;
  const idx = Number(key.slice(at + 1));
  const def = BUILDINGS[b];
  const inst = s.buildings[b][idx];
  if (!def || !inst) return null;
  const order = s.buildOrders.find(o => o.b === b && o.idx === idx);
  const org = inst.org ? s.orgs[inst.org] : undefined;
  const stalls = org ? stallInfo(s, org) : [];
  const fix = org ? stallFix(s, org) : null;
  const missing = new Set(fix?.kind === 'equip' ? fix.interior ?? [] : []);
  const status: BuildingSheet['status'] = !org ? 'empty' : stalls.length ? 'stalled' : 'ok';
  // 建筑是生产槽占用者的汇报：人顶岗时归他，机构入驻时归那支机构
  const hall = orgsOfTpl(s, 'hall')[0];
  const holder = hall ? slotHolder(s, hall, 'prod') : null;
  const steward: BuildingSheet['steward'] = !holder
    ? null
    : holder.kind === 'org'
      ? { kind: 'org', name: holder.org.name, orgId: holder.org.id }
      : { kind: 'person', name: holder.persons[0]?.name || '村民', orgId: hall!.id };
  const prodStaffed = hallSlotStaffed(s, 'prod');
  const foundable: FoundOption[] = !org
    ? ORG_TPL_IDS.filter(t => ORGS[t].bldg === b).map((t): FoundOption => {
        // 生产岗空着：这座建筑的交待没人接，先把岗补上
        if (!prodStaffed) return { tpl: t, name: ORGS[t].name, desc: ORGS[t].desc, blocked: '生产岗空岗' };
        // 顺着成立链看卡在哪：上级没成立、没待业的人跑腿……能成立就是空串（上级由"成立"一键逐级补齐）
        const link = orgLink(s, t);
        return { tpl: t, name: ORGS[t].name, desc: ORGS[t].desc, blocked: !link ? '' : link.state === 'running' ? '筹建中' : link.why };
      })
    : [];
  return {
    key,
    name: def.name,
    desc: def.desc,
    storeys: inst.storeys,
    maxStoreys: def.floors,
    status,
    note: order ? `正在${orderPhase(order)}` : (stalls[0] ?? ''),
    build: order ? { progress: orderProgress(order), phase: orderPhase(order), waiting: orderWaiting(order) } : null,
    org: org ? orgCard(s, org) : null,
    steward,
    foundable,
    interior: def.interior.map(d => {
      const why = buildBlocked(s, 'interior', b, d.id, idx);
      return { id: d.id, name: d.name, installed: !!inst.interior[d.id], cost: bill(s, d.cost), canInstall: !why, why: why ?? '', effect: d.effect, unlock: d.unlock, needFix: missing.has(d.id) };
    }),
    floor: (() => {
      const why = buildBlocked(s, 'floor', b, '', idx);
      return { can: !why, why: why ?? '' };
    })(),
  };
}

/** 施工队现状：建造菜单是市政厅生产岗的汇报——生产岗空着时先派人，再谈工程队。
    生产岗有占用者后走编制门槛：工程队 → 大匠 → 匠人（不退回"先建某座建筑"的旧口径）。 */
export function buildCrew(s: GameState): BuildCrew {
  const hall = orgsOfTpl(s, 'hall')[0];
  if (!hallSlotStaffed(s, 'prod')) {
    // 生产岗空着：建造菜单不归任何人管，先去市政厅把岗补上
    return { ok: false, leader: '', total: 0, why: '生产岗空岗', head: '', target: hall?.id ?? null, gate: 'prod' };
  }
  const eng = orgsOfTpl(s, 'engineers')[0];
  const prod = orgsOfTpl(s, 'prod_bureau')[0];
  const crews = collectCrews(s);
  const total = crews.carpenter.length + crews.roofer.length + crews.laborer.length;
  const leader = eng?.slots.master?.persons.map(pid => s.people[pid]?.name ?? '').find(Boolean) ?? '';
  const target = eng?.id ?? prod?.id ?? hall?.id ?? null;
  const first = s.buildOrders[0];
  const head = first ? `${BUILDINGS[first.b].name}·${orderPhase(first)}` : '';
  let why = '';
  if (!eng) why = prod ? '工程队未立' : '先立生产局';
  else if (!leader) why = '缺大匠';
  else if (!total) why = '缺匠人';
  return { ok: !!eng && !!leader && total > 0, leader, total, why, head, target, gate: 'crew' };
}

/** 建造菜单：每种建筑一张卡——要什么料、库里有多少、盖好能干什么。
    prefer＝从停摆提示点进来要扩的那座：排到第一张，标"推荐" */
export function buildMenu(s: GameState, prefer?: BuildingId): BuildCard[] {
  const crew = buildCrew(s);
  const cards = BUILDING_IDS.filter(b => b !== 'hall').map((b): BuildCard => {
    const def = BUILDINGS[b];
    const why = buildBlocked(s, 'shell', b) ?? '';
    const cost = bill(s, planTotal('shell', b).cost);
    const lacking = cost.some(c => c.have < c.need);
    const orgs: OrgTplId[] = ORG_TPL_IDS.filter(t => ORGS[t].bldg === b);
    // 排得进扩建位才知道落在哪一侧
    const side: Side | null = why ? null : pickSide(s);
    return {
      b,
      name: def.name,
      desc: def.desc,
      unlocks: orgs.length ? `→${orgs.map(t => ORGS[t].name).join('、')}` : def.housing ? `床位+${def.housing * def.floors}` : '容量·搬运',
      cost,
      // 施工队没起来时先别让人下单：单子排进去也没人干，只会变得莫名其妙
      canBuild: !why && crew.ok,
      // 施工队未立是全局原因，只在菜单顶部说一次；卡上不再逐张重复
      why: why || (crew.ok && lacking ? '料不齐' : ''),
      owned: s.buildings[b].length,
      side,
      queued: s.buildOrders.filter(o => o.b === b).length,
      // 自己没排单时，前面还有多少张单要等：菜单上写"等队 N"，别让人以为点了没反应
      ahead: s.buildOrders.length,
      rec: b === prefer,
    };
  });
  if (prefer) {
    const i = cards.findIndex(c => c.b === prefer);
    if (i > 0) cards.unshift(cards.splice(i, 1)[0]);
  }
  return cards;
}

/** 组织页：所有组织的卡片，挂了机构的槽可以钻取。first＝从停摆提示点进来，把这支组织排最前 */
export function orgCards(s: GameState, first?: number): OrgCard[] {
  const cards = liveOrgs(s).map(o => orgCard(s, o));
  if (first !== undefined) {
    const i = cards.findIndex(c => c.id === first);
    if (i > 0) cards.unshift(cards.splice(i, 1)[0]);
  }
  return cards;
}

/** 仓库页：按类别列出库存与余量 */
export function warehouseRows(s: GameState): WarehouseRow[] {
  return (['basic', 'mat', 'prod'] as const).map(cat => ({
    cat: cat === 'basic' ? '基础原料' : cat === 'mat' ? '材料' : '制品',
    items: ITEM_IDS.filter(id => ITEMS[id].cat === cat).map(id => ({ id, name: ITEMS[id].name, amount: resOf(s, id), room: catRoom(s, cat) })),
  }));
}

/** 人员页：先按组织/槽位顺序列出在岗的人（含下辖机构），再列待业。
    槽里坐的是人还是机构一目了然：人挂在自己那个槽上，不是"一个人的组织"。 */
export function personnelRows(s: GameState): PersonRow[] {
  const out: PersonRow[] = [];
  for (const org of liveOrgs(s)) {
    for (const slotId of slotOrder(org)) {
      const seat = org.slots[slotId];
      if (!seat) continue;
      const def = orgSlotDef(org, slotId);
      for (const pid of seat.persons) {
        const p = personById(s, pid);
        if (!p) continue;
        out.push({
          id: p.id,
          name: p.name || '村民',
          orgName: org.name,
          slotName: def.name,
          orgId: org.id,
          leader: leadSlotId(org) === slotId,
          injured: p.injured,
          idle: false,
        });
      }
    }
  }
  for (const p of Object.values(s.people).sort((a, b) => a.id - b.id)) {
    if (p.org !== 0) continue;
    out.push({
      id: p.id,
      name: p.name || '村民',
      orgName: '',
      slotName: '',
      orgId: 0,
      leader: false,
      injured: p.injured,
      idle: true,
    });
  }
  return out;
}

/** 一个人的属性名（个人卡用） */
export const ATTR_LABEL: Record<AttrKey, string> = { str: '力', int: '智', agi: '敏', cft: '艺', cmd: '指挥' };
