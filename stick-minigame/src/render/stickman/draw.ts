/* 火柴人绘制——把一张姿态画成"手绘火柴人"。全程在火柴人的局部坐标里画（x 向前、y 向上、单位 H），
   每人只改一次变换（含镜像与缩放），画完还原；不 save/restore、不逐帧分配。
   身体三次绘制走同一串抖动点：
     ① 整条路径用宽一圈的浅色描边（只有剪影外缘露出来——"贴纸"感）
     ② 远侧手臂与腿用浅一档的体色描（分出前后）
     ③ 近侧肢体用体色描，同时把头填实
   手绘感来自"沸腾"：每个关节、每段肢体中点的偏移是确定性哈希，每 SKETCH.boil 秒重掷一次，
   其间保持不变；逐人错拍，全屏不会同时抖一下。 */

import type { PoseIn, StickState } from "./anim";
import { buildPose } from "./anim";
import { drawDroppedShield, drawShield, drawWeapon, shieldInFront } from "./gear";
import type { StickLook } from "./look";
import { drawOutfitBack, drawOutfitFront } from "./outfit";
import { J, JN, RIG, solvePose } from "./rig";
import { TAU, clamp, hash2, hash3, jitter } from "../sketch";
import { SKETCH } from "../tokens";

type Ctx = CanvasRenderingContext2D;

/** 肢体表：每段肢体的两端关节 */
const LIMB_A = new Int32Array([J.hip, J.chest, J.neck, J.sh, J.elbF, J.sh, J.elbN, J.hip, J.kneeF, J.heelF, J.ankF, J.hip, J.kneeN, J.heelN, J.ankN]);
const LIMB_B = new Int32Array([J.chest, J.neck, J.headC, J.elbF, J.handF, J.elbN, J.handN, J.kneeF, J.ankF, J.ankF, J.toeF, J.kneeN, J.ankN, J.ankN, J.toeN]);
const NLIMB = LIMB_A.length;
const LIMB_ALL = Int32Array.from({ length: NLIMB }, (_, i) => i);
/** 远侧：另一条手臂与腿（表里第 3~10 段） */
const LIMB_FAR = new Int32Array([3, 4, 7, 8, 9, 10]);
const LIMB_NEAR = new Int32Array([0, 1, 2, 5, 6, 11, 12, 13, 14]);

const HEAD_N = 12;
const COS = new Float32Array(HEAD_N);
const SIN = new Float32Array(HEAD_N);
for (let i = 0; i < HEAD_N; i++) {
  COS[i] = Math.cos((i / HEAD_N) * TAU);
  SIN[i] = Math.sin((i / HEAD_N) * TAU);
}

export interface StickDraw {
  /** 屏幕上的落脚点（逻辑像素） */
  x: number;
  y: number;
  /** 每 H 的逻辑像素 */
  scale: number;
  /** 上下文的像素比（基础变换用） */
  px: number;
  facing: 1 | -1;
  /** 整体透明度（尸体淡出） */
  alpha: number;
  /** 实时间（秒）：只驱动沸腾与飘带，不受倍速/暂停影响 */
  time: number;
  /** 逐人种子 */
  seed: number;
}

/** 重掷抖动缓冲。amp 已换算成局部单位（约 1 像素） */
function rejitter(st: StickState, tick: number, seed: number, amp: number): void {
  const jit = st.jit;
  const aj = amp * 0.55;
  for (let i = 0; i < JN; i++) {
    jit[2 * i] = jitter(hash3(seed, i, tick), aj);
    jit[2 * i + 1] = jitter(hash3(seed, i + 64, tick), aj);
  }
  const am = amp * 0.8;
  for (let i = 0; i < NLIMB; i++) jit[2 * JN + i] = jitter(hash3(seed, i + 128, tick), am);
  for (let i = 0; i < HEAD_N; i++) jit[2 * JN + NLIMB + i] = jitter(hash3(seed, i + 200, tick), 0.05);
  st.jitTick = tick;
}

/** 往当前路径加几段肢体：端点用关节抖动，中点沿法线摆动 */
function addLimbs(ctx: Ctx, j: Float32Array, jit: Float32Array, list: Int32Array): void {
  for (let n = 0; n < list.length; n++) {
    const k = list[n];
    const a = LIMB_A[k];
    const b = LIMB_B[k];
    const ax = j[2 * a] + jit[2 * a];
    const ay = j[2 * a + 1] + jit[2 * a + 1];
    const bx = j[2 * b] + jit[2 * b];
    const by = j[2 * b + 1] + jit[2 * b + 1];
    const dx = bx - ax;
    const dy = by - ay;
    const inv = 1 / (Math.hypot(dx, dy) || 1);
    const m = jit[2 * JN + k];
    ctx.moveTo(ax, ay);
    ctx.lineTo((ax + bx) / 2 - dy * inv * m, (ay + by) / 2 + dx * inv * m);
    ctx.lineTo(bx, by);
  }
}

function addHead(ctx: Ctx, j: Float32Array, jit: Float32Array): void {
  const i = J.headC;
  const cx = j[2 * i] + jit[2 * i];
  const cy = j[2 * i + 1] + jit[2 * i + 1];
  const base = 2 * JN + NLIMB;
  const r = RIG.headR;
  for (let k = 0; k < HEAD_N; k++) {
    const rr = r * (1 + jit[base + k]);
    const x = cx + COS[k] * rr;
    const y = cy + SIN[k] * rr;
    if (k === 0) ctx.moveTo(x, y);
    else ctx.lineTo(x, y);
  }
  ctx.closePath();
}

/** 画一个火柴人：采样姿态 → 解算关节 → 设变换 → 分层绘制 */
export function drawStickman(ctx: Ctx, st: StickState, look: StickLook, pose: PoseIn, d: StickDraw): void {
  const gait = buildPose(st, pose);
  solvePose(st.pose, look.weapon, gait, st.joints);
  const j = st.joints;
  const jit = st.jit;
  const { scale, px } = d;

  ctx.setTransform(px * scale * d.facing, 0, 0, -px * scale, px * d.x, px * d.y);
  ctx.globalAlpha = d.alpha < 1 ? d.alpha : 1;
  ctx.lineCap = "round";
  ctx.lineJoin = "round";

  // 沸腾拍号：逐人错开 hash2(seed) 拍
  const tick = Math.floor(d.time / SKETCH.boil + hash2(d.seed, 5));
  if (tick !== st.jitTick) rejitter(st, tick, d.seed, clamp(scale / 44, 0.75, 1.5) / scale);

  const hit = look.flash > 0.5;
  const body = hit ? look.bodyHit : look.body;
  const bodyFar = hit ? look.bodyFarHit : look.bodyFar;
  const w = Math.max(RIG.limbW, 2.3 / scale);
  const rim = clamp(scale * 0.02, 0.75, 1.5) / scale;
  const minW = 1.1 / scale;

  // 倒地过半后盾脱手摊在地上（见 drawDroppedShield）
  const downed = pose.anim === "die" && pose.t > 0.6;
  drawOutfitBack(ctx, st, look, d.time, d.seed, minW);
  if (look.shield) {
    if (downed) drawDroppedShield(ctx, minW);
    else if (!shieldInFront(st.pose)) drawShield(ctx, st, minW);
  }

  ctx.beginPath();
  addLimbs(ctx, j, jit, LIMB_ALL);
  addHead(ctx, j, jit);
  if (look.weapon === "fist") {
    // 徒手：两只拳头画成小圆，一眼看得出是赤手
    const r = 0.032;
    ctx.moveTo(j[2 * J.handF] + r, j[2 * J.handF + 1]);
    ctx.arc(j[2 * J.handF], j[2 * J.handF + 1], r, 0, TAU);
    ctx.moveTo(j[2 * J.handN] + r, j[2 * J.handN + 1]);
    ctx.arc(j[2 * J.handN], j[2 * J.handN + 1], r, 0, TAU);
  }
  ctx.lineWidth = w + rim * 2;
  ctx.strokeStyle = hit ? look.outlineHit : look.outline;
  ctx.stroke();
  ctx.fillStyle = body;
  ctx.fill();

  ctx.beginPath();
  addLimbs(ctx, j, jit, LIMB_FAR);
  ctx.lineWidth = w;
  ctx.strokeStyle = bodyFar;
  ctx.stroke();

  ctx.beginPath();
  addLimbs(ctx, j, jit, LIMB_NEAR);
  ctx.strokeStyle = body;
  ctx.stroke();

  drawOutfitFront(ctx, st, look, d.time, d.seed, minW);
  drawWeapon(ctx, st, look, minW);
  if (look.shield && !downed && shieldInFront(st.pose)) drawShield(ctx, st, minW);

  ctx.setTransform(px, 0, 0, px, 0, 0);
  ctx.globalAlpha = 1;
}
