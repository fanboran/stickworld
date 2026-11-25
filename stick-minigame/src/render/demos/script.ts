/* 假战场剧本——给战斗渲染演示页用的"没有模拟的模拟"。
   渲染层只认 BattleView，核心模拟层在别处；这里用一份确定性的剧本直接造出 BattleView：
   给定时刻 T 就能算出每个兵在哪、做什么动作，有哪些特效——不积分、不留状态，所以 ?t=12 定格逐次一致，截图稳定。
   套路：攻方从左侧分批开进，追着自己的目标限速逼近（远则跑、近则走）；守方守在阵位上，按剧本退守。
   够着了就打：出手周期从"第一次够着"起算，命中帧在周期的 32% 处；挨打的一方要么举盾格挡、要么后仰硬直。
   血量、飘字、飞箭在 scriptFx.ts 里按同一套节拍推演；谁几时倒地、谁溃逃由剧本写死。这不是战斗规则，只是让画面里"像在打仗"。 */

import type { AnimName, ArmorId, BattleView, UnitRole, ViewFx, ViewObstacle, ViewSquad, ViewUnit, WeaponId } from "../battleView";
import { hash2 } from "../sketch";
import { ARMOR, DMG, HIT, PERIOD, REACH, RUN, STUN, WALK } from "./rules";
import { collectArrows, collectFx, hpAt } from "./scriptFx";

export type BattleForm = BattleView["form"];

export interface Spec {
  id: number;
  side: 0 | 1;
  weapon: WeaponId;
  shield: boolean;
  armor: ArmorId | null;
  helm: boolean;
  giant: boolean;
  role: UnitRole;
  /** 所在排 */
  y: number;
  /** 要绕行时走的通道排（营地拒马的口子）；接近目标时并回所在排 */
  passY?: number;
  /** 入场时刻与起点 */
  enter: number;
  from: number;
  /** 阵位 x（守方；攻方里站定不动的弓手与指挥官） */
  home: number;
  /** 退守：[时刻, 新阵位] */
  phases?: [number, number][];
  /** 攻方打谁（单位 id） */
  victim?: number;
  /** 攻方砸城门；破门后转打 victim */
  gate?: boolean;
  /** 排在谁后面等位（单位 id） */
  queue?: number;
  /** 出手周期（秒）与相位 */
  atk: number;
  phase: number;
  hpMax: number;
  dieAt?: number;
  routAt?: number;
  /** 有序后撤的时刻 */
  leaveAt?: number;
  controlled?: boolean;
  /** 传令兵：[起点 x, 终点 x, 往返周期秒] */
  errand?: [number, number, number];
  /** 站在城墙上：墙顶高度 */
  onWall?: number;
  /** 弓手的靶区：[x, y 下限, y 上限, 高度]；没给就不放箭 */
  shoot?: [number, number, number, number];
  shootFrom?: number;
  aim?: number;
  // 以下为推演结果（构造时一次算定）
  reach?: number;
  reach2?: number;
  xT?: number;
  x?: number;
}

export interface OrderFx {
  t: number;
  side: 0 | 1;
  text: string;
  x: number;
  y: number;
}

export interface Roster {
  specs: Spec[];
  obstacles: ViewObstacle[];
  squads: ViewSquad[];
  gateX: number;
  orders: OrderFx[];
}

export class FakeBattle {
  readonly view: BattleView;
  // 以下几项对 scriptFx.ts 开放：推演血量、飘字、箭时直接读
  /** 全体角色（按下标逐个推演） */
  readonly list: Spec[];
  /** 按 id 取角色（下标＝id） */
  readonly specs: Spec[];
  /** threat[id]＝与它交手的对手们 */
  readonly threat: Spec[][] = [];
  /** 每个角色的视图对象（下标＝id），造一次反复改写 */
  readonly all: ViewUnit[] = [];
  /** 本帧的飘字与特效 */
  readonly fx: ViewFx[] = [];
  readonly orders: OrderFx[];
  readonly gateX: number;
  readonly brokenAt: number;
  private visible: ViewUnit[] = [];

  constructor(form: BattleForm, roster: Roster, brokenAt: number) {
    this.gateX = roster.gateX;
    this.orders = roster.orders;
    this.brokenAt = brokenAt;
    this.list = roster.specs;
    this.specs = [];
    for (const s of roster.specs) this.specs[s.id] = s;
    for (const s of roster.specs) this.threat[s.id] = [];
    // 谁打谁：攻方打目标，目标（没死没跑）反打攻方
    for (const a of roster.specs) {
      if (a.victim === undefined) continue;
      const v = this.specs[a.victim];
      this.threat[v.id].push(a);
      this.threat[a.id].push(v);
    }
    this.view = { time: 0, form, length: 64, depth: 6, units: this.visible, arrows: [], obstacles: roster.obstacles, fx: this.fx, squads: roster.squads, speed: 1 };
    for (const s of roster.specs) {
      this.all[s.id] = {
        id: s.id, side: s.side, x: 0, y: s.y, z: 0, facing: s.side === 0 ? 1 : -1, hp: s.hpMax, hpMax: s.hpMax,
        weapon: s.weapon, shield: s.shield, armor: s.armor, helm: s.helm, state: "ready", anim: { name: "idle", t: 0 },
        role: s.role, controlled: false, giant: s.giant || undefined, speed: 0, aim: s.aim,
      };
    }
    // 一次推演全程，定下每个人"几时够着"（破门的人另有破门后的第二次）
    for (const s of this.list) {
      if (s.side === 0 && (s.victim !== undefined || s.gate) && !s.errand) this.pursuitX(s, s.enter + 50);
    }
    for (const s of this.list) {
      if (s.side === 0 || s.onWall !== undefined) continue;
      let first = Infinity;
      for (const a of this.threat[s.id]) if (a.reach !== undefined) first = Math.min(first, a.reach);
      if (Number.isFinite(first)) s.reach = first + 0.45;
    }
  }

  /** 阵位随时间（退守） */
  private homeAt(s: Spec, t: number): number {
    let h = s.home;
    if (s.phases) {
      for (const [tc, hx] of s.phases) {
        if (t < tc) break;
        h = hx;
      }
    }
    return h;
  }

  /** "走到阵位就站定"的单位：阵位往远处挪了就按走速跟过去。闭式，不推演 */
  private standerX(s: Spec, t: number): number {
    if (t <= s.enter) return s.from;
    let x = s.from;
    let tp = s.enter;
    let h = s.home;
    const ph = s.phases ?? [];
    let i = 0;
    while (i < ph.length && t >= ph[i][0]) {
      x = Math.min(h, x + WALK * (ph[i][0] - tp));
      tp = ph[i][0];
      h = ph[i][1];
      i++;
    }
    return Math.min(h, x + WALK * (t - tp));
  }

  /** t 时刻还在场上（没到入场时刻、已倒地、已溃逃都算不在） */
  alive(s: Spec, t: number): boolean {
    if (t < s.enter) return false;
    return !(s.dieAt !== undefined && t >= s.dieAt) && !(s.routAt !== undefined && t >= s.routAt);
  }

  /** 追击者的目标 x */
  private targetX(a: Spec, t: number): number {
    if (a.gate && t < this.brokenAt + 0.6) return this.gateX - REACH[a.weapon] * 0.9;
    const v = a.victim !== undefined ? this.specs[a.victim] : undefined;
    let tx = a.home;
    if (v) tx = this.alive(v, t) ? this.standerX(v, t) - REACH[a.weapon] : this.homeAt(v, t) + 0.5;
    if (a.queue !== undefined) tx = Math.min(tx, this.closedX(this.specs[a.queue], t) - 0.85);
    if (a.leaveAt !== undefined && t >= a.leaveAt) tx = this.pursuitX(a, a.leaveAt) - 3;
    return tx;
  }

  /** 追击者 x 的闭式近似（排队的人估前面那个人的位置用）：一路按跑速冲到目标为止 */
  private closedX(a: Spec, t: number): number {
    if (t <= a.enter) return a.from;
    const v = a.victim !== undefined ? this.specs[a.victim] : undefined;
    const tx = a.gate && t < this.brokenAt ? this.gateX - REACH[a.weapon] * 0.9 : v ? this.standerX(v, t) - REACH[a.weapon] : a.home;
    return Math.min(tx, a.from + RUN * (t - a.enter));
  }

  /** 追击者的 x：从入场起按 0.1 秒步长向目标限速逼近（远则跑、近则走、目标在后则退）。同一 T 只算一次 */
  private pursuitX(a: Spec, T: number): number {
    if (T <= a.enter) return a.from;
    if (a.xT === T) return a.x ?? a.from;
    let x = a.from;
    let t = a.enter;
    let reach = -1;
    let reach2 = -1;
    while (t < T - 1e-9) {
      const step = Math.min(0.1, T - t);
      const d = this.targetX(a, t) - x;
      if (reach < 0 && this.inRange(a, x, t)) reach = t;
      if (a.gate && t >= this.brokenAt && reach2 < 0 && this.inRange(a, x, t)) reach2 = t;
      const v = Math.abs(d) > 2.6 ? RUN : WALK;
      x += Math.max(-v * step, Math.min(v * step, d));
      t += step;
    }
    if (a.reach === undefined && T >= a.enter + 50) {
      a.reach = reach < 0 ? a.enter + 99 : reach;
      a.reach2 = reach2 < 0 ? a.enter + 99 : reach2;
    }
    a.xT = T;
    a.x = x;
    return x;
  }

  /** 此刻够没够着对手 */
  private inRange(s: Spec, x: number, T: number): boolean {
    if (s.gate) {
      if (T < this.brokenAt) return this.gateX - REACH[s.weapon] * 0.9 - x < 0.12;
      const g = s.victim !== undefined ? this.specs[s.victim] : undefined;
      return !!g && this.alive(g, T) && this.standerX(g, T) - REACH[s.weapon] - x < 0.15;
    }
    if (s.victim !== undefined) {
      const v = this.specs[s.victim];
      return this.alive(v, T) && this.standerX(v, T) - REACH[s.weapon] - x < 0.15;
    }
    for (const a of this.threat[s.id]) {
      if (!this.alive(a, T) || a.reach === undefined || T < a.reach) continue;
      if (a.gate && T < this.brokenAt) continue;
      if (Math.abs(this.xAt(a, T) - x) - REACH[a.weapon] < 0.2) return true;
    }
    return false;
  }

  /** 某单位在 t 时的 x（阵亡的冻在倒地处，溃逃的往己方后方跑） */
  private xAt(s: Spec, t: number): number {
    if (s.errand) {
      const [x0, x1, period] = s.errand;
      const ph = (((t - s.enter) % period) + period) % period;
      const half = period / 2;
      const u = ph < half ? ph / half : 2 - ph / half;
      return x0 + (x1 - x0) * u;
    }
    const chase = s.side === 0 && (s.victim !== undefined || s.gate);
    const pos = (tt: number): number => (s.onWall !== undefined ? s.home : chase ? this.pursuitX(s, tt) : this.standerX(s, tt));
    if (s.dieAt !== undefined && t >= s.dieAt) return pos(s.dieAt);
    if (s.routAt !== undefined && t >= s.routAt) return pos(s.routAt) + (s.side === 0 ? -4.4 : 4.4) * (t - s.routAt);
    return pos(t);
  }

  /** 这一击：0 格挡 / 1 普通 / 2 爆头，以及伤害 */
  hit(a: Spec, v: Spec, k: number): [number, number] {
    if (v.shield && hash2(a.id * 131 + k, v.id) < 0.45) return [0, 0];
    const crit = hash2(k * 17 + v.id, a.id) < (v.helm ? 0.05 : 0.16);
    const dmg = Math.round(DMG[a.weapon] * (0.85 + 0.3 * hash2(k, a.id + v.id * 7)) * (crit ? 1.5 : 1) * (v.armor ? ARMOR[v.armor] : 1));
    return [crit ? 2 : 1, dmg];
  }

  /** 出手周期从哪一刻起算：够着之后略微一顿（守方反应更慢半拍） */
  cycleStart(s: Spec, T: number): number {
    const base = s.gate && T >= this.brokenAt ? (s.reach2 ?? 99) : (s.reach ?? 99);
    return base + (s.side === 0 ? 0.15 : 0.45) + s.phase * s.atk;
  }

  /** 造出 T 时刻的视图（复用同一组对象） */
  sample(T: number): BattleView {
    const v = this.view;
    v.time = T;
    const vis = this.visible;
    vis.length = 0;
    for (let i = 0; i < this.list.length; i++) {
      const s = this.list[i];
      const u = this.all[s.id];
      this.fillUnit(s, T, u);
      if (u.state === "departed" || u.x < -3 || u.x > v.length + 4) continue;
      u.hp = hpAt(this, s, T);
      vis.push(u);
    }
    collectFx(this, T);
    collectArrows(this, T);
    this.syncScene(T);
    return v;
  }

  /** 城门血量、各班士气、占领进度：都是 T 的简单函数 */
  private syncScene(T: number): void {
    const v = this.view;
    for (const ob of v.obstacles) {
      if (ob.kind !== "gate") continue;
      let first = 99;
      for (const s of this.list) if (s.gate && s.reach !== undefined) first = Math.min(first, s.reach + 0.15 + HIT * s.atk);
      // 城门血量：从第一次挨砸起线性减到破门
      ob.hp = T >= this.brokenAt ? 0 : Math.round(360 * Math.max(0.04, 1 - (T - first) / Math.max(1, this.brokenAt - first)));
      ob.hpMax = 360;
      ob.broken = T >= this.brokenAt;
    }
    for (const q of v.squads) {
      if (q.id === 2) q.state = T >= 9.4 ? "wavering" : "fighting";
      if (q.id === 3) q.state = T >= 11 ? "routed" : "fighting";
      q.morale = q.id === 2 ? Math.max(20, 100 - T * 7) : q.id === 3 ? Math.max(0, 100 - T * 11) : Math.max(40, 100 - T * 4);
    }
    v.capture = v.form === "town" && T >= 36 ? { progress: Math.min(1, (T - 36) / 5), side: 0 } : undefined;
  }

  /** 位置、朝向、速度、动作与状态 */
  private fillUnit(s: Spec, T: number, u: ViewUnit): void {
    const x = this.xAt(s, T);
    let facing: 1 | -1 = s.side === 0 ? 1 : -1;
    let y = s.y;
    let speed = 0;
    let anim: AnimName = "idle";
    let at = (T * 0.31 + s.id * 0.17) % 1;
    let state: ViewUnit["state"] = "ready";
    u.deadFor = undefined;
    if (s.errand) speed = (Math.abs(s.errand[1] - s.errand[0]) / s.errand[2]) * 2;
    else if (s.onWall === undefined && !(s.side === 0 && (s.victim !== undefined || s.gate))) {
      // 站定位的人：阵位挪远了才算在走
      speed = this.standerX(s, T) < this.homeAt(s, T) - 0.002 ? WALK : 0;
    } else if (s.dieAt === undefined || T < s.dieAt) {
      const d = this.targetX(s, T) - x;
      speed = Math.abs(d) > 0.06 ? (Math.abs(d) > 2.6 ? RUN : WALK) : 0;
    }
    // 绕通道：离目标还远时走在通道排上，接近了并回所在排
    if (s.passY !== undefined) {
      const k = Math.max(0, Math.min(1, (this.targetX(s, T) - x - 0.5) / 1.3));
      y = s.y + (s.passY - s.y) * k;
    }

    if (T < s.enter) state = "departed";
    else if (s.dieAt !== undefined && T >= s.dieAt) {
      state = "dead";
      anim = "die";
      at = Math.min(1, T - s.dieAt);
      speed = 0;
      u.deadFor = T - s.dieAt;
    } else if (s.routAt !== undefined && T >= s.routAt) {
      state = "routing";
      anim = "rout";
      at = 0;
      facing = s.side === 0 ? -1 : 1;
      speed = 4.4;
    } else if (s.errand) {
      state = "runner";
      anim = "run";
      at = 0;
      facing = this.xAt(s, T + 0.01) >= x ? 1 : -1;
    } else if (speed > 0.35) {
      anim = speed > 2.9 ? "run" : "walk";
      at = 0;
      if (s.side === 1 && s.onWall === undefined) state = s.phases && T >= s.phases[0][0] ? "retreating" : "enter";
      else if (s.leaveAt !== undefined && T >= s.leaveAt) state = "retreating";
      else state = "enter";
    } else if (s.onWall !== undefined || s.weapon === "bow") {
      const start = s.shootFrom ?? 1;
      if (s.shoot && T >= start) {
        anim = "shoot";
        at = ((T - start) / PERIOD.bow + 0.64) % 1;
        state = "fight";
      }
    } else {
      // 近战：先看是不是正挨打
      let react: [AnimName, number] | null = null;
      for (const a of this.threat[s.id]) {
        if (!this.alive(a, T) || a.reach === undefined || T < a.reach) continue;
        const cs = this.cycleStart(a, T);
        const ph = ((T - cs) / a.atk) % 1;
        const k = Math.floor((T - cs) / a.atk);
        if (k >= 0 && ph >= HIT && ph < HIT + STUN / a.atk) {
          react = [s.shield && this.hit(a, s, k)[0] === 0 ? "block" : "hit", ((ph - HIT) * a.atk) / STUN];
          break;
        }
      }
      if (react) {
        [anim, at] = react;
        state = anim === "hit" ? "stunned" : "fight";
      } else if (this.inRange(s, x, T)) {
        const ph = ((T - this.cycleStart(s, T)) / s.atk) % 1;
        // 一轮里七成时间在出手，余下歇一口
        anim = ph < 0.72 ? "attack" : "idle";
        at = ph < 0.72 ? ph / 0.72 : (ph - 0.72) / 0.28;
        state = "fight";
      }
    }
    u.x = x;
    u.y = y;
    u.z = s.onWall ?? 0;
    u.facing = facing;
    u.speed = speed;
    u.state = state;
    u.anim.name = anim;
    u.anim.t = at;
    u.controlled = s.controlled === true;
  }
}
