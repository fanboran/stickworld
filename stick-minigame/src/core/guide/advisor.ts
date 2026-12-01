/* 开局引导——"下一步"只读状态，告诉玩家此刻该做的一件事，能一键照做的给出动作。
   路线：生产局 → 工程队 → 伐木队 → 运输队与收货 → 民居 → 农垦队 → 制造中心 → 锯木坊 → 采矿队 →
   锻造坊 → 第一把铁剑。先立组织、再给工作场所：伐木队没有伐木小屋也先伐木（小屋是后面的扩产）；
   锯木坊与锻造坊先在上级槽里成立，再盖坊装设备——组织与建筑独立，无建筑只是缺设备空转，不挡成立
   （01-组织系统 §2.5）。锻造坊的熔炉直接化铁矿出铁水，第一把剑不经过冶炼坊；炭窑与冶炼坊留给剑之后的
   铁锭建材线（图章墙的"四坊齐鸣/铁锭出炉"接着指路），不拿剑用不上的建筑占住新手引导。
   成立一个组织时，界面只说"成立伐木队"；它挂在哪条上级链上（生产局 → 采集中心 → 伐木队）由 applyAct 逐级补齐。
   它自己也是无头验证的对象：照着"下一步"一步步做，必须走到第一把铁剑（tests/guide.test.ts）。 */

import { BUILDINGS, CITY_W, type BuildingId } from '../catalog/buildings';
import { ORGS, type OrgTplId } from '../catalog/orgs';
import type { GameState, OrgRule } from '../state/types';
import type { Side } from '../api/types';
import { EPS } from '../util/math';
import { housingCap, liveOrgs, orgsOfTpl, resOf } from '../org/base';
import { idlePeople } from '../org/people';
import { QUIET, stallInfo } from '../org/queries';
import { buildBlocked } from '../sim/plan';
import { aboutHours } from '../sim/eta';
import { armyView, squadsOf } from '../sim/army';
import { RECOMMENDED_JOBS } from './jobs';
import { stallFocus } from './stall';
import { Staffer } from './staffing';
import { INTAKE_ITEMS } from './actions';
import { orgLink } from './links';
import { currentPhase, foundingEta, orderEtaText, orderFocus, orderProgress, orderWaiting, pickSide, type Drift } from './format';
import { pickExtendSide } from '../street';
import { layoutTips } from './layoutTips';
import { ruleTips } from './ruleTips';
import { STEWARD_STAGE } from './steward';
export { applyAct } from './actions';
export { chainOf, orgLink } from './links';
export type { Link } from './links';
export { pickSide } from './format';
export type { Drift } from './format';

export type Act =
  | { kind: 'ensureOrg'; tpl: OrgTplId }
  | { kind: 'build'; b: BuildingId; side: Side }
  | { kind: 'streetExtend'; side: 'left' | 'right' }
  | { kind: 'install'; b: BuildingId; idx: number; item: string }
  | { kind: 'intake' }
  | { kind: 'pullLead'; org: number; slot: string }
  | { kind: 'armyMuster' }
  | { kind: 'armyEquip' }
  | { kind: 'armyTrial'; site?: string }
  | { kind: 'worldAssault'; city: string }
  | { kind: 'orgUpgrade'; org: number }
  | { kind: 'orgExpand'; org: number }
  | { kind: 'orgRule'; org: number; index: number; rule: OrgRule }
  | { kind: 'marketTake' | 'marketDeliver'; id: number }
  | { kind: 'staff' }
  | { kind: 'staffAny' };

export type Focus =
  | { kind: 'plot'; side: Side }
  | { kind: 'building'; b: BuildingId; idx: number }
  /** first＝进组织页时把这支组织排到最前（从停摆提示点进来的） */
  | { kind: 'org'; id: number; first?: boolean }
  | { kind: 'hall' }
  /** 开建造菜单；给了 b 就把那张卡排到第一张（扩产） */
  | { kind: 'build'; b?: BuildingId }
  /** 直接切到管理页（委托备货看总览、查库存看仓库、攻城看地图） */
  | { kind: 'tab'; id: 'overview' | 'warehouse' | 'map' };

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

/** 一步此刻的样子：eta 可以不带（没得等就没话说） */
export type StageView = Omit<Step, 'id' | 'goal' | 'eta'> & { eta?: string };

export interface Stage {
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
    const side = pickSide(s, CITY_W[b]);
    const why = buildBlocked(s, 'shell', b, '', -1, side);
    if (why) {
      // 两翼街面都放不下：下一步改成拓街。否则自动玩家会反复点同一张排不进的单
      if (why.includes('街面满了')) return { text: '拓街', progress: null, act: { kind: 'streetExtend', side: pickExtendSide(s) }, blocked: '', focus: { kind: 'build' } };
      return { text: `${name}排不了`, progress: null, act: null, blocked: why, focus: { kind: 'plot', side } };
    }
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
  STEWARD_STAGE,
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
  // 布局类提示（仓库快满、街面满了）分在 layoutTips，判据与建造菜单同源；规则类（门口堆货）分在 ruleTips
  out.push(...layoutTips(s), ...ruleTips(s));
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
