/* 街上的人与特效——小人用渲染底座的火柴人：干活姿态接"抡工具"的动作片段，走动按实际位移迈步（脚钉在地上、不滑步）。
   头带是所属组织的颜色，待业的不戴；肩上有货的画一个包袱。
   特效是跳字、光环、尘土、火花与烟——视图给位置、色调与寿命，这里只管画。 */

import { createStickState, type PoseIn, type StickState } from '@/render/stickman/anim';
import { createLook, type StickLook } from '@/render/stickman/look';
import { drawStickman } from '@/render/stickman/draw';
import { J } from '@/render/stickman/rig';
import { clamp } from '@/render/sketch';
import type { TownAgent, TownFx } from '@/view/contracts';
import { inkText } from './sceneText';
import { TAU, type Ctx } from './sceneDraw';
import type { Painter } from './townBackdrop';

/** 一个小人的绘制状态：动作采样器、外观、上一帧的位置（算步速用） */
export interface Unit {
  st: StickState;
  look: StickLook;
  lx: number;
  ly: number;
}

/** 小人在屏幕上的落点（点选用） */
export interface AgentRect {
  id: number;
  x: number;
  y: number;
  /** 一人高的像素 */
  r: number;
}

/** 街上小人的视觉比例：在骨架基准（1H＝一人高）上整体放大一成二，街面上认得出人；脚底锚点不动 */
const BODY_SCALE = 1.12;
/** 干活姿态 → 每秒抡几下 */
const WORK_RATE: Partial<Record<TownAgent['pose'], number>> = { chop: 0.9, mine: 0.9, hoe: 1.1, hammer: 1.8, saw: 3, forge: 1.6 };
const FX_COLOR = { good: '#8be07a', warn: '#ffd24d', bad: '#ff7a6e', plain: '#fbf4e4' } as const;

/** 这个姿态算不算在干活（镜头找活动中心用） */
export const isWork = (pose: TownAgent['pose']): boolean => pose in WORK_RATE;

/** 按衣服色相调出头带色：一个组织一种颜色，街上认得出谁是谁的人 */
const bandOf = (hue: number): string => `hsl(${Math.round(hue)} 72% 58%)`;

export function newUnit(a: TownAgent): Unit {
  const look = createLook(0);
  look.accent = bandOf(a.hue);
  return { st: createStickState(a.id), look, lx: a.x, ly: a.y };
}

/** 画一个小人：影子、火柴人、肩上的货。离屏的不画，但位置照记。q 是调用方复用的姿态入参 */
export function drawAgent(p: Painter, a: TownAgent, u: Unit, dt: number, dpr: number, q: PoseIn): AgentRect | null {
  const speed = dt > 0 ? Math.hypot(a.x - u.lx, a.y - u.ly) / dt : 0;
  u.lx = a.x;
  u.ly = a.y;
  const sx = p.x(a.x);
  const out: AgentRect = { id: a.id, x: sx, y: 0, r: 0 };
  if (sx < -40 * p.k || sx > p.w + 40 * p.k) return null;
  const sy = p.gy + a.y * 7 * p.k;
  const scale = p.px * (1 + a.y * 0.04) * BODY_SCALE;
  out.y = sy;
  out.r = scale;
  const ctx: Ctx = p.ctx;
  // 影子跟着放大后的人走：锚点仍在脚底，脚下的一圈随体格略微铺开
  const r = scale * 0.34;
  ctx.beginPath();
  ctx.ellipse(sx, sy, r, r * 0.3, 0, 0, TAU);
  ctx.fillStyle = 'rgba(30, 40, 20, 0.22)';
  ctx.fill();
  const rate = WORK_RATE[a.pose];
  // 嘴上说在走、实际没挪窝的，换成待机呼吸——画面里没有定在半步上的人
  const moving = speed > 0.2;
  q.anim = a.pose === 'lie' ? 'die' : rate !== undefined ? 'attack' : moving ? (speed > 3.4 ? 'run' : 'walk') : 'idle';
  q.t = q.anim === 'attack' ? (a.poseT * (rate ?? 1)) % 1 : q.anim === 'idle' ? (p.time * 0.5 + a.id * 0.37) % 1 : q.anim === 'die' ? 1 : 0;
  q.weapon = rate !== undefined ? 'tool' : 'fist';
  q.shield = false;
  q.speed = speed;
  q.wx = a.x;
  q.facing = a.facing;
  q.dt = dt;
  u.look.band = a.orgName ? u.look.accent : null;
  drawStickman(ctx, u.st, u.look, q, { x: sx, y: sy, scale, px: dpr, facing: a.facing, alpha: 1, time: p.time, seed: a.id });
  if (a.carrying) {
    const hx = u.st.joints[2 * J.headC];
    const hy = u.st.joints[2 * J.headC + 1];
    ctx.beginPath();
    ctx.arc(sx + a.facing * (hx + 0.08) * scale, sy - (hy + 0.22) * scale, scale * 0.14, 0, TAU);
    ctx.fillStyle = '#d9b46c';
    ctx.fill();
    ctx.lineWidth = Math.max(1, scale * 0.07);
    ctx.strokeStyle = '#2a221c';
    ctx.stroke();
  }
  return out;
}

/** 一条特效：跳字往上飘、淡出；尘土与烟是越散越大的圆；火花是几粒飞出去的点；光环是一圈撑开的琥珀环 */
export function drawFx(p: Painter, f: TownFx): void {
  const ctx: Ctx = p.ctx;
  const k = p.k;
  const u = clamp(f.age / f.life, 0, 1);
  const sx = p.x(f.x);
  if (sx < -80 * k || sx > p.w + 80 * k) return;
  const sy = p.gy + f.y * 7 * k;
  switch (f.kind) {
    case 'text': {
      ctx.globalAlpha = 1 - u * u;
      inkText(ctx, f.text ?? '', sx, sy - p.px * 1.25 - u * 26 * k, Math.max(11, 13 * k), FX_COLOR[f.cls], true);
      ctx.globalAlpha = 1;
      break;
    }
    case 'burst': {
      ctx.beginPath();
      ctx.arc(sx, sy - 10 * k, (6 + u * 34) * k, 0, TAU);
      ctx.lineWidth = 3 * k * (1 - u) + 0.5;
      ctx.strokeStyle = `rgba(242, 173, 64, ${1 - u})`;
      ctx.stroke();
      break;
    }
    case 'dust':
    case 'puff': {
      const up = f.kind === 'puff' ? u * 14 * k : 0;
      ctx.beginPath();
      ctx.arc(sx, sy - 3 * k - up, (3 + u * (f.kind === 'puff' ? 9 : 5)) * k, 0, TAU);
      ctx.fillStyle = f.kind === 'puff' ? `rgba(236, 232, 226, ${0.5 * (1 - u)})` : `rgba(190, 160, 110, ${0.5 * (1 - u)})`;
      ctx.fill();
      break;
    }
    default: {
      ctx.fillStyle = `rgba(255, 196, 70, ${1 - u})`;
      for (let i = 0; i < 4; i++) {
        const a = i * 1.7 + 0.4;
        ctx.fillRect(sx + Math.cos(a) * u * 16 * k - 1.2 * k, sy - 14 * k - Math.sin(a) * u * 14 * k + u * u * 10 * k, 2.4 * k, 2.4 * k);
      }
    }
  }
}
