/* 特效——命中火花与飘字伤害、格挡、阵亡、号令、溃逃、破门，以及城镇的占领进度环。
   视图给的是每条特效的归一化寿命 t（0→1），这里只管按 t 画；倍速、暂停、定格都由视图那边的时间说了算。
   文字用手写体（StickHand），墨色描边保证亮地暗地都读得清；爆头的字更大更红。
   火花这类同形状的笔画并成一条路径；文字只能逐条发，好在同屏没几条。 */

import type { BattleView } from "../battleView";
import type { Projection } from "../camera";
import { TAU, clamp, hash2 } from "../sketch";
import { FONT_FAMILY } from "../tokens";

type Ctx = CanvasRenderingContext2D;

const INK = "rgba(20,16,12,0.9)";

/** 一行带墨边的字 */
function label(ctx: Ctx, text: string, x: number, y: number, size: number, color: string): void {
  ctx.font = `${size}px ${FONT_FAMILY.hand}`;
  ctx.lineWidth = Math.max(3, size * 0.2);
  ctx.strokeStyle = INK;
  ctx.strokeText(text, x, y);
  ctx.fillStyle = color;
  ctx.fillText(text, x, y);
}

function sparks(ctx: Ctx, view: BattleView, proj: Projection, crit: boolean): void {
  ctx.beginPath();
  for (const f of view.fx) {
    if ((f.kind === "crit") !== crit || (f.kind !== "hit" && f.kind !== "crit")) continue;
    const sx = proj.x(f.x, f.y);
    const sy = proj.y(f.y, f.z);
    const sc = proj.scale(f.y);
    const n = crit ? 8 : 5;
    const len = (crit ? 0.36 : 0.24) * sc * (1 - f.t * 0.55);
    const rot = (f.x * 3.1) % TAU;
    for (let i = 0; i < n; i++) {
      const a = (i / n) * TAU + rot;
      const r0 = len * (0.3 + f.t * 1.1);
      const r1 = r0 + len * 0.55;
      ctx.moveTo(sx + Math.cos(a) * r0, sy + Math.sin(a) * r0);
      ctx.lineTo(sx + Math.cos(a) * r1, sy + Math.sin(a) * r1);
    }
  }
  ctx.strokeStyle = crit ? "#ff8a4d" : "#fff3c4";
  ctx.lineWidth = 2;
  ctx.stroke();
}

export function drawFx(ctx: Ctx, view: BattleView, proj: Projection): void {
  if (!view.fx.length) return;
  ctx.lineCap = "round";
  ctx.textAlign = "center";
  ctx.textBaseline = "middle";
  ctx.globalAlpha = 1;
  sparks(ctx, view, proj, false);
  sparks(ctx, view, proj, true);

  // 阵亡：一小圈墨色的气与几道散线
  ctx.beginPath();
  for (const f of view.fx) {
    if (f.kind !== "death") continue;
    const sx = proj.x(f.x, f.y);
    const sy = proj.y(f.y, 0.35);
    const r = proj.scale(f.y) * (0.25 + f.t * 0.4);
    ctx.moveTo(sx + r, sy);
    ctx.arc(sx, sy, r, 0, TAU);
  }
  ctx.strokeStyle = "rgba(30,24,18,0.42)";
  ctx.lineWidth = 2;
  ctx.stroke();

  for (const f of view.fx) {
    const sx = proj.x(f.x, f.y);
    const sy = proj.y(f.y, f.z);
    const sc = proj.scale(f.y);
    const t = f.t;
    if (f.kind === "hit" || f.kind === "crit") {
      if (!f.text) continue;
      // 飘字：弹出、上飘、后四成淡出
      const pop = 1 + 0.55 * Math.max(0, 1 - t / 0.16);
      ctx.globalAlpha = t < 0.6 ? 1 : 1 - (t - 0.6) / 0.4;
      // 横向按挨打的位置错开：近战里几个人挤在一处，字全竖着排在一条线上就没法读
      const jx = (hash2(f.x * 7.1 + f.y * 3.3, 9.7) - 0.5) * sc * 0.5;
      label(ctx, f.text, sx + sc * 0.12 + jx, sy - sc * 0.5 - t * 30, (f.kind === "crit" ? 21 : 14) * pop, f.kind === "crit" ? "#ff6a4a" : f.side === 0 ? "#ffb3a6" : "#fffaf0");
    } else if (f.kind === "block") {
      ctx.globalAlpha = t < 0.7 ? 1 : 1 - (t - 0.7) / 0.3;
      // 盾面一闪：一圈短弧
      ctx.beginPath();
      ctx.arc(sx, sy, sc * (0.2 + t * 0.22), -1.2, 1.2);
      ctx.strokeStyle = "#e6f0f8";
      ctx.lineWidth = 3 * (1 - t);
      ctx.stroke();
      label(ctx, "格挡", sx, sy - sc * 0.55 - t * 18, 13, "#dfeaf5");
    } else if (f.kind === "order") {
      ctx.globalAlpha = t < 0.65 ? 1 : 1 - (t - 0.65) / 0.35;
      label(ctx, f.text ?? "号令", sx, sy - sc * 0.9 - t * 26, 16, f.side === 0 ? "#f2c36a" : "#ff9c86");
    } else if (f.kind === "rout") {
      ctx.globalAlpha = t < 0.65 ? 1 : 1 - (t - 0.65) / 0.35;
      // 三道惊慌的短线
      ctx.beginPath();
      for (let i = -1; i <= 1; i++) {
        const a = -Math.PI / 2 + i * 0.5;
        const r0 = sc * (0.34 + t * 0.2);
        ctx.moveTo(sx + Math.cos(a) * r0, sy - sc * 0.5 + Math.sin(a) * r0);
        ctx.lineTo(sx + Math.cos(a) * (r0 + sc * 0.14), sy - sc * 0.5 + Math.sin(a) * (r0 + sc * 0.14));
      }
      ctx.strokeStyle = "#fad14d";
      ctx.lineWidth = 2.2;
      ctx.stroke();
      label(ctx, "溃逃", sx, sy - sc * 0.95 - t * 22, 15, "#fad14d");
    } else if (f.kind === "break") {
      // 破门：木屑四溅（带重力）＋一团扬起的灰
      ctx.globalAlpha = (1 - t) * 0.6;
      ctx.beginPath();
      ctx.arc(sx, sy - sc * 0.2 - t * sc * 0.6, sc * (0.6 + t * 1.5), 0, TAU);
      ctx.fillStyle = "#cdbfa6";
      ctx.fill();
      ctx.globalAlpha = 1 - t * t;
      ctx.beginPath();
      for (let i = 0; i < 9; i++) {
        const a = ((i * 2.399) % TAU) - Math.PI;
        const v = sc * (0.9 + ((i * 37) % 10) * 0.09);
        const tt = t * 0.9;
        const px = sx + Math.cos(a) * v * tt;
        const py = sy + Math.sin(a) * v * tt * 0.5 + 2.4 * sc * tt * tt;
        const s = sc * (0.1 + (i % 3) * 0.045);
        ctx.moveTo(px, py - s);
        ctx.lineTo(px + s * 0.8, py);
        ctx.lineTo(px, py + s);
        ctx.lineTo(px - s * 0.8, py);
      }
      ctx.fillStyle = "#6b4a2b";
      ctx.fill();
    }
  }
  ctx.globalAlpha = 1;
  ctx.textAlign = "left";
  ctx.textBaseline = "alphabetic";
}

/** 城镇：指挥所上的占领进度环与百分比。只有有人在占点时视图才给 capture */
export function drawCapture(ctx: Ctx, view: BattleView, proj: Projection, time: number): void {
  const cap = view.capture;
  if (!cap) return;
  const post = view.obstacles.find(o => o.kind === "post");
  if (!post) return;
  const cx = proj.x(post.x, post.y);
  const cy = proj.y(post.y, 6.2);
  const r = 15;
  ctx.beginPath();
  ctx.arc(cx, cy, r, 0, TAU);
  ctx.fillStyle = "rgba(3,4,5,0.74)";
  ctx.fill();
  ctx.beginPath();
  ctx.arc(cx, cy, r - 3, -Math.PI / 2, -Math.PI / 2 + TAU * clamp(cap.progress, 0, 1));
  ctx.strokeStyle = cap.side === 0 ? "#f2ad40" : "#e5664e";
  ctx.lineWidth = 4;
  ctx.lineCap = "round";
  ctx.stroke();
  // 占点中：外圈呼吸
  if (cap.progress > 0 && cap.progress < 1) {
    ctx.beginPath();
    ctx.arc(cx, cy, r + 3 + Math.sin(time * 6) * 1.5, 0, TAU);
    ctx.strokeStyle = cap.side === 0 ? "rgba(242,173,64,0.55)" : "rgba(229,102,78,0.55)";
    ctx.lineWidth = 1.5;
    ctx.stroke();
  }
  ctx.textAlign = "center";
  ctx.textBaseline = "middle";
  label(ctx, `${Math.round(clamp(cap.progress, 0, 1) * 100)}%`, cx, cy + 1, 12, "#fbf4e4");
  label(ctx, cap.progress >= 1 ? "已占领" : "占领中", cx, cy + r + 12, 12, cap.progress >= 1 ? "#f2c36a" : "#fbf4e4");
  ctx.textAlign = "left";
  ctx.textBaseline = "alphabetic";
}
