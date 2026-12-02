/* 商会委托——城外的商队与邻镇在委托板上递单子：要一批货、回一批货、限期交付。
   单子不凭空刷：只会有商队见过的东西（仓库里到过，或开局就有的原料），要的量随人口走。
   接单占一个承接位（同时最多两单），交货从仓库现货里扣——所以"接哪单、先赶哪条产线"是玩家的调配决策；
   到期没交算错过，不罚库存，但白占了一个承接位。
   委托不带货币：给的是另一批实物（更深加工的料、兵器、甲），直接喂下一条产线。 */

import { ITEMS, ITEM_IDS, type ItemId } from '../catalog/items';
import type { GameState, MarketOffer, MarketState } from '../state/types';
import { resOf } from '../org/base';
import { report } from '../org/ops';
import { fail, ok, type Result } from '../util/result';
import { u01 } from '../util/hash';
import { addCappedRes } from './deposit';

/** 板上同时挂几张单 */
export const BOARD = 3;
/** 手上同时接几单 */
export const TAKEN_MAX = 2;
/** 至少几时来一张新单 */
export const OFFER_GAP = 8;
/** 单子在板上挂多久（时） */
export const OFFER_LIFE = 30;

/** 物品相对价值——越往加工链下游越贵；委托按价值配平，不让"拿铁剑换原木"这种单子出现 */
const VALUE: Record<ItemId, number> = {
  log: 1, iron_ore: 1.2, crop: 1, thatch: 0.7, lumber: 2, charcoal: 2.2,
  plank: 2.6, beam: 3, shingle: 3, door: 4, window: 4, ingot: 5.5,
  nail: 3.2, plate: 6, rope: 2.2, pole: 2.2, spearhead: 4.5, arrowhead: 3.2,
  thread: 2.4, cloth: 4.2, scale: 5.2, sword: 11, spear: 8.5, bow: 8.5,
  arrow: 0.6, shield: 7.5, padded_armor: 11, lamellar: 20, helm: 8, potion: 6, cart: 22,
};

/** 单子只会要"见过"的东西：开局的三样原料，加上仓库里到过的东西 */
function goodsPool(s: GameState): ItemId[] {
  const out: ItemId[] = [];
  for (const id of ITEM_IDS) {
    if (id === 'arrow') continue;
    if (id === 'log' || id === 'crop' || id === 'iron_ore') out.push(id);
    else if ((s.meta.stats[`peak.${id}`] ?? 0) > 0) out.push(id);
  }
  return out;
}

/** 来一张新单：要的货与回给的东西都从"见过"的货里挑，按价值配平 */
function spawnOffer(s: GameState): void {
  const pool = goodsPool(s);
  if (!pool.length) return;
  const m = s.market;
  const id = m.nextId++;
  const pop = Object.keys(s.people).length;
  const want = pool[Math.floor(u01(s.seed, id, 1) * pool.length)] ?? 'log';
  // 单子大小随人口涨；要的越便宜，件数越多
  const budget = (24 + pop * 0.5) * (0.75 + u01(s.seed, id, 2) * 0.9);
  const n = Math.max(1, Math.round(budget / VALUE[want]));
  const others = pool.filter(x => x !== want);
  const get = others[Math.floor(u01(s.seed, id, 3) * others.length)] ?? (want === 'log' ? 'crop' : 'log');
  // 回礼按 1.35 倍价值配平：接单有赚头，但赚的是"另一种料"，不是白送
  const getN = Math.max(1, Math.floor((n * VALUE[want] * 1.35) / VALUE[get]));
  m.offers.push({
    id, want, n, get, getN,
    until: s.hours + OFFER_LIFE + Math.floor(u01(s.seed, id, 4) * 12),
  });
}

/** 一拍：撤过期单、补新单。过期时接过的单记一次错过 */
export function runMarket(s: GameState): void {
  const m = s.market;
  if (!m || !Array.isArray(m.offers)) return;
  for (const o of [...m.offers]) {
    if (o.until > s.hours) continue;
    if (o.taken) {
      m.missed = (m.missed ?? 0) + 1;
      report(s, `委托过期·${ITEMS[o.want].name}×${o.n}`, 'bad');
    }
    m.offers = m.offers.filter(x => x.id !== o.id);
  }
  if (m.offers.length < BOARD && s.hours >= (m.nextAt ?? 0)) {
    spawnOffer(s);
    m.nextAt = s.hours + OFFER_GAP + Math.floor(u01(s.seed, m.nextId, 9) * 8);
  }
}

const find = (s: GameState, id: number): MarketOffer | undefined => s.market.offers.find(o => o.id === id);

/** 接单：占一个承接位，之后才能交货 */
export function takeOffer(s: GameState, id: number): Result {
  const o = find(s, id);
  if (!o) return fail('这张单已经撤了');
  if (o.taken) return fail('已经接了');
  if (s.market.offers.filter(x => x.taken).length >= TAKEN_MAX) return fail(`手上最多接 ${TAKEN_MAX} 单`);
  o.taken = true;
  report(s, `接单·${ITEMS[o.want].name}×${o.n}`, 'good');
  return ok;
}

/** 放弃：接过的单放弃会记一次错过；板上没接的单直接撤 */
export function dropOffer(s: GameState, id: number): Result {
  const o = find(s, id);
  if (!o) return fail('这张单已经撤了');
  if (o.taken) s.market.missed = (s.market.missed ?? 0) + 1;
  s.market.offers = s.market.offers.filter(x => x.id !== id);
  report(s, `撤单·${ITEMS[o.want].name}`, 'warn');
  return ok;
}

/** 交货：从仓库扣货、回礼入库。没接的单不能交 */
export function deliverOffer(s: GameState, id: number): Result {
  const o = find(s, id);
  if (!o) return fail('这张单已经撤了');
  if (!o.taken) return fail('先接单');
  const have = resOf(s, o.want);
  if (have < o.n) return fail(`仓库只有 ${Math.floor(have)}，还差 ${Math.ceil(o.n - have)}`);
  s.res[o.want] = have - o.n;
  const got = addCappedRes(s, o.get, o.getN);
  s.market.done = (s.market.done ?? 0) + 1;
  s.market.offers = s.market.offers.filter(x => x.id !== id);
  report(s, `交付·换回${ITEMS[o.get].name}×${Math.round(got)}`, 'good');
  return ok;
}

export interface MarketRow {
  id: number;
  want: ItemId;
  wantName: string;
  need: number;
  have: number;
  get: ItemId;
  getName: string;
  amount: number;
  taken: boolean;
  /** 还剩几时到期 */
  left: number;
  canTake: boolean;
  canDeliver: boolean;
  why: string;
}

export interface MarketView {
  rows: MarketRow[];
  done: number;
  missed: number;
  /** 已接几单 / 最多接几单 */
  taken: number;
  max: number;
  /** 距离下一张单还有几时（板满时不报） */
  next: number;
}

export function marketView(s: GameState): MarketView {
  const m: MarketState = s.market;
  const taken = m.offers.filter(o => o.taken).length;
  const rows: MarketRow[] = m.offers.map(o => {
    const have = resOf(s, o.want);
    const canDeliver = !!o.taken && have >= o.n;
    const why = !o.taken ? '先接单' : have < o.n ? `仓库只有 ${Math.floor(have)}` : '';
    return {
      id: o.id,
      want: o.want,
      wantName: ITEMS[o.want].name,
      need: o.n,
      have,
      get: o.get,
      getName: ITEMS[o.get].name,
      amount: o.getN,
      taken: !!o.taken,
      left: Math.max(0, Math.ceil(o.until - s.hours)),
      canTake: !o.taken && taken < TAKEN_MAX,
      canDeliver,
      why,
    };
  });
  return {
    rows,
    done: m.done ?? 0,
    missed: m.missed ?? 0,
    taken,
    max: TAKEN_MAX,
    next: m.offers.length >= BOARD ? 0 : Math.max(0, Math.ceil((m.nextAt ?? 0) - s.hours)),
  };
}
