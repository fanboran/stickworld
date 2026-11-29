/* 开局引导——"下一步"只读状态，告诉玩家此刻该做的一件事，能一键照做的给出动作。
   路线：生产局 → 工程队 → 伐木队 → 运输队与收货 → 民居 → 农垦队 → 制造中心 → 锯木坊 → 采矿队 →
   锻造坊 → 第一把铁剑。先立组织、再给工作场所：伐木队没有伐木小屋也先伐木（小屋是后面的扩产）；
   锯木坊与锻造坊先在上级槽里成立，再盖坊装设备——组织与建筑独立，无建筑只是缺设备空转，不挡成立
   （01-组织系统 §2.5）。锻造坊的熔炉直接化铁矿出铁水，第一把剑不经过冶炼坊；炭窑与冶炼坊留给剑之后的
   铁锭建材线（图章墙的"四坊齐鸣/铁锭出炉"接着指路），不拿剑用不上的建筑占住新手引导。
   成立一个组织时，界面只说"成立伐木队"；它挂在哪条上级链上（生产局 → 采集中心 → 伐木队）由 applyAct 逐级补齐。
   它自己也是无头验证的对象：照着"下一步"一步步做，必须走到第一把铁剑（tests/guide.test.ts）。 */

import { BUILDINGS, type BuildingId } from '../catalog/buildings';
import { type ItemId } from '../catalog/items';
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
import { armyView, equipArmy, muster, runTrial, squadsOf } from '../sim/army';
import { RECOMMENDED_JOBS } from './jobs';
import { stallFocus } from './stall';
import { PARENT } from './chain';
import { anySeatCommand, Staffer } from './staffing';

export type Act =
  | { kind: 'ensureOrg'; tpl: OrgTplId }
  | { kind: 'build'; b: BuildingId; side: Side }
  | { kind: 'install'; b: BuildingId; idx: number; item: string }
  | { kind: 'intake' }
  | { kind: 'pullLead'; org: number; slot: string }
  | { kind: 'armyMuster' }
  | { kind: 'armyEquip' }
  | { kind: 'armyTrial' }
  | { kind: 'staff' }
  | { kind: 'staffAny' };

export type Focus =
  | { kind: 'plot'; side: Side }
  | { kind: 'building'; b: BuildingId; idx: number }
  /** first＝进组织页时把这支组织排到最前（从停摆提示点进来的） */
  | { kind: 'org'; id: number; first?: boolean }
  | { kind: 'hall' }
  /** 开建造菜单；给了 b 就把那张卡排到第一张（扩产） */
  | { kind: 'build'; b?: BuildingId };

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
    if (link.state === 'running') return { text: `筹建${name}`, progress: link.progress, eta: foundingEta(s, link), act: null, blocked: '', focus };
    if (link.state === 'blocked') {
      // 筹建要一个待业的人跑腿。人人有活干时：住房还有空位就等移民，住满了就先盖民居
      if (link.why === '缺人' && housingCap(s) - Object.keys(s.people).length <= 0) {
        const house = s.buildOrders.find(o => o.b === 'house' && o.kind === 'shell');
        if (house) return { text: '盖民居·等移民', progress: orderProgress(house), eta: orderEtaText(s, house, drift), act: null, blocked: '', focus: orderFocus(house) };
        const side = pickSide(s);
        if (!buildBlocked(s, 'shell', 'house')) {
          return { text: '盖民居·等移民', progress: null, act: { kind: 'build', b: 'house', side }, blocked: '', focus: { kind: 'plot', side } };
        }
      }
      return { text: `成立${name}`, progress: null, act: null, blocked: link.why, focus };
    }
    return { text: `成立${name}`, progress: null, act: { kind: 'ensureOrg', tpl }, blocked: '', focus };
  },
});

/** count＝要几座（民居要连着盖：空床位多，移民才跟得上后面各坊的手艺岗） */
const buildStage = (id: string, goal: string, b: BuildingId, count = 1): Stage => ({
  id,
  goal,
  done: s => s.buildings[b].length >= count,
  view: (s, drift) => {
    const name = BUILDINGS[b].name;
    const order = s.buildOrders.find(o => o.b === b && o.kind === 'shell');
    if (order) {
      return { text: `盖${name}·${currentPhase(order)}`, progress: orderProgress(order), eta: orderEtaText(s, order, drift), act: null, blocked: orderWaiting(order) ? '等料' : '', focus: orderFocus(order) };
    }
    const side = pickSide(s);
    const why = buildBlocked(s, 'shell', b);
    if (why) return { text: `${name}排不了`, progress: null, act: null, blocked: why, focus: { kind: 'plot', side } };
    return { text: `盖${name}`, progress: null, act: { kind: 'build', b, side }, blocked: '', focus: { kind: 'plot', side } };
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
      return { text: `装${part}`, progress: orderProgress(order), eta: orderEtaText(s, order, drift), act: null, blocked: orderWaiting(order) ? '等料' : '', focus: orderFocus(order) };
    }
    const idx = s.buildings[b].findIndex(inst => !inst.interior[item]);
    if (idx < 0) return BLANK;
    const focus: Focus = { kind: 'building', b, idx };
    const why = buildBlocked(s, 'interior', b, item, idx);
    if (why) return { text: `装${part}`, progress: null, act: null, blocked: why, focus };
    return { text: `装${part}`, progress: null, act: { kind: 'install', b, idx, item }, blocked: '', focus };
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
  // 生产槽开局已坐着人：生产局是槽里的组织升级，不是"一个人的组织"
  orgStage('prod', '生产槽里已有人，再设生产局', 'prod_bureau'),
  orgStage('engineers', '得有工程队，才有人盖房', 'engineers'),
  // 伐木队没有伐木小屋也照样先伐木；小屋是后面的扩产（工具架提速、信息岗），不进第一把剑主线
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
        text: '调度让位',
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
    view: () => ({ text: '开收货', progress: null, act: { kind: 'intake' }, blocked: '', focus: null }),
  },
  {
    id: 'logs',
    goal: '攒木头',
    done: s => firstHouseOrdered(s) || resOf(s, 'log') >= LOGS_FOR_HOUSE,
    view: (s, drift) => {
      const rate = drift.log ?? 0;
      return {
        text: `攒原木 ${Math.floor(resOf(s, 'log'))}/${LOGS_FOR_HOUSE}`,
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
  // 后面各坊要手艺岗：先多备几张床位，移民才跟得上（茅草有农垦队在产，连盖不愁料）
  buildStage('house2', '空床位多，移民才来得多', 'house', 4),
  // 各坊先在上级槽里成立（可以没有建筑），再盖工作场所、装设备：成立后短暂"无工作场所/缺设备"是正常状态
  orgStage('mfg', '各制造坊要有人统筹', 'mfg_center'),
  orgStage('sawmillOrg', '先立锯木坊，场所后补', 'sawmill'),
  buildStage('sawmill', '锯木坊缺工作场所，先盖一座', 'sawmill'),
  installStage('sawHorse', '锯木坊开张', 'sawmill', 'saw_horse'),
  installStage('planer', '锯木坊开张', 'sawmill', 'planer'),
  installStage('beamBench', '梁柱构的房屋要梁、瓦、门窗', 'sawmill', 'beam_bench'),
  installStage('shingleKnife', '梁柱构的房屋要梁、瓦、门窗', 'sawmill', 'shingle_knife'),
  installStage('doorBench', '梁柱构的房屋要梁、瓦、门窗', 'sawmill', 'door_bench'),
  installStage('windowBench', '梁柱构的房屋要梁、瓦、门窗', 'sawmill', 'window_bench'),
  orgStage('mining', '铁剑从铁矿开始', 'mining_crew'),
  orgStage('forgeOrg', '先立锻造坊，场所后补', 'forge'),
  buildStage('forge', '锻造坊缺工作场所，先盖一座', 'forge'),
  installStage('furnace', '锻造坊开工', 'forge', 'furnace'),
  installStage('anvil', '锻造坊开工', 'forge', 'anvil'),
  installStage('quenchTub', '锻造坊开工', 'forge', 'quench_tub'),
  installStage('whetstone', '锻造坊开工', 'forge', 'whetstone'),
  {
    id: 'sword',
    goal: '第一把铁剑',
    done: s => resOf(s, 'sword') >= 1,
    view: () => ({ text: '等铁剑', progress: null, act: null, blocked: '', focus: { kind: 'building', b: 'forge', idx: 0 } }),
  },
  // ── 剑之后：建材线、军备、扩产，接着给下一步 ──
  orgStage('kilnOrg', '木炭是冶炼的燃料', 'kiln_crew'),
  buildStage('kiln', '炭窑', 'charcoal_kiln'),
  installStage('kilnOven', '炭窑开火', 'charcoal_kiln', 'kiln'),
  {
    id: 'charcoal',
    goal: '第一窑木炭',
    done: s => resOf(s, 'charcoal') >= 1,
    view: s => ({ text: `等木炭 ${Math.floor(resOf(s, 'charcoal'))}/1`, progress: null, act: null, blocked: '', focus: { kind: 'building', b: 'charcoal_kiln', idx: 0 } }),
  },
  orgStage('smelterOrg', '冶炼坊把矿炼成锭', 'smelter'),
  buildStage('smelter', '冶炼坊', 'smelter'),
  installStage('smelterFurnace', '冶炼炉点火', 'smelter', 'smelting_furnace'),
  {
    id: 'ingot',
    goal: '第一块铁锭',
    done: s => resOf(s, 'ingot') >= 1,
    view: s => ({ text: `等铁锭 ${Math.floor(resOf(s, 'ingot'))}/1`, progress: null, act: null, blocked: '', focus: { kind: 'building', b: 'smelter', idx: 0 } }),
  },
  {
    id: 'armyStock',
    goal: '备下军资',
    done: s => resOf(s, 'sword') >= 2 && resOf(s, 'crop') >= 50,
    view: s => ({
      text: `备军资 剑${Math.floor(resOf(s, 'sword'))}/2 · 粮${Math.floor(resOf(s, 'crop'))}/50`,
      progress: Math.min(1, Math.min(resOf(s, 'sword') / 2, resOf(s, 'crop') / 50)),
      act: null,
      blocked: '',
      focus: { kind: 'building', b: 'forge', idx: 0 },
    }),
  },
  buildStage('barracks', '兵营', 'barracks'),
  orgStage('armyOrg', '常备军成军', 'army'),
  {
    id: 'armyMuster',
    goal: '编出第一班兵',
    done: s => squadsOf(s).some(q => (q.slots.soldier?.persons.length ?? 0) > 0),
    view: (s, drift) => {
      // 编制要待业的人；床位满了先盖民居等移民，别让"编班"按钮空转
      if (!idlePeople(s).length) {
        const house = s.buildOrders.find(o => o.b === 'house' && o.kind === 'shell');
        if (house) return { text: '盖民居·添兵', progress: orderProgress(house), eta: orderEtaText(s, house, drift), act: null, blocked: '', focus: orderFocus(house) };
        const side = pickSide(s);
        if (housingCap(s) - Object.keys(s.people).length <= 0 && !buildBlocked(s, 'shell', 'house')) {
          return { text: '盖民居·添兵', progress: null, act: { kind: 'build', b: 'house', side }, blocked: '', focus: { kind: 'plot', side } };
        }
        return { text: '等移民', progress: null, act: null, blocked: '', focus: { kind: 'building', b: 'house', idx: Math.max(0, s.buildings.house.length - 1) } };
      }
      return { text: '编班', progress: null, act: { kind: 'armyMuster' }, blocked: '', focus: { kind: 'building', b: 'barracks', idx: 0 } };
    },
  },
  {
    id: 'armyEquip',
    goal: '给兵配上武器',
    // 打过仗后兵马会减员/带伤，装备数会回落；这一段只要求"第一次整装完成"，不能倒退
    done: s => !!s.army.last || (() => {
      const v = armyView(s);
      return v.total > 0 && v.armed >= v.total;
    })(),
    view: () => ({ text: '配装', progress: null, act: { kind: 'armyEquip' }, blocked: '', focus: { kind: 'building', b: 'barracks', idx: 0 } }),
  },
  {
    id: 'firstVictory',
    goal: '打下第一处山贼营地',
    // 引导只负责把第一仗打出去；输赢与再战是玩家的决策，别让自动引导反复送死
    done: s => !!s.army.last,
    view: s => {
      const v = armyView(s);
      if (v.rest > 0) return { text: `队伍休整 ${v.rest} 时`, progress: null, act: null, blocked: '', focus: { kind: 'building', b: 'barracks', idx: 0 } };
      return { text: '出征试炼', progress: null, act: { kind: 'armyTrial' }, blocked: '', focus: { kind: 'building', b: 'barracks', idx: 0 } };
    },
  },
  buildStage('woodshop', '木工房', 'woodshop'),
  orgStage('woodshopOrg', '木器坊开张', 'woodshop'),
  buildStage('weavery', '织坊', 'weavery'),
  orgStage('weaverOrg', '织坊开张', 'weaver'),
  buildStage('house6', '更多床位，更多移民', 'house', 6),
  buildStage('house8', '更多床位，更多移民', 'house', 8),
  {
    // 长线管家：没有"最后一章"，城市一直有下一件该做的事——扩床位、补仓、编军、盖没盖过的作坊
    id: 'steward',
    goal: '把城继续做大',
    done: () => false,
    view: (s, drift) => {
      const idle = idlePeople(s).length;
      const cmd = new Staffer(RECOMMENDED_JOBS).step(s, 0);
      if (cmd && idle > 0) return { text: `派工 ${idle}`, progress: null, act: { kind: 'staff' }, blocked: '', focus: null };
      if (!cmd && idle > 0 && anySeatCommand(s)) return { text: `补岗 ${idle}`, progress: null, act: { kind: 'staffAny' }, blocked: '', focus: null };
      const house = s.buildOrders.find(o => o.b === 'house' && o.kind === 'shell');
      if (house) return { text: '盖民居', progress: orderProgress(house), eta: orderEtaText(s, house, drift), act: null, blocked: '', focus: orderFocus(house) };
      // 一次只排一张单：长线管家不把施工队埋进几十张单里
      const first = s.buildOrders[0];
      if (first) return { text: `盖${BUILDINGS[first.b].name}·${currentPhase(first)}`, progress: orderProgress(first), eta: orderEtaText(s, first, drift), act: null, blocked: orderWaiting(first) ? '等料' : '', focus: orderFocus(first) };
      if (housingCap(s) - Object.keys(s.people).length < 4) {
        const side = pickSide(s);
        return { text: '盖民居', progress: null, act: { kind: 'build', b: 'house', side }, blocked: '', focus: { kind: 'plot', side } };
      }
      // 仓容紧：先加仓库
      if ((['basic', 'mat', 'prod'] as const).some(c => catRoom(s, c) < 40)) {
        const side = pickSide(s);
        if (!buildBlocked(s, 'shell', 'warehouse')) return { text: '盖仓库', progress: null, act: { kind: 'build', b: 'warehouse', side }, blocked: '', focus: { kind: 'plot', side } };
      }
      // 常备军：班不够就编，没武器就配，歇够了就打
      if (orgsOfTpl(s, 'army').length) {
        const v = armyView(s);
        if (squadsOf(s).length < 3 && v.canMuster) return { text: '扩班', progress: null, act: { kind: 'armyMuster' }, blocked: '', focus: { kind: 'building', b: 'barracks', idx: 0 } };
        // 伤兵不能配装：先让他们养伤，管家去干别的
        if (v.total > v.armed && v.injured === 0 && v.canEquip) return { text: '配装', progress: null, act: { kind: 'armyEquip' }, blocked: '', focus: { kind: 'building', b: 'barracks', idx: 0 } };
      }
      // 没盖过的作坊/设施按序补；都齐了就继续扩民居
      const nextB: BuildingId[] = ['pharmacy', 'woodshop', 'weavery', 'training_ground', 'office', 'lumber_camp', 'sawmill', 'forge', 'smelter', 'charcoal_kiln'];
      for (const b of nextB) {
        if (s.buildings[b].length) continue;
        const why = buildBlocked(s, 'shell', b);
        if (why) continue;
        const side = pickSide(s);
        return { text: `盖${BUILDINGS[b].name}`, progress: null, act: { kind: 'build', b, side }, blocked: '', focus: { kind: 'plot', side } };
      }
      // 城市饱和后按人口扩产：每 50 人加一座坊，产能跟着人口长
      const want = 1 + Math.floor(Object.keys(s.people).length / 50);
      for (const b of ['sawmill', 'forge', 'smelter', 'lumber_camp', 'warehouse'] as BuildingId[]) {
        if (s.buildings[b].length >= want) continue;
        const why = buildBlocked(s, 'shell', b);
        if (why) continue;
        const side = pickSide(s);
        return { text: `盖${BUILDINGS[b].name}`, progress: null, act: { kind: 'build', b, side }, blocked: '', focus: { kind: 'plot', side } };
      }
      // 还有闲人：加一座产房把人吃进去（不设上限，按需扩）
      if (idle >= 4) {
        for (const b of ['sawmill', 'forge', 'smelter', 'lumber_camp', 'warehouse'] as BuildingId[]) {
          const why = buildBlocked(s, 'shell', b);
          if (why) continue;
          const side = pickSide(s);
          return { text: `盖${BUILDINGS[b].name}·扩产`, progress: null, act: { kind: 'build', b, side }, blocked: '', focus: { kind: 'plot', side } };
        }
      }
      if (housingCap(s) - Object.keys(s.people).length < 4) {
        const side = pickSide(s);
        return { text: '盖民居', progress: null, act: { kind: 'build', b: 'house', side }, blocked: '', focus: { kind: 'plot', side } };
      }
      return { text: '城市在转', progress: null, act: null, blocked: '', focus: { kind: 'building', b: 'hall', idx: 0 } };
    },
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
    goal: '派人上工',
    text: idle > 0 ? `派工 ${idle}` : '派工',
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
    out.push({ id: 'staff', cls: 'info', text: idle > 0 ? `派工 ${idle}` : '派工', act: { kind: 'staff' }, focus: null });
  }
  for (const org of liveOrgs(s)) {
    if (org.hall) continue;
    const info = stallInfo(s, org);
    // 歇线不是毛病（产出够用了产线就停，等下游来取；料先让给施工也不是卡住）：全是这类的不提示，
    // 免得黄色警告常亮，玩家学会无视警告
    if (!info.length || info.every(i => QUIET.includes(i))) continue;
    // 刚成立还没派人的，交给"一键派工"
    if (cmd && info.every(i => i === '没人上工')) continue;
    // 先立组织、后建场所是引导的正常节奏：没工作场所的坊等下一步盖作坊，不亮黄条
    //（"无工作场所"在 QUIET 里；它与"没人上工"等并存时上面几条拦不住，这里整条略过）
    if (info.includes('无工作场所')) continue;
    out.push({ id: `stall:${org.id}`, cls: 'warn', text: `${org.name}·${info[0]}`, act: null, focus: stallFocus(s, org) });
  }
  // 引导走过了收货那一步之后，收货又被关掉：货堆在场地上进不了仓
  const off = INTAKE_ITEMS.filter(item => !s.intake[item]);
  if (off.length && firstHouseOrdered(s)) {
    out.push({ id: 'intake', cls: 'warn', text: '收货关', act: { kind: 'intake' }, focus: null });
  }
  // 仓库哪一类快满了就提示再盖一座（料装不进仓，全线停产）
  if ((['basic', 'mat', 'prod'] as const).some(c => catRoom(s, c) < 60) && !buildBlocked(s, 'shell', 'warehouse')) {
    out.push({ id: 'warehouse', cls: 'warn', text: '仓库快满', act: { kind: 'build', b: 'warehouse', side: pickSide(s) }, focus: null });
  }
  // "下一步"已经写着等料时，提示行不再逐单重复——一排同样的黄条只会把别的事挤没
  if (step?.blocked !== '等料') {
    for (const o of s.buildOrders) {
      const p = o.phases.find(x => x.waiting && !x.finished);
      if (!p) continue;
      out.push({ id: `wait:${o.b}:${o.idx}:${o.item}`, cls: 'warn', text: `${BUILDINGS[o.b].name}等料`, act: null, focus: orderFocus(o) });
    }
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
    case 'armyMuster':
      return muster(s);
    case 'armyEquip':
      return equipArmy(s);
    case 'armyTrial':
      return runTrial(s);
    case 'staffAny': {
      const cmd = anySeatCommand(s);
      return cmd ? dispatch(s, cmd) : ok;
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
