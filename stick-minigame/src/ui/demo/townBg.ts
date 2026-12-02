/* 演示背景——"背后的小城还在转"的替身：暖金天空渐变、飘云、色块搭的街景、走动干活的火柴人。
   正片的城镇渲染在 src/render/ 另立；这里只服务 UI 演示，目的是让黑玻璃的通透看得出来：
   背景够亮、够饱和、有东西在动。画法是平涂色块 + 粗墨线（与图标同一副贴纸感）。 */

import { COLOR } from "@/render/tokens";

type Ctx = CanvasRenderingContext2D;
type P = readonly [number, number];
const TAU = Math.PI * 2;

/** 带墨线的色块 */
function block(ctx: Ctx, pts: ReadonlyArray<P>, fill: string, line = 2): void {
  ctx.beginPath();
  pts.forEach(([x, y], i) => (i === 0 ? ctx.moveTo(x, y) : ctx.lineTo(x, y)));
  ctx.closePath();
  ctx.fillStyle = fill;
  ctx.fill();
  if (line > 0) {
    ctx.strokeStyle = COLOR.ink;
    ctx.lineWidth = line;
    ctx.lineJoin = "round";
    ctx.stroke();
  }
}

function cloud(ctx: Ctx, x: number, y: number, s: number): void {
  ctx.fillStyle = "rgba(255, 252, 240, 0.92)";
  ctx.beginPath();
  ctx.arc(x, y, 16 * s, 0, TAU);
  ctx.arc(x + 20 * s, y - 9 * s, 21 * s, 0, TAU);
  ctx.arc(x + 44 * s, y - 2 * s, 16 * s, 0, TAU);
  ctx.arc(x + 24 * s, y + 6 * s, 18 * s, 0, TAU);
  ctx.fill();
}

/** 火柴人：原点在两脚之间。walk＝步态相位；arm 给了就举着工具干活。战斗演示背景也用它 */
export function stickman(ctx: Ctx, x: number, y: number, s: number, face: number, walk: number, arm?: number): void {
  ctx.save();
  ctx.translate(x, y);
  ctx.scale(s * face, s);
  ctx.strokeStyle = COLOR.ink;
  ctx.lineWidth = 3.4;
  ctx.lineCap = "round";
  ctx.lineJoin = "round";
  const a = Math.sin(walk) * 0.6;
  const hip = -30;
  const neck = -56;
  ctx.beginPath();
  ctx.arc(0, -66, 8.5, 0, TAU);
  ctx.moveTo(0, neck);
  ctx.lineTo(0, hip);
  ctx.moveTo(0, hip);
  ctx.lineTo(Math.sin(a) * 17, -Math.max(0, Math.sin(a)) * 5);
  ctx.moveTo(0, hip);
  ctx.lineTo(Math.sin(-a) * 17, -Math.max(0, -Math.sin(a)) * 5);
  ctx.stroke();
  ctx.beginPath();
  if (arm === undefined) {
    ctx.moveTo(0, neck + 4);
    ctx.lineTo(Math.sin(-a) * 15, -34);
    ctx.moveTo(0, neck + 4);
    ctx.lineTo(Math.sin(a) * 15, -34);
    ctx.stroke();
  } else {
    // 干活：一只手抡锤，锤头跟着手走
    const hx = Math.cos(arm) * 19;
    const hy = neck + 6 + Math.sin(arm) * 19;
    ctx.moveTo(0, neck + 4);
    ctx.lineTo(hx, hy);
    ctx.moveTo(0, neck + 4);
    ctx.lineTo(12, -36);
    ctx.stroke();
    ctx.lineWidth = 3;
    ctx.beginPath();
    ctx.moveTo(hx, hy);
    ctx.lineTo(hx + Math.cos(arm - 1.2) * 15, hy + Math.sin(arm - 1.2) * 15);
    ctx.stroke();
    ctx.fillStyle = "#6f7378";
    ctx.fillRect(hx + Math.cos(arm - 1.2) * 13 - 5, hy + Math.sin(arm - 1.2) * 13 - 5, 11, 11);
  }
  ctx.restore();
}

interface House {
  /** 街上的位置（0..1 宽） */
  u: number;
  w: number;
  h: number;
  wall: string;
  roof: string;
  /** 0＝后排，越大越靠前 */
  depth: number;
  hall?: boolean;
  chimney?: boolean;
  site?: boolean;
}

const STREET: House[] = [
  { u: 0.5, w: 100, h: 94, wall: "#e6c279", roof: "#b5563c", depth: 0, hall: true },
  { u: 0.13, w: 66, h: 60, wall: "#d9a45a", roof: "#8a5a34", depth: 0.45 },
  { u: 0.86, w: 68, h: 0, wall: "#c9b48a", roof: "#8a5a34", depth: 0.45, site: true },
  { u: 0.34, w: 62, h: 54, wall: "#efd794", roof: "#7a8a4a", depth: 0.85 },
  { u: 0.69, w: 76, h: 58, wall: "#a7a0a0", roof: "#55565c", depth: 0.85, chimney: true },
];

function drawHouse(ctx: Ctx, o: House, cx: number, gy: number, k: number, t: number): void {
  const w = o.w * k;
  const h = o.h * k;
  const x = cx - w / 2;
  const y = gy - h;
  if (o.site) {
    // 工地：立架 + 慢慢长高的墙（8 秒一轮）
    const rise = (Math.sin(t * 0.8) * 0.5 + 0.5) * 34 + 14;
    block(ctx, [[x, gy], [x + w, gy], [x + w, gy - 8], [x, gy - 8]], "#b99a6a");
    block(ctx, [[x + 6, gy - 8], [x + w - 6, gy - 8], [x + w - 6, gy - 8 - rise], [x + 6, gy - 8 - rise]], "#dcc08a", 0);
    ctx.strokeStyle = COLOR.ink;
    ctx.lineWidth = 2.2;
    ctx.beginPath();
    for (let i = 0; i <= 2; i++) {
      ctx.moveTo(x + 4 + ((w - 8) * i) / 2, gy);
      ctx.lineTo(x + 4 + ((w - 8) * i) / 2, gy - 62 * k);
    }
    ctx.moveTo(x + 2, gy - 60 * k);
    ctx.lineTo(x + w - 2, gy - 60 * k);
    ctx.moveTo(x + 2, gy - 60 * k);
    ctx.lineTo(x + w - 2, gy - 6);
    ctx.stroke();
    stickman(ctx, cx + w * 0.62, gy + 10, k * 0.92, -1, 0, -0.5 + Math.sin(t * 5.5) * 0.85);
    return;
  }
  block(ctx, [[x, gy], [x, y], [x + w, y], [x + w, gy]], o.wall);
  block(ctx, [[x - 6 * k, y + 2], [cx, y - w * 0.46], [x + w + 6 * k, y + 2]], o.roof);
  if (o.chimney) block(ctx, [[x + w * 0.68, y - 4], [x + w * 0.68, y - 26 * k], [x + w * 0.84, y - 26 * k], [x + w * 0.84, y - 4]], "#7d6a5c", 0);
  // 门与窗
  ctx.fillStyle = COLOR.ink;
  ctx.fillRect(cx - 8 * k, gy - 26 * k, 16 * k, 26 * k);
  const win = (wx: number, wy: number): void => {
    ctx.fillStyle = o.hall ? "#ffe9a8" : "#f6e6a8";
    ctx.fillRect(wx, wy, 14 * k, 12 * k);
    ctx.strokeStyle = COLOR.ink;
    ctx.lineWidth = 1.6;
    ctx.strokeRect(wx, wy, 14 * k, 12 * k);
  };
  win(x + 10 * k, y + 14 * k);
  win(x + w - 24 * k, y + 14 * k);
  if (o.hall) {
    win(cx - 7 * k, y + 14 * k);
    win(x + 14 * k, y + 38 * k);
    win(x + w - 28 * k, y + 38 * k);
    // 旗：杆 + 随风摆的三角旗
    const top = y - w * 0.46;
    ctx.strokeStyle = COLOR.ink;
    ctx.lineWidth = 2.4;
    ctx.beginPath();
    ctx.moveTo(cx, top);
    ctx.lineTo(cx, top - 30 * k);
    ctx.stroke();
    const flap = Math.sin(t * 3.2) * 3;
    block(ctx, [[cx, top - 30 * k], [cx + 22 * k + flap, top - 24 * k + flap * 0.5], [cx, top - 18 * k]], "#f2ad40", 1.8);
  }
  if (o.chimney) {
    // 烟：四团错相位的圆，升起变大变淡
    const sx = x + w * 0.76;
    const sy = y - 26 * k;
    for (let i = 0; i < 4; i++) {
      const age = (t * 0.32 + i * 0.25) % 1;
      ctx.fillStyle = `rgba(255, 252, 245, ${((1 - age) * 0.62).toFixed(3)})`;
      ctx.beginPath();
      ctx.arc(sx + age * 16 + Math.sin(age * 6 + i) * 4, sy - age * 78, 5 + age * 11, 0, TAU);
      ctx.fill();
    }
  }
}

/** 前景：右下角一棵大树、路下散布的草丛小花——压在面板与页签栏后面，透过玻璃正好看见在晃 */
function foreground(ctx: Ctx, w: number, h: number, t: number): void {
  const sway = Math.sin(t * 0.8) * 2;
  const tx = w * 0.935;
  const ty = h + 6;
  block(ctx, [[tx - 8, ty], [tx - 6, ty - 66], [tx + 6, ty - 66], [tx + 8, ty]], "#7a5230", 2);
  // 叶子不描墨线：隔着玻璃描边会浮出一圈圈线，平涂只留一团柔和的暗影
  const leaf = (x: number, y: number, r: number, fill: string): void => {
    ctx.beginPath();
    ctx.arc(x, y, r, 0, TAU);
    ctx.fillStyle = fill;
    ctx.fill();
  };
  leaf(tx - 32 + sway, ty - 70, 30, "#5f9a44");
  leaf(tx + 28 + sway, ty - 68, 27, "#5f9a44");
  leaf(tx + sway, ty - 94, 40, "#6fae4e");
  leaf(tx - 12 + sway, ty - 106, 17, "#8cc25e");
  // 草丛与小花：位置由下标定死，不随帧变
  const petals = ["#f2ad40", "#e86a5a", "#f6f0dc"];
  for (let i = 0; i < 9; i++) {
    const x = ((i * 71 + 46) % (w - 24)) + 12;
    const y = h * 0.655 + ((i * 53) % Math.max(40, h * 0.2));
    ctx.lineWidth = 2.2;
    ctx.strokeStyle = "#4f8a3c";
    ctx.beginPath();
    ctx.moveTo(x, y);
    ctx.lineTo(x + Math.sin(t * 2 + i) * 1.5, y - 12);
    ctx.moveTo(x - 5, y);
    ctx.lineTo(x - 8, y - 8);
    ctx.moveTo(x + 5, y);
    ctx.lineTo(x + 8, y - 8);
    ctx.stroke();
    ctx.fillStyle = petals[i % 3];
    for (let k = 0; k < 4; k++) {
      ctx.beginPath();
      ctx.arc(x + Math.cos((k * Math.PI) / 2) * 4, y - 14 + Math.sin((k * Math.PI) / 2) * 4, 3.6, 0, TAU);
      ctx.fill();
    }
    ctx.fillStyle = "#f6e6a8";
    ctx.beginPath();
    ctx.arc(x, y - 14, 2.6, 0, TAU);
    ctx.fill();
  }
}

/** 画整张小城背景。t＝秒（动画时间）。
    竖向分区：天空 0~40%，街景 40~59%，前景草地到底——抽屉/模态露出的那一段（约 22%~44%）
    正好是远山、屋顶、飞鸟与太阳，背后始终有东西在动 */
export function drawTown(ctx: Ctx, w: number, h: number, t: number): void {
  const horizon = h * 0.4;
  const sky = ctx.createLinearGradient(0, 0, 0, horizon);
  sky.addColorStop(0, "#f9e6b4");
  sky.addColorStop(0.55, "#f4c97e");
  sky.addColorStop(1, "#eaa860");
  ctx.fillStyle = sky;
  ctx.fillRect(0, 0, w, horizon + 2);
  const sun = ctx.createRadialGradient(w * 0.8, h * 0.21, 4, w * 0.8, h * 0.21, 104);
  sun.addColorStop(0, "rgba(255, 250, 222, 0.98)");
  sun.addColorStop(0.22, "rgba(255, 236, 170, 0.75)");
  sun.addColorStop(1, "rgba(255, 224, 150, 0)");
  ctx.fillStyle = sun;
  ctx.fillRect(0, 0, w, horizon);
  const span = w + 220;
  cloud(ctx, ((t * 9 + 40) % span) - 110, h * 0.05, 1);
  cloud(ctx, ((t * 6 + 260) % span) - 110, h * 0.125, 0.72);
  cloud(ctx, ((t * 4 + 520) % span) - 110, h * 0.265, 0.8);
  cloud(ctx, ((t * 5 + 760) % span) - 110, h * 0.315, 0.5);
  // 飞鸟：三个小"人"字横穿天空
  ctx.strokeStyle = COLOR.ink;
  ctx.lineWidth = 1.8;
  ctx.beginPath();
  for (let i = 0; i < 3; i++) {
    const bx = ((t * 26 + i * 54) % (w + 120)) - 60;
    const by = h * 0.225 + i * 12 + Math.sin(t * 2 + i) * 4;
    const flap = Math.sin(t * 7 + i * 2) * 3;
    ctx.moveTo(bx - 6, by + flap);
    ctx.lineTo(bx, by);
    ctx.lineTo(bx + 6, by + flap);
  }
  ctx.stroke();
  // 远山
  ctx.fillStyle = "#9fc0b4";
  ctx.beginPath();
  ctx.ellipse(w * 0.22, horizon + 30, w * 0.42, 88, 0, Math.PI, TAU);
  ctx.fill();
  ctx.fillStyle = "#7fb0a2";
  ctx.beginPath();
  ctx.ellipse(w * 0.84, horizon + 36, w * 0.36, 72, 0, Math.PI, TAU);
  ctx.fill();
  // 草地
  const grass = ctx.createLinearGradient(0, horizon, 0, h);
  grass.addColorStop(0, "#bcd466");
  grass.addColorStop(1, "#7fae4e");
  ctx.fillStyle = grass;
  ctx.fillRect(0, horizon, w, h - horizon);
  // 耕地：几道斜的麦垄
  ctx.strokeStyle = "#e2c766";
  ctx.lineWidth = 4;
  ctx.beginPath();
  for (let i = 0; i < 5; i++) {
    ctx.moveTo(w * 0.03, horizon + 16 + i * 7);
    ctx.lineTo(w * 0.2, horizon + 10 + i * 7);
  }
  ctx.stroke();
  // 街：后排在先，前排压在后排上
  const k = Math.min(1, w / 390);
  const gy = h * 0.52;
  for (const hs of STREET) drawHouse(ctx, hs, w * hs.u, gy + hs.depth * 16, k * (1 + hs.depth * 0.06), t);
  // 路
  const ry = gy + 28;
  block(ctx, [[0, ry], [w, ry], [w, ry + 30], [0, ry + 30]], "#dcbf7c", 0);
  ctx.fillStyle = "#c7a765";
  for (let i = 0; i < 9; i++) ctx.fillRect(((i * 53 + 20) % w) | 0, ry + 12 + (i % 2) * 7, 9, 3);
  ctx.fillStyle = COLOR.ink;
  ctx.fillRect(0, ry - 1.5, w, 2);
  // 赶路的火柴人：各自不同的速度与相位，走到头折返
  const walkers: [number, number, number][] = [
    [0.23, 0.11, 0],
    [0.17, -0.085, 2.1],
    [0.3, 0.064, 4.2],
  ];
  for (const [amp, spd, ph] of walkers) {
    const p = t * spd + ph;
    stickman(ctx, w * (0.5 + amp * Math.sin(p)), ry + 29, k * 0.96, Math.cos(p) >= 0 ? 1 : -1, t * 7.5);
  }
  foreground(ctx, w, h, t);
}
