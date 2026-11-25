/* 城镇特效袋——街上飘着的字与光效：进出货的跳字、落成的炸花、刚落成的标记，以及核心事件（落成、装好、成立）到画面的翻译。
   跳字限流：同一处最短隔一段，全屏任意两条也隔一段——倍速时把零碎的增量攒成一条，再多就糊成一片没人看得清。 */

import { BUILDINGS } from '../core/catalog/buildings';
import { ITEMS, ITEM_IDS } from '../core/catalog/items';
import { parsePileKey } from '../core/catalog/terrain';
import { bus } from '../core/state/events';
import type { GameState } from '../core/state/types';
import type { TownFx } from './contracts';
import type { Layout } from './layout';
import { homeSpot } from './spots';

/** 同一处两次跳字的最短间隔（秒） */
const TEXT_COOLDOWN = 1.4;
/** 全屏任意两条跳字的最短间隔（秒） */
const TEXT_GAP = 0.4;
const FX_MAX = 90;

const fmt = (n: number): string => String(Math.round(n * 10) / 10);
const spotKey = (b: string, idx: number): string => `${b}#${idx}`;

export class TownFxBag {
  fx: TownFx[] = [];
  /** 刚落成、刚装好的建筑：到这个时刻（秒）前标着 fresh */
  readonly freshUntil = new Map<string, number>();

  private nextFx = 1;
  private lastTextAt = -1;
  /** 最近一帧的时刻（秒）：事件可能在两帧之间到，fresh 的时长从这里接 */
  private clock = 0;
  private lastRes: Record<string, number> = {};
  private lastPile: Record<string, number> = {};
  private pendRes: Record<string, number> = {};
  private pendPile: Record<string, number> = {};
  private coolRes: Record<string, number> = {};
  private coolPile: Record<string, number> = {};

  push(f: Omit<TownFx, 'id' | 'age'>): void {
    this.fx.push({ id: this.nextFx++, age: 0, ...f });
    if (this.fx.length > FX_MAX) this.fx.splice(0, this.fx.length - FX_MAX);
  }

  isFresh(key: string, clock: number): boolean {
    return (this.freshUntil.get(key) ?? -1) > clock;
  }

  /** 在街上某一处（建筑 key）的上方挂一条字；burst＝同时炸一下 */
  announce(layout: Layout, key: string, text: string, kind: 'text' | 'burst' = 'text'): void {
    const sp = layout.byKey.get(key);
    const x = sp ? sp.x + sp.w / 2 : 0;
    const y = sp ? 3.6 : 2.6;
    if (kind === 'burst') this.push({ kind, x, y, cls: 'good', life: 0.9 });
    this.push({ kind: 'text', x, y: kind === 'burst' ? y + 1 : y, text, cls: 'good', life: kind === 'burst' ? 2.2 : 1.8 });
  }

  /** 听核心事件：落成、装好、组织成立。状态与布局由调用方每帧提供（事件里只有 id）。返回退订函数 */
  listen(state: () => GameState | null, layout: () => Layout | null): () => void {
    const off = [
      bus.on('built', e => {
        const key = spotKey(e.b, e.idx);
        const lay = layout();
        this.freshUntil.set(key, this.clock + 3);
        if (lay) this.announce(lay, key, `${BUILDINGS[e.b].name}落成`, 'burst');
      }),
      bus.on('installed', e => {
        const key = spotKey(e.b, e.idx);
        const lay = layout();
        this.freshUntil.set(key, this.clock + 2);
        if (lay) this.announce(lay, key, `装好了${BUILDINGS[e.b].interior.find(i => i.id === e.item)?.name ?? '设备'}`);
      }),
      bus.on('orgCreated', ({ id }) => {
        const s = state();
        const org = s?.orgs[id];
        const host = org && s ? s.orgs[org.hostOrg] : undefined;
        const lay = layout();
        if (org && lay) this.announce(lay, host?.bldg ? spotKey(host.bldg.b, host.bldg.idx) : 'hall#0', `${org.name}成立`);
      }),
    ];
    return () => {
      for (const u of off) u();
    };
  }

  /** 进出货的跳字：库存涨了挂在出处门口，场地堆涨了挂在产地 */
  stock(s: GameState, layout: Layout, clock: number): void {
    this.clock = clock;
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
    // 全屏限流：刚出过字就先攒着
    if (clock - this.lastTextAt < TEXT_GAP) return;
    for (const id of ITEM_IDS) {
      const pend = this.pendRes[id] ?? 0;
      if (pend < 0.5 || clock < (this.coolRes[id] ?? 0)) continue;
      const home = homeSpot(s, id, layout);
      this.push({ kind: 'text', x: home.x, y: home.y, text: `+${fmt(pend)} ${ITEMS[id].name}`, cls: 'good', life: 1.7 });
      this.pendRes[id] = 0;
      this.coolRes[id] = clock + TEXT_COOLDOWN;
      this.lastTextAt = clock;
      return;
    }
    for (const [key, pend] of Object.entries(this.pendPile)) {
      if (pend < 0.5 || clock < (this.coolPile[key] ?? 0)) continue;
      const { terrain, item } = parsePileKey(key);
      const st = layout.sites[terrain];
      this.push({ kind: 'text', x: st.x + st.w / 2, y: 2.6, text: `+${fmt(pend)} ${ITEMS[item].name}`, cls: 'plain', life: 1.5 });
      this.pendPile[key] = 0;
      this.coolPile[key] = clock + TEXT_COOLDOWN * 1.4;
      this.lastTextAt = clock;
      return;
    }
  }

  /** 老化：到寿的删掉 */
  age(dtReal: number): void {
    for (let i = this.fx.length - 1; i >= 0; i--) {
      const f = this.fx[i];
      f.age += dtReal;
      if (f.age >= f.life) this.fx.splice(i, 1);
    }
  }
}
