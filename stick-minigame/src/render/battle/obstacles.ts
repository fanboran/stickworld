/* 障碍层——城墙、城门、箭塔、拒马、房屋、指挥所。
   每件障碍物整体画进一张离屏小图缓存（画法见 props.ts / propsTown.ts），主循环里只贴图；
   缩放变了同 backdrop 一样先拉伸、等静止再重画（ZoomGate）。
   单位可能站在工事顶上（城墙上的弓手），所以能站人的工事要沿纵深切成条（每 0.5 个身高一条），
   和单位放进同一张远近序列里画：条以"这一段的远端 y"为序键，站在该段里的人排在它之后、下一段之前——
   人脚下那一段先画、身前那一段后画，人就像真站在墙头上。
   切法：自远而近，第 c 条从小图里"左侧面的屏幕位置在第 c 段远端处的 x"起，到下一段的同一位置止
   （左侧面随 y 单调右移），最后一条到小图右缘；条与条严丝合缝。房屋、拒马没人站，整件一条。 */

import type { BattleView, ViewObstacle } from "../battleView";
import { clearOffscreen, offscreen, offscreenDpr, type Offscreen } from "../canvas";
import { VIEW, ZoomGate, type Projection } from "../camera";
import { DEFAULT_TALL, gateSpan, paintObstacle } from "./props";
import { paintHouse, paintPost } from "./propsTown";
import { COLOR, FONT, FONT_FAMILY } from "../tokens";
import { clamp } from "../sketch";

type Ctx = CanvasRenderingContext2D;

const SLICE = 0.5;
const MAX_OBS = 24;
const MAX_CUTS = 96;
const KIND: Record<ViewObstacle["kind"], number> = { chevaux: 0, wall: 1, gate: 2, tower: 3, house: 4, post: 5 };

interface Entry {
  ob: ViewObstacle;
  sprite: Offscreen;
  zoom: number;
  /** 锚点（障碍物远左角的地面点）在小图里的位置 */
  ax: number;
  ay: number;
  n: number;
  /** 近侧房屋（布景片） */
  near: boolean;
  /** 这帧要画成半透明：它挡着街上的单位了 */
  ghost: boolean;
  /** 各条的远端 y、小图内横向起点（逻辑像素） */
  ya: Float32Array;
  x0: Float32Array;
  /** 重建判据 */
  kind: number;
  x: number;
  y: number;
  w: number;
  h: number;
  tall: number;
  broken: number;
  /** 指挥所的大旗归谁：1 守方（没被占领）0 攻方（已占领） */
  owner: number;
}

/** 作画范围超出障碍物左、右、上、下边缘的量（H） */
function artExtents(ob: ViewObstacle, tall: number, kind: number): [number, number, number, number] {
  if (kind === KIND.wall) return [0.6, ob.w + 0.6, tall + 0.9, 0.3];
  if (kind === KIND.gate) return [0.2, ob.w + 0.2, tall + 0.8, 0.25];
  if (kind === KIND.tower) return [0.15, ob.w + 0.55, tall + 0.75, 0.2];
  if (kind === KIND.chevaux) return [0.7, ob.w + 0.15, 1.3, 0.2];
  if (kind === KIND.post) return [0.95, 1.5, 6.6, 0.3];
  return [0.1, ob.w + 0.1, tall + 1.5, 0.2];
}

/** 左侧面离障碍物左边缘的距离（H，负＝更靠左）：切条的横向分界线画在这道面上 */
function faceOffset(kind: number): number {
  return kind === KIND.post ? -0.8 : 0;
}

export class ObstacleLayer {
  private entries: Entry[] = [];
  private gate = new ZoomGate(0);
  /** 本帧可见的条数 */
  n = 0;
  readonly key = new Float32Array(MAX_CUTS);
  private dx0 = new Float32Array(MAX_CUTS);
  private dx1 = new Float32Array(MAX_CUTS);
  private ox = new Float32Array(MAX_CUTS);
  private oy = new Float32Array(MAX_CUTS);
  private of: Entry[] = [];

  resize(): void {
    this.gate.settle(0);
  }

  private build(i: number, ob: ViewObstacle, proj: Projection, kind: number, tall: number, broken: number, owner: number): Entry {
    const zoom = this.gate.zoom;
    const f = proj.unitPx * zoom;
    const [al, ar, at, ab] = artExtents(ob, tall, kind);
    // 斜二测把远端整体左移、近端右移：小图的左右留白要盖住整件的错开量
    const shiftFar = (VIEW.depth / 2 - ob.y) * VIEW.slant;
    const shiftNear = (VIEW.depth / 2 - ob.y - ob.h) * VIEW.slant;
    const padL = al + Math.max(0, shiftFar, shiftNear) + 0.06;
    const padR = ar + Math.max(0, -shiftFar, -shiftNear) + 0.06;
    const ax = padL * f;
    const ay = at * f * Math.min(1.3, proj.rowK(ob.y + ob.h));
    const old = this.entries[i];
    const sprite = offscreen((padL + padR) * f, ay + ab * f, offscreenDpr(), old?.sprite);
    clearOffscreen(sprite);
    // 局部投影：锚点落在小图的 (ax, ay)。横向要扣掉这一排的斜错开量——投影的中线对应的是纵深带正中那一排
    const lp = proj.derive(ax - (ob.y - VIEW.depth / 2) * VIEW.slant * f, ay - (proj.groundY(ob.y) - proj.gyMid), ob.x, zoom);
    if (kind === KIND.house) paintHouse(sprite.ctx, lp, ob);
    else if (kind === KIND.post) paintPost(sprite.ctx, lp, ob, owner === 0 ? "#c9862a" : "#854540");
    else paintObstacle(sprite.ctx, lp, ob);

    const standable = kind === KIND.wall || kind === KIND.gate || kind === KIND.tower;
    const step = standable ? SLICE : ob.h;
    const ys: number[] = [];
    // 没有纵深的（指挥所）整件一条；有纵深的按条切，最后一条贴到近边缘
    if (ob.h < 1e-3) ys.push(ob.y);
    else for (let y = ob.y; y < ob.y + ob.h - 1e-4; y += step) ys.push(Math.min(y, ob.y + ob.h - 1e-3));
    const n = ys.length;
    const fo = faceOffset(kind);
    const e: Entry = {
      ob, sprite, zoom, ax, ay, n, ya: Float32Array.from(ys), x0: new Float32Array(n),
      kind, x: ob.x, y: ob.y, w: ob.w, h: ob.h, tall, broken, owner,
      near: kind === KIND.house && ob.y >= VIEW.depth / 2, ghost: false,
    };
    for (let c = 0; c < n; c++) {
      e.x0[c] = n === 1 ? 0 : lp.x(ob.x + fo, ys[c]);
    }
    this.entries[i] = e;
    return e;
  }

  /** 同步缓存并收集本帧可见的条 */
  prepare(view: BattleView, proj: Projection, dt: number): void {
    const zoom = proj.zoom;
    const all = this.gate.zoom === 0 || this.gate.update(zoom, dt);
    if (all) this.gate.settle(zoom);
    const obs = view.obstacles;
    this.n = 0;
    for (let i = 0; i < obs.length && i < MAX_OBS; i++) {
      const ob = obs[i];
      const kind = KIND[ob.kind];
      const tall = ob.tall ?? DEFAULT_TALL[ob.kind];
      const broken = ob.broken ? 1 : 0;
      const cap = view.capture;
      const owner = cap && cap.progress >= 1 ? cap.side : 1;
      let e = this.entries[i];
      if (all || !e || e.kind !== kind || e.x !== ob.x || e.y !== ob.y || e.w !== ob.w || e.h !== ob.h || e.tall !== tall || e.broken !== broken || e.owner !== owner) {
        e = this.build(i, ob, proj, kind, tall, broken, owner);
      }
      e.ob = ob;
      e.ghost = e.near && this.hiddenUnits(view, ob);
      const s = zoom / e.zoom;
      const ax = proj.x(ob.x, ob.y);
      const ay = proj.groundY(ob.y);
      const w = e.sprite.w;
      for (let c = 0; c < e.n && this.n < MAX_CUTS; c++) {
        const x0 = ax + (e.x0[c] - e.ax) * s;
        const x1 = ax + ((c + 1 < e.n ? e.x0[c + 1] : w) - e.ax) * s;
        if (x1 < -2 || x0 > proj.w + 2) continue;
        const k = this.n++;
        this.key[k] = e.ya[c];
        this.dx0[k] = x0;
        this.dx1[k] = x1;
        this.ox[k] = ax - e.ax * s;
        this.oy[k] = ay - e.ay * s;
        this.of[k] = e;
      }
    }
  }

  /** 这件近侧房屋后面（更远离相机的那半条街）有没有人：有人就得让它透出来 */
  private hiddenUnits(view: BattleView, ob: ViewObstacle): boolean {
    const units = view.units;
    for (let i = 0; i < units.length; i++) {
      const u = units[i];
      if (u.state === "departed" || u.y >= ob.y || u.x < ob.x - 0.9 || u.x > ob.x + ob.w + 0.9) continue;
      return true;
    }
    return false;
  }

  /** 第 i 条属于哪件障碍物（场景层按种类追加覆盖层） */
  entryOf(i: number): Entry {
    return this.of[i];
  }

  /** 贴第 i 条。条与条的接缝按设备像素对齐，不留缝也不叠边 */
  drawCut(ctx: Ctx, i: number, dpr: number, zoom: number): void {
    const e = this.of[i];
    const s = zoom / e.zoom;
    const X0 = Math.round(this.dx0[i] * dpr);
    const X1 = Math.round(this.dx1[i] * dpr);
    const OX = Math.round(this.ox[i] * dpr);
    const OY = Math.round(this.oy[i] * dpr);
    const cv = e.sprite.canvas;
    if (e.ghost) ctx.globalAlpha = 0.42;
    ctx.drawImage(cv, (X0 - OX) / s, 0, (X1 - X0) / s, cv.height, X0 / dpr, OY / dpr, (X1 - X0) / dpr, (cv.height * s) / dpr);
    if (e.ghost) ctx.globalAlpha = 1;
  }

  /** 第 i 条是不是某件城门的最后一条——门上的裂纹该在它之后、身前的人之前补上 */
  isGateCutEnd(i: number): boolean {
    const e = this.of[i];
    return e.kind === KIND.gate && (i + 1 >= this.n || this.of[i + 1] !== e);
  }

  /** 城门裂纹：随血量加深。i＝该城门的任意一条 */
  drawGateCracks(ctx: Ctx, proj: Projection, i: number): void {
    const e = this.of[i];
    const ob = e.ob;
    if (ob.broken || !ob.hpMax || ob.hp === undefined || ob.hp >= ob.hpMax) return;
    const dmg = 1 - ob.hp / ob.hpMax;
    const [d0, d1, zt] = gateSpan(ob);
    ctx.beginPath();
    for (let k = 0; k < this.n; k++) {
      if (this.of[k] !== e) continue;
      const ya = this.key[k];
      const yb = k + 1 < this.n && this.of[k + 1] === e ? this.key[k + 1] : d1;
      if (ya >= d1 || yb <= d0) continue;
      const y0 = Math.max(d0, ya) + 0.04;
      const crack = (y: number, z: number, dy: number, dz: number): void => {
        let cy = y;
        let cz = z;
        ctx.moveTo(proj.x(ob.x - 0.01, cy), proj.y(cy, cz));
        for (let s = 0; s < 4; s++) {
          cy += dy / 4 + (s % 2 ? 0.05 : -0.04);
          cz += dz / 4;
          ctx.lineTo(proj.x(ob.x - 0.01, cy), proj.y(cy, clamp(cz, 0.04, zt - 0.06)));
        }
      };
      crack(y0, 0.08, 0.04, 1.2);
      if (dmg > 0.34) crack(y0 + 0.2, 0.06, 0.1, 0.8);
      if (dmg > 0.67) crack(y0 + 0.1, zt - 0.06, 0.12, -0.7);
    }
    ctx.strokeStyle = "rgba(20,14,10,0.8)";
    ctx.lineWidth = 1.2;
    ctx.stroke();
  }

  /** 城门血条与名签：只在挨砸之后出现，画在门拱上方。返回是否画了 */
  drawGateBar(ctx: Ctx, proj: Projection, view: BattleView): void {
    ctx.textAlign = "center";
    ctx.textBaseline = "alphabetic";
    ctx.font = `${FONT.tiny}px ${FONT_FAMILY.hand}`;
    for (const ob of view.obstacles) {
      if (ob.kind !== "gate" || ob.broken || !ob.hpMax || ob.hp === undefined || ob.hp >= ob.hpMax) continue;
      const w = 46;
      const tall = ob.tall ?? DEFAULT_TALL.gate;
      const x = proj.x(ob.x, ob.y + ob.h / 2) - w / 2;
      // 抬到垛口上方，免得和门上的飘字挤在一起
      const yy = proj.y(ob.y + ob.h / 2, tall + 0.78) - 14;
      ctx.fillStyle = "rgba(20,16,12,0.8)";
      ctx.fillRect(x - 1, yy - 1, w + 2, 7);
      ctx.fillRect(x + w / 2 - 17, yy - 16, 34, 14);
      ctx.fillStyle = "#dfe6ea";
      ctx.fillRect(x, yy, w * clamp(ob.hp / ob.hpMax, 0, 1), 5);
      ctx.fillStyle = COLOR.text;
      ctx.fillText("城门", x + w / 2, yy - 5);
    }
  }
}
