/* 预计时间——照现在的状态把施工队列往下推一遍，回答"这张单还要等多久"。
   推法与 runConstruct 是同一套规则（施工单一张一张办；在办环节分摊同一批匠人；环节开工先付料），
   只是不写状态：各环节的进度与料款都记在副本上，付掉的料从"手上的料"里扣。
   推三遍得到三个数：work 只算工时（料当作随到随有，是完工时刻的下界）；plain 只算仓里现有的料（够就是完工时刻）；
   drift 按近期库存的涨落把等料算进去（料在进就估得出，不进就估不出）。
   人手会变、料是成批到的，所以给的都是"约"；估不准就给区间（work~drift），不给假精确。 */

import { TRADE_ATTR } from '../catalog/buildings';
import { type Bill, type ItemId } from '../catalog/items';
import { attrMult, resOf } from '../org/base';
import { collectCrews } from '../org/queries';
import { BUILD_PACE } from './construct';
import type { BuildOrder, GameState } from '../state/types';
import { EPS } from '../util/math';

type Trade = keyof typeof TRADE_ATTR;
type Rates = Record<Trade, number>;

export interface Eta {
  /** 只算工时：还要多少时；一个能干活的匠人都没有为 null */
  work: number | null;
  /** 只算现有的料：够则为完工时刻，不够为 null */
  plain: number | null;
  /** 按近期库存涨落把等料算进去：估得出为估计值，否则 null */
  drift: number | null;
  /** 现有的料付不起的那几样与缺口（推到卡住的那一刻） */
  missing: Bill;
}

/** 再往上就不给数了（时）：那不是"等一等"，是卡住了 */
const CAP = 2000;

/** 料怎么来：某一刻手上有多少、一张料单还要等多久才付得起 */
interface Policy {
  have(id: ItemId, t: number, spent: Bill): number;
  wait(t: number, cost: Bill, spent: Bill): number;
}

/** 一张料单的各行（键带上料的类型） */
const lines = (bill: Bill): [ItemId, number][] => Object.entries(bill).map(([id, n]) => [id as ItemId, n ?? 0]);

/** 料当作随到随有 */
const FREE: Policy = { have: () => Infinity, wait: () => 0 };

/** 只认仓里现有的料 */
const STOCK = (s: GameState): Policy => {
  const have = (id: ItemId, _t: number, spent: Bill): number => resOf(s, id) - (spent[id] ?? 0);
  return {
    have,
    wait: (t, cost, spent) => (lines(cost).every(([id, n]) => have(id, t, spent) + EPS >= n) ? 0 : Infinity),
  };
};

/** 现有的料＋按近期每时涨落进账；不进的料等不来 */
const DRIFT = (s: GameState, drift: Partial<Record<ItemId, number>>): Policy => {
  const have = (id: ItemId, t: number, spent: Bill): number => resOf(s, id) + (drift[id] ?? 0) * t - (spent[id] ?? 0);
  return {
    have,
    wait: (t, cost, spent) => {
      let w = 0;
      for (const [id, n] of lines(cost)) {
        const lack = n - have(id, t, spent);
        if (lack <= EPS) continue;
        const rate = drift[id] ?? 0;
        if (rate <= EPS) return Infinity;
        w = Math.max(w, lack / rate);
      }
      return w;
    },
  };
};

/** 各工种每时能推进多少工作量（人数×手艺），口径同 runConstruct */
function crewRates(s: GameState): Rates {
  const crews = collectCrews(s);
  return {
    laborer: crews.laborer.length * attrMult(crews.laborer, TRADE_ATTR.laborer) * BUILD_PACE,
    carpenter: crews.carpenter.length * attrMult(crews.carpenter, TRADE_ATTR.carpenter) * BUILD_PACE,
    roofer: crews.roofer.length * attrMult(crews.roofer, TRADE_ATTR.roofer) * BUILD_PACE,
  };
}

/** 往下推到 isTarget 认的那张单办完，返回还要多少时与卡住时缺的料；推不到头时 t 为 Infinity。
    事件驱动：两个事件之间各环节的速率不变，所以一步跳到下一个事件（某环节完工、等料的环节付得起） */
function simulate(s: GameState, isTarget: (o: BuildOrder) => boolean, policy: Policy, rates: Rates): { t: number; missing: Bill } {
  const queue = s.buildOrders.map(o => ({ o, ph: o.phases.map(p => ({ done: p.done, finished: p.finished, paid: p.paid })) }));
  const spent: Bill = {};
  const missing: Bill = {};
  let t = 0;
  while (queue.length) {
    const { o, ph } = queue[0];
    const idx = (id: string): number => o.phases.findIndex(x => x.id === id);
    // 在办环节＝没完成且依赖已满足。等料的、没人的也算在内：匠人照摊在所有在办环节上（与 runConstruct 同一口径）
    const active: number[] = [];
    ph.forEach((p, i) => {
      if (!p.finished && o.phases[i].deps.every(d => ph[idx(d)]?.finished)) active.push(i);
    });
    if (!active.length) {
      if (isTarget(o)) return { t, missing };
      queue.shift();
      continue;
    }
    let next = Infinity;
    const run: number[] = [];
    for (const i of active) {
      const p = ph[i];
      const def = o.phases[i];
      if (!p.paid) {
        const w = policy.wait(t, def.cost, spent);
        if (w > 0) {
          for (const [id, n] of lines(def.cost)) {
            const lack = n - policy.have(id, t, spent);
            if (lack > EPS) missing[id] = Math.max(missing[id] ?? 0, lack);
          }
          if (Number.isFinite(w)) next = Math.min(next, t + w);
          continue;
        }
        p.paid = true;
        for (const [id, n] of lines(def.cost)) spent[id] = (spent[id] ?? 0) + n;
      }
      if (rates[def.trade] > 0) run.push(i);
    }
    for (const i of run) {
      next = Math.min(next, t + ((o.phases[i].vol - ph[i].done) * active.length) / rates[o.phases[i].trade]);
    }
    // 没有下一个事件（卡住）或推得太远：不给数
    if (!(next > t) || next > CAP) return { t: Infinity, missing };
    const dt = next - t;
    for (const i of run) {
      const p = ph[i];
      const def = o.phases[i];
      p.done = Math.min(def.vol, p.done + (rates[def.trade] * dt) / active.length);
      if (p.done >= def.vol - EPS) {
        p.done = def.vol;
        p.finished = true;
      }
    }
    t = next;
  }
  return { t: Infinity, missing };
}

/** 队列里 isTarget 认的第一张单办完还要多少时——排在它前面的单也一起推。不在队列里为 null。
    drift＝各料近期每时的库存涨落（界面从采样里量出来传进来）；不给就只按现有的料算 */
export function orderEta(s: GameState, isTarget: (o: BuildOrder) => boolean, drift: Partial<Record<ItemId, number>> = {}): Eta | null {
  if (!s.buildOrders.some(isTarget)) return null;
  const rates = crewRates(s);
  const work = simulate(s, isTarget, FREE, rates).t;
  const stock = simulate(s, isTarget, STOCK(s), rates);
  const flow = simulate(s, isTarget, DRIFT(s, drift), rates).t;
  return {
    work: Number.isFinite(work) ? work : null,
    plain: Number.isFinite(stock.t) ? stock.t : null,
    drift: Number.isFinite(flow) ? flow : null,
    missing: stock.missing,
  };
}

const about = (h: number): string => (h < 1 ? '不到 1' : String(Math.round(h)));

/** 区间的端点取得粗一些：本来就不准，写得太细是假精确 */
const nice = (h: number): number => Math.max(1, Math.round(h >= 30 ? h / 10 : h >= 10 ? h / 5 : h));

/** 上界超过下界的这么多倍就不给区间了——那是"等多久说不准"，不是"大概这么久" */
const RANGE_MAX = 2.5;

/** "还要约 N 时"——有进度条、按固定速率走的等待（筹建跑腿一类）用它 */
export const aboutHours = (h: number): string => `还要约 ${about(h)} 时`;

/** 把估计说成一句人话：料够给一个数；要等料、料在进，给区间；等多久说不准（料不进，或上界离谱），就说至少多久、还要等料 */
export function etaText(e: Eta): string {
  if (e.work === null) return '没人在施工';
  if (e.plain !== null) return aboutHours(e.plain);
  if (e.drift !== null && e.drift <= e.work * RANGE_MAX) {
    const a = nice(e.work);
    const b = Math.max(a, nice(e.drift));
    return a === b ? `还要约 ${a} 时` : `还要约 ${a}~${b} 时`;
  }
  return `至少 ${about(e.work)} 时，还要等料`;
}
