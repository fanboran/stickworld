/* 施工类指令——排队/撤单/拆除/拓街。排队只查"能不能排"（重复、层数、格宽、街面）；
   料在各环节开工时才付，拓街是市政工程，料到即办。 */

import { BUILDINGS, CITY_W } from '../catalog/buildings';
import type { GameState } from '../state/types';
import { feed } from '../state/feed';
import { fail, ok, type Result } from '../util/result';
import { canPay, gain, lacking, liveOrgs, pay } from '../org/base';
import { delOrg } from '../org/ops';
import type { Command } from './types';
import { makeOrder, planTotal } from '../sim/plan';
import { buildBlocked } from '../sim/plan';
import { extendBlocked, pickBuildSide, STREET_EXTEND } from '../street';
import { moveBlocked, moveDevice } from '../interior/layout';

export type BuildCmd = Extract<Command, { type: 'build.queue' | 'build.cancel' | 'build.dismantle' | 'street.extend' | 'building.layout' }>;

/** 拆除回收：按新建料单的四分之一退料 */
const SALVAGE = 0.25;

export function buildCmd(s: GameState, c: BuildCmd): Result {
  switch (c.type) {
    case 'build.queue': {
      const item = c.item ?? '';
      const idx = c.idx ?? -1;
      const side = c.side ?? pickBuildSide(s, CITY_W[c.b]);
      const why = buildBlocked(s, c.kind, c.b, item, idx, side);
      if (why) return fail(why);
      s.buildOrders.push(makeOrder(c.kind, c.b, item, idx, side));
      const name = BUILDINGS[c.b].name;
      const what = c.kind === 'shell' ? name : c.kind === 'floor' ? `${name}的加层` : `${name}的${BUILDINGS[c.b].interior.find(i => i.id === item)?.name ?? '软装'}`;
      feed(s, `${what}·已排`);
      return ok;
    }
    case 'street.extend': {
      const gate = extendBlocked(s, c.side);
      if (!gate.ok) return fail(gate.why);
      if (!canPay(s, gate.cost)) return fail(`缺少：${lacking(s, gate.cost).join(' ')}`);
      pay(s, gate.cost);
      s.street[c.side] += STREET_EXTEND;
      s.street.lv[c.side] += 1;
      feed(s, `${c.side === 'left' ? '左街' : '右街'}·拓街 +${STREET_EXTEND}格`, 'good');
      return ok;
    }
    case 'build.cancel': {
      const ord = s.buildOrders[c.index];
      if (!ord) return fail('没有这张施工单');
      s.buildOrders.splice(c.index, 1);
      // 已付料的环节：料退回仓
      for (const p of ord.phases) {
        if (p.paid) gain(s, p.cost);
      }
      feed(s, `${BUILDINGS[ord.b].name}·撤单`);
      return ok;
    }
    case 'building.layout': {
      const why = moveBlocked(s, c.b, c.idx, c.item, c.f, c.c);
      if (why) return fail(why);
      const inst = s.buildings[c.b][c.idx];
      moveDevice(c.b, inst, c.item, c.f, c.c);
      feed(s, `${BUILDINGS[c.b].name}·动线调整`, 'good');
      return ok;
    }
    case 'build.dismantle': {
      const def = BUILDINGS[c.b];
      const inst = s.buildings[c.b][c.idx];
      if (!inst) return fail('没有这座建筑');
      if (def.prebuilt && s.buildings[c.b].length <= 1) return fail(`${def.name}至少得留一座`);
      if (s.buildOrders.some(o => o.b === c.b && o.idx === c.idx)) return fail('这座建筑正在施工');
      if (inst.org !== 0) delOrg(s, inst.org);
      for (const cells of [s.cityLeft, s.cityRight, s.citySat]) {
        const i = cells.findIndex(x => x.b === c.b && x.idx === c.idx);
        if (i >= 0) cells.splice(i, 1);
        for (const cell of cells) {
          if (cell.b === c.b && cell.idx > c.idx) cell.idx -= 1;
        }
      }
      s.buildings[c.b].splice(c.idx, 1);
      // 后面的实例下标前移：组织驻址跟着改
      for (const org of liveOrgs(s)) {
        if (org.bldg?.b === c.b && org.bldg.idx > c.idx) org.bldg.idx -= 1;
      }
      gain(s, planTotal('shell', c.b).cost, SALVAGE * inst.storeys);
      feed(s, `${def.name}·已拆`, 'warn');
      return ok;
    }
  }
}
