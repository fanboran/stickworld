/* 采集——三条产地线各自出料进场堆（05 §四）。
   槽上有人就有产出：采集速率 × 力气 × 人数。
   伐木小屋的工具架、采矿队的提升岗各提速四分之一；矿场堆容有限（堆满停采）；
   耕地另出副产茅草（与农作物同堆同运）。没有专门队时，生产局「采集」槽的人泛采集。 */

import { ORGS } from '../catalog/orgs';
import { TERRAIN, pileKey, parsePileKey } from '../catalog/terrain';
import { attrMult, liveOrgs, mineCap, onDuty, orgActive, orgEquip, orgsOfTpl } from '../org/base';
import { ALL_PILES } from '../org/queries';
import { TickCtx, addPile, present } from './ctx';
import { intakeOn } from './notify';

/** 耕地副产：每份农作物带出半份茅草 */
export const THATCH_BY = 0.5;

export function runGather(ctx: TickCtx): void {
  const { s, dt, mult } = ctx;
  const cap = mineCap(s);
  for (const org of liveOrgs(s)) {
    const work = ORGS[org.tpl].slots.filter(sl => sl.terrain);
    if (!work.length) continue;
    const equip = orgEquip(s, org);
    const toolUp = equip.has('tool_rack') ? 1.25 : 1;
    const hasHoist = ORGS[org.tpl].slots.some(sl => sl.id === 'hoist');
    const hoistUp = hasHoist && orgActive(s, org) && onDuty(s, org, 'hoist').length > 0 ? 1.25 : 1;
    for (const sl of work) {
      const crew = present(ctx, org, sl.id);
      if (!crew.length) continue;
      const terrain = sl.terrain!;
      const rate = (sl.gatherRate ?? s.knobs.gather) * toolUp * hoistUp;
      const amount = rate * crew.length * attrMult(crew, 'str') * mult * dt;
      for (const item of TERRAIN[terrain].products) {
        const key = pileKey(terrain, item);
        const have = s.piles[key] ?? 0;
        const room = TERRAIN[terrain].capped ? Math.max(0, cap - have) : Infinity;
        const got = Math.min(amount, room);
        if (got <= 0) continue;
        addPile(ctx, key, got);
        if (terrain === 'field') addPile(ctx, pileKey('field', 'thatch'), got * THATCH_BY);
      }
    }
  }
  // 生产局「采集」槽兜底：各产地平摊，收货关着的产地不出
  for (const bureau of orgsOfTpl(s, 'prod_bureau')) {
    const crew = present(ctx, bureau, 'gather');
    if (!crew.length) continue;
    const keys = ALL_PILES.filter(k => {
      const { terrain, item } = parsePileKey(k);
      return terrain !== 'field' || item === 'crop';
    }).filter(k => intakeOn(s, parsePileKey(k).item));
    if (!keys.length) continue;
    const each = (s.knobs.deptGather * crew.length * attrMult(crew, 'str') * mult * dt) / keys.length;
    for (const key of keys) {
      const { terrain } = parsePileKey(key);
      const have = s.piles[key] ?? 0;
      const room = TERRAIN[terrain].capped ? Math.max(0, cap - have) : Infinity;
      const got = Math.min(each, room);
      if (got <= 0) continue;
      addPile(ctx, key, got);
      if (terrain === 'field') addPile(ctx, pileKey('field', 'thatch'), got * THATCH_BY);
    }
  }
}
