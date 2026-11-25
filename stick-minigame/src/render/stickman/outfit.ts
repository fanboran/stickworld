/* 衣甲与身份标识——甲、盔、头带、背旗、披风。画在火柴人局部坐标里（x 向前、y 向上，单位 H）。
   · 布甲＝躯干上加一层浅色厚线（像件袄）；铁甲＝深色宽线上再压几段铁灰"甲片"，段间露出深色底就是甲片的缝。
   · 背旗＝班长与指挥官的标识，插在背后腰间，不占手：所以持什么兵器、做什么动作都不用为旗子改姿势。
   · 头带是我方的敌我标识（琥珀）；戴盔时画在盔沿上，标识不丢。 */

import type { StickLook } from "./look";
import { CH, J, RIG } from "./rig";
import type { StickState } from "./anim";

type Ctx = CanvasRenderingContext2D;

const PADDED = "#e9dfc6";
const PADDED_EDGE = "#4a4036";
const LAMELLAR = "#3e4852";
const LAMELLAR_EDGE = "#1d2126";
const LACING = "#a3b3c0";
const HELM = "#9aa6b2";
const INK = "#2b2622";

/** 衣甲＝躯干外的一件"背心"：肩宽腰窄、下摆外扩一小截裙边。沿髋→颈方向量高度（H），前后各半宽。
 *  画成一块多边形而不是给躯干加粗：加粗会变成一根粗柱子，把火柴人的身形吃掉。 */
function armor(ctx: Ctx, st: StickState, look: StickLook, minW: number): void {
  const j = st.joints;
  const hx = j[2 * J.hip];
  const hy = j[2 * J.hip + 1];
  let ux = j[2 * J.neck] - hx;
  let uy = j[2 * J.neck + 1] - hy;
  const inv = 1 / (Math.hypot(ux, uy) || 1);
  ux *= inv;
  uy *= inv;
  const fx = uy;
  const fy = -ux;
  const P = (a: number, b: number): [number, number] => [hx + ux * a + fx * b, hy + uy * a + fy * b];
  const outline: [number, number][] = [P(0.3, 0.078), P(0.04, 0.058), P(-0.055, 0.088), P(-0.055, -0.088), P(0.04, -0.058), P(0.3, -0.078)];
  ctx.beginPath();
  outline.forEach(([x, y], i) => (i === 0 ? ctx.moveTo(x, y) : ctx.lineTo(x, y)));
  ctx.closePath();
  ctx.fillStyle = look.armor === "lamellar" ? LAMELLAR : PADDED;
  ctx.fill();
  ctx.lineWidth = Math.max(0.02, minW);
  ctx.strokeStyle = look.armor === "lamellar" ? LAMELLAR_EDGE : PADDED_EDGE;
  ctx.stroke();
  if (look.armor !== "lamellar") return;
  // 甲片的缀线：三道浅色横线
  ctx.beginPath();
  for (const a of [0.215, 0.13, 0.045]) {
    const half = 0.058 + ((a - 0.04) / 0.26) * 0.02 - 0.014;
    let [x, y] = P(a, -half);
    ctx.moveTo(x, y);
    [x, y] = P(a, half);
    ctx.lineTo(x, y);
  }
  ctx.lineWidth = Math.max(0.012, minW * 0.8);
  ctx.strokeStyle = LACING;
  ctx.stroke();
}

/** 头的朝向（从竖直向上量、向前为正） */
function headTilt(st: StickState): number {
  const p = st.pose;
  return p[CH.torso] + p[CH.bend] + p[CH.head];
}

function helm(ctx: Ctx, st: StickState, minW: number): void {
  const j = st.joints;
  const cx = j[2 * J.headC];
  const cy = j[2 * J.headC + 1];
  const r = RIG.headR * 1.04;
  const th = headTilt(st);
  const a0 = -th - 0.28;
  const a1 = Math.PI - th + 0.28;
  ctx.beginPath();
  for (let i = 0; i <= 8; i++) {
    const a = a0 + ((a1 - a0) * i) / 8;
    const x = cx + Math.cos(a) * r;
    const y = cy + Math.sin(a) * r;
    if (i === 0) ctx.moveTo(x, y);
    else ctx.lineTo(x, y);
  }
  ctx.closePath();
  // 护鼻：从盔沿前端垂下的一小片
  const fx = cx + Math.cos(a0) * r;
  const fy = cy + Math.sin(a0) * r;
  const rx = Math.cos(th);
  const ry = -Math.sin(th);
  const dx = -Math.sin(th);
  const dy = -Math.cos(th);
  ctx.moveTo(fx + rx * 0.014, fy + ry * 0.014);
  ctx.lineTo(fx + rx * 0.011 + dx * 0.042, fy + ry * 0.011 + dy * 0.042);
  ctx.lineTo(fx - rx * 0.011 + dx * 0.042, fy - ry * 0.011 + dy * 0.042);
  ctx.lineTo(fx - rx * 0.014, fy - ry * 0.014);
  ctx.closePath();
  ctx.fillStyle = HELM;
  ctx.fill();
  ctx.lineWidth = Math.max(0.016, minW);
  ctx.strokeStyle = INK;
  ctx.stroke();
}

function headband(ctx: Ctx, st: StickState, color: string, onHelm: boolean, time: number, seed: number, minW: number): void {
  const j = st.joints;
  const cx = j[2 * J.headC];
  const cy = j[2 * J.headC + 1];
  const r = RIG.headR;
  const th = headTilt(st);
  const ux = Math.sin(th);
  const uy = Math.cos(th);
  const rx = Math.cos(th);
  const ry = -Math.sin(th);
  const off = onHelm ? -0.2 * r : 0.28 * r;
  const mx = cx + ux * off;
  const my = cy + uy * off;
  // 脑后飘带
  const fl = Math.sin(time * 9 + seed) * 0.012;
  const bx = mx - rx * r * 0.96;
  const by = my - ry * r * 0.96;
  ctx.beginPath();
  ctx.moveTo(mx + rx * r * 0.98, my + ry * r * 0.98);
  ctx.lineTo(bx, by);
  ctx.moveTo(bx, by);
  ctx.lineTo(bx - 0.07 - fl, by - 0.03 + fl);
  ctx.moveTo(bx, by);
  ctx.lineTo(bx - 0.055 + fl, by - 0.065);
  ctx.lineWidth = Math.max(0.034, minW * 1.5);
  ctx.strokeStyle = color;
  ctx.stroke();
}

/** 画在身体之后：披风、背旗 */
export function drawOutfitBack(ctx: Ctx, st: StickState, look: StickLook, time: number, seed: number, minW: number): void {
  const j = st.joints;
  const p = st.pose;
  const moving = st.gait.blend > 0.5;
  if (look.role === "commander") {
    // 披风：从两肩垂下，跑起来向后飘
    const flow = moving ? 0.11 * st.gait.g + Math.sin(time * 6 + seed) * 0.02 : Math.sin(time * 2.2 + seed) * 0.012;
    const tx = j[2 * J.neck] - 0.02;
    const ty = j[2 * J.neck + 1] - 0.03;
    ctx.beginPath();
    ctx.moveTo(tx - 0.055, ty);
    ctx.lineTo(tx + 0.05, ty);
    ctx.lineTo(tx + 0.05 - flow * 0.4, ty - 0.2);
    ctx.lineTo(tx + 0.0 - flow, ty - 0.47);
    ctx.lineTo(tx - 0.2 - flow, ty - 0.45);
    ctx.lineTo(tx - 0.1 - flow * 0.4, ty - 0.2);
    ctx.closePath();
    ctx.fillStyle = look.cape;
    ctx.fill();
    ctx.lineWidth = Math.max(0.018, minW);
    ctx.strokeStyle = INK;
    ctx.stroke();
  }
  if (look.role === "leader" || look.role === "commander") {
    const big = look.role === "commander";
    const bx = j[2 * J.hip] + (j[2 * J.chest] - j[2 * J.hip]) * 0.8 - 0.075;
    const by = j[2 * J.hip + 1] + (j[2 * J.chest + 1] - j[2 * J.hip + 1]) * 0.8;
    const ang = (p[CH.torso] + p[CH.bend]) * 0.5 - 0.3;
    const len = big ? 0.98 : 0.62;
    const tx = bx + Math.sin(ang) * len;
    const ty = by + Math.cos(ang) * len;
    const fw = (big ? 0.27 : 0.17) * (moving ? 1 + 0.35 * st.gait.g : 1);
    const fh = big ? 0.17 : 0.1;
    const fl = Math.sin(time * 7 + seed) * 0.012;
    ctx.beginPath();
    ctx.moveTo(bx, by);
    ctx.lineTo(tx, ty);
    ctx.moveTo(tx, ty);
    ctx.lineTo(tx - fw, ty - 0.012 + fl);
    ctx.lineTo(tx - fw * 0.92, ty - fh + fl * 0.5);
    ctx.lineTo(tx - 0.004, ty - fh * 0.9);
    ctx.closePath();
    ctx.fillStyle = look.flag;
    ctx.fill();
    ctx.lineWidth = Math.max(0.018, minW);
    ctx.strokeStyle = INK;
    ctx.stroke();
  }
}

/** 画在身体之前：甲、盔、头带 */
export function drawOutfitFront(ctx: Ctx, st: StickState, look: StickLook, time: number, seed: number, minW: number): void {
  if (look.armor) armor(ctx, st, look, minW);
  if (look.helm) helm(ctx, st, minW);
  if (look.band) headband(ctx, st, look.band, look.helm, time, seed, minW);
}
