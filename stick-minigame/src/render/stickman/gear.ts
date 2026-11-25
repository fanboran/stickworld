/* 兵器与盾——画在火柴人的局部坐标里（x 向前、y 向上，单位＝身高 H），由 draw.ts 设好变换后调用。
   省绘制次数的画法：一件兵器只发两次——先填充后描边走同一条路径。
   描边色兼作暗部（剑柄、护手、矛杆、盾板缝都是描边色画出来的线），填充只上主体的那一块颜色。
   兵器是硬物，不做沸腾抖动；抖动只给身体。 */

import type { StickLook } from "./look";
import { CH, J, type Pose } from "./rig";
import type { StickState } from "./anim";
import { TAU, lerp } from "../sketch";

const INK = "#2b2622";
const STEEL = "#e6edf1";
const WOOD = "#8a5a2c";
const WOOD_DARK = "#4a3218";
const STRING = "#efe6d2";
const SHIELD_RIM = "#3a2716";
const SHIELD_WOOD = "#a76b34";

type Ctx = CanvasRenderingContext2D;

/** 兵器各部位离握点的距离（H）：握点在近侧手 */
const LEN = {
  swordBlade: 0.45, swordGrip: 0.1,
  spearBack: 0.45, spearFront: 0.82, spearHead: 0.2,
  toolBack: 0.12, toolFront: 0.5,
  clubBack: 0.15, clubFront: 0.95,
  bowHalf: 0.37,
} as const;

function sword(ctx: Ctx, hx: number, hy: number, dx: number, dy: number, minW: number): void {
  // 垂直于剑轴、朝前一侧
  const px = -dy;
  const py = dx;
  ctx.beginPath();
  ctx.moveTo(hx + dx * 0.02 + px * 0.021, hy + dy * 0.02 + py * 0.021);
  ctx.lineTo(hx + dx * (LEN.swordBlade - 0.02) + px * 0.008, hy + dy * (LEN.swordBlade - 0.02) + py * 0.008);
  ctx.lineTo(hx + dx * LEN.swordBlade, hy + dy * LEN.swordBlade);
  ctx.lineTo(hx + dx * (LEN.swordBlade - 0.02) - px * 0.008, hy + dy * (LEN.swordBlade - 0.02) - py * 0.008);
  ctx.lineTo(hx + dx * 0.02 - px * 0.021, hy + dy * 0.02 - py * 0.021);
  ctx.closePath();
  // 十字护手
  ctx.moveTo(hx + px * 0.062, hy + py * 0.062);
  ctx.lineTo(hx - px * 0.062, hy - py * 0.062);
  // 剑柄
  ctx.moveTo(hx - dx * 0.012, hy - dy * 0.012);
  ctx.lineTo(hx - dx * LEN.swordGrip, hy - dy * LEN.swordGrip);
  // 配重球
  const bx = hx - dx * (LEN.swordGrip + 0.016);
  const by = hy - dy * (LEN.swordGrip + 0.016);
  ctx.moveTo(bx + 0.017, by);
  ctx.arc(bx, by, 0.017, 0, TAU);
  ctx.fillStyle = STEEL;
  ctx.fill();
  // 剑的描边比别的兵器细：剑刃本来就近，描边一粗就只剩一圈黑
  ctx.lineWidth = Math.max(0.02, minW);
  ctx.strokeStyle = INK;
  ctx.stroke();
}

function spear(ctx: Ctx, hx: number, hy: number, dx: number, dy: number, minW: number, accent: string): void {
  const px = -dy;
  const py = dx;
  ctx.beginPath();
  ctx.moveTo(hx - dx * LEN.spearBack, hy - dy * LEN.spearBack);
  ctx.lineTo(hx + dx * LEN.spearFront, hy + dy * LEN.spearFront);
  ctx.moveTo(hx + dx * (LEN.spearFront - 0.02), hy + dy * (LEN.spearFront - 0.02));
  ctx.lineTo(hx + dx * (LEN.spearFront + 0.045) + px * 0.036, hy + dy * (LEN.spearFront + 0.045) + py * 0.036);
  ctx.lineTo(hx + dx * (LEN.spearFront + LEN.spearHead), hy + dy * (LEN.spearFront + LEN.spearHead));
  ctx.lineTo(hx + dx * (LEN.spearFront + 0.045) - px * 0.036, hy + dy * (LEN.spearFront + 0.045) - py * 0.036);
  ctx.closePath();
  ctx.fillStyle = STEEL;
  ctx.fill();
  ctx.lineWidth = Math.max(0.032, minW * 1.5);
  ctx.strokeStyle = WOOD_DARK;
  ctx.stroke();
  // 矛缨：本方色的一小撮布条，远看也是敌我标识
  const tx = hx + dx * (LEN.spearFront - 0.05);
  const ty = hy + dy * (LEN.spearFront - 0.05);
  ctx.beginPath();
  ctx.moveTo(tx, ty);
  ctx.lineTo(tx - dx * 0.09 + px * 0.02, ty - dy * 0.09 + py * 0.02);
  ctx.lineTo(tx - dx * 0.07 + px * 0.055, ty - dy * 0.07 + py * 0.055);
  ctx.closePath();
  ctx.fillStyle = accent;
  ctx.fill();
}

/** 斧头的轮廓（沿柄 u、垂直柄 v，单位 H） */
const AXE: [number, number][] = [[0.4, 0.022], [0.44, 0.1], [0.52, 0.15], [0.63, 0.15], [0.6, 0], [0.4, -0.036]];
/** 巨人木桩的轮廓：一头粗一头细的平头木桩 */
const CLUB: [number, number][] = [
  [-LEN.clubBack, 0.034], [0.3, 0.05], [0.72, 0.1], [LEN.clubFront, 0.088], [LEN.clubFront, -0.088], [0.72, -0.1], [0.3, -0.05], [-LEN.clubBack, -0.034],
];

/** 沿一条折线走一遍路径 */
function trace(ctx: Ctx, pts: [number, number][], hx: number, hy: number, dx: number, dy: number, px: number, py: number): void {
  for (let i = 0; i < pts.length; i++) {
    const u = pts[i][0];
    const v = pts[i][1];
    if (i === 0) ctx.moveTo(hx + dx * u + px * v, hy + dy * u + py * v);
    else ctx.lineTo(hx + dx * u + px * v, hy + dy * u + py * v);
  }
}

function tool(ctx: Ctx, hx: number, hy: number, dx: number, dy: number, minW: number): void {
  // 农具＝一把长柄斧：斧刃朝前一侧
  const px = -dy;
  const py = dx;
  ctx.beginPath();
  ctx.moveTo(hx - dx * LEN.toolBack, hy - dy * LEN.toolBack);
  ctx.lineTo(hx + dx * LEN.toolFront, hy + dy * LEN.toolFront);
  trace(ctx, AXE, hx, hy, dx, dy, px, py);
  ctx.closePath();
  ctx.fillStyle = STEEL;
  ctx.fill();
  ctx.lineWidth = Math.max(0.034, minW * 1.6);
  ctx.strokeStyle = WOOD_DARK;
  ctx.stroke();
}

function club(ctx: Ctx, hx: number, hy: number, dx: number, dy: number, minW: number): void {
  const px = -dy;
  const py = dx;
  ctx.beginPath();
  trace(ctx, CLUB, hx, hy, dx, dy, px, py);
  ctx.closePath();
  ctx.fillStyle = WOOD;
  ctx.fill();
  ctx.lineWidth = Math.max(0.03, minW * 1.4);
  ctx.strokeStyle = INK;
  ctx.stroke();
  // 木纹两道、一个节疤：一眼看出是根木头而不是一块板子
  ctx.beginPath();
  ctx.moveTo(hx - dx * 0.05 + px * 0.016, hy - dy * 0.05 + py * 0.016);
  ctx.lineTo(hx + dx * 0.52 + px * 0.036, hy + dy * 0.52 + py * 0.036);
  ctx.moveTo(hx - dx * 0.02 - px * 0.016, hy - dy * 0.02 - py * 0.016);
  ctx.lineTo(hx + dx * 0.6 - px * 0.04, hy + dy * 0.6 - py * 0.04);
  ctx.moveTo(hx + dx * 0.3 + px * 0.026 + 0.014, hy + dy * 0.3 + py * 0.026);
  ctx.arc(hx + dx * 0.3 + px * 0.026, hy + dy * 0.3 + py * 0.026, 0.014, 0, TAU);
  ctx.lineWidth = Math.max(0.012, minW * 0.7);
  ctx.strokeStyle = WOOD_DARK;
  ctx.stroke();
  // 粗头端面：浅色年轮
  const ex = hx + dx * LEN.clubFront;
  const ey = hy + dy * LEN.clubFront;
  ctx.beginPath();
  ctx.ellipse(ex, ey, 0.026, 0.062, Math.atan2(dy, dx), 0, TAU);
  ctx.fillStyle = "#c99a5b";
  ctx.fill();
  ctx.beginPath();
  ctx.ellipse(ex, ey, 0.01, 0.026, Math.atan2(dy, dx), 0, TAU);
  ctx.stroke();
}

function bow(ctx: Ctx, st: StickState, look: StickLook, minW: number): void {
  const p = st.pose;
  const j = st.joints;
  const aim = p[CH.wpn];
  const ax = Math.cos(aim);
  const ay = Math.sin(aim);
  const bx = j[2 * J.handF];
  const by = j[2 * J.handF + 1];
  const h = LEN.bowHalf;
  // 弓身：垂直于瞄准线，弓背朝目标方向鼓
  ctx.beginPath();
  ctx.moveTo(bx + ay * h, by - ax * h);
  ctx.quadraticCurveTo(bx + ax * 0.075, by + ay * 0.075, bx - ay * h, by + ax * h);
  ctx.lineWidth = Math.max(0.034, minW * 1.5);
  ctx.strokeStyle = WOOD;
  ctx.stroke();
  // 弦：搭箭点被近侧手拉向射手
  const pull = 0.03 + 0.3 * p[CH.draw];
  const nx = bx - ax * pull;
  const ny = by - ay * pull;
  ctx.beginPath();
  ctx.moveTo(bx + ay * h, by - ax * h);
  ctx.lineTo(nx, ny);
  ctx.lineTo(bx - ay * h, by + ax * h);
  ctx.lineWidth = Math.max(0.012, minW * 0.7);
  ctx.strokeStyle = STRING;
  ctx.stroke();
  if (p[CH.draw] <= 0.04) return;
  // 箭：从弦上指向目标
  const tx = nx + ax * 0.6;
  const ty = ny + ay * 0.6;
  ctx.beginPath();
  ctx.moveTo(nx, ny);
  ctx.lineTo(tx, ty);
  ctx.moveTo(tx - ax * 0.075, ty - ay * 0.075);
  ctx.lineTo(tx - ay * 0.022, ty + ax * 0.022);
  ctx.lineTo(tx + ay * 0.022, ty - ax * 0.022);
  ctx.closePath();
  ctx.fillStyle = STEEL;
  ctx.fill();
  ctx.lineWidth = Math.max(0.014, minW);
  ctx.strokeStyle = INK;
  ctx.stroke();
}

/** 近侧手里的兵器 */
export function drawWeapon(ctx: Ctx, st: StickState, look: StickLook, minW: number): void {
  const p = st.pose;
  const j = st.joints;
  if (look.weapon === "bow") {
    bow(ctx, st, look, minW);
    return;
  }
  if (look.weapon === "fist") return;
  const hx = j[2 * J.handN];
  const hy = j[2 * J.handN + 1];
  const a = p[CH.wpn];
  const dx = Math.sin(a);
  const dy = Math.cos(a);
  if (look.weapon === "sword") sword(ctx, hx, hy, dx, dy, minW);
  else if (look.weapon === "spear") spear(ctx, hx, hy, dx, dy, minW, look.accent);
  else if (look.weapon === "tool") tool(ctx, hx, hy, dx, dy, minW);
  else club(ctx, hx, hy, dx, dy, minW);
}

/** 盾是否举到了身前（画在身体之后还是之前） */
export function shieldInFront(p: Pose): boolean {
  return p[CH.shield] > 0.6;
}

/** 画一面椭圆盾：中心、两半轴。板缝与中央铁包走同一路径的描边 */
function shieldShape(ctx: Ctx, cx: number, cy: number, rx: number, ry: number, minW: number): void {
  ctx.beginPath();
  ctx.ellipse(cx, cy, rx, ry, 0, 0, TAU);
  const q = rx / ry;
  ctx.moveTo(cx - rx * 0.36, cy - ry * 0.9 * q);
  ctx.lineTo(cx - rx * 0.36, cy + ry * 0.9 * q);
  ctx.moveTo(cx + rx * 0.36, cy - ry * 0.9 * q);
  ctx.lineTo(cx + rx * 0.36, cy + ry * 0.9 * q);
  ctx.moveTo(cx + ry * 0.2, cy);
  ctx.arc(cx, cy, ry * 0.2, 0, TAU);
  ctx.fillStyle = SHIELD_WOOD;
  ctx.fill();
  ctx.lineWidth = Math.max(0.03, minW * 1.4);
  ctx.strokeStyle = SHIELD_RIM;
  ctx.stroke();
}

/** 木盾：挎在远侧小臂上。垂在体侧时是侧对的窄椭圆，举起来时转向敌人、变大 */
export function drawShield(ctx: Ctx, st: StickState, minW: number): void {
  const p = st.pose;
  const j = st.joints;
  const sh = p[CH.shield];
  const r = lerp(0.17, 0.24, sh);
  const q = lerp(0.42, 0.62, sh);
  const ex = j[2 * J.elbF];
  const ey = j[2 * J.elbF + 1];
  const hx = j[2 * J.handF];
  const hy = j[2 * J.handF + 1];
  const cx = lerp((ex + hx) / 2, hx + 0.1, sh);
  const cy = lerp((ey + hy) / 2, hy - 0.15, sh);
  shieldShape(ctx, cx, cy, r * q, r, minW);
}

/** 人倒地后盾脱手：平摊在尸体旁边的地上 */
export function drawDroppedShield(ctx: Ctx, minW: number): void {
  shieldShape(ctx, -0.3, 0.05, 0.2, 0.085, minW);
}
