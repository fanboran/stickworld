/* 战斗操作层——横版战场的替身背景 + 左下浮动摇杆 + 号令一排 + 右上倍速 + 点兵接管。
   战场渲染在 src/render/ 另立；这里只验证操作层的布局与触控：摇杆与号令可两手同时按（多点触控）。
   主要操作都落在下半屏：号令条在摇杆区上方，右手拇指够得着；摇杆起手区占左下整块。 */

import { COLOR } from "@/render/tokens";
import type { Ui } from "../core/ui";
import { Rect } from "../core/types";
import { drawGlyphIn } from "../draw/icons";
import { sketchCircle } from "../draw/sketch";
import { drawText, measure } from "../draw/text";
import { KIT } from "../draw/theme";
import { stickman } from "./townBg";
import { note, type DemoState } from "./state";

const COMMANDS = [
  { label: "进攻", icon: "短剑", hint: "全军进攻：各班向前压上接敌。" },
  { label: "坚守", icon: "圆盾", hint: "坚守：原地列阵，不主动接敌。" },
  { label: "冲锋", icon: "旗帜", hint: "冲锋：全速突进；被长矛一击止冲。" },
  { label: "撤退", icon: "战鼓", hint: "撤退：且战且退。跑出战场边缘的兵这一仗不再回来，但人没死。" },
  { label: "集结", icon: "哨子", hint: "集结溃兵：把溃逃的班收拢回来。" },
];

/** 站位：u 为屏宽比例（攻方在左、守方在右），d 为纵深排（越大越靠前） */
const OWN = [
  { u: 0.13, d: 0 },
  { u: 0.17, d: 1 },
  { u: 0.25, d: 0.5 },
  { u: 0.34, d: 1 },
  { u: 0.4, d: 0.3 },
];
const FOE = [
  { u: 0.56, d: 0.4 },
  { u: 0.61, d: 1 },
  { u: 0.66, d: 0 },
  { u: 0.7, d: 0.6 },
  { u: 0.63, d: 0.2 },
];

type Ctx = CanvasRenderingContext2D;

/** 战场替身：浅天、远山、沙地，右侧营地栅栏与帐篷，两面旗。ground＝地平线的 y */
function drawField(ctx: Ctx, w: number, h: number, t: number, ground: number): void {
  const sky = ctx.createLinearGradient(0, 0, 0, ground);
  sky.addColorStop(0, "#c9e2f2");
  sky.addColorStop(1, "#f1e4c6");
  ctx.fillStyle = sky;
  ctx.fillRect(0, 0, w, ground + 2);
  ctx.fillStyle = "#a9c4b0";
  ctx.beginPath();
  ctx.ellipse(w * 0.3, ground + 26, w * 0.5, 92, 0, Math.PI, Math.PI * 2);
  ctx.fill();
  ctx.fillStyle = "#8fb394";
  ctx.beginPath();
  ctx.ellipse(w * 0.86, ground + 30, w * 0.4, 70, 0, Math.PI, Math.PI * 2);
  ctx.fill();
  const sand = ctx.createLinearGradient(0, ground, 0, h);
  sand.addColorStop(0, "#d6c391");
  sand.addColorStop(1, "#bda671");
  ctx.fillStyle = sand;
  ctx.fillRect(0, ground, w, h - ground);
  ctx.fillStyle = "#9dbc5e";
  ctx.fillRect(0, ground - 2, w, 9);
  // 营地：帐篷 + 栅栏（营地是守方据点，阵地前有拒马）
  ctx.lineJoin = "round";
  const tent = (cx: number, k: number, fill: string): void => {
    ctx.beginPath();
    ctx.moveTo(cx - 34 * k, ground + 6);
    ctx.lineTo(cx, ground - 46 * k);
    ctx.lineTo(cx + 34 * k, ground + 6);
    ctx.closePath();
    ctx.fillStyle = fill;
    ctx.fill();
    ctx.strokeStyle = COLOR.ink;
    ctx.lineWidth = 2;
    ctx.stroke();
  };
  tent(w * 0.8, 1, "#e0a24a");
  tent(w * 0.93, 0.8, "#b5563c");
  ctx.strokeStyle = COLOR.ink;
  ctx.lineWidth = 1.8;
  ctx.fillStyle = "#9a7248";
  for (let x = w * 0.76; x < w + 10; x += 15) {
    ctx.beginPath();
    ctx.moveTo(x - 6, ground + 16);
    ctx.lineTo(x - 6, ground - 52);
    ctx.lineTo(x, ground - 64);
    ctx.lineTo(x + 6, ground - 52);
    ctx.lineTo(x + 6, ground + 16);
    ctx.closePath();
    ctx.fill();
    ctx.stroke();
  }
  // 两面旗：攻方琥珀、守方红
  const flag = (x: number, fill: string, ph: number): void => {
    ctx.lineWidth = 2.6;
    ctx.beginPath();
    ctx.moveTo(x, ground + 60);
    ctx.lineTo(x, ground - 78);
    ctx.stroke();
    const k = Math.sin(t * 3 + ph) * 3;
    ctx.beginPath();
    ctx.moveTo(x, ground - 78);
    ctx.lineTo(x + 26 + k, ground - 70 + k * 0.5);
    ctx.lineTo(x, ground - 60);
    ctx.closePath();
    ctx.fillStyle = fill;
    ctx.fill();
    ctx.stroke();
  };
  flag(w * 0.04, "#f2ad40", 0);
  flag(w * 0.95, "#c0453a", 1.3);
}

/** 一个兵：火柴人 + 斜挎的阵营色带 + 手里的兵器（枪或剑） */
function soldier(ctx: Ctx, x: number, y: number, sash: string, t: number, i: number, spear: boolean): void {
  const lunge = Math.sin(t * 2.4 + i * 1.7) * 7;
  stickman(ctx, x + lunge, y, 0.98, 1, Math.sin(t * 3 + i) * 0.5);
  ctx.save();
  ctx.translate(x + lunge, y);
  ctx.lineCap = "round";
  ctx.strokeStyle = sash;
  ctx.lineWidth = 3.6;
  ctx.beginPath();
  ctx.moveTo(-7, -50);
  ctx.lineTo(7, -38);
  ctx.stroke();
  ctx.strokeStyle = COLOR.ink;
  ctx.lineWidth = spear ? 2.4 : 3;
  ctx.beginPath();
  if (spear) {
    ctx.moveTo(-14, -20);
    ctx.lineTo(34, -70);
  } else {
    ctx.moveTo(13, -36);
    ctx.lineTo(34, -58);
  }
  ctx.stroke();
  ctx.restore();
}

/** 这一帧己方兵的落位（屏幕坐标，胸口处）——测试钩子按它去点人 */
export const ownUnits: Array<{ x: number; y: number }> = [];

/** 画整层（背景 + 操作件）。t＝秒。先算落位再画：地平线要让兵站在号令条上方 */
export function drawBattle(ui: Ui, s: DemoState, t: number): void {
  const ctx = ui.ctx;
  const w = ui.w;
  const h = ui.h;
  const safe = ui.safe;
  const narrow = w < 375;
  const speedW = narrow ? 108 : 190;
  const joyH = h < 640 ? 124 : 150;
  const bottom = safe.y + safe.h;
  const cr = { x: safe.x, y: bottom - joyH - 8 - 64, w: safe.w, h: 64 };
  // 天空留出上部两成；兵的地带在号令条上方留足一个人的高度
  const ground = Math.max(h * 0.2, Math.min(h * 0.47, cr.y - 190));
  const at = (u: number, d: number): { x: number; y: number } => ({ x: w * u, y: ground + 56 + d * 34 });

  drawField(ctx, w, h, t, ground);
  FOE.forEach((f, i) => soldier(ctx, at(f.u, f.d).x, at(f.u, f.d).y, "#c0453a", t, i + 5, i % 2 === 1));
  OWN.forEach((o, i) => {
    const p = at(o.u, o.d);
    if (s.possess === i) sketchCircle(ctx, p.x, p.y + 2, 27, ui.seedOf(`ring:${i}`), undefined, "rgba(242, 173, 64, 0.45)", 5);
    soldier(ctx, p.x, p.y, "#f2ad40", t, i, false);
  });

  // ── 顶部：战况（左）与倍速（右） ──
  const tb = { x: safe.x, y: safe.y, w: safe.w - 8 - speedW, h: 58 };
  ui.panel(tb, { tone: "light", id: "bt.title" });
  drawGlyphIn(ctx, "flag", { x: tb.x + 12, y: tb.y + 16, w: 22, h: 22 }, COLOR.accent, ui.seedOf("bt.flag"), 1);
  drawText(ctx, "匪营", tb.x + 40, tb.y + 27, { size: KIT.text.value, color: COLOR.text, bold: true }, ui.dpr);
  drawText(ctx, `00:${String(37 + Math.floor(t)).padStart(2, "0")}`, tb.x + tb.w - 12, tb.y + 27, { size: KIT.text.value, color: COLOR.textDim, align: "right" }, ui.dpr);
  drawText(ctx, "我 14 · 敌 9 · 第 1 关", tb.x + 14, tb.y + 46, { size: KIT.text.tab, color: COLOR.textDim, maxWidth: tb.w - 28 }, ui.dpr);
  const sb = { x: safe.x + safe.w - speedW, y: safe.y, w: speedW, h: 58 };
  ui.panel(sb, { tone: "light", id: "bt.speed" });
  if (ui.iconButton("bt.pause", { x: sb.x + 2, y: sb.y + 7, w: 50, h: 44 }, "pause", { bare: true, size: 0.4, hint: "暂停：仗停在这里，随时接着打。" })) {
    s.speed = s.speed === 0 ? 1 : 0;
    note(s, `bt.pause:${s.speed}`);
  }
  const speedHint = "倍速是时间流速，不是产量乘数。一场 30~90 秒，×2 更快看完。";
  if (narrow) {
    // 窄屏放不下三格：换成一个点一下换挡的钮
    if (ui.button("bt.speed", { x: sb.x + 54, y: sb.y + 9, w: 50, h: 40 }, `×${Math.max(1, s.speed)}`, { glyph: "fast", size: KIT.text.chip, hint: speedHint })) {
      s.speed = (Math.max(1, s.speed) % 3) + 1;
      note(s, `bt.speed:${s.speed}`);
    }
  } else {
    const picked = ui.segmented("bt.speed", { x: sb.x + 54, y: sb.y + 7, w: 132, h: 44 }, ["×1", "×2", "×3"], Math.max(0, s.speed - 1), { hint: speedHint });
    if (s.speed !== picked + 1) {
      s.speed = picked + 1;
      note(s, `bt.speed:${s.speed}`);
    }
  }

  // ── 底部：摇杆（左下起手区）+ 号令一排 ──
  const joy = ui.joystick("joy", { x: 0, y: h - joyH, w: 220, h: joyH }, { label: "走位", hint: "接管后左摇杆走位，自动攻击最近的敌人；接管中缓慢回血。" });
  s.joy = { x: Math.round(joy.x * 100) / 100, y: Math.round(joy.y * 100) / 100, active: joy.active };
  // 号令条压在一块浅玻璃上：按钮的白描边是为深底画的，直接浮在沙地上读不出
  ui.panel({ x: safe.x - 4, y: cr.y - 8, w: safe.w + 8, h: 80 }, { tone: "light", id: "bt.cmds" });
  const gap = 6;
  const cw = (cr.w - gap * 4) / 5;
  COMMANDS.forEach((c, i) => {
    if (ui.button(`cmd.${i}`, { x: cr.x + (cw + gap) * i, y: cr.y, w: cw, h: cr.h }, c.label, { kind: s.command === i ? "accent" : "normal", icon: c.icon, stack: true, hint: c.hint })) {
      s.command = i;
      note(s, `cmd:${i}`);
    }
  });
  // 点兵接管；接管中多一个「交还」。没接管时在第一个兵头上招手
  if (s.possess < 0) {
    const p = at(OWN[0].u, OWN[0].d);
    const tw = measure(ctx, "点兵接管", KIT.text.tab) + 20;
    // 提示牌放在头右上方，别压着身后的旗
    const pill = { x: Math.max(8, Math.min(w - tw - 8, p.x + 14)), y: p.y - 126, w: tw, h: 28 };
    ui.panel(pill, { tone: "light" });
    drawText(ctx, "点兵接管", pill.x + tw / 2, pill.y + 14, { size: KIT.text.tab, color: COLOR.text, bold: true, align: "center" }, ui.dpr);
    sketchCircle(ctx, p.x, p.y + 2, 27 + Math.sin(t * 4) * 2, ui.seedOf("ring:invite"), undefined, "rgba(242, 173, 64, 0.5)", 3);
  } else if (ui.button("bt.release", { x: safe.x + safe.w - 108, y: cr.y - 60, w: 108, h: 48 }, "交还", { icon: "火柴人", hint: "一键交还：回到指挥视角，接着下号令。" })) {
    s.possess = -1;
    note(s, "release");
  }
  // 点兵接管：兵站得密，一人一个方框会互相压着（点到的是后登记的那个）。
  // 整片己方站区登记成一块，点下去挑离手指最近的那个
  ownUnits.length = 0;
  for (const o of OWN) {
    const p = at(o.u, o.d);
    ownUnits.push({ x: p.x, y: p.y - 40 });
  }
  const xs = ownUnits.map(p => p.x);
  const ys = ownUnits.map(p => p.y);
  const zone: Rect = { x: Math.min(...xs) - 30, y: Math.min(...ys) - 50, w: Math.max(...xs) - Math.min(...xs) + 60, h: Math.max(...ys) - Math.min(...ys) + 110 };
  ui.hit("bt.units", zone, {
    onTap: p => {
      let best = 0;
      let bd = Infinity;
      ownUnits.forEach((q, i) => {
        const d = Math.hypot(q.x - p.x, q.y - p.y);
        if (d < bd) {
          bd = d;
          best = i;
        }
      });
      s.possess = best;
      note(s, `possess:${best}`);
      ui.toast("已接管：左摇杆走位，自动攻击最近的敌人");
    },
  });
}
