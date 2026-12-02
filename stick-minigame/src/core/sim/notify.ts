/* 场地通报——"信息有主人"在采集线上的落法（05 §四）。
   场地堆过了通报线，得有人把消息带回市政厅，搬运工才知道该去拉：
   · 有信息岗在岗（木材信息/矿石信息/农情信息）→ 随时都通报，不占人手；
   · 没有信息岗 → 每拍从干活的人里抽一个当信使（本拍不产出）；
   · 干活的合计不到两人 → 抽不出人，场地处于"未通报"（搬运减效，见 haul）。
   收货关着的货不通报——市长说了不要，堆着就是。 */

import { ORGS, type SlotDef } from '../catalog/orgs';
import { pileKey, type TerrainId } from '../catalog/terrain';
import type { ItemId } from '../catalog/items';
import type { GameState, Org } from '../state/types';
import { leadSlotId, liveOrgs, orgEquip, slotStaffed } from '../org/base';
import { pileItemsOf } from '../org/queries';
import { TickCtx, borrow, present } from './ctx';

/** 通报线：场地堆过线才值得跑一趟；伐木小屋放了椅子，报信的人有地方坐，线降得更低 */
export const notifyLine = (s: GameState, org: Org): number =>
  s.knobs.notify * (orgEquip(s, org).has('extra_chair') ? 0.15 : 0.3);

/** 收货开关：茅草跟农作物同堆同运，没有自己的开关 */
export function intakeOn(s: GameState, item: ItemId): boolean {
  if (s.intake[item] !== undefined) return s.intake[item] === true;
  return item === 'thatch' ? intakeOn(s, 'crop') : true;
}

function pileOver(s: GameState, terrain: TerrainId, line: number): boolean {
  for (const item of pileItemsOf(terrain)) {
    if (!intakeOn(s, item)) continue;
    if ((s.piles[pileKey(terrain, item)] ?? 0) > line) return true;
  }
  return false;
}

/** 抽谁去报信：人最多的那个岗（至少两人）抽一个；各岗都只有一个人时，全员合计够两人就抽主管岗 */
function pickSender(ctx: TickCtx, org: Org, work: readonly SlotDef[]): { pid: number; slotId: string } | null {
  let total = 0;
  let best: { pid: number; slotId: string } | null = null;
  let bestN = 1;
  for (const sl of work) {
    const crew = present(ctx, org, sl.id);
    total += crew.length;
    if (crew.length > bestN) {
      bestN = crew.length;
      best = { pid: crew[crew.length - 1].id, slotId: sl.id };
    }
  }
  if (!best && total >= 2) {
    const lead = leadSlotId(org);
    const crew = present(ctx, org, lead);
    if (crew.length) best = { pid: crew[0].id, slotId: lead };
  }
  return best;
}

export function runNotify(ctx: TickCtx): void {
  const { s } = ctx;
  for (const org of liveOrgs(s)) {
    const work = ORGS[org.tpl].slots.filter(sl => sl.terrain);
    if (!work.length) continue;
    const line = notifyLine(s, org);
    let over = false;
    for (const sl of work) {
      if (pileOver(s, sl.terrain as TerrainId, line)) {
        over = true;
        break;
      }
    }
    if (!over) {
      ctx.notified.add(org.id);
      continue;
    }
    const info = ORGS[org.tpl].slots.find(sl => sl.info);
    if (info && slotStaffed(s, org, info.id)) {
      ctx.notified.add(org.id);
      continue;
    }
    const sender = pickSender(ctx, org, work);
    if (!sender) continue;
    borrow(ctx, { org: org.id, slot: sender.slotId, pid: sender.pid, to: 'hall' });
    ctx.notified.add(org.id);
  }
}
