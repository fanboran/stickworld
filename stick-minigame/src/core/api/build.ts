/* 施工类指令——排队/撤单/拆除。排队只查"能不能排"（重复、层数、格宽）；料在各环节开工时才付。 */

import { BUILDINGS } from '../catalog/buildings';
import type { GameState } from '../state/types';
import { feed } from '../state/feed';
import { fail, ok, type Result } from '../util/result';
import { gain, liveOrgs } from '../org/base';
import { delOrg } from '../org/ops';
import type { Command } from './types';
import { makeOrder, planTotal } from '../sim/plan';
import { buildBlocked } from '../sim/plan';

export type BuildCmd = Extract<Command, { type: 'build.queue' | 'build.cancel' | 'build.dismantle' }>;

/** 拆除回收：按新建料单的四分之一退料 */
const SALVAGE = 0.25;

export function buildCmd(s: GameState, c: BuildCmd): Result {
  switch (c.type) {
    case 'build.queue': {
      const item = c.item ?? '';
      const idx = c.idx ?? -1;
      const side = c.side ?? 'right';
      const why = buildBlocked(s, c.kind, c.b, item, idx);
      if (why) return fail(why);
      s.buildOrders.push(makeOrder(c.kind, c.b, item, idx, side));
      const name = BUILDINGS[c.b].name;
      const what = c.kind === 'shell' ? name : c.kind === 'floor' ? `${name}的加层` : `${name}的${BUILDINGS[c.b].interior.find(i => i.id === item)?.name ?? '软装'}`;
      feed(s, `${what}排进了施工队列`);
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
      feed(s, `${BUILDINGS[ord.b].name}的施工单取消了，已付的料退回仓`);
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
      feed(s, `${def.name}拆了，回收了些木料`, 'warn');
      return ok;
    }
  }
}
