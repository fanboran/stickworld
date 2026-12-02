/* 城镇件的画法——房屋与指挥所。口径同 props.ts：按世界坐标画进离屏小图。
   · 远侧房屋（在街的另一半、比街上的单位更远离相机）画成完整的小盒：临街的近端面、左山墙面、看得见的两坡屋面。
   · 近侧房屋（夹在街与相机之间）只画临街立面当"布景片"：真按盒子画会整排挡住街上的仗——
     剖开房子、抽掉朝向相机的那面墙，是娃娃屋视图的惯例。 */

import type { ViewObstacle } from "../battleView";
import { VIEW, type Projection } from "../camera";
import { frontFace, sideFace, stonework } from "./props";

type Ctx = CanvasRenderingContext2D;

const INK = "rgba(43,38,34,0.6)";
const TIMBER = "#6b4a2e";
const DOOR = "#4f3620";
const GLASS = "#3d444d";
const FRAME = "#f7f1e2";
const ROOFS = ["#b0604c", "#a2574a", "#9c6a52"];
const PLASTERS = ["#efe4cc", "#e6d8b8", "#d8ccb0"];

/** 这个障碍物是不是"近侧房屋"（整体落在纵深带靠近相机的一半） */
export function isNearHouse(ob: ViewObstacle): boolean {
  return ob.kind === "house" && ob.y >= VIEW.depth / 2;
}

/** 临街立面：墙、木构、门、窗 */
function facade(ctx: Ctx, lp: Projection, y: number, x0: number, x1: number, tall: number, plaster: string, seed: number): void {
  const s = lp.scale(y);
  const gy = lp.y(y, 0);
  const ax = lp.x(x0, y);
  const bx = lp.x(x1, y);
  const px = (x: number): number => lp.x(x, y);
  const winY = gy - tall * s + 0.3 * s;
  const wins = [x0 + 0.4, x0 + (x1 - x0) / 2 - 0.3, x1 - 1.0];
  ctx.beginPath();
  frontFace(ctx, lp, y, x0, x1, 0, tall);
  ctx.fillStyle = plaster;
  ctx.fill();
  // 窗：深色洞口＋浅色窗框十字
  ctx.beginPath();
  for (const wx of wins) ctx.rect(px(wx), winY, 0.6 * s, 0.5 * s);
  ctx.fillStyle = GLASS;
  ctx.fill();
  ctx.beginPath();
  for (const wx of wins) {
    ctx.moveTo(px(wx + 0.3), winY);
    ctx.lineTo(px(wx + 0.3), winY + 0.5 * s);
    ctx.moveTo(px(wx), winY + 0.25 * s);
    ctx.lineTo(px(wx + 0.6), winY + 0.25 * s);
  }
  ctx.strokeStyle = FRAME;
  ctx.lineWidth = Math.max(1, 0.03 * s);
  ctx.stroke();
  // 木构：立柱、横梁、墙脚
  ctx.beginPath();
  for (const tx of [x0 + 0.06, x0 + (x1 - x0) * 0.36, x0 + (x1 - x0) * 0.64, x1 - 0.06]) {
    ctx.moveTo(px(tx), gy);
    ctx.lineTo(px(tx), gy - tall * s);
  }
  ctx.moveTo(ax, gy - (tall - 0.2) * s);
  ctx.lineTo(bx, gy - (tall - 0.2) * s);
  ctx.moveTo(ax, gy - 0.12 * s);
  ctx.lineTo(bx, gy - 0.12 * s);
  ctx.strokeStyle = TIMBER;
  ctx.lineWidth = Math.max(1.4, 0.055 * s);
  ctx.stroke();
  // 门
  const doorX = seed % 2 ? x0 + 1.5 : x1 - 1.6;
  ctx.fillStyle = DOOR;
  ctx.fillRect(px(doorX), gy - 0.95 * s, 0.62 * s, 0.95 * s);
  ctx.beginPath();
  frontFace(ctx, lp, y, x0, x1, 0, tall);
  ctx.strokeStyle = INK;
  ctx.lineWidth = 1;
  ctx.stroke();
}

/** 一坡屋面：从 eaveY 处的檐口（高 z）斜升到 ridgeY 处的屋脊（高 z+rise） */
function slope(ctx: Ctx, lp: Projection, x0: number, x1: number, eaveY: number, ridgeY: number, z: number, rise: number, color: string): void {
  const n = 4;
  ctx.beginPath();
  for (let i = 0; i <= n; i++) {
    const y = eaveY + ((ridgeY - eaveY) * i) / n;
    const zz = z + (rise * i) / n;
    if (i === 0) ctx.moveTo(lp.x(x0, y), lp.y(y, zz));
    else ctx.lineTo(lp.x(x0, y), lp.y(y, zz));
  }
  for (let i = n; i >= 0; i--) {
    const y = eaveY + ((ridgeY - eaveY) * i) / n;
    ctx.lineTo(lp.x(x1, y), lp.y(y, z + (rise * i) / n));
  }
  ctx.closePath();
  ctx.fillStyle = color;
  ctx.fill();
  ctx.strokeStyle = INK;
  ctx.lineWidth = 1;
  ctx.stroke();
}

/** 屋面上的瓦垄 */
function tileLines(ctx: Ctx, lp: Projection, x0: number, x1: number, eaveY: number, ridgeY: number, z: number, rise: number): void {
  ctx.beginPath();
  for (let k = 1; k < 4; k++) {
    const u = k / 4;
    const y = eaveY + (ridgeY - eaveY) * u;
    ctx.moveTo(lp.x(x0, y), lp.y(y, z + rise * u));
    ctx.lineTo(lp.x(x1, y), lp.y(y, z + rise * u));
  }
  ctx.strokeStyle = "rgba(80,36,30,0.35)";
  ctx.lineWidth = 1;
  ctx.stroke();
}

export function paintHouse(ctx: Ctx, lp: Projection, ob: ViewObstacle): void {
  const x0 = ob.x;
  const x1 = ob.x + ob.w;
  const y0 = ob.y;
  const y1 = ob.y + ob.h;
  const tall = ob.tall ?? 2.4;
  const rise = 0.85;
  const ym = (y0 + y1) / 2;
  const seed = Math.round(ob.x);
  const plaster = PLASTERS[seed % PLASTERS.length];
  const roof = ROOFS[seed % ROOFS.length];
  ctx.lineJoin = "round";
  if (isNearHouse(ob)) {
    facade(ctx, lp, y0, x0, x1, tall, plaster, seed);
    slope(ctx, lp, x0, x1, y0, y0 - ob.h * 0.5, tall, rise, roof);
    tileLines(ctx, lp, x0, x1, y0, y0 - ob.h * 0.5, tall, rise);
    return;
  }
  // 远坡：只从屋脊上露一条
  slope(ctx, lp, x0, x1, y0, ym, tall, rise, "#8a4a3e");
  // 左山墙（连带下面的侧墙）
  ctx.beginPath();
  ctx.moveTo(lp.x(x0, y0), lp.y(y0, 0));
  ctx.lineTo(lp.x(x0, y1), lp.y(y1, 0));
  ctx.lineTo(lp.x(x0, y1), lp.y(y1, tall));
  ctx.lineTo(lp.x(x0, ym), lp.y(ym, tall + rise));
  ctx.lineTo(lp.x(x0, y0), lp.y(y0, tall));
  ctx.closePath();
  ctx.fillStyle = "#cfc2a6";
  ctx.fill();
  ctx.strokeStyle = INK;
  ctx.lineWidth = 1;
  ctx.stroke();
  facade(ctx, lp, y1, x0, x1, tall, plaster, seed);
  slope(ctx, lp, x0, x1, y1, ym, tall, rise, roof);
  tileLines(ctx, lp, x0, x1, y1, ym, tall, rise);
  // 烟囱
  const cs = lp.scale(ym);
  const cx = lp.x(x0 + ob.w * 0.72, ym);
  const ctop = lp.y(ym, tall + rise) - 0.44 * cs;
  ctx.fillStyle = "#8d8274";
  ctx.fillRect(cx, ctop, 0.22 * cs, 0.52 * cs);
  ctx.strokeStyle = INK;
  ctx.lineWidth = 1;
  ctx.strokeRect(cx, ctop, 0.22 * cs, 0.52 * cs);
}

/** 指挥所：一座矮石台，顶上立大旗。旗色归占领方 */
export function paintPost(ctx: Ctx, lp: Projection, ob: ViewObstacle, banner: string): void {
  const r = 0.8;
  const tall = ob.tall ?? 2;
  const x0 = ob.x - r;
  const x1 = ob.x + r;
  const y0 = ob.y - r;
  const y1 = ob.y + r;
  ctx.lineJoin = "round";
  ctx.beginPath();
  sideFace(ctx, lp, x0, y0, y1, 0, tall);
  ctx.fillStyle = "#a79c88";
  ctx.fill();
  ctx.strokeStyle = INK;
  ctx.lineWidth = 1;
  ctx.stroke();
  const s = lp.scale(y1);
  const gy = lp.y(y1, 0);
  const fx0 = lp.x(x0, y1);
  const fx1 = lp.x(x1, y1);
  ctx.beginPath();
  frontFace(ctx, lp, y1, x0, x1, 0, tall);
  ctx.fillStyle = "#bdb3a0";
  ctx.fill();
  ctx.stroke();
  // 正面的砖缝：横缝通长，竖缝逐行错开
  const bw = fx1 - fx0;
  ctx.beginPath();
  for (let r = 1; r <= Math.floor(tall / 0.48); r++) {
    ctx.moveTo(fx0, gy - r * 0.48 * s);
    ctx.lineTo(fx1, gy - r * 0.48 * s);
  }
  for (let r = 0; r < Math.floor(tall / 0.48); r++) {
    const za = gy - (r * 0.48 + 0.04) * s;
    const zb = gy - (Math.min(tall, (r + 1) * 0.48) - 0.04) * s;
    if (r % 2) {
      ctx.moveTo(fx0 + bw * 0.33, za);
      ctx.lineTo(fx0 + bw * 0.33, zb);
      ctx.moveTo(fx0 + bw * 0.66, za);
      ctx.lineTo(fx0 + bw * 0.66, zb);
    } else {
      ctx.moveTo(fx0 + bw * 0.5, za);
      ctx.lineTo(fx0 + bw * 0.5, zb);
    }
  }
  ctx.strokeStyle = "rgba(70,62,52,0.34)";
  ctx.lineWidth = 1;
  ctx.stroke();
  stonework(ctx, lp, x0, y0, y1, 0, tall);
  // 垛齿
  const mw = ((fx1 - fx0) / 3) * 0.62;
  ctx.beginPath();
  for (let i = 0; i < 3; i++) ctx.rect(fx0 + ((fx1 - fx0) * i) / 3 + 0.03 * s, gy - (tall + 0.3) * s, mw, 0.3 * s);
  ctx.fillStyle = "#bdb3a0";
  ctx.fill();
  ctx.strokeStyle = INK;
  ctx.stroke();
  // 旗杆与大旗
  const px = lp.x(ob.x, ob.y);
  const base = lp.y(ob.y, tall);
  const top = base - 3.3 * lp.scale(ob.y);
  ctx.beginPath();
  ctx.moveTo(px, base);
  ctx.lineTo(px, top);
  ctx.strokeStyle = "#3a2c20";
  ctx.lineWidth = Math.max(1.6, 0.04 * s);
  ctx.stroke();
  const fw = 1.25 * s;
  const fh = 0.8 * s;
  ctx.beginPath();
  ctx.moveTo(px, top + 0.04 * s);
  ctx.quadraticCurveTo(px + fw * 0.5, top - 0.06 * s, px + fw, top + 0.05 * s);
  ctx.lineTo(px + fw * 0.94, top + fh * 0.55);
  ctx.lineTo(px + fw, top + fh);
  ctx.quadraticCurveTo(px + fw * 0.5, top + fh * 0.88, px, top + fh + 0.02 * s);
  ctx.closePath();
  ctx.fillStyle = banner;
  ctx.fill();
  ctx.strokeStyle = INK;
  ctx.lineWidth = 1.2;
  ctx.stroke();
  // 台脚的木箱
  ctx.fillStyle = "#b98a52";
  ctx.fillRect(fx1 - 0.15 * s, gy - 0.34 * s, 0.42 * s, 0.34 * s);
  ctx.strokeRect(fx1 - 0.15 * s, gy - 0.34 * s, 0.42 * s, 0.34 * s);
}
