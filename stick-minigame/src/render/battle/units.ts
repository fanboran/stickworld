/* 单位层——每个兵一条绘制记录：步相与抖动缓冲（StickState）、阵营外观（StickLook）、闪白与尸体淡出的计时。
   每帧一次遍历完成：剔除屏外的、更新计时、算屏幕位置，产出"远近序列"用的序键（按所在排 y），
   由场景层与障碍物条合并排序后逐个调 drawUnit。
   零分配：位置、透明度等都进预分配的 typed array；记录按单位 id 建表，两秒没露面的回收。
   头顶的标记（血条、班旗、传令徽记）不在这里画——先收进 Markers，等所有单位画完再统一画到最上层，
   否则会被站在前面的人盖住。 */

import type { BattleView } from "../battleView";
import type { Projection } from "../camera";
import { clamp, hash2 } from "../sketch";
import { createLook, type StickLook } from "../stickman/look";
import { createStickState, type PoseIn, type StickState } from "../stickman/anim";
import { drawStickman } from "../stickman/draw";
import type { Markers } from "./markers";

const MAX_UNITS = 160;
const GIANT = 2.2;

interface Rec {
  st: StickState;
  look: StickLook;
  lastHp: number;
  /** 掉血闪白的剩余时间（秒，实时间） */
  flash: number;
  /** 倒地姿势定格后已过去多久（视图没给 deadFor 时用它淡出） */
  lie: number;
  /** 最近一次掉血的视图时刻：血条在这之后 2.6 秒内常驻、再淡出 */
  hurtAt: number;
  stamp: number;
}

export class UnitLayer {
  private recs = new Map<number, Rec>();
  private stamp = 0;
  /** 本帧要画的单位数 */
  n = 0;
  readonly key = new Float32Array(MAX_UNITS);
  private slot = new Uint16Array(MAX_UNITS);
  private sx = new Float32Array(MAX_UNITS);
  private sy = new Float32Array(MAX_UNITS);
  private sc = new Float32Array(MAX_UNITS);
  private alpha = new Float32Array(MAX_UNITS);
  private rec: Rec[] = [];
  /** 本帧已是某班班长的单位 id（避免指挥官旗重复） */
  private leaders = new Set<number>();
  private pose: PoseIn = { anim: "idle", t: 0, weapon: "fist", shield: false, speed: 0, wx: 0, facing: 1, dt: 0, aim: 0.3 };

  prepare(view: BattleView, proj: Projection, time: number, dt: number, markers: Markers): void {
    this.stamp++;
    this.n = 0;
    const units = view.units;
    const towers = view.obstacles;
    for (let i = 0; i < units.length && this.n < MAX_UNITS; i++) {
      const u = units[i];
      if (u.state === "departed") continue;
      let r = this.recs.get(u.id);
      if (!r) {
        if (this.recs.size > 400) this.sweep(-1);
        r = { st: createStickState(u.id), look: createLook(u.side), lastHp: u.hp, flash: 0, lie: 0, hurtAt: u.hp < u.hpMax ? view.time : -99, stamp: this.stamp };
        this.recs.set(u.id, r);
      }
      r.stamp = this.stamp;

      // 掉血闪白；受击动作的前三成也是白的
      if (u.hp < r.lastHp - 0.5) {
        r.flash = 0.16;
        r.hurtAt = view.time;
      }
      r.lastHp = u.hp;
      r.flash = Math.max(0, r.flash - dt);
      r.look.flash = (u.anim.name === "hit" && u.anim.t < 0.3) || r.flash > 0 ? 1 : 0;

      // 尸体淡出：视图给了"死了多久"就按它算（定格、回放都稳定），否则自己计时
      let alpha = 1;
      if (u.state === "dead") {
        if (u.deadFor !== undefined) alpha = 1 - clamp((u.deadFor - 2.4) / 1.8, 0, 1);
        else if (u.anim.name === "die") {
          if (u.anim.t >= 0.999) r.lie += dt;
          alpha = 1 - clamp((r.lie - 1.2) / 1.8, 0, 1);
        }
      } else r.lie = 0;
      if (alpha <= 0.01) continue;

      // 站在箭塔 footprint 里的人：画到塔顶上、排在整座塔之后
      let uy = u.y;
      let uz = u.z;
      if (u.z > 0) {
        for (let k = 0; k < towers.length; k++) {
          const t = towers[k];
          const tall = t.tall ?? 4.4;
          if (t.kind !== "tower" || u.x < t.x || u.x > t.x + t.w || uy < t.y || uy > t.y + t.h) continue;
          uy = t.y + t.h - 0.02;
          uz = Math.max(uz, tall);
        }
      }
      const giant = u.giant ? GIANT : 1;
      const x = proj.x(u.x, uy);
      const sc = proj.scale(uy) * giant;
      if (x < -90 * giant || x > proj.w + 90 * giant) continue;

      const dead = u.state === "dead" || u.anim.name === "die";
      const k = this.n++;
      this.key[k] = uy - (dead ? 0.25 : 0);
      this.slot[k] = i;
      this.sx[k] = x;
      this.sy[k] = proj.y(uy, uz);
      this.sc[k] = sc;
      this.alpha[k] = alpha;
      this.rec[k] = r;

      const look = r.look;
      look.weapon = u.weapon;
      look.shield = u.shield;
      look.armor = u.armor;
      look.helm = u.helm;
      look.role = u.role;

      if (!dead && u.hp < u.hpMax) {
        const since = view.time - r.hurtAt;
        markers.addBar(x, this.sy[k] - 1.16 * sc, Math.max(15, 0.4 * sc), clamp(u.hp / u.hpMax, 0, 1), u.side, 1 - clamp((since - 2.6) / 0.6, 0, 1));
      }
      if (u.state === "runner") markers.addRunner(x, this.sy[k] - 1.22 * sc, u.side, u.facing);
    }
    // 班旗挂在班长头顶，旗况跟着班的士气；号令文字只给我方看
    this.leaders.clear();
    for (const sq of view.squads) {
      if (sq.state === "gone" || sq.leader < 0) continue;
      const leader = units[sq.leader];
      if (!leader || leader.state === "dead" || leader.state === "departed") continue;
      this.leaders.add(sq.leader);
      for (let k = 0; k < this.n; k++) {
        if (this.slot[k] !== sq.leader) continue;
        markers.addFlag(this.sx[k], this.sy[k] - 1.24 * this.sc[k], sq.side, sq.state === "wavering" ? 1 : sq.state === "routed" ? 2 : 0, leader.role === "commander", sq.side === 0 ? sq.order : undefined);
      }
    }
    // 不兼班长的指挥官另有一面大旗
    for (let k = 0; k < this.n; k++) {
      const u = units[this.slot[k]];
      if (u.role !== "commander" || this.leaders.has(u.id) || u.state === "dead" || u.state === "departed") continue;
      markers.addFlag(this.sx[k], this.sy[k] - 1.24 * this.sc[k], u.side, 0, true, undefined);
    }
    if ((this.stamp & 63) === 0) this.sweep(this.stamp - 120);
  }

  /** 回收久未露面的记录 */
  private sweep(before: number): void {
    if (before < 0) {
      this.recs.clear();
      return;
    }
    for (const [id, r] of this.recs) if (r.stamp < before) this.recs.delete(id);
  }

  /** 所有人的影子：一条路径一次填完，画在单位之前 */
  drawShadows(ctx: CanvasRenderingContext2D, view: BattleView): void {
    ctx.fillStyle = "rgba(30,24,18,0.2)";
    ctx.beginPath();
    for (let k = 0; k < this.n; k++) {
      const rx = 0.24 * this.sc[k];
      const u = view.units[this.slot[k]];
      const flat = u.state === "dead" || u.anim.name === "die";
      const cx = flat ? this.sx[k] - u.facing * 0.32 * this.sc[k] : this.sx[k];
      const rw = flat ? 0.62 * this.sc[k] : rx;
      ctx.moveTo(cx + rw, this.sy[k]);
      ctx.ellipse(cx, this.sy[k], rw, rw * 0.3, 0, 0, Math.PI * 2);
    }
    ctx.fill();
  }

  /** 画第 k 个单位。dpr＝上下文像素比；time＝实时间（驱动沸腾） */
  drawUnit(ctx: CanvasRenderingContext2D, k: number, view: BattleView, dpr: number, time: number, dt: number): void {
    const u = view.units[this.slot[k]];
    const r = this.rec[k];
    const p = this.pose;
    p.anim = u.state === "stunned" ? "hit" : u.anim.name;
    // 待机逐人错开呼吸节拍
    p.t = p.anim === "idle" ? (u.anim.t + hash2(u.id, 11)) % 1 : u.anim.t;
    p.weapon = u.weapon;
    p.shield = r.look.shield;
    p.speed = u.speed;
    p.wx = u.x;
    p.facing = u.facing;
    p.dt = dt;
    p.aim = u.aim ?? 0.3;
    const x = this.sx[k];
    const y = this.sy[k];
    const sc = this.sc[k];
    if (u.controlled) this.ring(ctx, x, y, sc, time);
    drawStickman(ctx, r.st, r.look, p, { x, y, scale: sc, px: dpr, facing: u.facing, alpha: this.alpha[k], time, seed: u.id });
  }

  /** 被接管的兵：脚下一圈琥珀标记（墨线垫底，亮地暗地都看得清） */
  private ring(ctx: CanvasRenderingContext2D, x: number, y: number, sc: number, time: number): void {
    const rx = 0.46 * sc * (1 + 0.05 * Math.sin(time * 5));
    const ry = rx * 0.34;
    ctx.beginPath();
    ctx.ellipse(x, y, rx, ry, 0, 0, Math.PI * 2);
    ctx.moveTo(x + rx * 1.28, y);
    ctx.lineTo(x + rx * 1.12, y);
    ctx.moveTo(x - rx * 1.28, y);
    ctx.lineTo(x - rx * 1.12, y);
    ctx.lineWidth = Math.max(3, sc * 0.1);
    ctx.strokeStyle = "rgba(20,16,12,0.7)";
    ctx.stroke();
    ctx.lineWidth = Math.max(1.6, sc * 0.05);
    ctx.strokeStyle = "#f2ad40";
    ctx.stroke();
  }

  /** 相机自动跟随的焦点：双方存活单位的重心取中点（两边等权，人多的一边不会把镜头拽走） */
  focus(view: BattleView): number {
    let ax = 0;
    let an = 0;
    let bx = 0;
    let bn = 0;
    for (const u of view.units) {
      if (u.state === "dead" || u.state === "departed") continue;
      if (u.controlled) return u.x;
      if (u.side === 0) {
        ax += u.x;
        an++;
      } else {
        bx += u.x;
        bn++;
      }
    }
    if (!an && !bn) return NaN;
    if (!an) return bx / bn;
    if (!bn) return ax / an;
    return (ax / an + bx / bn) / 2;
  }
}
