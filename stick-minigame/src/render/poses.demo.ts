/* 动作表演示页——全部动作 × 全部武器的火柴人图鉴，外加循环逐相条与装备/敌我对照。验收动作质量用的工位。
   截图: node scripts/shot.mjs --demo render/poses --size 390x844
   参数: scroll=<像素> 把图卷滚到指定高度再截（图卷比一屏长）；play=1 让各格动作循环播放（默认定格，截图稳定）；
         scale=<每身高像素> 覆盖小人比例。 */

import type { DemoModule } from "../app/devApp";
import { createSurface, type Surface } from "./canvas";
import { COLOR, FONT, FONT_FAMILY } from "./tokens";
import { drawStickman } from "./stickman/draw";
import { createLook, type StickLook } from "./stickman/look";
import { createStickState, type PoseIn, type StickState } from "./stickman/anim";
import type { AnimName, Side, WeaponId } from "./battleView";

type Gear = Partial<Pick<StickLook, "shield" | "armor" | "helm" | "role" | "giant">>;

interface Cell {
  anim: AnimName;
  t: number;
  weapon: WeaponId;
  cap: string;
  side?: Side;
  speed?: number;
  phase?: number;
  aim?: number;
  gear?: Gear;
  /** 按 2.2 倍体型画（巨人） */
  big?: boolean;
}

interface Row {
  title: string;
  cells: Cell[];
  /** 行内一格的高度（不含标题与说明），单位＝身高 */
  h: number;
}

const WEAPON_NAMES: [WeaponId, string][] = [["sword", "剑盾"], ["spear", "长矛"], ["bow", "木弓"], ["tool", "农具"], ["fist", "徒手"], ["giant_club", "木桩"]];
const GEAR_BY_WEAPON: Record<WeaponId, Gear> = {
  sword: { shield: true, armor: "lamellar", helm: true },
  spear: { shield: true, armor: "lamellar" },
  bow: { armor: "padded_armor" },
  tool: {},
  fist: {},
  giant_club: {},
};
const ANIM_ROWS: [AnimName, string, number][] = [
  ["idle", "待机", 0.3], ["walk", "走", 0], ["run", "跑", 0], ["attack", "攻击", 0.32],
  ["shoot", "射箭", 0.56], ["block", "格挡", 0], ["hit", "受击", 0.28], ["die", "倒地", 1], ["rout", "溃逃", 0],
];

const grid = (anim: AnimName, t: number): Cell[] =>
  WEAPON_NAMES.map(([weapon, name]) => ({ anim, t, weapon, cap: name, gear: GEAR_BY_WEAPON[weapon], phase: anim === "walk" ? 0.6 : anim === "run" ? 0.6 : undefined, speed: anim === "run" ? 3.6 : 2.2, aim: 0.3 }));

/** 逐相条：一个动作在若干进度上各画一格 */
const strip = (weapon: WeaponId, anim: AnimName, ts: number[], speed = 2.2): Cell[] =>
  ts.map(t => ({ anim, t, weapon, cap: anim === "walk" || anim === "run" ? `${Math.round((t * 180) / Math.PI)}°` : `t=${t}`, gear: GEAR_BY_WEAPON[weapon], phase: anim === "walk" || anim === "run" ? t : undefined, speed, aim: 0.3 }));

const PH8 = [0, 0.79, 1.57, 2.36, 3.14, 3.93, 4.71, 5.5];

function buildRows(): Row[] {
  const rows: Row[] = ANIM_ROWS.map(([anim, name, t]) => ({ title: name, cells: grid(anim, t), h: 1.25 }));
  const sw = GEAR_BY_WEAPON.sword;
  const pair = (label: string, gear: Gear): Cell[] => [
    { anim: "idle", t: 0.3, weapon: "sword", cap: `我方·${label}`, side: 0, gear },
    { anim: "idle", t: 0.3, weapon: "sword", cap: `敌方·${label}`, side: 1, gear },
    { anim: "walk", t: 0, weapon: "sword", cap: "我方行军", side: 0, gear, phase: 0.6, speed: 2.2 },
    { anim: "walk", t: 0, weapon: "sword", cap: "敌方行军", side: 1, gear, phase: 2.2, speed: 2.2 },
  ];
  rows.push({ title: "敌我对照 · 班长（背旗）", cells: pair("班长", { ...sw, role: "leader" }), h: 1.75 });
  rows.push({ title: "敌我对照 · 指挥官（披风）", cells: pair("指挥官", { ...sw, role: "commander" }), h: 1.75 });
  rows.push({
    title: "衣甲头盔",
    h: 1.25,
    cells: [
      { anim: "idle", t: 0.3, weapon: "sword", cap: "布甲", gear: { armor: "padded_armor" } },
      { anim: "idle", t: 0.3, weapon: "sword", cap: "铁甲", gear: { armor: "lamellar" } },
      { anim: "idle", t: 0.3, weapon: "sword", cap: "铁盔", gear: { helm: true } },
      { anim: "idle", t: 0.3, weapon: "sword", cap: "布甲＋盔", gear: { armor: "padded_armor", helm: true } },
      { anim: "idle", t: 0.3, weapon: "fist", cap: "徒手布甲", gear: { armor: "padded_armor" } },
      { anim: "idle", t: 0.3, weapon: "spear", cap: "矛盾布甲", gear: { shield: true, armor: "padded_armor" } },
    ],
  });
  rows.push({ title: "巨人（2.2 倍体型）", h: 2.5, cells: [
    { anim: "idle", t: 0.3, weapon: "giant_club", cap: "待机", big: true },
    { anim: "walk", t: 0, weapon: "giant_club", cap: "走", big: true, phase: 1.2, speed: 2.2 },
    { anim: "attack", t: 0.3, weapon: "giant_club", cap: "高举", big: true },
    { anim: "attack", t: 0.38, weapon: "giant_club", cap: "砸下", big: true },
  ] });
  rows.push({ title: "步行循环 2.2H/秒", cells: strip("sword", "walk", PH8), h: 1.25 });
  rows.push({ title: "跑步循环 3.6H/秒", cells: strip("sword", "run", PH8, 3.6), h: 1.25 });
  const atk = [0, 0.14, 0.22, 0.28, 0.32, 0.4, 0.55, 0.85];
  for (const [weapon, name] of WEAPON_NAMES) rows.push({ title: `${name} · ${weapon === "bow" ? "射箭" : "攻击"}逐帧`, cells: strip(weapon, weapon === "bow" ? "shoot" : "attack", weapon === "bow" ? [0, 0.2, 0.4, 0.55, 0.62, 0.66, 0.74, 0.9] : atk), h: 1.25 });
  rows.push({ title: "倒地逐帧", cells: strip("sword", "die", [0, 0.1, 0.2, 0.32, 0.5, 0.62, 0.78, 1]), h: 0.75 });
  return rows;
}

const mod: DemoModule = {
  mount(root, opts) {
    const { w } = opts;
    const scale = Number(opts.query.get("scale")) || Math.max(42, Math.min(124, w / 8.2));
    const play = opts.query.get("play") === "1";
    const rows = buildRows();
    const titleH = 54;
    const headH = 22;
    const capH = 16;
    const pad = 6;
    let sheetH = titleH + headH;
    for (const r of rows) sheetH += r.h * scale + headH + capH + pad;

    // 图卷比一屏长：套一层可滚动容器
    const scroller = document.createElement("div");
    scroller.style.cssText = "position:absolute;inset:0;overflow-y:auto;overflow-x:hidden;overscroll-behavior:contain";
    root.appendChild(scroller);
    const surface: Surface = createSurface(scroller, w, sheetH);
    surface.canvas.style.position = "relative";
    surface.canvas.style.display = "block";
    const { ctx } = surface;

    const states = new Map<Cell, StickState>();
    const looks = new Map<Cell, StickLook>();
    const pose: PoseIn = { anim: "idle", t: 0, weapon: "fist", shield: false, speed: 0, wx: 0, facing: 1, dt: 0, aim: 0 };
    let seed = 1;

    const draw = (time: number): void => {
      ctx.fillStyle = "#f4ecd8";
      ctx.fillRect(0, 0, w, sheetH);
      ctx.fillStyle = COLOR.ink;
      ctx.font = `${FONT.title}px ${FONT_FAMILY.hand}`;
      ctx.textBaseline = "alphabetic";
      ctx.textAlign = "left";
      ctx.fillText("火柴人动作表", 14, 36);
      ctx.font = `${FONT.hint}px ${FONT_FAMILY.hand}`;
      ctx.fillStyle = "rgba(43,38,34,0.55)";
      ctx.fillText(play ? "播放中" : "定格（scroll=像素 定位，play=1 播放）", 160, 36);
      let y = titleH;
      for (const row of rows) {
        const n = row.cells.length;
        const cellW = w / n;
        const cellH = row.h * scale;
        ctx.fillStyle = "rgba(43,38,34,0.06)";
        ctx.fillRect(0, y, w, headH);
        ctx.fillStyle = "rgba(43,38,34,0.7)";
        ctx.font = `${FONT.section}px ${FONT_FAMILY.hand}`;
        ctx.textAlign = "left";
        ctx.fillText(row.title, 12, y + 16);
        y += headH;
        const ground = y + cellH - capH;
        row.cells.forEach((cell, i) => {
          const cx = cellW * (i + 0.5);
          ctx.strokeStyle = "rgba(43,38,34,0.22)";
          ctx.lineWidth = 1;
          ctx.beginPath();
          ctx.moveTo(cellW * i + 8, ground);
          ctx.lineTo(cellW * (i + 1) - 8, ground);
          ctx.stroke();
          let st = states.get(cell);
          if (!st) {
            st = createStickState(seed);
            states.set(cell, st);
            looks.set(cell, Object.assign(createLook(cell.side ?? 0), cell.gear ?? {}));
            seed++;
          }
          const look = looks.get(cell)!;
          look.weapon = cell.weapon;
          pose.anim = cell.anim;
          pose.t = play && cell.phase === undefined && cell.anim !== "idle" ? (cell.t + time * 0.45) % 1 : cell.t;
          pose.weapon = cell.weapon;
          pose.shield = look.shield;
          pose.speed = cell.speed ?? 0;
          pose.phase = cell.phase;
          pose.aim = cell.aim ?? 0;
          pose.dt = 0;
          drawStickman(ctx, st, look, pose, {
            x: cx, y: ground, scale: scale * (cell.big ? 2.2 : 1), px: surface.dpr, facing: 1, alpha: 1, time, seed,
          });
          ctx.font = `${FONT.tiny}px ${FONT_FAMILY.hand}`;
          ctx.textAlign = "center";
          ctx.fillStyle = "rgba(43,38,34,0.72)";
          ctx.fillText(cell.cap, cx, ground + 13);
        });
        y += cellH + pad;
      }
    };

    draw(0);
    const scroll = Number(opts.query.get("scroll")) || 0;
    if (scroll) scroller.scrollTop = scroll;
    opts.onFrame((_dt, t) => draw(t));
  },
};

export default mod;
