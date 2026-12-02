/* 火柴人骨架——比例、姿态通道、步态，以及角度→关节的解算。零绘制、零分配，可被城镇场景复用。
   比例参考正片 stick_rig 的 stickman_skeleton（腿≈身高一半、髋到颈≈三分之一），头放大到约六分之一身高，
   小尺寸（屏幕上 44px）下才认得出头与头盔。
   坐标：局部系 x 向前（面朝方向）、y 向上，原点在脚下的地面点；单位＝身高 H（头顶到脚底＝1）。
   角度口径：四肢从"竖直向下"量起、向前为正；躯干从"竖直向上"量起、向前倾为正；
           脚从"水平向前"量起、脚尖上翘为正；武器从"竖直向上"量起、向前倒为正。内部一律存弧度。 */

import type { WeaponId } from "../battleView";
import { TAU, clamp, lerp } from "../sketch";

/** 姿态通道表：一张姿态就是这 20 个数 */
export const CH = {
  hipX: 0, hipZ: 1, torso: 2, bend: 3, head: 4,
  armF: 5, elbF: 6, armN: 7, elbN: 8,
  legF: 9, kneeF: 10, footF: 11, legN: 12, kneeN: 13, footN: 14,
  wpn: 15, shield: 16, draw: 17, gripN: 18, grip2: 19,
} as const;
export type Channel = keyof typeof CH;
export const POSE_N = 20;
export type Pose = Float32Array;

/** 角度通道（源码里按度书写，编译成弧度） */
export const ANGLE_CH: ReadonlySet<string> = new Set([
  "torso", "bend", "head", "armF", "elbF", "armN", "elbN", "legF", "kneeF", "footF", "legN", "kneeN", "footN", "wpn",
]);

/** 骨长（H） */
export const RIG = {
  thigh: 0.235, shin: 0.235, torsoLo: 0.17, torsoHi: 0.15, neck: 0.025, headR: 0.085,
  uArm: 0.185, fArm: 0.165, toe: 0.085, heel: 0.035,
  /** 脚踝离地、脚掌线离地（线条有宽度，脚掌线比踝低一点） */
  ankleZ: 0.045, footZ: 0.015,
  standHip: 0.485, limbW: 0.066,
} as const;

/** 关节表：out[2*i]、out[2*i+1] 为该关节的局部 x、y */
export const J = {
  hip: 0, chest: 1, neck: 2, headC: 3, sh: 4,
  elbF: 5, handF: 6, elbN: 7, handN: 8,
  kneeF: 9, ankF: 10, toeF: 11, heelF: 12,
  kneeN: 13, ankN: 14, toeN: 15, heelN: 16,
} as const;
export const JN = 17;
/** 沸腾抖动缓冲的长度：关节偏移 2×JN ＋ 肢体中点摆幅 16 ＋ 头轮廓起伏 12（布局见 anim.ts 的 StickState.jit） */
export const JIT_N = 2 * JN + 16 + 12;

/** 双手握持时，远侧手在武器轴上离近侧手的距离（H） */
export const HAFT2: Record<WeaponId, number> = { sword: 0.16, spear: 0.24, bow: 0.2, tool: 0.17, fist: 0.1, giant_club: 0.3 };

const set2 = (out: Float32Array, i: number, x: number, y: number): void => {
  out[2 * i] = x;
  out[2 * i + 1] = y;
};

/** 二骨反向运动学：根 (sx,sy)、目标 (tx,ty)、两段长 l1/l2；中间关节落在 (px,py) 指向的那一侧。
 *  目标够不着时沿方向拉直。结果写进 out 的 iMid、iEnd 两个关节 */
export function ik(
  out: Float32Array, iMid: number, iEnd: number,
  sx: number, sy: number, tx: number, ty: number, l1: number, l2: number, px: number, py: number,
): void {
  let dx = tx - sx;
  let dy = ty - sy;
  let d = Math.hypot(dx, dy);
  if (d < 1e-6) {
    dx = 0;
    dy = -1;
    d = 1e-6;
  }
  const ux = dx / d;
  const uy = dy / d;
  const reach = clamp(d, Math.abs(l1 - l2) + 1e-3, l1 + l2 - 1e-3);
  const a = Math.acos(clamp((l1 * l1 + reach * reach - l2 * l2) / (2 * l1 * reach), -1, 1));
  const ca = Math.cos(a);
  const sa = Math.sin(a);
  // 中间关节的两个候选位置：把根→目标方向分别顺、逆时针转 a
  const c1x = ux * ca + uy * sa;
  const c1y = uy * ca - ux * sa;
  const c2x = ux * ca - uy * sa;
  const c2y = uy * ca + ux * sa;
  const first = c1x * px + c1y * py >= c2x * px + c2y * py;
  const cx = first ? c1x : c2x;
  const cy = first ? c1y : c2y;
  set2(out, iMid, sx + cx * l1, sy + cy * l1);
  set2(out, iEnd, sx + ux * reach, sy + uy * reach);
}

/** 由脚踝位置与脚掌朝向算脚尖、脚跟 */
function foot(out: Float32Array, iToe: number, iHeel: number, ax: number, az: number, ang: number): void {
  const c = Math.cos(ang);
  const s = Math.sin(ang);
  set2(out, iToe, ax + c * RIG.toe, az + s * RIG.toe - RIG.footZ);
  set2(out, iHeel, ax - c * RIG.heel, az - s * RIG.heel - RIG.footZ);
}

function legFk(out: Float32Array, iKnee: number, iAnk: number, iToe: number, iHeel: number, hx: number, hz: number, thigh: number, knee: number, ang: number): void {
  const kx = hx + Math.sin(thigh) * RIG.thigh;
  const kz = hz - Math.cos(thigh) * RIG.thigh;
  const a = thigh + knee;
  set2(out, iKnee, kx, kz);
  set2(out, iAnk, kx + Math.sin(a) * RIG.shin, kz - Math.cos(a) * RIG.shin);
  foot(out, iToe, iHeel, out[2 * iAnk], out[2 * iAnk + 1], ang);
}

/** 反解一条腿的三个角度：髋 (hx,hz)、脚踝目标 (tx,ty)。膝朝前。用于把"脚踩在哪"写进姿态关键帧 */
export function legIk(hx: number, hz: number, tx: number, ty: number): [number, number] {
  const { thigh, shin } = RIG;
  const dx = tx - hx;
  const dy = ty - hz;
  const d = clamp(Math.hypot(dx, dy), 1e-3, thigh + shin - 1e-3);
  const theta = Math.atan2(dx, -dy);
  const alpha = Math.acos(clamp((thigh * thigh + d * d - shin * shin) / (2 * thigh * d), -1, 1));
  const beta = Math.acos(clamp((shin * shin + d * d - thigh * thigh) / (2 * shin * d), -1, 1));
  return [theta + alpha, -(alpha + beta)];
}

// ───────────────────────── 步态 ─────────────────────────
// 走跑的腿不是关键帧，是按"脚钉在地上"算出来的：
// 支撑相里脚相对身体匀速后移、腾空相里脚划到前方——步相只随实际位移推进，所以脚不滑步。
// 一步长度 s 由速度定（走 0.34H、跑 0.75H），步频自然是 速度/步长。

export interface Gait {
  /** 步相（弧度）：π＝迈一步 */
  phase: number;
  /** 步态：0 走 1 跑 */
  g: number;
  /** 一步长度 */
  s: number;
  /** 触地时脚在身前 / 蹬离时脚在身后的距离 */
  af: number;
  ab: number;
  /** 每半步里腾空占的比例 */
  f: number;
  /** 摆动腿抬脚高度 */
  lift: number;
  /** 步态腿与片段腿的混合系数：1＝完全按步态；起步/停步时在 0~1 间过渡，避免腿一帧跳到半步姿势 */
  blend: number;
}

export function createGait(): Gait {
  return { phase: 0, g: 0, s: 0.34, af: 0.17, ab: 0.17, f: 0, lift: 0.05, blend: 0 };
}

const REACH = (RIG.thigh + RIG.shin) * 0.985;

/** 按步态值定步长与腿幅；over>1 是超速加长（传令兵 5.2H/秒） */
export function gaitParams(g: Gait, k: number, over = 1): void {
  g.g = k;
  g.s = lerp(0.34, 0.75, k) * over;
  g.af = lerp(0.17, 0.14, k);
  g.ab = lerp(0.17, 0.2, k);
  g.f = clamp((g.s - g.af - g.ab) / g.s, 0, 0.5);
  g.lift = lerp(0.05, 0.17, k);
}

/** 按速度（H/秒）定步长与步态。核心层里走 2.2、跑 3.6、传令 5.2 */
export function gaitFromSpeed(g: Gait, speed: number): void {
  gaitParams(g, clamp((speed - 0.9) / 2.5, 0, 1), 1 + Math.max(0, speed - 3.4) * 0.12);
}

/** 髋高随步相起伏：走＝支撑腿竖直时最高（ vault 过重心），跑＝支撑中期最低、腾空最高 */
export function gaitHipZ(g: Gait): number {
  const h1 = Math.sqrt(Math.max(0, REACH * REACH - g.af * g.af));
  const h2 = Math.sqrt(Math.max(0, REACH * REACH - g.ab * g.ab));
  const p = ((g.phase % Math.PI) + Math.PI) % Math.PI;
  const stance = Math.PI * (1 - g.f);
  if (p < stance) {
    const u = p / stance;
    const mid = lerp(REACH, Math.min(h1, h2) - 0.025, g.g);
    return lerp(h1, h2, u) + (mid - lerp(h1, h2, 0.5)) * Math.sin(Math.PI * u);
  }
  const u = (p - stance) / (Math.PI * g.f);
  return lerp(h2, h1, u) + 0.05 * g.g * 4 * u * (1 - u);
}

const FOOT = new Float32Array(3);

/** 某条腿在其步相 p 下的脚踝位置（相对身体原点）与脚掌朝向，写进 FOOT：[x, 抬高, 角度] */
function gaitFoot(g: Gait, p: number): void {
  const tw = ((p % TAU) + TAU) % TAU;
  const stance = Math.PI * (1 - g.f);
  if (tw < stance) {
    const u = tw / stance;
    FOOT[0] = g.af - (g.af + g.ab) * u;
    FOOT[1] = 0;
    FOOT[2] = 0;
    return;
  }
  const u = (tw - stance) / (Math.PI * g.f);
  const e = u - 0.12 * Math.sin(TAU * u);
  FOOT[0] = -g.ab + (g.af + g.ab) * e;
  FOOT[1] = g.lift * Math.sin(Math.PI * u) * (1 - 0.2 * u);
  FOOT[2] = -0.5 * Math.sin(Math.PI * u);
}

function gaitLeg(out: Float32Array, g: Gait, p: number, hx: number, hz: number, iKnee: number, iAnk: number, iToe: number, iHeel: number): void {
  gaitFoot(g, p);
  ik(out, iKnee, iAnk, hx, hz, FOOT[0], RIG.ankleZ + FOOT[1], RIG.thigh, RIG.shin, 1, 0);
  foot(out, iToe, iHeel, out[2 * iAnk], out[2 * iAnk + 1], FOOT[2]);
}

/** 走跑时按步态覆盖两条腿（髋高须已由调用方写进姿态） */
export function applyGaitLegs(p: Pose, g: Gait, out: Float32Array): void {
  const hx = p[CH.hipX];
  const hz = p[CH.hipZ];
  gaitLeg(out, g, g.phase, hx, hz, J.kneeN, J.ankN, J.toeN, J.heelN);
  gaitLeg(out, g, g.phase + Math.PI, hx, hz, J.kneeF, J.ankF, J.toeF, J.heelF);
}

// ───────────────────────── 解算 ─────────────────────────

const LEGS_TMP = new Float32Array(2 * (JN - J.kneeF));

/** 姿态 → 关节位置。gait 非空时两条腿走步态（姿态里的腿通道被忽略），髋高也随步相起伏。gait 非空时两条腿走步态（姿态里的腿通道被忽略）。
 *  武器耦合：grip2>0 时远侧手握在武器柄上（近侧手下方）；弓固定在远侧手，gripN>0 时近侧手扣在弦上。 */
export function solvePose(p: Pose, weapon: WeaponId, gait: Gait | null, out: Float32Array): void {
  const blend = gait ? gait.blend : 0;
  if (gait) p[CH.hipZ] = blend >= 1 ? gaitHipZ(gait) : lerp(p[CH.hipZ], gaitHipZ(gait), blend);
  const hipX = p[CH.hipX];
  const hipZ = p[CH.hipZ];
  set2(out, J.hip, hipX, hipZ);
  const t0 = p[CH.torso];
  const t1 = t0 + p[CH.bend];
  const th = t1 + p[CH.head];
  const chX = hipX + Math.sin(t0) * RIG.torsoLo;
  const chZ = hipZ + Math.cos(t0) * RIG.torsoLo;
  set2(out, J.chest, chX, chZ);
  const s1 = Math.sin(t1);
  const c1 = Math.cos(t1);
  set2(out, J.neck, chX + s1 * RIG.torsoHi, chZ + c1 * RIG.torsoHi);
  const shX = chX + s1 * RIG.torsoHi * 0.86;
  const shZ = chZ + c1 * RIG.torsoHi * 0.86;
  set2(out, J.sh, shX, shZ);
  const hr = RIG.neck + RIG.headR;
  set2(out, J.headC, out[2 * J.neck] + Math.sin(th) * hr, out[2 * J.neck + 1] + Math.cos(th) * hr);

  if (gait) {
    if (gait.blend >= 1) {
      applyGaitLegs(p, gait, out);
    } else {
      // 过渡期：片段腿（正向运动学）与步态腿各解一遍，按 blend 混合关节位置
      legFk(out, J.kneeF, J.ankF, J.toeF, J.heelF, hipX, hipZ, p[CH.legF], p[CH.kneeF], p[CH.footF]);
      legFk(out, J.kneeN, J.ankN, J.toeN, J.heelN, hipX, hipZ, p[CH.legN], p[CH.kneeN], p[CH.footN]);
      LEGS_TMP.set(out.subarray(2 * J.kneeF, 2 * JN));
      applyGaitLegs(p, gait, out);
      const k = gait.blend;
      for (let i = 0; i < LEGS_TMP.length; i++) {
        const o = 2 * J.kneeF + i;
        out[o] = LEGS_TMP[i] * (1 - k) + out[o] * k;
      }
    }
  } else {
    legFk(out, J.kneeF, J.ankF, J.toeF, J.heelF, hipX, hipZ, p[CH.legF], p[CH.kneeF], p[CH.footF]);
    legFk(out, J.kneeN, J.ankN, J.toeN, J.heelN, hipX, hipZ, p[CH.legN], p[CH.kneeN], p[CH.footN]);
  }

  armFk(out, J.elbF, shX, shZ, p[CH.armF], p[CH.elbF]);
  armFk(out, J.elbN, shX, shZ, p[CH.armN], p[CH.elbN]);

  if (weapon === "bow") {
    // 弓在远侧手；近侧手扣弦：弦被拉到离弓多远由 draw 定
    const aim = p[CH.wpn];
    const pull = 0.05 + 0.3 * p[CH.draw];
    blendIk(out, J.elbN, p[CH.gripN], shX, shZ, out[2 * J.handF] - Math.cos(aim) * pull, out[2 * J.handF + 1] - Math.sin(aim) * pull);
  } else if (p[CH.grip2] > 0.001) {
    const d = HAFT2[weapon];
    blendIk(out, J.elbF, p[CH.grip2], shX, shZ, out[2 * J.handN] - Math.sin(p[CH.wpn]) * d, out[2 * J.handN + 1] - Math.cos(p[CH.wpn]) * d);
  }
}

function armFk(out: Float32Array, iElb: number, sx: number, sy: number, upper: number, fore: number): void {
  const ex = sx + Math.sin(upper) * RIG.uArm;
  const ey = sy - Math.cos(upper) * RIG.uArm;
  set2(out, iElb, ex, ey);
  const a = upper + fore;
  set2(out, iElb + 1, ex + Math.sin(a) * RIG.fArm, ey - Math.cos(a) * RIG.fArm);
}

/** 把 iElb 起的手臂从当前正向运动学姿势平滑过渡到伸向 (tx,ty) 的反向运动学姿势（k=1 完全到位）。肘朝下后方 */
function blendIk(out: Float32Array, iElb: number, k: number, sx: number, sy: number, tx: number, ty: number): void {
  const ex = out[2 * iElb];
  const ey = out[2 * iElb + 1];
  const hx = out[2 * iElb + 2];
  const hy = out[2 * iElb + 3];
  ik(out, iElb, iElb + 1, sx, sy, tx, ty, RIG.uArm, RIG.fArm, -0.55, -0.83);
  out[2 * iElb] = ex + (out[2 * iElb] - ex) * k;
  out[2 * iElb + 1] = ey + (out[2 * iElb + 1] - ey) * k;
  out[2 * iElb + 2] = hx + (out[2 * iElb + 2] - hx) * k;
  out[2 * iElb + 3] = hy + (out[2 * iElb + 3] - hy) * k;
}
