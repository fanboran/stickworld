/* 城镇生活——表现层的"活鱼缸"。核心状态里没有人的坐标（经营是按岗位算的），这里按每个人真实的岗位
   给他派一件看得见的活：伐木的在林子里抡斧、挖矿的在坑口挥镐、搬运的在产地和仓库之间来回、施工的在工地敲、
   待业的在市政厅前闲逛。线停了人就歇手——玩家一眼看得出哪条线不动了。
   纯装饰：不进存档、不改账，只读核心状态、只听核心事件。 */

import { BUILDINGS, type BuildingId } from '../core/catalog/buildings';
import { ITEMS, ITEM_IDS, type ItemId } from '../core/catalog/items';
import { ORGS, type OrgTplId } from '../core/catalog/orgs';
import { parsePileKey, type TerrainId } from '../core/catalog/terrain';
import { bus } from '../core/state/events';
import type { GameState, Org, Person } from '../core/state/types';
import { orgActive } from '../core/org/base';
import { stallInfo } from '../core/org/queries';
import type { Pose, TownFx } from './contracts';
import type { Layout } from './layout';
import { homeSpot } from './spots';

/** 步速（H/秒） */
const WALK = 3.2;
/** 同一处两次跳字的最短间隔（秒）：倍速时把零碎的增量攒成一条 */
const TEXT_COOLDOWN = 1.4;
/** 全屏任意两条跳字的最短间隔（秒）：再多就糊成一片，没人看得清 */
const TEXT_GAP = 0.4;
const FX_MAX = 90;

type Place = { kind: 'site'; terrain: TerrainId } | { kind: 'spot'; key: string } | { kind: 'hall' } | { kind: 'wander' } | { kind: 'haul' };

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

interface Area {
  x0: number;
  x1: number;
  y0: number;
  y1: number;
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

const fmt = (n: number): string => String(Math.round(n * 10) / 10);

export class TownLife {
  readonly life = new Map<number, Life>();
  fx: TownFx[] = [];
  /** 刚落成、刚装好的建筑：到这个时刻前标着 fresh */
  readonly freshUntil = new Map<string, number>();
  clock = 0;

  private s: GameState | null = null;
  private layout: Layout | null = null;
  private nextFx = 1;
  private seed: number;
  private lastRes: Record<string, number> = {};
  private lastPile: Record<string, number> = {};
  private pendRes: Record<string, number> = {};
  private pendPile: Record<string, number> = {};
  private coolRes: Record<string, number> = {};
  private coolPile: Record<string, number> = {};
  private lastTextAt = -1;
  private workCache = new Map<number, boolean>();
  private unsub: (() => void)[] = [];

  constructor(seed: number) {
    this.seed = seed >>> 0 || 1;
    // 核心事件只带 id：落点由最近一帧的布局换算，所以事件里只记事，字在下一帧挂上去
    this.unsub.push(
      bus.on('built', e => this.announce(`${BUILDINGS[e.b].name}落成`, `${e.b}#${e.idx}`, 'burst')),
      bus.on('installed', e => this.announce(`装好了${BUILDINGS[e.b].interior.find(i => i.id === e.item)?.name ?? '设备'}`, `${e.b}#${e.idx}`)),
      bus.on('orgCreated', ({ id }) => {
        const org = this.s?.orgs[id];
        const host = org && this.s ? this.s.orgs[org.hostOrg] : undefined;
        if (org) this.announce(`${org.name}成立`, host?.bldg ? `${host.bldg.b}#${host.bldg.idx}` : 'hall#0');
      }),
    );
  }

  dispose(): void {
    for (const u of this.unsub) u();
    this.unsub = [];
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

  private push(f: Omit<TownFx, 'id' | 'age'>): void {
    this.fx.push({ id: this.nextFx++, age: 0, ...f });
    if (this.fx.length > FX_MAX) this.fx.splice(0, this.fx.length - FX_MAX);
  }

  /** 在街上某一处（建筑 key）的上方挂一条字；burst＝同时炸一下 */
  private announce(text: string, key: string, kind: 'text' | 'burst' = 'text'): void {
    const sp = this.layout?.byKey.get(key);
    const x = sp ? sp.x + sp.w / 2 : 0;
    this.push({ kind, x, y: sp ? 3.6 : 2.6, text: kind === 'burst' ? undefined : text, cls: 'good', life: 1.8 });
    if (kind === 'burst') this.push({ kind: 'text', x, y: 4.6, text, cls: 'good', life: 2.2 });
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
      if (gone) this.push({ kind: 'text', x: gone.x, y: 2.6, text: '走了', cls: 'bad', life: 1.5 });
      this.life.delete(id);
    }
    const hall = layout.byKey.get('hall#0');
    const hallArea = this.hallArea(layout);
    for (const p of Object.values(s.people)) {
      if (this.life.has(p.id)) continue;
      // 开局的人在市政厅前；后来的人从街口走进来
      const late = !p.founder && this.clock > 1;
      const x = late ? (this.rnd() < 0.5 ? layout.bounds.x0 + 4 : layout.bounds.x1 - 4) : hall ? hall.x + this.rnd() * hall.w : 0;
      const y = 0.3 + this.rnd() * 2;
      const [tx, ty] = late ? this.pointIn(hallArea) : [x, y];
      this.life.set(p.id, {
        x, y, tx, ty, pose: 'idle', poseT: 0, facing: tx >= x ? 1 : -1, stride: 0, carrying: null,
        place: late ? { kind: 'hall' } : { kind: 'wander' }, workPose: 'idle', thinkAt: this.rnd() * 0.4, holdUntil: 0,
        haul: 'rest', site: 'forest', item: 'log', hue: Math.floor(this.rnd() * 360),
      });
      if (late) this.push({ kind: 'text', x, y: 2.6, text: '新来投', cls: 'good', life: 2 });
    }
    for (const p of Object.values(s.people)) {
      const a = this.life.get(p.id);
      if (a) this.drive(s, p, a, layout, dt, dtReal);
    }
    this.stock(s, layout);
    this.ambient(s, layout);
    for (let i = this.fx.length - 1; i >= 0; i--) {
      const f = this.fx[i];
      f.age += dtReal;
      if (f.age >= f.life) this.fx.splice(i, 1);
    }
  }

  private setPose(a: Life, pose: Pose): void {
    if (a.pose !== pose) {
      a.pose = pose;
      a.poseT = 0;
    }
  }

  private hallArea(layout: Layout): Area {
    const hall = layout.byKey.get('hall#0');
    return hall ? { x0: hall.x - 2.5, x1: hall.x + hall.w + 2.5, y0: 0.2, y1: 2.8 } : { x0: -8, x1: 8, y0: 0.2, y1: 2.8 };
  }

  /** 一类地方里站得下的范围：街面纵深越大画得越靠上 */
  private areaOf(place: Place, layout: Layout): Area {
    switch (place.kind) {
      case 'site': {
        const st = layout.sites[place.terrain];
        return { x0: st.x + 0.8, x1: st.x + st.w - 0.8, y0: 0.4, y1: 2.8 };
      }
      case 'spot': {
        const sp = layout.byKey.get(place.key);
        // 建筑门口一条活儿线
        return sp ? { x0: sp.x + 0.3, x1: sp.x + sp.w - 0.3, y0: 0.15, y1: 1.4 } : this.hallArea(layout);
      }
      case 'hall':
        return this.hallArea(layout);
      default: {
        // 整条街：两个扩建位之间
        const l = layout.byKey.get('plot:left');
        const r = layout.byKey.get('plot:right');
        return { x0: (l?.x ?? -12) + 1, x1: (r?.x ?? 12) + (r?.w ?? 0) - 1, y0: 0.2, y1: 2.8 };
      }
    }
  }

  private pointIn(area: Area): [number, number] {
    return [area.x0 + this.rnd() * (area.x1 - area.x0), area.y0 + this.rnd() * (area.y1 - area.y0)];
  }

  /** 搬运工去哪产地拉货：场地堆里货最多的那处 */
  private bestPile(s: GameState): { terrain: TerrainId; item: ItemId } | null {
    let best: { terrain: TerrainId; item: ItemId } | null = null;
    let most = 0.5;
    for (const key of Object.keys(s.piles)) {
      const v = s.piles[key] ?? 0;
      if (v <= most) continue;
      const { terrain, item } = parsePileKey(key);
      most = v;
      best = { terrain, item };
    }
    return best;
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
      a.carrying = null;
    } else {
      const working = this.working(s, org);
      const terrain = ORGS[org.tpl]?.slots.find(x => x.id === p.slot)?.terrain;
      if (terrain) {
        a.place = { kind: 'site', terrain };
        a.workPose = working ? TERRAIN_POSE[terrain] : 'idle';
        a.carrying = null;
      } else if (org.tpl === 'transport' && (p.slot === 'hauler' || p.slot === 'keeper')) {
        a.place = { kind: 'haul' };
        a.workPose = 'idle';
        this.thinkHaul(s, a, layout, working);
        return;
      } else if (BUILD_ORGS.has(org.tpl)) {
        const order = s.buildOrders.find(o => !o.phases.every(x => x.finished) && !o.phases.some(x => x.waiting));
        const key = order ? (order.idx >= 0 ? `${order.b}#${order.idx}` : `plot:${order.side}`) : '';
        const busy = !!order && key && working && layout.byKey.has(key);
        a.place = busy ? { kind: 'spot', key } : { kind: 'wander' };
        a.workPose = busy ? 'hammer' : 'idle';
        a.carrying = null;
      } else if (org.bldg) {
        a.place = { kind: 'spot', key: `${org.bldg.b}#${org.bldg.idx}` };
        a.workPose = working ? (POSE_OF[org.tpl] ?? 'idle') : 'idle';
        a.carrying = null;
      } else {
        a.place = { kind: 'hall' };
        a.workPose = 'idle';
        a.carrying = null;
      }
    }
    // 时不时换个地方站，不然一排人钉死在一条线上
    if (this.clock >= a.holdUntil) {
      this.moveTo(a, ...this.pointIn(this.areaOf(a.place, layout)));
      a.holdUntil = this.clock + 1.4 + this.rnd() * 3.2;
    }
  }

  private thinkHaul(s: GameState, a: Life, layout: Layout, working: boolean): void {
    if (!working) {
      a.carrying = null;
      a.haul = 'rest';
      a.place = { kind: 'spot', key: layout.byKey.has('warehouse#0') ? 'warehouse#0' : 'hall#0' };
      if (this.clock >= a.holdUntil) {
        this.moveTo(a, ...this.pointIn(this.areaOf(a.place, layout)));
        a.holdUntil = this.clock + 1.5 + this.rnd() * 2;
      }
      return;
    }
    a.place = { kind: 'haul' };
    if (a.haul !== 'rest' || this.clock < a.holdUntil) return;
    const best = this.bestPile(s);
    if (!best) {
      a.holdUntil = this.clock + 1.2;
      return;
    }
    a.site = best.terrain;
    a.item = best.item;
    a.haul = 'toSite';
    this.moveTo(a, ...this.pointIn(this.areaOf({ kind: 'site', terrain: best.terrain }, layout)));
  }

  /** 搬运循环：去产地 → 装货 → 回仓 → 卸货 */
  private haulArrive(a: Life, layout: Layout): void {
    const store: Place = { kind: 'spot', key: layout.byKey.has('warehouse#0') ? 'warehouse#0' : 'hall#0' };
    if (a.haul === 'toSite') {
      a.haul = 'load';
      a.holdUntil = this.clock + 0.5;
    } else if (a.haul === 'load') {
      if (this.clock < a.holdUntil) return;
      a.carrying = a.item;
      a.haul = 'toStore';
      this.moveTo(a, ...this.pointIn(this.areaOf(store, layout)));
    } else if (a.haul === 'toStore') {
      a.haul = 'drop';
      a.holdUntil = this.clock + 0.4;
    } else if (a.haul === 'drop' && this.clock >= a.holdUntil) {
      a.carrying = null;
      a.haul = 'rest';
      a.holdUntil = this.clock + 0.25;
    }
  }

  private moveTo(a: Life, x: number, y: number): void {
    a.tx = x;
    a.ty = y;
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

  /** 进出货的跳字：库存涨了挂在出处门口，场地堆涨了挂在产地 */
  private stock(s: GameState, layout: Layout): void {
    for (const id of ITEM_IDS) {
      const v = s.res[id] ?? 0;
      const d = v - (this.lastRes[id] ?? 0);
      this.lastRes[id] = v;
      if (d > 0.01) this.pendRes[id] = (this.pendRes[id] ?? 0) + d;
    }
    for (const [key, v] of Object.entries(s.piles)) {
      const d = v - (this.lastPile[key] ?? 0);
      this.lastPile[key] = v;
      if (d > 0.01) this.pendPile[key] = (this.pendPile[key] ?? 0) + d;
    }
    // 全屏限流：这一帧已经出过字了就先攒着
    if (this.clock - this.lastTextAt < TEXT_GAP) return;
    for (const id of ITEM_IDS) {
      const pend = this.pendRes[id] ?? 0;
      if (pend < 0.5 || this.clock < (this.coolRes[id] ?? 0)) continue;
      this.lastTextAt = this.clock;
      const home = homeSpot(s, id, layout);
      this.push({ kind: 'text', x: home.x, y: home.y, text: `+${fmt(pend)} ${ITEMS[id].name}`, cls: 'good', life: 1.7 });
      this.pendRes[id] = 0;
      this.coolRes[id] = this.clock + TEXT_COOLDOWN;
    }
    for (const [key, pend] of Object.entries(this.pendPile)) {
      if (pend < 0.5 || this.clock < (this.coolPile[key] ?? 0)) continue;
      this.lastTextAt = this.clock;
      const { terrain, item } = parsePileKey(key);
      const st = layout.sites[terrain];
      this.push({ kind: 'text', x: st.x + st.w / 2, y: 2.6, text: `+${fmt(pend)} ${ITEMS[item].name}`, cls: 'plain', life: 1.5 });
      this.pendPile[key] = 0;
      this.coolPile[key] = this.clock + TEXT_COOLDOWN * 1.6;
    }
  }

  /** 环境动效：工地扬尘、锻打火星、开工的窑与炉冒烟 */
  private ambient(s: GameState, layout: Layout): void {
    for (const o of s.buildOrders) {
      const idle = o.phases.every(x => x.finished) || o.phases.some(x => x.waiting);
      const sp = o.idx >= 0 ? layout.byKey.get(`${o.b}#${o.idx}`) : layout.byKey.get(`plot:${o.side}`);
      if (!idle && sp && this.rnd() < 0.5) this.push({ kind: 'dust', x: sp.x + 0.6 + this.rnd() * (sp.w - 1.2), y: 0.4, cls: 'plain', life: 0.9 });
    }
    for (const a of this.life.values()) {
      if (a.pose === 'forge' && this.rnd() < 0.2) this.push({ kind: 'spark', x: a.x + a.facing * 0.45, y: 1.0, cls: 'warn', life: 0.45 });
    }
    for (const [b, rx, y] of SMOKY) {
      s.buildings[b].forEach((inst, idx) => {
        const org = inst.org ? s.orgs[inst.org] : undefined;
        if (!org || !this.working(s, org) || this.rnd() > 0.3) return;
        const sp = layout.byKey.get(`${b}#${idx}`);
        if (sp) this.push({ kind: 'puff', x: sp.x + sp.w * rx, y, cls: 'plain', life: 1.6 });
      });
    }
  }
}
