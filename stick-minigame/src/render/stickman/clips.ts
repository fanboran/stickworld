/* 动作片段——除走跑（步态程序生成，见 rig.ts）与待机（呼吸程序生成，见 anim.ts）之外的全部动作：
   攻击（按武器）、射箭、举盾、受击、倒地。每个片段是一串关键帧姿势，采样时按段缓动插值。
   命中帧统一摆在 t≈0.32：核心层的出手节奏是"冷却计时为权威、动画可被截断"，各武器的命中时点都落在
   前摇约占三分之一处——片段照这个口径摆：前摇扬起、0.32 前后砸到命中姿势、随后顺势收招回位。
   缓动：'s' 平滑（蓄力）、'i' 三次方加速（越靠近命中帧越快）、'o' 减速（命中后的顺势）。 */

import type { AnimName, WeaponId } from "../battleView";
import { ANGLE_CH, CH, POSE_N, RIG, legIk, type Channel, type Pose } from "./rig";
import { STANCE, type PV } from "./stances";

export type Ease = "l" | "s" | "i" | "o";
export interface Key {
  t: number;
  p: PV;
  /** 从本帧到下一帧的缓动 */
  e?: Ease;
}

interface Clip {
  n: number;
  t: Float32Array;
  /** n 行 × POSE_N 列 */
  v: Float32Array;
  e: Uint8Array;
}

const DEG = Math.PI / 180;
const CH_LIST = Object.keys(CH) as Channel[];
const EASE_CODE: Record<Ease, number> = { l: 0, s: 1, i: 2, o: 3 };

const LEGS_BRACE: PV = { hipX: 0.01, hipZ: 0.462, footNIK: [0.19, 0], footFIK: [-0.15, 0] };
const LEGS_LUNGE: PV = { hipX: 0.06, hipZ: 0.4, footNIK: [0.36, 0], footFIK: [-0.24, 0] };
const LEGS_ARCHER: PV = { hipZ: 0.468, footNIK: [0.2, 0], footFIK: [-0.2, 0] };

function ease(u: number, e: number): number {
  if (e === 2) return u * u * u;
  if (e === 3) return 1 - (1 - u) * (1 - u);
  if (e === 1) return u * u * (3 - 2 * u);
  return u;
}

const IK_FEET = [
  ["footNIK", CH.legN, CH.kneeN, CH.footN],
  ["footFIK", CH.legF, CH.kneeF, CH.footF],
] as const;

/** 基底姿势叠上一份书写 → 姿态数组；脚踩点反解成关节角 */
function build(base: PV, over: PV | undefined): Pose {
  const p = new Float32Array(POSE_N);
  for (let i = 0; i < POSE_N; i++) {
    const k = CH_LIST[i];
    const v = over && over[k] !== undefined ? over[k] : base[k];
    p[i] = v === undefined ? 0 : ANGLE_CH.has(k) ? v * DEG : v;
  }
  for (const [name, iLeg, iKnee, iFoot] of IK_FEET) {
    const tgt = (over ?? base)[name];
    if (!tgt) continue;
    const [a, b] = legIk(p[CH.hipX], p[CH.hipZ], tgt[0], RIG.ankleZ + tgt[1]);
    p[iLeg] = a;
    p[iKnee] = b;
    p[iFoot] = tgt[1] > 0.02 ? 0.3 : 0;
  }
  return p;
}

function compile(keys: Key[], base: PV): Clip {
  const rows: Pose[] = [];
  const ts: number[] = [];
  const es: number[] = [];
  keys.forEach((k, i) => {
    if (i === 0 && k.t > 0) {
      rows.push(build(base, undefined));
      ts.push(0);
      es.push(EASE_CODE[k.e ?? "s"]);
    }
    rows.push(build(base, k.p));
    ts.push(k.t);
    es.push(EASE_CODE[k.e ?? "s"]);
  });
  if (ts[ts.length - 1] < 1) {
    rows.push(rows[rows.length - 1]);
    ts.push(1);
    es.push(0);
  }
  const n = rows.length;
  const v = new Float32Array(n * POSE_N);
  rows.forEach((r, i) => v.set(r, i * POSE_N));
  return { n, t: Float32Array.from(ts), v, e: Uint8Array.from(es) };
}

/** 采样：t∈[0,1] 的姿势写进 out */
export function sampleClip(c: Clip, t: number, out: Pose): void {
  const last = c.n - 1;
  let i = 0;
  while (i < last - 1 && t >= c.t[i + 1]) i++;
  const span = c.t[i + 1] - c.t[i];
  const u = span > 1e-6 ? ease(Math.min(1, Math.max(0, (t - c.t[i]) / span)), c.e[i]) : 0;
  const a = i * POSE_N;
  const b = a + POSE_N;
  for (let k = 0; k < POSE_N; k++) out[k] = c.v[a + k] + (c.v[b + k] - c.v[a + k]) * u;
}

/** 顶点停顿：与上一帧同一姿势，下一帧从这里加速出发 */
const HOLD = (t: number, p: PV): Key => ({ t, p, e: "i" });

const RAISE_TOOL: PV = { hipZ: 0.485, footNIK: [0.12, 0], footFIK: [-0.14, 0], torso: -10, bend: -10, head: -8, armN: 150, elbN: 55, wpn: -32, grip2: 1 };
const RAISE_CLUB: PV = { hipX: -0.04, hipZ: 0.485, footNIK: [0.12, 0], footFIK: [-0.14, 0], torso: -14, bend: -10, head: -10, armN: 160, elbN: 25, wpn: -14, grip2: 1 };
const COIL_SPEAR: PV = { hipX: -0.05, hipZ: 0.462, footNIK: [0.1, 0], footFIK: [-0.18, 0], torso: -6, bend: -4, armN: 14, elbN: 82, wpn: 80 };
const DRAWN: PV = { torso: -4, bend: -2, head: 6, draw: 1, gripN: 1 };

const ATTACK: Record<WeaponId, Key[]> = {
  // 剑：扬剑后引 → 斜劈 → 顺势收剑
  sword: [
    { t: 0, p: {}, e: "s" },
    { t: 0.2, p: { ...LEGS_BRACE, hipX: -0.05, torso: -10, bend: -12, head: -5, armN: 150, elbN: 45, wpn: -40, armF: 20, elbF: 60 }, e: "i" },
    { t: 0.32, p: { ...LEGS_LUNGE, torso: 20, bend: 11, head: 8, armN: 88, elbN: 4, wpn: 128, armF: -25, elbF: 35 }, e: "o" },
    { t: 0.5, p: { ...LEGS_LUNGE, torso: 17, bend: 9, head: 7, armN: 62, elbN: 8, wpn: 205, armF: -15, elbF: 30 }, e: "s" },
    { t: 1, p: {} },
  ],
  // 矛：后坐蓄力 → 停顿 → 突刺到底 → 收
  spear: [
    { t: 0, p: {}, e: "s" },
    { t: 0.18, p: COIL_SPEAR, e: "s" },
    HOLD(0.27, COIL_SPEAR),
    { t: 0.34, p: { ...LEGS_LUNGE, torso: 18, bend: 10, head: 8, armN: 86, elbN: 2, wpn: 88 }, e: "o" },
    { t: 0.55, p: { ...LEGS_LUNGE, hipZ: 0.415, torso: 13, bend: 8, head: 5, armN: 78, elbN: 8, wpn: 86 }, e: "s" },
    { t: 1, p: {} },
  ],
  // 农具：双手举过头顶 → 劈下
  tool: [
    { t: 0, p: {}, e: "s" },
    { t: 0.2, p: RAISE_TOOL, e: "i" },
    HOLD(0.28, RAISE_TOOL),
    { t: 0.35, p: { ...LEGS_LUNGE, torso: 30, bend: 18, head: 14, armN: 92, elbN: 2, wpn: 152, grip2: 1 }, e: "o" },
    { t: 0.56, p: { ...LEGS_LUNGE, torso: 26, bend: 14, head: 11, armN: 80, elbN: 6, wpn: 162, grip2: 1 }, e: "s" },
    { t: 1, p: {} },
  ],
  // 拳（弓手没箭时的肉搏同此）：后拉 → 直拳 → 收
  fist: [
    { t: 0, p: {}, e: "s" },
    { t: 0.15, p: { hipX: -0.02, torso: -4, bend: -4, armN: -25, elbN: 112 }, e: "i" },
    { t: 0.28, p: { ...LEGS_BRACE, hipX: 0.06, torso: 14, bend: 8, head: 6, armN: 90, elbN: 0, armF: 20, elbF: 110 }, e: "o" },
    { t: 0.5, p: { torso: 6, bend: 4, armN: 55, elbN: 70 }, e: "s" },
    { t: 1, p: {} },
  ],
  // 巨人木桩：双手高举 → 砸到地上 → 慢慢拔起来
  giant_club: [
    { t: 0, p: {}, e: "s" },
    { t: 0.2, p: RAISE_CLUB, e: "i" },
    HOLD(0.3, RAISE_CLUB),
    { t: 0.38, p: { ...LEGS_LUNGE, torso: 32, bend: 22, head: 16, armN: 80, elbN: 2, wpn: 141, grip2: 1 }, e: "o" },
    { t: 0.66, p: { ...LEGS_LUNGE, hipZ: 0.39, torso: 28, bend: 18, head: 12, armN: 78, elbN: 2, wpn: 144, grip2: 1 }, e: "s" },
    { t: 1, p: {} },
  ],
  bow: [],
};
ATTACK.bow = ATTACK.fist;

// 射箭：抬弓 → 拉满 → 瞄准停顿 → 撒放 → 回手取箭。远臂由瞄准仰角决定（anim.ts 覆盖），此处不写
const SHOOT: Key[] = [
  { t: 0, p: { ...LEGS_ARCHER, torso: 2, bend: 0, head: 0, draw: 0, gripN: 1, shield: 0 }, e: "s" },
  { t: 0.55, p: DRAWN, e: "s" },
  { t: 0.62, p: DRAWN, e: "l" },
  { t: 0.66, p: { torso: -2, head: 4, draw: 0, gripN: 0, armN: -35, elbN: 105 }, e: "o" },
  { t: 0.82, p: { torso: 6, bend: 6, head: 10, draw: 0, gripN: 0, armN: 25, elbN: 115 }, e: "s" },
  { t: 1, p: { torso: 2, bend: 0, head: 0, draw: 0, gripN: 1 } },
];

// 举盾：缩在盾后，兵器手收在腰后
const BLOCK_SHIELD: Key[] = [
  { t: 0, p: { hipX: -0.01, hipZ: 0.452, footNIK: [0.2, 0], footFIK: [-0.2, 0], torso: 10, bend: 12, head: 16, armF: 86, elbF: 96, shield: 1, grip2: 0, armN: 12, elbN: 84, wpn: 30 } },
];
// 没盾可举时：交叉小臂护脸
const BLOCK_BARE: Key[] = [
  { t: 0, p: { hipX: -0.02, hipZ: 0.44, footNIK: [0.16, 0], footFIK: [-0.16, 0], torso: 12, bend: 16, head: 18, armN: 95, elbN: 95, armF: 85, elbF: 110, wpn: 20, grip2: 0, shield: 0 } },
];

// 受击：上身后仰、头后甩、前脚尖翘起，再回到戒备
const HIT: Key[] = [
  { t: 0, p: {}, e: "o" },
  { t: 0.28, p: { hipX: -0.08, hipZ: 0.468, footNIK: [0.04, 0.03], footFIK: [-0.16, 0], torso: -20, bend: -12, head: -26, armN: 110, elbN: 35, armF: -45, elbF: 35, shield: 0.2, wpn: 60 }, e: "o" },
  { t: 1, p: {}, e: "s" },
];

// 倒地：膝盖一软 → 向后倒 → 着地微微一顿 → 摊平（兵器脱手横在地上）。之后保持末帧，淡出交给场景层
const LIE: PV = { hipX: -0.44, hipZ: 0.068, torso: -90, bend: 0, head: 10, armN: -88, elbN: 18, armF: -100, elbF: 30, wpn: -95, grip2: 0, shield: 0, legN: 96, kneeN: -20, footN: 50, legF: 108, kneeF: -46, footF: 30 };
const DIE: Key[] = [
  { t: 0, p: { torso: -16, bend: -10, head: -22, armN: 100, elbN: 40, armF: -40, elbF: 30 }, e: "o" },
  { t: 0.2, p: { hipX: -0.05, hipZ: 0.3, footNIK: [0.1, 0], footFIK: [-0.12, 0], torso: -16, bend: -8, head: -28, armN: 135, elbN: 25, armF: -70, elbF: 20, wpn: 20 }, e: "o" },
  { t: 0.5, p: { hipX: -0.24, hipZ: 0.235, footNIK: [0.05, 0], footFIK: [-0.02, 0], torso: -58, bend: -10, head: -18, armN: 160, elbN: 15, armF: 150, elbF: 25, wpn: -40, grip2: 0 }, e: "i" },
  { t: 0.78, p: { ...LIE, hipX: -0.42, hipZ: 0.085, torso: -86, head: 6, legN: 88, kneeN: -14, footN: 36, legF: 100, kneeF: -36 }, e: "o" },
  { t: 1, p: LIE },
];

/** 溃逃的上半身：双手抱头、埋头弓背。腿走跑步态 */
export const ROUT: PV = { torso: 16, bend: 14, head: 26, armN: 150, elbN: 122, armF: 148, elbF: 112, wpn: -60, shield: 0.1, grip2: 0, draw: 0 };

const WEAPONS = Object.keys(STANCE) as WeaponId[];
const perWeapon = <T,>(make: (w: WeaponId) => T): Record<WeaponId, T> =>
  Object.fromEntries(WEAPONS.map(w => [w, make(w)])) as Record<WeaponId, T>;

/** 各武器的三种持械姿势（已编译） */
export const STANCE_POSE = perWeapon(w => ({
  idle: build(STANCE[w].idle, undefined),
  walk: build(STANCE[w].walk, undefined),
  run: build(STANCE[w].run, undefined),
}));

/** 各武器的溃逃姿势（已编译） */
export const ROUT_POSE = perWeapon(w => build(STANCE[w].idle, ROUT));

const cache = new Map<string, Clip>();

/** 取片段；走跑/待机/溃逃由程序生成，返回 null */
export function clipFor(anim: AnimName, weapon: WeaponId, shield: boolean): Clip | null {
  let keys: Key[] | null = null;
  if (anim === "attack") keys = ATTACK[weapon];
  else if (anim === "shoot") keys = SHOOT;
  else if (anim === "block") keys = shield ? BLOCK_SHIELD : BLOCK_BARE;
  else if (anim === "hit") keys = HIT;
  else if (anim === "die") keys = DIE;
  if (!keys) return null;
  const id = `${anim}:${weapon}:${shield ? 1 : 0}`;
  let c = cache.get(id);
  if (!c) {
    c = compile(keys, STANCE[weapon].idle);
    cache.set(id, c);
  }
  return c;
}
