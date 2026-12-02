/* 战斗状态类型——一场战斗是一棵可 JSON 序列化的纯数据树（录像/战报/扫荡复算都靠它）。
   坐标：单位＝火柴人身高 H。x 沿战场（攻方在左、x 小），y 纵深带，z 离地高度。 */

import type { AttrKey, Gear } from '../state/types';
import type { ArmorId, BattleForm, OrderId, Personality, WeaponId } from './catalog';

export type Side = 0 | 1;

/** 入场中 / 待命 / 交战 / 传令 / 溃逃 / 有序撤退 / 阵亡 / 离场（人活着，但这一仗不在了） */
export type UnitState = 'enter' | 'ready' | 'fight' | 'runner' | 'routing' | 'retreating' | 'dead' | 'departed';
export type SquadState = 'fighting' | 'wavering' | 'routed' | 'gone';
export type EndReason = 'annihilation' | 'rout' | 'withdraw' | 'capture' | 'timeout' | 'mutual';
export type FxKind = 'hit' | 'crit' | 'block' | 'death' | 'order' | 'rout' | 'break';
export type LogKind =
  | 'start' | 'order' | 'leader_down' | 'commander_down' | 'rout' | 'rally' | 'gate' | 'capture' | 'fallback' | 'end';

/** 决斗目标的特殊值：城门 */
export const GATE = -2;

export interface FighterSpec {
  /** 城里的人（0＝不是城里的人，如敌兵） */
  pid: number;
  name: string;
  attr: Record<AttrKey, number>;
  gear?: Gear;
  /** 动员兵：没发兵器时拿的是手边的农具 */
  militia?: boolean;
  giant?: boolean;
  /** 开场血量占满血的比例（缺省 1）——带伤上阵用 */
  hpRatio?: number;
}

export interface SquadSpec {
  name?: string;
  members: FighterSpec[];
  /** 班长是 members 里的第几个 */
  leader: number;
}

export interface SideSpec {
  squads: SquadSpec[];
  /** 指挥官（缺省由指挥最高的班长兼任） */
  commander?: FighterSpec;
  personality?: Personality;
  defaultOrder?: OrderId;
}

export interface BattleSpec {
  seed: number;
  form: BattleForm;
  attacker: SideSpec;
  defender: SideSpec;
  timeLimit?: number;
  /** 各方是否由 AI 指挥官下号令（缺省：攻方等玩家指挥，守方 AI） */
  auto?: [boolean, boolean];
}

export interface Unit {
  id: number;
  pid: number;
  side: Side;
  squad: number;
  name: string;
  role: 'soldier' | 'leader' | 'commander';
  attr: Record<AttrKey, number>;
  weapon: WeaponId;
  ammo: number;
  shield: boolean;
  shieldHp: number;
  armor: ArmorId | null;
  armorHp: number;
  helm: boolean;
  giant: boolean;
  x: number;
  y: number;
  z: number;
  vx: number;
  vy: number;
  facing: 1 | -1;
  hp: number;
  hpMax: number;
  state: UnitState;
  /** 决斗锁定的目标（-1＝无；GATE＝砸城门） */
  target: number;
  /** 0 待机 / 1 前摇 / 2 收招；t＝本阶段已进行的时间 */
  atk: { phase: 0 | 1 | 2; t: number };
  /** 距离可以出手还剩多久 */
  cooldown: number;
  stun: number;
  stunImmune: number;
  /** 正在冲锋（吃长矛会被一击止冲） */
  charge: boolean;
  /** 站定了多久（秒）：端平的长矛靠它 */
  braced: number;
  /** 这一击是端平长矛的突刺，记着对方撞上来的速度（0＝不是突刺） */
  thrust: number;
  /** 班方阵里的槽位（相对班锚点） */
  slotX: number;
  slotY: number;
  /** 个体相位 [0,1)：决策节拍、伤害判定的去齐步化种子 */
  phase: number;
  thinkAt: number;
  /** 新号令的个人生效时刻（错开反应） */
  reactAt: number;
  /** 传令任务；viaCommander＝还没到指挥官跟前领令 */
  task: { squad: number; order: OrderId; viaCommander: boolean } | null;
  /** 本拍的目标点与是否跑步 */
  goalX: number;
  goalY: number;
  run: boolean;
  /** 本人现行的号令与它对应的班号令时刻（反应延迟用） */
  order: OrderId;
  orderSeenAt: number;
  /** 站在城墙上（近战够不着） */
  onWall: boolean;
  /** 战术避战：后退到什么时候 */
  backUntil: number;
  enterAt: number;
  kills: number;
  damage: number;
  /** 本拍实际速度（表现层据此定步频） */
  speedNow: number;
}

export interface Squad {
  id: number;
  side: Side;
  name: string;
  /** 全部成员的单位 id（含已阵亡的——结算要按人回账） */
  members: number[];
  leader: number;
  initial: number;
  deaths: number;
  /** 士气的永久分量（0~100，只随损失下降） */
  morale: number;
  /** 临时冲击（≤0，随时间恢复到 0） */
  shock: number;
  state: SquadState;
  order: OrderId;
  /** 班锚点：方阵中心 x，按号令移动 */
  anchorX: number;
  anchorGoal: number;
  anchorY: number;
  /** 被集结过一次（第二次溃逃就拉不回来） */
  rallied: boolean;
  orderAt: number;
  /** 开拔时刻：攻方的班到点才拔营，之前锚点不动、人在开拔线列队 */
  startAt: number;
}

export interface Messenger {
  unit: number;
  squad: number;
  order: OrderId;
  sentAt: number;
}

export interface SideState {
  index: Side;
  squads: number[];
  /** 指挥官的单位 id（-1＝没有） */
  commander: number;
  commanderDead: boolean;
  personality: Personality;
  /** 全军现行号令（最近一次下达的） */
  order: OrderId;
  /** 待传的号令（先进先出） */
  queue: { squad: number; order: OrderId }[];
  messengers: Messenger[];
  nextSendAt: number;
  lastOrderAt: number;
  /** 上次派人去集结溃兵的时刻 */
  lastRallyAt: number;
  nextThink: number;
  kills: number;
  arrowsShot: number;
  /** 自上次决策以来挨的箭数（决策后清零） */
  arrowHits: number;
  /** 被箭压制过：射不回去，守着就是活靶子——此后不再改回坚守，除非己方弓手反超 */
  pinned: boolean;
}

export interface Arrow {
  id: number;
  side: Side;
  /** 射箭的人（-1＝箭塔射的） */
  owner: number;
  x: number;
  y: number;
  z: number;
  vx: number;
  vy: number;
  vz: number;
  dmg: number;
  ttl: number;
}

export interface Obstacle {
  kind: 'chevaux' | 'wall' | 'gate' | 'tower' | 'house' | 'post';
  /** 左近角 x/y 与沿 x/y 的尺寸 */
  x: number;
  y: number;
  w: number;
  h: number;
  /** 高度（箭飞得比它高就过得去） */
  tall: number;
  hp: number;
  hpMax: number;
  broken: boolean;
  /** 指挥所：半径 */
  r: number;
}

export interface FxEvent {
  seq: number;
  kind: FxKind;
  x: number;
  y: number;
  z: number;
  t: number;
  side?: Side;
  text?: string;
  amount?: number;
}

export interface LogEvent {
  t: number;
  kind: LogKind;
  side?: Side;
  text: string;
}

export interface BattleState {
  seed: number;
  form: BattleForm;
  t: number;
  tick: number;
  dt: number;
  length: number;
  depth: number;
  timeLimit: number;
  units: Unit[];
  squads: Squad[];
  sides: [SideState, SideState];
  arrows: Arrow[];
  obstacles: Obstacle[];
  fx: FxEvent[];
  fxSeq: number;
  log: LogEvent[];
  /** 被玩家接管的单位（-1＝无） */
  controlled: number;
  /** 接管输入：归一化方向 */
  input: { dx: number; dy: number };
  /** 这一方的号令由 AI 指挥官下（扫荡与看海时双方都是；玩家亲自指挥时关掉） */
  auto: [boolean, boolean];
  /** 城镇：占领进度（秒） */
  capture: number;
  /** 城镇：守方退守到第几道街口 */
  fallback: number;
  /** 箭塔的下次放箭时刻 */
  towerAt: number;
  over: { winner: Side | -1; reason: EndReason } | null;
  nextArrow: number;
}

export interface UnitOutcome {
  unitId: number;
  pid: number;
  side: Side;
  name: string;
  outcome: 'alive' | 'dead' | 'departed';
  hp: number;
  hpMax: number;
  kills: number;
  ammo: number;
  shield: boolean;
  armor: ArmorId | null;
}

export interface BattleResult {
  winner: Side | -1;
  reason: EndReason;
  duration: number;
  outcomes: UnitOutcome[];
  log: LogEvent[];
  /** 双方的击杀数与射出的箭数 */
  stats: [{ kills: number; arrows: number }, { kills: number; arrows: number }];
}
