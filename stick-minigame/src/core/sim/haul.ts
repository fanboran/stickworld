/* 搬运——运输队把各处场地的货搬回仓（拉动制：场地堆有货才搬，收货开关说了算）。
   一个运输队一套人马：库管在岗（库务所入驻即履职）才运转；搬运工出力，调度排计划。
   · 未通报的场地（没人报信）搬运减效，调度在岗则免——调度认得每条路；
   · 矿洞没有卫星仓就得远背，运距打六折；
   · 手推车一队一辆，用车的那个搬运工多运一半；车用久了会散架；
   · 场地货单品入库有上限（rawCap），分类总量受仓库容量约束。 */

import type { ItemId } from '../catalog/items';
import { TERRAIN, pileKey, parsePileKey } from '../catalog/terrain';
import { ORGS } from '../catalog/orgs';
import type { GameState } from '../state/types';
import { feed } from '../state/feed';
import { attrMult, liveOrgs, onDuty, orgsOfTpl, resOf, satWarehouses, slotStaffed } from '../org/base';
import { ALL_PILES, catRoom, itemCat, pileItemsOf } from '../org/queries';
import { EPS } from '../util/math';
import { TickCtx, addPile, addRes, present } from './ctx';
import { intakeOn } from './notify';

/** 调度的运输计划 → 偏重的货 */
const PLAN_ITEM: Readonly<Record<string, ItemId>> = {
  偏重原木: 'log',
  偏重铁矿: 'iron_ore',
  偏重农作物: 'crop',
};

/** 用车的搬运工多运一半 */
export const CART_BOOST = 1.5;
/** 手推车寿命（使用时数） */
export const CART_LIFE = 240;

interface Job {
  key: string;
  item: ItemId;
  pile: number;
  /** 运距折算 */
  dist: number;
  /** 场地是否已通报（没人报信的场地搬运减效） */
  known: boolean;
}

/** 各场地堆本拍的在采与通报情况：已无人在采的场地货就摆在那儿，谁都知道 */
function survey(ctx: TickCtx): Map<string, boolean> {
  const known = new Map<string, boolean>();
  for (const org of liveOrgs(ctx.s)) {
    for (const sl of ORGS[org.tpl].slots) {
      if (!sl.terrain) continue;
      for (const item of pileItemsOf(sl.terrain)) {
        const key = pileKey(sl.terrain, item);
        if (!onDuty(ctx.s, org, sl.id).length) {
          known.set(key, true);
          continue;
        }
        known.set(key, (known.get(key) ?? false) || ctx.notified.has(org.id));
      }
    }
  }
  return known;
}

function wearCart(s: GameState, used: number): void {
  s.wear.cart += used;
  if (s.wear.cart >= CART_LIFE) {
    s.wear.cart = 0;
    s.res.cart = Math.max(0, resOf(s, 'cart') - 1);
    feed(s, '一辆手推车散了架——木工房得再装一辆', 'warn');
  }
}

export function runHaul(ctx: TickCtx): void {
  const { s, mult, dt } = ctx;
  const teams = orgsOfTpl(s, 'transport');
  if (!teams.length) return;
  const known = survey(ctx);
  const near = satWarehouses(s) > 0;
  const jobs: Job[] = [];
  for (const key of ALL_PILES) {
    const { terrain, item } = parsePileKey(key);
    if (!intakeOn(s, item)) continue;
    const pile = s.piles[key] ?? 0;
    if (pile <= EPS) continue;
    jobs.push({ key, item, pile, dist: TERRAIN[terrain].far && !near ? 0.6 : 1, known: known.get(key) !== false });
  }
  if (!jobs.length) return;
  let carts = Math.floor(resOf(s, 'cart') + EPS);
  for (const team of teams) {
    const haulers = present(ctx, team, 'hauler');
    if (!haulers.length || !slotStaffed(s, team, 'keeper')) continue;
    const dispatcher = onDuty(s, team, 'dispatcher').length > 0;
    const useCart = team.settings.vehicle === '手推车' && carts > 0;
    if (useCart) carts -= 1;
    const cartHands = useCart ? CART_BOOST : 1;
    const capacity = s.knobs.haul * attrMult(haulers, 'str') * (cartHands + haulers.length - 1) * mult * dt;
    const plan = dispatcher ? PLAN_ITEM[String(team.settings.plan)] : undefined;
    const bulkFirst = team.settings.loading === '大宗优先';
    // 入库限额：分类余量与场地货单品上限取小；已经堆到上限的货不参与分运力（免得白占份额）
    const roomOf = (item: ItemId): number => Math.max(0, Math.min(catRoom(s, itemCat(item)), s.knobs.rawCap - resOf(s, item)));
    const live = jobs.filter(j => roomOf(j.item) > EPS);
    if (!live.length) continue;
    // 权重：通报 1／未通报打折；调度在岗且计划偏重的货加倍；再乘运距
    const weights = live.map(j => {
      let w = j.known || dispatcher ? 1 : s.knobs.uninfo;
      if (plan !== undefined && j.item === plan) w *= 2;
      return w * j.dist;
    });
    const wSum = weights.reduce((a, b) => a + b, 0);
    if (wSum <= EPS) continue;
    let left = capacity;
    const order = bulkFirst ? live.map((_, i) => i).sort((a, b) => live[b].pile - live[a].pile || a - b) : live.map((_, i) => i);
    for (const i of order) {
      if (left <= EPS) break;
      const j = live[i];
      // 均匀分运按权重摊运力；大宗优先把剩余运力全给当前最大的堆
      const share = bulkFirst ? left : (left * weights[i]) / wSum;
      const m = Math.min(share * j.dist, j.pile, roomOf(j.item));
      if (m <= EPS) continue;
      addPile(ctx, j.key, -m);
      addRes(ctx, j.item, m);
      j.pile -= m;
      left -= m / j.dist;
    }
    if (useCart) wearCart(s, mult * dt);
  }
}
