/* 工事的画法——城墙、城门、箭塔、拒马。每个函数把一件障碍物整体画进一张离屏小图（见 obstacles.ts），
   小图里用自己的局部投影 lp，所以这里一律用世界坐标作画：x 沿战场、y 纵深、z 高度，单位＝身高 H。
   看得见面的是物体的左侧面（朝向攻方）、近端面（朝向相机）与顶面——斜二测投影下这三面可见。
   石墙的质感只靠两样：几道水平石层与错缝的竖缝；不在小图里堆细节，屏幕上它只有几十像素宽。 */

import type { ViewObstacle } from "../battleView";
import { VIEW, type Projection } from "../camera";

type Ctx = CanvasRenderingContext2D;

const STONE = "#b8ad98";
const STONE_DK = "#9a8f7a";
const STONE_LT = "#cfc5b0";
const MORTAR = "rgba(70,62,52,0.34)";
const INK = "rgba(43,38,34,0.6)";
const WOOD = "#8a5f36";
const WOOD_DK = "#4a321c";
const IRON = "#474c52";

/** 各类障碍物的默认高度（H）；视图给了 tall 就用视图的 */
export const DEFAULT_TALL: Record<ViewObstacle["kind"], number> = { chevaux: 1, wall: 3.2, gate: 3.2, tower: 4.4, house: 2.4, post: 2 };

/** 沿 x 的竖直面（物体的左侧面）：y 从 y0 到 y1，高从 z0 到 z1。上下沿按透视画成微弯的曲线 */
export function sideFace(ctx: Ctx, lp: Projection, x: number, y0: number, y1: number, z0: number, z1: number): void {
  const n = 4;
  ctx.moveTo(lp.x(x, y0), lp.y(y0, z0));
  for (let i = 1; i <= n; i++) {
    const y = y0 + ((y1 - y0) * i) / n;
    ctx.lineTo(lp.x(x, y), lp.y(y, z0));
  }
  for (let i = n - 1; i >= 0; i--) {
    const y = y0 + ((y1 - y0) * i) / n;
    ctx.lineTo(lp.x(x, y), lp.y(y, z1));
  }
  ctx.closePath();
}

/** 正对相机的竖直面（y 固定）：x 从 x0 到 x1，高从 z0 到 z1 */
export function frontFace(ctx: Ctx, lp: Projection, y: number, x0: number, x1: number, z0: number, z1: number): void {
  const s = lp.scale(y);
  ctx.moveTo(lp.x(x0, y), lp.y(y, z0));
  ctx.lineTo(lp.x(x1, y), lp.y(y, z0));
  ctx.lineTo(lp.x(x1, y), lp.y(y, z0) - (z1 - z0) * s);
  ctx.lineTo(lp.x(x0, y), lp.y(y, z0) - (z1 - z0) * s);
  ctx.closePath();
}

/** 水平面（顶面） */
export function topFace(ctx: Ctx, lp: Projection, x0: number, x1: number, y0: number, y1: number, z: number): void {
  const n = 4;
  ctx.moveTo(lp.x(x0, y0), lp.y(y0, z));
  for (let i = 1; i <= n; i++) {
    const y = y0 + ((y1 - y0) * i) / n;
    ctx.lineTo(lp.x(x0, y), lp.y(y, z));
  }
  for (let i = n; i >= 0; i--) {
    const y = y0 + ((y1 - y0) * i) / n;
    ctx.lineTo(lp.x(x1, y), lp.y(y, z));
  }
  ctx.closePath();
}

/** 石砌面上的石层与错缝竖缝 */
export function stonework(ctx: Ctx, lp: Projection, x: number, y0: number, y1: number, z0: number, z1: number): void {
  const rows = Math.floor((z1 - z0) / 0.48);
  ctx.beginPath();
  for (let r = 1; r <= rows; r++) {
    const z = z0 + r * 0.48;
    ctx.moveTo(lp.x(x, y0), lp.y(y0, z));
    for (let i = 1; i <= 4; i++) {
      const y = y0 + ((y1 - y0) * i) / 4;
      ctx.lineTo(lp.x(x, y), lp.y(y, z));
    }
  }
  for (let r = 0; r < rows; r++) {
    const za = z0 + r * 0.48 + 0.04;
    const zb = Math.min(z1, z0 + (r + 1) * 0.48) - 0.04;
    for (let y = y0 + (r % 2 ? 0.46 : 0.2); y < y1; y += 0.66) {
      ctx.moveTo(lp.x(x, y), lp.y(y, za));
      ctx.lineTo(lp.x(x, y), lp.y(y, zb));
    }
  }
  ctx.strokeStyle = MORTAR;
  ctx.lineWidth = 1;
  ctx.stroke();
}

/** 女儿墙上的垛齿：沿外侧边一排，齿间是射击口 */
function merlons(ctx: Ctx, lp: Projection, x: number, y0: number, y1: number, z: number, h: number, thick: number): void {
  const period = 0.92;
  // 矮墙基：沿外侧边连续的一段，垛齿从它上面长出来——没有它垛齿像一排孤零零的牙
  ctx.beginPath();
  sideFace(ctx, lp, x, y0, y1, z, z + 0.16);
  ctx.fillStyle = STONE_DK;
  ctx.fill();
  ctx.beginPath();
  topFace(ctx, lp, x, x + thick, y0, y1, z + 0.16);
  ctx.fillStyle = STONE_LT;
  ctx.fill();
  ctx.strokeStyle = INK;
  ctx.lineWidth = 1;
  ctx.stroke();
  const left = (): void => {
    ctx.beginPath();
    for (let m = Math.floor(y0 / period) * period; m < y1; m += period) {
      const a = Math.max(y0, m);
      const b = Math.min(y1, m + 0.56);
      if (b - a < 0.04) continue;
      sideFace(ctx, lp, x, a, b, z + 0.13, z + h);
    }
  };
  left();
  ctx.fillStyle = STONE;
  ctx.fill();
  ctx.strokeStyle = INK;
  ctx.lineWidth = 1;
  ctx.stroke();
  ctx.beginPath();
  for (let m = Math.floor(y0 / period) * period; m < y1; m += period) {
    const a = Math.max(y0, m);
    const b = Math.min(y1, m + 0.56);
    if (b - a < 0.04) continue;
    topFace(ctx, lp, x, x + thick, a, b, z + h);
  }
  ctx.fillStyle = STONE_LT;
  ctx.fill();
  ctx.stroke();
}

/** 城门：左侧面上的拱门——门框、木门、竖板缝、铁箍。broken＝已被砸开：门洞黑洞＋残板 */
function gateDoor(ctx: Ctx, lp: Projection, x: number, ob: ViewObstacle, broken: boolean): void {
  const d0 = ob.y + 0.3;
  const d1 = ob.y + ob.h - 0.3;
  const r = (d1 - d0) / 2;
  const zm = (d0 + d1) / 2;
  const zs = 1.5;
  const arch = (e: number): void => {
    ctx.moveTo(lp.x(x, d0 - e), lp.y(d0 - e, 0));
    ctx.lineTo(lp.x(x, d0 - e), lp.y(d0 - e, zs));
    for (let i = 0; i <= 8; i++) {
      const a = Math.PI - (i * Math.PI) / 8;
      const y = zm - (r + e) * Math.cos(a);
      ctx.lineTo(lp.x(x, y), lp.y(y, zs + (r + e) * Math.sin(a)));
    }
    ctx.lineTo(lp.x(x, d1 + e), lp.y(d1 + e, 0));
    ctx.closePath();
  };
  ctx.beginPath();
  arch(0.2);
  ctx.fillStyle = "#b49c74";
  ctx.fill();
  ctx.strokeStyle = INK;
  ctx.lineWidth = 1.2;
  ctx.stroke();
  ctx.beginPath();
  arch(0);
  if (broken) {
    // 破门：门洞黑洞，底下留几截撕断的门板，门前一堆碎木石
    ctx.fillStyle = "#1c1612";
    ctx.fill();
    ctx.beginPath();
    const stub = (y: number, w: number, top: number): void => {
      ctx.moveTo(lp.x(x, y), lp.y(y, 0));
      ctx.lineTo(lp.x(x, y), lp.y(y, top));
      ctx.lineTo(lp.x(x, y + w * 0.5), lp.y(y + w * 0.5, top + 0.12));
      ctx.lineTo(lp.x(x, y + w), lp.y(y + w, top - 0.08));
      ctx.lineTo(lp.x(x, y + w), lp.y(y + w, 0));
      ctx.closePath();
    };
    stub(d0, 0.16, 0.7);
    stub(d0 + 0.26, 0.12, 0.36);
    stub(d1 - 0.14, 0.14, 0.9);
    ctx.fillStyle = WOOD_DK;
    ctx.fill();
    ctx.beginPath();
    for (let i = 0; i < 5; i++) {
      const y = d0 + 0.12 + i * 0.27;
      const gx = lp.x(x - 0.32 + (i % 2) * 0.12, y);
      const gy = lp.y(y, 0);
      const r = lp.scale(y) * 0.07;
      ctx.moveTo(gx + r, gy);
      ctx.lineTo(gx + r * 0.3, gy - r * 0.9);
      ctx.lineTo(gx - r * 0.7, gy - r * 0.5);
      ctx.lineTo(gx - r, gy);
    }
    ctx.fillStyle = STONE_DK;
    ctx.fill();
    return;
  }
  ctx.fillStyle = WOOD;
  ctx.fill();
  ctx.strokeStyle = INK;
  ctx.lineWidth = 1;
  ctx.stroke();
  ctx.beginPath();
  for (let k = 1; k < 4; k++) {
    const y = d0 + ((d1 - d0) * k) / 4;
    const top = zs + Math.sqrt(Math.max(0, r * r - (y - zm) * (y - zm)));
    ctx.moveTo(lp.x(x, y), lp.y(y, 0.03));
    ctx.lineTo(lp.x(x, y), lp.y(y, top - 0.03));
  }
  ctx.strokeStyle = "#33220f";
  ctx.lineWidth = 1.2;
  ctx.stroke();
  ctx.beginPath();
  for (const z of [0.5, 1.1]) {
    ctx.moveTo(lp.x(x, d0 + 0.03), lp.y(d0 + 0.03, z));
    ctx.lineTo(lp.x(x, d1 - 0.03), lp.y(d1 - 0.03, z));
  }
  ctx.strokeStyle = IRON;
  ctx.lineWidth = Math.max(1.6, lp.scale(zm) * 0.07);
  ctx.stroke();
}

/** 一段城墙（或带门的城门段） */
function wall(ctx: Ctx, lp: Projection, ob: ViewObstacle): void {
  const x = ob.x;
  const y0 = ob.y;
  const y1 = ob.y + ob.h;
  const tall = ob.tall ?? DEFAULT_TALL.wall;
  const end = y1 >= VIEW.depth - 0.05;
  ctx.beginPath();
  sideFace(ctx, lp, x, y0, y1, 0, tall);
  ctx.fillStyle = STONE;
  ctx.fill();
  ctx.beginPath();
  sideFace(ctx, lp, x, y0, y1, 0, 0.26);
  ctx.fillStyle = STONE_DK;
  ctx.fill();
  stonework(ctx, lp, x, y0, y1, 0.26, tall);
  ctx.beginPath();
  topFace(ctx, lp, x, x + ob.w, y0, y1, tall);
  ctx.fillStyle = STONE_LT;
  ctx.fill();
  ctx.strokeStyle = INK;
  ctx.lineWidth = 1;
  ctx.stroke();
  merlons(ctx, lp, x, y0, y1, tall, 0.42, 0.24);
  if (ob.kind === "gate") gateDoor(ctx, lp, x, ob, ob.broken === true);
  if (end) wallEnd(ctx, lp, ob, tall);
}

/** 城墙近端：正对相机的端面，外挑一座与垛口齐平的堡座。
 *  堡座刻意不高过垛口：墙头的弓手可能就站在它后面，高出一截就把人挡没了 */
function wallEnd(ctx: Ctx, lp: Projection, ob: ViewObstacle, tall: number): void {
  const y = ob.y + ob.h;
  const x0 = ob.x;
  const x1 = ob.x + ob.w;
  const bx0 = x0 - 0.45;
  const bx1 = x1 + 0.45;
  const by = y - 0.5;
  ctx.beginPath();
  sideFace(ctx, lp, bx0, by, y, 0, tall);
  ctx.fillStyle = STONE_DK;
  ctx.fill();
  ctx.strokeStyle = INK;
  ctx.lineWidth = 1;
  ctx.stroke();
  stonework(ctx, lp, bx0, by, y, 0.26, tall);
  const s = lp.scale(y);
  const gy = lp.y(y, 0);
  const fx0 = lp.x(bx0, y);
  const fx1 = lp.x(bx1, y);
  ctx.beginPath();
  frontFace(ctx, lp, y, bx0, bx1, 0, tall);
  ctx.fillStyle = STONE_LT;
  ctx.fill();
  ctx.strokeStyle = INK;
  ctx.stroke();
  ctx.beginPath();
  frontFace(ctx, lp, y, x0, x1, 0, 0.26);
  ctx.fillStyle = STONE_DK;
  ctx.fill();
  ctx.beginPath();
  for (let z = 0.5; z < tall; z += 0.48) {
    ctx.moveTo(fx0, gy - z * s);
    ctx.lineTo(fx1, gy - z * s);
  }
  ctx.strokeStyle = MORTAR;
  ctx.lineWidth = 1;
  ctx.stroke();
  // 堡座正面上沿的垛齿与箭窗
  const mw = ((fx1 - fx0) / 3) * 0.6;
  ctx.beginPath();
  for (let i = 0; i < 3; i++) ctx.rect(fx0 + ((fx1 - fx0) * i) / 3 + 0.03 * s, gy - (tall + 0.42) * s, mw, 0.42 * s);
  ctx.fillStyle = STONE_LT;
  ctx.fill();
  ctx.strokeStyle = INK;
  ctx.stroke();
  ctx.fillStyle = "#2a241f";
  ctx.fillRect(lp.x(x0 + ob.w / 2, y) - 0.04 * s, gy - tall * s + 0.3 * s, 0.08 * s, 0.42 * s);
  // 堡座左外沿的垛齿
  merlons(ctx, lp, bx0, by, y, tall, 0.42, 0.24);
}

/** 箭塔：方塔，顶上带垛口，正面挂旗 */
function tower(ctx: Ctx, lp: Projection, ob: ViewObstacle): void {
  const x0 = ob.x;
  const x1 = ob.x + ob.w;
  const y0 = ob.y;
  const y1 = ob.y + ob.h;
  const tall = ob.tall ?? DEFAULT_TALL.tower;
  ctx.beginPath();
  sideFace(ctx, lp, x0, y0, y1, 0, tall);
  ctx.fillStyle = STONE;
  ctx.fill();
  stonework(ctx, lp, x0, y0, y1, 0, tall);
  ctx.beginPath();
  frontFace(ctx, lp, y1, x0, x1, 0, tall);
  ctx.fillStyle = STONE_LT;
  ctx.fill();
  ctx.strokeStyle = INK;
  ctx.lineWidth = 1;
  ctx.stroke();
  ctx.beginPath();
  for (let z = 0.5; z < tall; z += 0.48) {
    ctx.moveTo(lp.x(x0, y1), lp.y(y1, z));
    ctx.lineTo(lp.x(x1, y1), lp.y(y1, z));
  }
  ctx.strokeStyle = MORTAR;
  ctx.stroke();
  const s = lp.scale(y1);
  const gy = lp.y(y1, 0);
  const cx = lp.x((x0 + x1) / 2, y1);
  ctx.fillStyle = "#2a241f";
  ctx.fillRect(cx - 0.04 * s, gy - tall * s + 0.3 * s, 0.08 * s, 0.5 * s);
  ctx.fillRect(cx - 0.04 * s, gy - tall * s + 1.3 * s, 0.08 * s, 0.5 * s);
  // 挂旗
  ctx.fillStyle = "#854540";
  ctx.beginPath();
  ctx.moveTo(cx + 0.2 * s, gy - tall * s + 0.35 * s);
  ctx.lineTo(cx + 0.42 * s, gy - tall * s + 0.35 * s);
  ctx.lineTo(cx + 0.42 * s, gy - tall * s + 1.35 * s);
  ctx.lineTo(cx + 0.31 * s, gy - tall * s + 1.2 * s);
  ctx.lineTo(cx + 0.2 * s, gy - tall * s + 1.35 * s);
  ctx.closePath();
  ctx.fill();
  ctx.beginPath();
  topFace(ctx, lp, x0, x1, y0, y1, tall);
  ctx.fillStyle = STONE_LT;
  ctx.fill();
  ctx.strokeStyle = INK;
  ctx.stroke();
  merlons(ctx, lp, x0, y0, y1, tall, 0.4, 0.22);
}

/** 拒马：两副交叉木架用横木连起来，朝攻方斜插尖桩 */
function chevaux(ctx: Ctx, lp: Projection, ob: ViewObstacle): void {
  const x0 = ob.x;
  const x1 = ob.x + ob.w;
  const ya = ob.y + 0.32;
  const yb = ob.y + ob.h - 0.32;
  const h = ob.tall ?? DEFAULT_TALL.chevaux;
  const seg = (ax: number, ay: number, az: number, bx: number, by: number, bz: number): void => {
    ctx.moveTo(lp.x(ax, ay), lp.y(ay, az));
    ctx.lineTo(lp.x(bx, by), lp.y(by, bz));
  };
  ctx.beginPath();
  for (const y of [ya, yb]) {
    seg(x0 + 0.12, y, 0.02, x1 - 0.12, y, h);
    seg(x1 - 0.12, y, 0.02, x0 + 0.12, y, h);
  }
  seg((x0 + x1) / 2, ya, h * 0.56, (x0 + x1) / 2, yb, h * 0.56);
  // 尖桩：从横木朝左上斜出
  for (let k = 0; k <= 3; k++) {
    const y = ya + ((yb - ya) * k) / 3;
    seg((x0 + x1) / 2, y, h * 0.56, x0 - 0.5, y, h * 0.56 + 0.34);
  }
  ctx.strokeStyle = WOOD;
  ctx.lineWidth = Math.max(2, lp.scale(ob.y) * 0.075);
  ctx.lineCap = "round";
  ctx.stroke();
  ctx.strokeStyle = INK;
  ctx.lineWidth = 1;
  ctx.stroke();
  // 桩尖削白
  ctx.beginPath();
  for (let k = 0; k <= 3; k++) {
    const y = ya + ((yb - ya) * k) / 3;
    seg(x0 - 0.5 + 0.17, y, h * 0.56 + 0.34 - 0.11, x0 - 0.5, y, h * 0.56 + 0.34);
  }
  ctx.strokeStyle = "#d9cdb2";
  ctx.lineWidth = Math.max(1.5, lp.scale(ob.y) * 0.045);
  ctx.stroke();
}

/** 按种类分派 */
export function paintObstacle(ctx: Ctx, lp: Projection, ob: ViewObstacle): void {
  ctx.lineJoin = "round";
  if (ob.kind === "wall" || ob.kind === "gate") wall(ctx, lp, ob);
  else if (ob.kind === "tower") tower(ctx, lp, ob);
  else if (ob.kind === "chevaux") chevaux(ctx, lp, ob);
}

/** 供逐帧覆盖层定位城门：门洞在世界里的范围 */
export function gateSpan(ob: ViewObstacle): [number, number, number] {
  return [ob.y + 0.3, ob.y + ob.h - 0.3, 1.5 + (ob.h - 0.6) / 2];
}
