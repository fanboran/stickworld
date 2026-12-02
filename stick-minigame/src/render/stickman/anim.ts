/* 姿态采样——把"动作名 + 进度 + 速度 + 位移"变成一张姿态。每个火柴人一份 StickState（步相、上一帧位置、姿态缓冲）。
   步相只随实际位移推进：位移÷步长×π。这样脚钉在地上、不滑步，步频自然是 速度÷步长。
   走不动（位移为 0）时腿停在当前步相上，等再走起来接着迈——不做原地踏步。 */

import type { AnimName, WeaponId } from "../battleView";
import { TAU, approach, hash2, lerp } from "../sketch";
import { ROUT_POSE, STANCE_POSE, clipFor, sampleClip } from "./clips";
import { CH, JIT_N, JN, POSE_N, createGait, gaitParams, type Gait, type Pose } from "./rig";
import { SWING } from "./stances";

const DEG = Math.PI / 180;

export interface StickState {
  gait: Gait;
  /** 步态值的平滑结果（0 走 1 跑） */
  g: number;
  /** 采样缓冲：buildPose 写、solvePose 读 */
  pose: Pose;
  /** 关节位置（solvePose 的输出，绘制的输入） */
  joints: Float32Array;
  /** 沸腾抖动缓冲：关节偏移(2×JN) → 肢体中点摆幅(16) → 头轮廓起伏(12)。每 SKETCH.boil 秒重掷一次，其间复用 */
  jit: Float32Array;
  /** 上次重掷时的沸腾拍号 */
  jitTick: number;
  lastX: number;
  lastFacing: number;
  seen: boolean;
}

export function createStickState(seed = 0): StickState {
  const gait = createGait();
  // 初相错开：同一排的人不会齐步走
  gait.phase = hash2(seed, 3) * TAU;
  return {
    gait, g: 0, pose: new Float32Array(POSE_N), joints: new Float32Array(2 * JN), jit: new Float32Array(JIT_N), jitTick: -1,
    lastX: 0, lastFacing: 1, seen: false,
  };
}

export interface PoseIn {
  anim: AnimName;
  /** 动作进度 0~1 */
  t: number;
  weapon: WeaponId;
  shield: boolean;
  /** 当前速度（H/秒） */
  speed: number;
  /** 世界 x（用来算位移） */
  wx: number;
  facing: 1 | -1;
  /** 距上一帧的秒数 */
  dt: number;
  /** 射箭仰角（弧度，正＝向上） */
  aim: number;
  /** 直接指定步相（弧度）：动作表逐相展示走跑循环时用。给了就不再按位移推进 */
  phase?: number;
}

/** 是否走步态（腿由位移算，而不是片段） */
function isLocomotion(anim: AnimName): boolean {
  return anim === "walk" || anim === "run" || anim === "rout";
}

/** 按速度定步态值：跑步类动作（跑、溃逃）不低于 0.7，看着才像跑 */
function gaitOf(anim: AnimName, v: number): number {
  let target = Math.min(1, Math.max(0, (v - 0.9) / 2.5));
  if (anim !== "walk") target = Math.max(target, 0.7);
  return target;
}

/** 推进步相与步态值。速度没给时用位移÷时间估 */
function advance(st: StickState, sp: PoseIn): void {
  const g = st.gait;
  // 首次见到、转身、被瞬移、切后台回来：只对位不推进
  const fresh = !st.seen || sp.facing !== st.lastFacing || Math.abs(sp.wx - st.lastX) > 2 || !(sp.dt > 0) || sp.dt > 0.5;
  const dx = fresh ? 0 : (sp.wx - st.lastX) * sp.facing;
  const v = sp.speed > 0.05 ? sp.speed : fresh ? 0 : Math.abs(dx) / sp.dt;
  st.lastX = sp.wx;
  st.lastFacing = sp.facing;
  st.seen = true;
  const k = approach(sp.dt, 10);
  if (isLocomotion(sp.anim)) {
    const target = gaitOf(sp.anim, v);
    st.g = fresh ? target : st.g + (target - st.g) * k;
    gaitParams(g, st.g, 1 + Math.max(0, v - 3.4) * 0.12);
    if (Math.abs(dx) > 1e-5) g.phase += (dx / g.s) * Math.PI;
    g.blend = fresh ? 1 : g.blend + (1 - g.blend) * approach(sp.dt, 16);
  } else {
    g.blend *= 1 - approach(sp.dt, 16);
  }
}

/** 定相：不推进，直接摆到指定步相 */
function pinPhase(st: StickState, sp: PoseIn): void {
  st.g = gaitOf(sp.anim, sp.speed);
  gaitParams(st.gait, st.g, 1 + Math.max(0, sp.speed - 3.4) * 0.12);
  st.gait.phase = sp.phase ?? 0;
  st.gait.blend = 1;
  // 下一次正常调用要重新对位
  st.seen = false;
}

/** 待机：持械姿势 + 呼吸（髋随吐气微沉、背微驼、头微点）+ 重心微移 */
function idlePose(base: Pose, t: number, out: Pose): void {
  out.set(base);
  const b = 0.5 - 0.5 * Math.cos(t * TAU);
  out[CH.hipZ] -= 0.007 * b;
  out[CH.bend] += 3.5 * b * DEG;
  out[CH.head] += 3 * b * DEG;
  out[CH.torso] += 1.5 * b * DEG;
  out[CH.hipX] += Math.sin(t * TAU) * 0.006;
}

/** 走跑：持械姿势按步态值在走/跑两档间混合，再叠摆臂。腿交给步态 */
function locomotion(st: StickState, sp: PoseIn, out: Pose): void {
  const stp = STANCE_POSE[sp.weapon];
  const g = st.gait;
  for (let c = 0; c < POSE_N; c++) out[c] = stp.walk[c] + (stp.run[c] - stp.walk[c]) * g.g;
  const c0 = Math.cos(g.phase);
  const sw = SWING[sp.weapon];
  const freeF = !sp.shield && sp.weapon !== "bow" && out[CH.grip2] <= 0.5;
  const freeN = sp.weapon === "fist" || sp.weapon === "bow";
  if (freeF) {
    out[CH.armF] += lerp(sw[0], sw[1], g.g) * DEG * c0;
    out[CH.elbF] += 0.3 * g.g * Math.max(0, c0);
  }
  if (freeN) {
    out[CH.armN] -= lerp(sw[2], sw[3], g.g) * DEG * c0;
    out[CH.elbN] += 0.3 * g.g * Math.max(0, -c0);
  }
  if (sp.shield && sp.weapon !== "bow") {
    // 盾挎在远侧小臂上，行军时垂在体侧
    out[CH.armF] = 14 * DEG;
    out[CH.elbF] = 25 * DEG;
    out[CH.shield] = 0.15;
  }
}

/** 采样出姿态（写进 st.pose）。返回非空表示腿走步态（solvePose 要带上） */
export function buildPose(st: StickState, sp: PoseIn): Gait | null {
  if (sp.phase !== undefined) pinPhase(st, sp);
  else advance(st, sp);
  const p = st.pose;
  const w = sp.weapon;
  switch (sp.anim) {
    case "idle":
      idlePose(STANCE_POSE[w].idle, sp.t, p);
      return null;
    case "walk":
    case "run":
      locomotion(st, sp, p);
      return st.gait;
    case "rout":
      p.set(ROUT_POSE[w]);
      return st.gait;
    default: {
      const c = clipFor(sp.anim, w, sp.shield);
      if (!c) {
        idlePose(STANCE_POSE[w].idle, sp.t, p);
        return null;
      }
      sampleClip(c, sp.t, p);
      if (sp.anim === "shoot") {
        // 持弓臂沿瞄准线伸直，略沉一点肘
        p[CH.armF] = Math.PI / 2 - sp.aim - 0.14;
        p[CH.elbF] = 0.16;
        p[CH.wpn] = sp.aim;
      }
      return null;
    }
  }
}
