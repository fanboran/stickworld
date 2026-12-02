/* 纵深带远端之外的点缀物——世界锁定（跟单位同速横移）、每帧现画的零星静景：树、帐篷、篝火、栅盾、楼。
   这些东西位置随战形与世界坐标而定、不能做成周期平铺图，所以不进缓存；好在同屏只有三五个，
   每个三五笔。摆放按"点缀位"来：每隔 SLOT 个身高一个位，位里放什么、偏多少由确定性哈希定，
   相机来回走看到的始终是同一片。 */

import type { BattleView } from "../battleView";
import type { Projection } from "../camera";
import { TAU, hash2 } from "../sketch";

type Form = BattleView["form"];
type Ctx = CanvasRenderingContext2D;

const SLOT = 5.5;
const FORM_SEED: Record<Form, number> = { field: 0, camp: 1, fortress: 2, town: 3 };

const INK = "rgba(43,38,34,0.6)";

function tree(ctx: Ctx, sx: number, sy: number, s: number, seed: number, dark: string, light: string): void {
  const lean = (hash2(seed, 1) - 0.5) * 0.2 * s;
  const r = 0.46 * s * (0.85 + 0.4 * hash2(seed, 2));
  const tx = sx + lean;
  const ty = sy - 1.28 * s;
  const canopy = (grow: number): void => {
    ctx.beginPath();
    ctx.moveTo(tx + r + grow, ty);
    ctx.arc(tx, ty, r + grow, 0, TAU);
    ctx.moveTo(tx - 0.44 * s + r * 0.74 + grow, ty + 0.3 * s);
    ctx.arc(tx - 0.44 * s, ty + 0.3 * s, r * 0.74 + grow, 0, TAU);
    ctx.moveTo(tx + 0.46 * s + r * 0.78 + grow, ty + 0.26 * s);
    ctx.arc(tx + 0.46 * s, ty + 0.26 * s, r * 0.78 + grow, 0, TAU);
  };
  ctx.strokeStyle = "#6a4a30";
  ctx.lineWidth = Math.max(1.5, 0.09 * s);
  ctx.beginPath();
  ctx.moveTo(sx, sy + 1);
  ctx.lineTo(tx, ty + r * 0.4);
  ctx.stroke();
  // 树冠两遍：深色大一圈当轮廓，浅色压在上面
  canopy(0);
  ctx.fillStyle = dark;
  ctx.fill();
  canopy(-Math.max(1.5, 0.03 * s));
  ctx.fillStyle = light;
  ctx.fill();
}

function tent(ctx: Ctx, sx: number, sy: number, s: number, seed: number): void {
  const w = 0.6 * s * (0.85 + hash2(seed, 3) * 0.3);
  const h = 0.9 * s;
  const back = 0.45 * s;
  const up = 0.3 * s;
  ctx.beginPath();
  ctx.moveTo(sx - w, sy);
  ctx.lineTo(sx - w - back, sy - up);
  ctx.lineTo(sx - back, sy - h - up);
  ctx.lineTo(sx, sy - h);
  ctx.closePath();
  ctx.fillStyle = "#cbbb98";
  ctx.fill();
  ctx.stroke();
  ctx.beginPath();
  ctx.moveTo(sx - w, sy);
  ctx.lineTo(sx + w, sy);
  ctx.lineTo(sx, sy - h);
  ctx.closePath();
  ctx.fillStyle = "#eadfc6";
  ctx.fill();
  ctx.stroke();
  ctx.beginPath();
  ctx.moveTo(sx - 0.17 * s, sy);
  ctx.lineTo(sx + 0.17 * s, sy);
  ctx.lineTo(sx, sy - 0.44 * s);
  ctx.closePath();
  ctx.fillStyle = "#4a3a2c";
  ctx.fill();
}

function fire(ctx: Ctx, sx: number, sy: number, s: number, time: number, seed: number): void {
  const fl = 1 + 0.18 * Math.sin(time * 13 + seed) + 0.1 * Math.sin(time * 21 + seed * 2);
  // 烟：三团循环上升、越升越大越淡
  for (let k = 0; k < 3; k++) {
    const u = (time * 0.22 + k / 3 + hash2(seed, 4)) % 1;
    ctx.fillStyle = `rgba(240,238,230,${(0.42 * (1 - u)).toFixed(3)})`;
    ctx.beginPath();
    const dx = Math.sin(time * 0.9 + k * 2 + seed) * 0.1 * s;
    ctx.arc(sx + dx + u * 0.25 * s, sy - 0.35 * s - u * 0.95 * s, (0.07 + u * 0.16) * s, 0, TAU);
    ctx.fill();
  }
  ctx.strokeStyle = "#6a4a30";
  ctx.lineWidth = Math.max(1.5, 0.07 * s);
  ctx.beginPath();
  ctx.moveTo(sx - 0.22 * s, sy);
  ctx.lineTo(sx + 0.2 * s, sy - 0.1 * s);
  ctx.moveTo(sx + 0.22 * s, sy);
  ctx.lineTo(sx - 0.2 * s, sy - 0.1 * s);
  ctx.stroke();
  const flame = (k: number, color: string): void => {
    ctx.fillStyle = color;
    ctx.beginPath();
    ctx.moveTo(sx - 0.17 * s * k, sy - 0.06 * s);
    ctx.quadraticCurveTo(sx - 0.2 * s * k, sy - 0.3 * s * fl * k, sx + Math.sin(time * 9 + seed) * 0.04 * s, sy - 0.5 * s * fl * k);
    ctx.quadraticCurveTo(sx + 0.2 * s * k, sy - 0.3 * s * fl * k, sx + 0.17 * s * k, sy - 0.06 * s);
    ctx.closePath();
    ctx.fill();
  };
  flame(1, "#f2ad40");
  flame(0.55, "#fff0b0");
}

/** 栅盾：攻城时立在阵地前的大盾 */
function mantlet(ctx: Ctx, sx: number, sy: number, s: number, seed: number): void {
  const r = 0.42 * s * (0.9 + hash2(seed, 5) * 0.2);
  ctx.strokeStyle = "#5a3e24";
  ctx.lineWidth = Math.max(1.5, 0.06 * s);
  ctx.beginPath();
  ctx.moveTo(sx - r * 0.7, sy);
  ctx.lineTo(sx, sy - r * 1.5);
  ctx.lineTo(sx + r * 0.7, sy);
  ctx.stroke();
  ctx.beginPath();
  ctx.ellipse(sx, sy - r * 1.05, r * 0.62, r * 0.78, 0, 0, TAU);
  ctx.fillStyle = "#a76b34";
  ctx.fill();
  ctx.strokeStyle = INK;
  ctx.lineWidth = Math.max(1, 0.025 * s);
  ctx.stroke();
}

function banner(ctx: Ctx, sx: number, sy: number, s: number, color: string): void {
  ctx.strokeStyle = INK;
  ctx.lineWidth = Math.max(1.2, 0.035 * s);
  ctx.beginPath();
  ctx.moveTo(sx, sy);
  ctx.lineTo(sx, sy - 1.7 * s);
  ctx.stroke();
  ctx.beginPath();
  ctx.moveTo(sx, sy - 1.7 * s);
  ctx.lineTo(sx + 0.62 * s, sy - 1.58 * s);
  ctx.lineTo(sx, sy - 1.36 * s);
  ctx.closePath();
  ctx.fillStyle = color;
  ctx.fill();
  ctx.stroke();
}

/** 城墙后的高楼：只露出一截塔身与垛口 */
function keep(ctx: Ctx, sx: number, sy: number, s: number, seed: number): void {
  const w = 1.5 * s;
  const h = (4.2 + hash2(seed, 6) * 1.2) * s;
  ctx.fillStyle = "#b9ae9b";
  ctx.fillRect(sx - w / 2, sy - h, w, h);
  ctx.fillStyle = "#a39884";
  ctx.fillRect(sx + w / 2 - w * 0.3, sy - h, w * 0.3, h);
  ctx.fillStyle = "#8f8470";
  ctx.beginPath();
  for (let i = 0; i < 3; i++) ctx.rect(sx - w / 2 + (i * w) / 3, sy - h - 0.22 * s, w / 4.6, 0.22 * s);
  ctx.fill();
  ctx.fillStyle = "#4a3f34";
  ctx.fillRect(sx - 0.06 * s, sy - h * 0.62, 0.12 * s, 0.3 * s);
}

function roofedHouse(ctx: Ctx, sx: number, sy: number, s: number, seed: number): void {
  const w = 2.6 * s;
  const wall = 1.7 * s;
  const rise = 0.9 * s;
  ctx.fillStyle = "#d9ccb0";
  ctx.fillRect(sx - w / 2, sy - wall, w, wall);
  ctx.fillStyle = hash2(seed, 7) > 0.5 ? "#b0624f" : "#a2574a";
  ctx.beginPath();
  ctx.moveTo(sx - w / 2 - 0.1 * s, sy - wall);
  ctx.lineTo(sx - w * 0.16, sy - wall - rise);
  ctx.lineTo(sx + w * 0.2, sy - wall - rise);
  ctx.lineTo(sx + w / 2 + 0.1 * s, sy - wall);
  ctx.closePath();
  ctx.fill();
  ctx.fillStyle = "#5c4a3a";
  ctx.fillRect(sx + w * 0.2, sy - wall - rise - 0.4 * s, 0.22 * s, 0.5 * s);
}

export function drawEdgeProps(ctx: Ctx, proj: Projection, form: Form, wallX: number, time: number): void {
  if (form === "town") return;
  const seed = FORM_SEED[form];
  const dry = form === "fortress";
  const hw = proj.viewHalf() + 3;
  const i0 = Math.floor((proj.camX - hw) / SLOT);
  const i1 = Math.ceil((proj.camX + hw) / SLOT);
  ctx.lineJoin = "round";
  ctx.lineCap = "round";
  for (let i = i0; i <= i1; i++) {
    const h = hash2(i, 91 + seed);
    const wx = i * SLOT + (h - 0.5) * 3;
    let wy = -0.6 - hash2(i, 92) * 0.9;
    let kind = "";
    if (form === "field") kind = h < 0.42 ? "tree" : h < 0.58 ? "bush" : h < 0.7 ? "rock" : "";
    else if (form === "camp") kind = h < 0.3 ? "tent" : h < 0.46 ? "tree" : h < 0.56 ? "fire" : h < 0.64 ? "crates" : "";
    else if (form === "fortress") {
      // 城里：楼与高塔退到更远处，从墙头上露出来；城外远处：攻方的营地
      if (wx > wallX + 1.5) {
        wy = -1.5 - hash2(i, 93) * 1.2;
        kind = h < 0.5 ? "keep" : h < 0.85 ? "house" : "";
      } else if (wx < wallX - 5) kind = h < 0.26 ? "tent" : h < 0.4 ? "mantlet" : h < 0.5 ? "banner" : "";
    }
    if (!kind) continue;
    const sx = proj.x(wx, wy);
    if (sx < -120 || sx > proj.w + 120) continue;
    const sy = proj.groundY(wy);
    const s = proj.scale(wy);
    if (kind === "tree") tree(ctx, sx, sy, s, i, dry ? "#6d7f40" : "#3f8248", dry ? "#9aae5a" : "#62b05c");
    else if (kind === "tent") tent(ctx, sx, sy, s, i);
    else if (kind === "fire") fire(ctx, sx, sy, s, time, i);
    else if (kind === "mantlet") mantlet(ctx, sx, sy, s, i);
    else if (kind === "banner") banner(ctx, sx, sy, s, "#f2ad40");
    else if (kind === "keep") keep(ctx, sx, sy, s, i);
    else if (kind === "house") roofedHouse(ctx, sx, sy, s, i);
    else if (kind === "bush") {
      ctx.fillStyle = "#4a8c4e";
      ctx.beginPath();
      ctx.arc(sx, sy - 0.2 * s, 0.3 * s, 0, TAU);
      ctx.arc(sx + 0.3 * s, sy - 0.16 * s, 0.24 * s, 0, TAU);
      ctx.fill();
      ctx.fillStyle = "#6cb25f";
      ctx.beginPath();
      ctx.arc(sx - 0.03 * s, sy - 0.26 * s, 0.2 * s, 0, TAU);
      ctx.fill();
    } else if (kind === "rock") {
      ctx.fillStyle = "#a9a496";
      ctx.beginPath();
      ctx.ellipse(sx, sy - 0.1 * s, 0.26 * s, 0.16 * s, 0, 0, TAU);
      ctx.fill();
      ctx.fillStyle = "#8c877a";
      ctx.beginPath();
      ctx.ellipse(sx + 0.04 * s, sy - 0.05 * s, 0.2 * s, 0.08 * s, 0, 0, Math.PI);
      ctx.fill();
    } else if (kind === "crates") {
      ctx.fillStyle = "#b98a52";
      ctx.strokeStyle = INK;
      ctx.lineWidth = Math.max(1, 0.02 * s);
      ctx.beginPath();
      ctx.rect(sx - 0.5 * s, sy - 0.42 * s, 0.42 * s, 0.42 * s);
      ctx.rect(sx - 0.04 * s, sy - 0.42 * s, 0.42 * s, 0.42 * s);
      ctx.rect(sx - 0.28 * s, sy - 0.8 * s, 0.42 * s, 0.38 * s);
      ctx.fill();
      ctx.stroke();
    }
  }
}
