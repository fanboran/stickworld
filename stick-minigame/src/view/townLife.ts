/* 城镇生活——表现层的"活鱼缸"。核心状态里没有人的坐标（经营是按岗位算的），这里按每个人真实的岗位
   给他派一件看得见的活：伐木的在林子里抡斧、挖矿的在坑口挥镐、搬运的在产地和仓库之间来回、施工的在工地敲、
   待业的在市政厅前闲逛。线停了人就歇手——玩家一眼看得出哪条线不动了。
   纯装饰：不进存档、不改账，只读核心状态、只听核心事件。飘字与落成提示在 TownFxBag。 */

import type { BuildingId } from '../core/catalog/buildings';
import type { ItemId } from '../core/catalog/items';
import { ORGS, type OrgTplId } from '../core/catalog/orgs';
import type { TerrainId } from '../core/catalog/terrain';
import type { GameState, Org, Person } from '../core/state/types';
import { orgActive } from '../core/org/base';
import { stallInfo } from '../core/org/queries';
import type { Pose, TownFx } from './contracts';
import type { Layout } from './layout';
import { areaOf, bestPile, hallArea, pointIn, type Place } from './townPlaces';
import { TownFxBag } from './townFx';

/** 步速（H/秒） */
const WALK = 3.2;

interface Life {
  x: number;
  y: number;
  tx: number;
  ty: number;
  pose: Pose;
  poseT: number;
  facing: 1 | -1;
  stride: number;
  carrying: ItemId | null;
  place: Place;
  workPose: Pose;
  thinkAt: number;
  holdUntil: number;
  haul: 'rest' | 'toSite' | 'load' | 'toStore' | 'drop';
  site: TerrainId;
  item: ItemId;
  hue: number;
}

/** 采集地形 → 干活姿态 */
const TERRAIN_POSE: Record<TerrainId, Pose> = { forest: 'chop', mine: 'mine', field: 'hoe' };

/** 有手艺活的组织 → 干活姿态（没列的站着忙事务） */
export const POSE_OF: Partial<Record<OrgTplId, Pose>> = {
  sawmill: 'saw', woodshop: 'saw', forge: 'forge', smelter: 'forge', weaver: 'hammer', pharmacy: 'hammer',
};

/** 施工队伍：有活就在工地上敲 */
const BUILD_ORGS: ReadonlySet<OrgTplId> = new Set<OrgTplId>(['engineers', 'carpenter_crew', 'mason_crew']);

/** 开工时冒烟的地方：建筑、烟囱在占宽的哪个比例、烟囱口的高度 */
const SMOKY: [BuildingId, number, number][] = [['charcoal_kiln', 0.5, 2.3], ['smelter', 0.72, 3.6], ['forge', 0.2, 3.4]];

export class TownLife {
  readonly life = new Map<number, Life>();
  readonly fxs = new TownFxBag();
  clock = 0;

  private s: GameState | null = null;
  private layout: Layout | null = null;
  private seed: number;
  private workCache = new Map<number, boolean>();
  private unsub: (() => void) | null = null;

  constructor(seed: number) {
    this.seed = seed >>> 0 || 1;
    // 核心事件只带 id：落点由最近一帧的布局换算，所以事件里只记事，字在下一帧挂上去
    this.unsub = this.fxs.listen(() => this.s, () => this.layout);
  }

  get fx(): TownFx[] {
    return this.fxs.fx;
  }

  dispose(): void {
    this.unsub?.();
    this.unsub = null;
  }

  /** 只为装饰效果可复现的伪随机 */
  private rnd(): number {
    this.seed = (Math.imul(this.seed, 1664525) + 1013904223) >>> 0;
    return this.seed / 4294967296;
  }

  /** 这个组织现在是不是真的在转：必须岗齐、没卡住 */
  isWorking(s: GameState, org: Org): boolean {
    return orgActive(s, org) && stallInfo(s, org).length === 0;
  }

  private working(s: GameState, org: Org): boolean {
    let v = this.workCache.get(org.id);
    if (v === undefined) {
      v = this.isWorking(s, org);
      this.workCache.set(org.id, v);
    }
    return v;
  }

  /** 跑一帧。dtReal＝真实经过的秒数；speed＝游戏倍速 */
  update(s: GameState, dtReal: number, speed: number, layout: Layout): void {
    this.s = s;
    this.layout = layout;
    this.clock += dtReal;
    // 倍速时小人也走快些，但不快成抽搐
    const dt = Math.min(dtReal, 0.05) * Math.min(speed, 2.5);
    this.workCache.clear();

    for (const id of [...this.life.keys()]) {
      if (s.people[id]) continue;
      const gone = this.life.get(id);
      if (gone) this.fxs.push({ kind: 'text', x: gone.x, y: 2.6, text: '走了', cls: 'bad', life: 1.5 });
      this.life.delete(id);
    }
    const hall = layout.byKey.get('hall#0');
    for (const p of Object.values(s.people)) {
      if (this.life.has(p.id)) continue;
      // 开局的人在市政厅前；后来的人从街口走进来
      const late = !p.founder && this.clock > 1;
      const x = late ? (this.rnd() < 0.5 ? layout.bounds.x0 + 4 : layout.bounds.x1 - 4) : hall ? hall.x + this.rnd() * hall.w : 0;
      const y = 0.3 + this.rnd() * 2;
      const [tx, ty] = late ? pointIn(hallArea(layout), () => this.rnd()) : [x, y];
      this.life.set(p.id, {
        x, y, tx, ty, pose: 'idle', poseT: 0, facing: tx >= x ? 1 : -1, stride: 0, carrying: null,
        place: late ? { kind: 'hall' } : { kind: 'wander' }, workPose: 'idle', thinkAt: this.rnd() * 0.4, holdUntil: 0,
        haul: 'rest', site: 'forest', item: 'log', hue: Math.floor(this.rnd() * 360),
      });
      if (late) this.fxs.push({ kind: 'text', x, y: 2.6, text: '新来投', cls: 'good', life: 2 });
    }
    for (const p of Object.values(s.people)) {
      const a = this.life.get(p.id);
      if (a) this.drive(s, p, a, layout, dt, dtReal);
    }
    this.fxs.stock(s, layout, this.clock);
    this.ambient(s, layout);
    this.fxs.age(dtReal);
  }

  private setPose(a: Life, pose: Pose): void {
    if (a.pose !== pose) {
      a.pose = pose;
      a.poseT = 0;
    }
  }

  private moveTo(a: Life, x: number, y: number): void {
    a.tx = x;
    a.ty = y;
  }

  /** 隔三差五想一次：我该在哪、干什么 */
  private think(s: GameState, p: Person, a: Life, layout: Layout): void {
    a.thinkAt = this.clock + 0.3 + this.rnd() * 0.3;
    if (p.injured > 0) {
      a.place = { kind: 'spot', key: layout.byKey.has('house#0') ? 'house#0' : 'hall#0' };
      a.workPose = 'lie';
      a.carrying = null;
      return;
    }
    const org = p.org ? s.orgs[p.org] : undefined;
    if (!org) {
      a.place = { kind: 'wander' };
      a.workPose = 'idle';
    } else {
      const working = this.working(s, org);
      const terrain = ORGS[org.tpl]?.slots.find(x => x.id === p.slot)?.terrain;
      if (terrain) {
        a.place = { kind: 'site', terrain };
        a.workPose = working ? TERRAIN_POSE[terrain] : 'idle';
      } else if (org.tpl === 'transport' && (p.slot === 'hauler' || p.slot === 'keeper')) {
        a.place = { kind: 'haul' };
        a.workPose = 'idle';
        this.thinkHaul(s, a, layout, working);
        return;
      } else if (BUILD_ORGS.has(org.tpl)) {
        const order = s.buildOrders.find(o => !o.phases.every(x => x.finished) && !o.phases.some(x => x.waiting));
        const key = order ? (order.idx >= 0 ? `${order.b}#${order.idx}` : `plot:${order.side}`) : '';
        const busy = !!order && !!key && working && layout.byKey.has(key);
        a.place = busy ? { kind: 'spot', key } : { kind: 'wander' };
        a.workPose = busy ? 'hammer' : 'idle';
      } else if (org.bldg) {
        a.place = { kind: 'spot', key: `${org.bldg.b}#${org.bldg.idx}` };
        a.workPose = working ? (POSE_OF[org.tpl] ?? 'idle') : 'idle';
      } else {
        a.place = { kind: 'hall' };
        a.workPose = 'idle';
      }
      a.carrying = null;
    }
    // 时不时换个地方站，不然一排人钉死在一条线上
    if (this.clock >= a.holdUntil) {
      this.moveTo(a, ...pointIn(areaOf(a.place, layout), () => this.rnd()));
      a.holdUntil = this.clock + 1.4 + this.rnd() * 3.2;
    }
  }

  private thinkHaul(s: GameState, a: Life, layout: Layout, working: boolean): void {
    const store: Place = { kind: 'spot', key: layout.byKey.has('warehouse#0') ? 'warehouse#0' : 'hall#0' };
    if (!working) {
      a.carrying = null;
      a.haul = 'rest';
      a.place = store;
      if (this.clock >= a.holdUntil) {
        this.moveTo(a, ...pointIn(areaOf(store, layout), () => this.rnd()));
        a.holdUntil = this.clock + 1.5 + this.rnd() * 2;
      }
      return;
    }
    if (a.haul !== 'rest' || this.clock < a.holdUntil) return;
    const best = bestPile(s);
    if (!best) {
      a.holdUntil = this.clock + 1.2;
      return;
    }
    a.site = best.terrain;
    a.item = best.item;
    a.haul = 'toSite';
    this.moveTo(a, ...pointIn(areaOf({ kind: 'site', terrain: best.terrain }, layout), () => this.rnd()));
  }

  /** 搬运循环：去产地 → 装货 → 回仓 → 卸货 */
  private haulArrive(a: Life, layout: Layout): void {
    if (a.haul === 'toSite') {
      a.haul = 'load';
      a.holdUntil = this.clock + 0.5;
    } else if (a.haul === 'load') {
      if (this.clock < a.holdUntil) return;
      a.carrying = a.item;
      a.haul = 'toStore';
      const store: Place = { kind: 'spot', key: layout.byKey.has('warehouse#0') ? 'warehouse#0' : 'hall#0' };
      this.moveTo(a, ...pointIn(areaOf(store, layout), () => this.rnd()));
    } else if (a.haul === 'toStore') {
      a.haul = 'drop';
      a.holdUntil = this.clock + 0.4;
    } else if (a.haul === 'drop' && this.clock >= a.holdUntil) {
      a.carrying = null;
      a.haul = 'rest';
      a.holdUntil = this.clock + 0.25;
    }
  }

  private drive(s: GameState, p: Person, a: Life, layout: Layout, dt: number, dtReal: number): void {
    a.poseT += dtReal;
    if (this.clock >= a.thinkAt) this.think(s, p, a, layout);
    const dx = a.tx - a.x;
    const dy = a.ty - a.y;
    const d = Math.hypot(dx, dy);
    if (d > 0.06) {
      const step = WALK * dt;
      if (step >= d) {
        a.x = a.tx;
        a.y = a.ty;
      } else {
        a.x += (dx / d) * step;
        a.y += (dy / d) * step;
        if (Math.abs(dx) > 0.02) a.facing = dx > 0 ? 1 : -1;
      }
      a.stride = (a.stride + step * 1.4) % 1;
      this.setPose(a, a.carrying ? 'carry' : 'walk');
      return;
    }
    if (a.place.kind === 'haul') this.haulArrive(a, layout);
    if (a.pose === 'walk' || a.pose === 'carry') this.setPose(a, a.workPose);
  }

  /** 环境动效：工地扬尘、锻打火星、开工的窑与炉冒烟 */
  private ambient(s: GameState, layout: Layout): void {
    for (const o of s.buildOrders) {
      const idle = o.phases.every(x => x.finished) || o.phases.some(x => x.waiting);
      const sp = o.idx >= 0 ? layout.byKey.get(`${o.b}#${o.idx}`) : layout.byKey.get(`plot:${o.side}`);
      if (!idle && sp && this.rnd() < 0.5) this.fxs.push({ kind: 'dust', x: sp.x + 0.6 + this.rnd() * (sp.w - 1.2), y: 0.4, cls: 'plain', life: 0.9 });
    }
    for (const a of this.life.values()) {
      if (a.pose === 'forge' && this.rnd() < 0.2) this.fxs.push({ kind: 'spark', x: a.x + a.facing * 0.45, y: 1.0, cls: 'warn', life: 0.45 });
    }
    for (const [b, rx, y] of SMOKY) {
      s.buildings[b].forEach((inst, idx) => {
        const org = inst.org ? s.orgs[inst.org] : undefined;
        const sp = layout.byKey.get(`${b}#${idx}`);
        if (!org || !sp || !this.working(s, org) || this.rnd() > 0.3) return;
        this.fxs.push({ kind: 'puff', x: sp.x + sp.w * rx, y, cls: 'plain', life: 1.6 });
      });
    }
  }
}
