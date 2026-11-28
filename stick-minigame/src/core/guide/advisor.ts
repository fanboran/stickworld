/* 开局引导——"下一步"只读状态，告诉玩家此刻该做的一件事，能一键照做的给出动作。
   路线与黄金路径是同一条（tests/helpers/bootstrap.ts）：生产局 → 工程队 → 伐木小屋与伐木队 → 运输队与收货 →
   民居 → 农垦队 → 锯木坊 → 炭窑 → 采矿队 → 冶炼坊 → 锻造坊 → 第一把铁剑。
   成立一个组织时，界面只说"成立伐木队"；它挂在哪条上级链上（生产局 → 采集中心 → 伐木队）由 applyAct 逐级补齐。
   它自己也是无头验证的对象：照着"下一步"一步步做，必须走到第一把铁剑（tests/guide.test.ts）。 */

import { BUILDINGS, type BuildingId } from '../catalog/buildings';
import { ITEMS, type ItemId } from '../catalog/items';
import { ORGS, type OrgTplId } from '../catalog/orgs';
import { type BuildOrder, type GameState, type Org } from '../state/types';
import { dispatch } from '../api/dispatch';
import type { Side } from '../api/types';
import { fail, ok, type Result } from '../util/result';
import { EPS } from '../util/math';
import { catRoom, housingCap, liveOrgs, orgsOfTpl, resOf } from '../org/base';
import { createBlocked } from '../org/ops';
import { idlePeople } from '../org/people';
import { QUIET, stallInfo } from '../org/queries';
import { buildBlocked } from '../sim/plan';
import { aboutHours, etaText, orderEta } from '../sim/eta';
import { RECOMMENDED_JOBS } from './jobs';
import { Staffer } from './staffing';

/** 成立一个组织要沿着哪条上级链走：子组织 → 它挂在哪个父组织下（槽位取目录的 host） */
const PARENT: Partial<Record<OrgTplId, OrgTplId>> = {
  prod_bureau: 'hall', engineers: 'prod_bureau', mfg_center: 'prod_bureau', gather_center: 'prod_bureau',
  logging_crew: 'gather_center', mining_crew: 'gather_center', farming_crew: 'gather_center',
  transport: 'hall', hr: 'hall', intel: 'hall', army: 'hall', research: 'hall', training_camp: 'army',
  sawmill: 'mfg_center', forge: 'mfg_center', smelter: 'mfg_center', kiln_crew: 'mfg_center',
  pharmacy: 'mfg_center', woodshop: 'mfg_center', weaver: 'mfg_center',
};

export type Act =
  | { kind: 'ensureOrg'; tpl: OrgTplId }
  | { kind: 'build'; b: BuildingId; side: Side }
  | { kind: 'install'; b: BuildingId; idx: number; item: string }
  | { kind: 'intake' }
  | { kind: 'pullLead'; org: number; slot: string }
  | { kind: 'staff' };

export type Focus =
  | { kind: 'plot'; side: Side }
  | { kind: 'building'; b: BuildingId; idx: number }
  | { kind: 'org'; id: number }
  | { kind: 'hall' };

export interface Step {
  id: string;
  /** 这一段在干什么（目标） */
  goal: string;
  /** 此刻该做的一件事 */
  text: string;
  /** 0~1；瞬时动作或说不好进度时为 null */
  progress: number | null;
  /** 还要等多久（"还要约 5 时"一类）；瞬时动作或说不好时为空串 */
  eta: string;
  /** 一键照做；null＝只能等，或被别的事卡着 */
  act: Act | null;
  /** 被什么卡住了（缺人、缺料……）；空串＝没卡 */
  blocked: string;
  /** 点一下把镜头或界面带到哪 */
  focus: Focus | null;
}

/** 成立链上离根最近、还没成立的那一环：现在能不能筹建、卡在哪 */
export interface Link {
  tpl: OrgTplId;
  state: 'ready' | 'running' | 'blocked';
  why: string;
  progress: number | null;
  host: Org | null;
}

/** 从最上层的待成立组织到它自己（聚落永远在，不算） */
export function chainOf(tpl: OrgTplId): OrgTplId[] {
  const out: OrgTplId[] = [];
  const seen = new Set<OrgTplId>();
  for (let t: OrgTplId | undefined = tpl; t && t !== 'hall' && !seen.has(t); t = PARENT[t]) {
    seen.add(t);
    out.unshift(t);
  }
  return out;
}

export function orgLink(s: GameState, tpl: OrgTplId): Link | null {
  for (const t of chainOf(tpl)) {
    if (orgsOfTpl(s, t).length) continue;
    const parent = PARENT[t] as OrgTplId;
    const host = orgsOfTpl(s, parent)[0] ?? null;
    if (!host) return { tpl: t, state: 'blocked', why: `先成立${ORGS[parent].name}`, progress: null, host };
    const slot = ORGS[t].host;
    const task = s.orgTasks.find(k => k.hostOrg === host.id && k.slot === slot);
    if (task) return { tpl: t, state: 'running', why: '', progress: task.prog / task.need, host };
    const why = createBlocked(s, host, slot, t);
    return { tpl: t, state: why ? 'blocked' : 'ready', why: why ?? '', progress: null, host };
  }
  return null;
}

/** 盖在街的短的那一翼，城两头匀着长 */
export function pickSide(s: GameState): Side {
  return s.cityLeft.length <= s.cityRight.length ? 'left' : 'right';
}

const orderProgress = (o: BuildOrder): number => {
  const vol = o.phases.reduce((a, p) => a + p.vol, 0);
  return vol > 0 ? o.phases.reduce((a, p) => a + Math.min(p.done, p.vol), 0) / vol : 0;
};
const currentPhase = (o: BuildOrder): string => o.phases.find(p => !p.finished)?.name ?? '收尾';
const orderWaiting = (o: BuildOrder): boolean => o.phases.some(p => p.waiting && !p.finished);
const orderFocus = (o: BuildOrder): Focus => (o.idx >= 0 ? { kind: 'building', b: o.b, idx: o.idx } : { kind: 'plot', side: o.side });

/** 各料近期每时的库存涨落（界面从采样里量出来传进来）：估计等料时用它 */
type Drift = Partial<Record<ItemId, number>>;

/** 一张施工单还要等多久，写成一句话；不在队列里为空串 */
const orderEtaText = (s: GameState, o: BuildOrder | undefined, drift: Drift): string => {
  if (!o) return '';
  const e = orderEta(s, x => x === o, drift);
  return e ? etaText(e) : '';
};

/** 筹建跑腿还要多久：经办人的筹建单按固定时限走 */
const foundingEta = (s: GameState, link: Link): string => {
  const host = link.host;
  const task = host ? s.orgTasks.find(k => k.hostOrg === host.id && k.slot === ORGS[link.tpl].host) : undefined;
  return task ? aboutHours(task.need - task.prog) : '';
};

/** 一步此刻的样子：eta 可以不带（没得等就没话说） */
type StageView = Omit<Step, 'id' | 'goal' | 'eta'> & { eta?: string };

interface Stage {
  id: string;
  goal: string;
  done: (s: GameState) => boolean;
  view: (s: GameState, drift: Drift) => StageView;
}

const BLANK: StageView = { text: '', progress: null, act: null, blocked: '', focus: null };

const orgStage = (id: string, goal: string, tpl: OrgTplId): Stage => ({
  id,
  goal,
  done: s => orgsOfTpl(s, tpl).length > 0,
  view: (s, drift) => {
    const link = orgLink(s, tpl);
    if (!link) return BLANK;
    const name = ORGS[link.tpl].name;
    const h = link.host;
    const focus: Focus = !h ? { kind: 'hall' } : h.bldg ? { kind: 'building', ...h.bldg } : h.hall ? { kind: 'hall' } : { kind: 'org', id: h.id };
    if (link.state === 'running') return { text: `正在成立${name}`, progress: link.progress, eta: foundingEta(s, link), act: null, blocked: '', focus };
    if (link.state === 'blocked') {
      // 筹建要一个待业的人跑腿。人人有活干时：住房还有空位就等移民，住满了就先盖民居
      const noHands = link.why.includes('无待业者');
      if (noHands && housingCap(s) - Object.keys(s.people).length <= 0) {
        const house = s.buildOrders.find(o => o.b === 'house' && o.kind === 'shell');
        if (house) return { text: `正在盖民居，等移民来投`, progress: orderProgress(house), eta: orderEtaText(s, house, drift), act: null, blocked: '', focus: orderFocus(house) };
        const side = pickSide(s);
        if (!buildBlocked(s, 'shell', 'house')) {
          return { text: `人手不够成立${name}，先盖一座民居等移民`, progress: null, act: { kind: 'build', b: 'house', side }, blocked: '', focus: { kind: 'plot', side } };
        }
      }
      return { text: noHands ? `人手不够成立${name}，等新移民来投` : `${name}还成立不了`, progress: null, act: null, blocked: link.why, focus };
    }
    return { text: `成立${name}`, progress: null, act: { kind: 'ensureOrg', tpl }, blocked: '', focus };
  },
});

const buildStage = (id: string, goal: string, b: BuildingId): Stage => ({
  id,
  goal,
  done: s => s.buildings[b].length > 0,
  view: (s, drift) => {
    const name = BUILDINGS[b].name;
    const order = s.buildOrders.find(o => o.b === b && o.kind === 'shell');
    if (order) {
      return { text: `正在盖${name}：${currentPhase(order)}`, progress: orderProgress(order), eta: orderEtaText(s, order, drift), act: null, blocked: orderWaiting(order) ? '施工等料' : '', focus: orderFocus(order) };
    }
    const side = pickSide(s);
    const why = buildBlocked(s, 'shell', b);
    if (why) return { text: `${name}还排不了队`, progress: null, act: null, blocked: why, focus: { kind: 'plot', side } };
    return { text: `盖一座${name}`, progress: null, act: { kind: 'build', b, side }, blocked: '', focus: { kind: 'plot', side } };
  },
});

const installStage = (id: string, goal: string, b: BuildingId, item: string): Stage => ({
  id,
  goal,
  done: s => s.buildings[b].some(inst => inst.interior[item]),
  view: (s, drift) => {
    const part = BUILDINGS[b].interior.find(i => i.id === item)?.name ?? '设备';
    const order = s.buildOrders.find(o => o.b === b && o.kind === 'interior' && o.item === item);
    if (order) {
      return { text: `正在装${part}`, progress: orderProgress(order), eta: orderEtaText(s, order, drift), act: null, blocked: orderWaiting(order) ? '施工等料' : '', focus: orderFocus(order) };
    }
    const idx = s.buildings[b].findIndex(inst => !inst.interior[item]);
    if (idx < 0) return BLANK;
    const focus: Focus = { kind: 'building', b, idx };
    const why = buildBlocked(s, 'interior', b, item, idx);
    if (why) return { text: `${part}还装不了`, progress: null, act: null, blocked: why, focus };
    return { text: `${BUILDINGS[b].name}装上${part}`, progress: null, act: { kind: 'install', b, idx, item }, blocked: '', focus };
  },
});

/** 盖第一座民居前先攒的原木数（与黄金路径同值） */
const LOGS_FOR_HOUSE = 20;

/** 头几步是一次性的：第一座民居一排上队就算走完。之后再出现同类情况（原木被下游吃空、收货被关掉、
    调度位又坐了人）归"提示"管，不回头占"下一步"——"下一步"的完成条件必须是只进不退的，
    不然原木一掉到二十以下，后面每一步都得给"攒木头"让路 */
const firstHouseOrdered = (s: GameState): boolean =>
  s.buildings.house.length > 0 || s.buildOrders.some(o => o.b === 'house' && o.kind === 'shell');
/** 开局要打开收货的三种场地货 */
const INTAKE_ITEMS = ['log', 'crop', 'iron_ore'] as const;

const STAGES: readonly Stage[] = [
  orgStage('prod', '有人替你统筹采集、建造和制造', 'prod_bureau'),
  orgStage('engineers', '得有工程队，才有人盖房', 'engineers'),
  buildStage('lumberCamp', '伐木队要有个落脚的地方', 'lumber_camp'),
  orgStage('logging', '原木是一切的开始', 'logging_crew'),
  orgStage('transport', '不然木头只能堆在林子里', 'transport'),
  {
    id: 'transportLead',
    goal: '运输队的人手各就各位',
    done: s => firstHouseOrdered(s) || orgsOfTpl(s, 'transport').every(o => o.slots.dispatcher.persons.length === 0),
    view: s => {
      const org = orgsOfTpl(s, 'transport')[0];
      if (!org) return BLANK;
      return {
        text: '筹建的人别占着调度的位子，让他去搬运',
        progress: null,
        act: { kind: 'pullLead', org: org.id, slot: 'dispatcher' },
        blocked: '',
        focus: { kind: 'org', id: org.id },
      };
    },
  },
  {
    id: 'intake',
    goal: '让各处场地的货搬回仓',
    done: s => firstHouseOrdered(s) || INTAKE_ITEMS.every(item => s.intake[item] === true),
    view: () => ({ text: '打开原木、农作物、铁矿的收货', progress: null, act: { kind: 'intake' }, blocked: '', focus: null }),
  },
  {
    id: 'logs',
    goal: '攒木头',
    done: s => firstHouseOrdered(s) || resOf(s, 'log') >= LOGS_FOR_HOUSE,
    view: (s, drift) => {
      const rate = drift.log ?? 0;
      return {
        text: `等仓库攒到 ${LOGS_FOR_HOUSE} 原木（现在 ${Math.floor(resOf(s, 'log'))}）`,
        progress: Math.min(1, resOf(s, 'log') / LOGS_FOR_HOUSE),
        // 原木在进才说还要多久；不进或往外流就只报数
        eta: rate > EPS ? aboutHours((LOGS_FOR_HOUSE - resOf(s, 'log')) / rate) : '',
        act: null,
        blocked: '',
        focus: { kind: 'building', b: 'warehouse', idx: 0 },
      };
    },
  },
  buildStage('house', '有空床位，移民才来投', 'house'),
  orgStage('farming', '农作物入药、纺线，也是烧炭的料', 'farming_crew'),
  buildStage('sawmill', '原木要锯开才好用', 'sawmill'),
  installStage('sawHorse', '锯木坊开张', 'sawmill', 'saw_horse'),
  installStage('planer', '锯木坊开张', 'sawmill', 'planer'),
  orgStage('mfg', '各制造坊要有人统筹', 'mfg_center'),
  orgStage('sawmillOrg', '锯木坊要有人开工', 'sawmill'),
  installStage('beamBench', '梁柱构的房屋要梁、瓦、门窗', 'sawmill', 'beam_bench'),
  installStage('shingleKnife', '梁柱构的房屋要梁、瓦、门窗', 'sawmill', 'shingle_knife'),
  installStage('doorBench', '梁柱构的房屋要梁、瓦、门窗', 'sawmill', 'door_bench'),
  installStage('windowBench', '梁柱构的房屋要梁、瓦、门窗', 'sawmill', 'window_bench'),
  buildStage('kiln', '炼铁要炭', 'charcoal_kiln'),
  installStage('kilnCore', '炼铁要炭', 'charcoal_kiln', 'kiln'),
  orgStage('kilnCrew', '炭窑要有人守', 'kiln_crew'),
  orgStage('mining', '铁剑从铁矿开始', 'mining_crew'),
  buildStage('smelter', '把矿石炼成铁锭', 'smelter'),
  installStage('smeltFurnace', '把矿石炼成铁锭', 'smelter', 'smelting_furnace'),
  orgStage('smelterOrg', '冶炼坊要有人开炉', 'smelter'),
  buildStage('forge', '兵器从这里打出来', 'forge'),
  installStage('furnace', '锻造坊开工', 'forge', 'furnace'),
  installStage('anvil', '锻造坊开工', 'forge', 'anvil'),
  installStage('quenchTub', '锻造坊开工', 'forge', 'quench_tub'),
  installStage('whetstone', '锻造坊开工', 'forge', 'whetstone'),
  orgStage('forgeOrg', '锻造坊要有人掌锤', 'forge'),
  {
    id: 'sword',
    goal: '第一把铁剑',
    done: s => resOf(s, 'sword') >= 1,
    view: () => ({ text: '等第一把铁剑出炉', progress: null, act: null, blocked: '', focus: { kind: 'building', b: 'forge', idx: 0 } }),
  },
];

/** 此刻该做的下一件事；一路走到第一把铁剑之后返回 null（之后看 tips）。
    drift＝各料近期每时的库存涨落（界面从采样里量出来），估计"还要等多久"时把等料算进去 */
export function advise(s: GameState, drift: Drift = {}): Step | null {
  for (const st of STAGES) {
    if (st.done(s)) continue;
    const step: Step = { id: st.id, goal: st.goal, eta: '', ...st.view(s, drift) };
    // 能照做、或者被别的事卡住的，照原样给；只能等的（施工、筹建在读条）先看有没有闲人可派
    return step.act || step.blocked ? step : staffFirst(s, step);
  }
  return null;
}

/** 只能等的这一步换成派工：有闲人不派，工程就没人手、读条永远读不完。
    没有可派的座位就原样返回那一步 */
function staffFirst(s: GameState, wait: Step): Step {
  if (!new Staffer(RECOMMENDED_JOBS).step(s, 0)) return wait;
  const idle = idlePeople(s).length;
  return {
    id: `staff:${wait.id}`,
    goal: '把手头闲着的人派上工',
    text: idle > 0 ? `${idle} 个人没活干，先派到缺人的岗位上` : '有空着的岗位，调整一下人手',
    progress: null,
    eta: '',
    act: { kind: 'staff' },
    blocked: '',
    focus: null,
  };
}

/** 此刻的"下一步"要不要留一个待业者当筹建的经办人——派工时别把人派光 */
export function advisorSpare(s: GameState): number {
  const step = advise(s);
  return step?.act?.kind === 'ensureOrg' ? 1 : 0;
}

export interface Tip {
  id: string;
  /** info＝可以顺手做的事；warn＝卡住了 */
  cls: 'info' | 'warn';
  text: string;
  act: Act | null;
  focus: Focus | null;
}

/** "下一步"之外的提示：可以顺手做的，和卡住了该去看的 */
export function tips(s: GameState): Tip[] {
  const out: Tip[] = [];
  const idle = idlePeople(s).length;
  const step = advise(s);
  const cmd = new Staffer(RECOMMENDED_JOBS).step(s, step?.act?.kind === 'ensureOrg' ? 1 : 0);
  // "下一步"已经是派工的时候，提示行不再重复一枚——两张卡写同一句话，等于白占一行
  if (cmd && step?.act?.kind !== 'staff') {
    out.push({ id: 'staff', cls: 'info', text: idle > 0 ? `${idle} 个人没活干，一键派工` : '有空着的岗位，调整人手', act: { kind: 'staff' }, focus: null });
  }
  // 刚成立还没派人的，交给"一键派工"；没驻建筑的，等它自己的成立步骤
  for (const org of liveOrgs(s)) {
    if (org.hall) continue;
    const info = stallInfo(s, org);
    // 歇线不是毛病（产出够用了产线就停，等下游来取；料先让给施工也不是卡住）：全是这类的不提示，
    // 免得黄色警告常亮，玩家学会无视警告
    if (!info.length || info.every(i => QUIET.includes(i))) continue;
    // 刚成立还没派人的，交给"一键派工"；没驻建筑的，等它自己的成立步骤
    if (cmd && info.every(i => i === '没人上工')) continue;
    if (info[0] === '未驻建筑') continue;
    const focus: Focus = org.bldg ? { kind: 'building', ...org.bldg } : { kind: 'org', id: org.id };
    out.push({ id: `stall:${org.id}`, cls: 'warn', text: `${org.name}：${info.join('，')}`, act: null, focus });
  }
  // 引导走过了收货那一步之后，收货又被关掉：货堆在场地上进不了仓
  const off = INTAKE_ITEMS.filter(item => !s.intake[item]);
  if (off.length && firstHouseOrdered(s)) {
    out.push({ id: 'intake', cls: 'warn', text: `收货关着：${off.map(item => ITEMS[item].name).join('、')}进不了仓`, act: { kind: 'intake' }, focus: null });
  }
  // 仓库哪一类快满了就提示再盖一座（料装不进仓，全线停产）
  if ((['basic', 'mat', 'prod'] as const).some(c => catRoom(s, c) < 60) && !buildBlocked(s, 'shell', 'warehouse')) {
    out.push({ id: 'warehouse', cls: 'warn', text: '仓库快满了，再盖一座', act: { kind: 'build', b: 'warehouse', side: pickSide(s) }, focus: null });
  }
  for (const o of s.buildOrders) {
    const p = o.phases.find(x => x.waiting && !x.finished);
    if (!p) continue;
    const need = Object.entries(p.cost)
      .map(([id, n]) => `${id}×${n}`)
      .join(' ');
    out.push({ id: `wait:${o.b}:${o.idx}:${o.item}`, cls: 'warn', text: `${BUILDINGS[o.b].name}的${currentPhase(o)}在等料：${need}`, act: null, focus: orderFocus(o) });
  }
  return out;
}

/** 照做：把一个动作落成指令。spare＝派工时要留住的待业者数 */
export function applyAct(s: GameState, act: Act, spare = 0): Result {
  switch (act.kind) {
    case 'ensureOrg': {
      const link = orgLink(s, act.tpl);
      if (!link) return ok;
      if (link.state !== 'ready' || !link.host) return fail(link.why || '还在筹建');
      return dispatch(s, { type: 'org.found', host: link.host.id, slot: ORGS[link.tpl].host, tpl: link.tpl });
    }
    case 'build':
      return dispatch(s, { type: 'build.queue', kind: 'shell', b: act.b, side: act.side });
    case 'install':
      return dispatch(s, { type: 'build.queue', kind: 'interior', b: act.b, item: act.item, idx: act.idx });
    case 'intake': {
      for (const item of INTAKE_ITEMS) {
        if (s.intake[item]) continue;
        const r = dispatch(s, { type: 'policy.intake', item, on: true });
        if (!r.ok) return r;
      }
      return ok;
    }
    case 'pullLead': {
      const org = s.orgs[act.org];
      if (!org?.slots[act.slot]) return fail('没有这个岗位');
      for (const pid of [...org.slots[act.slot].persons]) {
        const r = dispatch(s, { type: 'slot.pull', org: org.id, slot: act.slot, pid });
        if (!r.ok) return r;
      }
      return ok;
    }
    case 'staff': {
      const staffer = new Staffer(RECOMMENDED_JOBS);
      for (let guard = 0; guard < 200; guard++) {
        const cmd = staffer.step(s, spare);
        // 被拒就停：指令是照着当前状态算的，硬发下去只会一条条错
        if (!cmd || !dispatch(s, cmd).ok) break;
      }
      return ok;
    }
  }
}
