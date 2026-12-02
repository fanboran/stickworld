/* 照做——把"下一步"的一个动作落成指令。引导、提示行与界面上的照做按钮都走这里。
   spare＝派工时要留住的待业者数（开局要留一个筹建经办人）。 */

import { ORGS } from '../catalog/orgs';
import type { GameState } from '../state/types';
import { dispatch } from '../api/dispatch';
import { fail, ok, type Result } from '../util/result';
import { equipArmy, muster } from '../sim/army';
import { runTrial } from '../sim/expedition';
import { assaultCity } from '../sim/world';
import { deliverOffer, takeOffer } from '../sim/market';
import type { Act } from './advisor';
import { orgLink } from './links';
import { RECOMMENDED_JOBS } from './jobs';
import { anySeatCommand, Staffer } from './staffing';

/** 开局要打开收货的三种场地货 */
export const INTAKE_ITEMS = ['log', 'crop', 'iron_ore'] as const;

/** 照做：把一个动作落成指令 */
export function applyAct(s: GameState, act: Act, spare = 0): Result {
  switch (act.kind) {
    case 'ensureOrg': {
      const link = orgLink(s, act.tpl);
      if (!link) return ok;
      if (link.state !== 'ready' || !link.host) return fail(link.why || '还在筹建');
      return dispatch(s, { type: 'org.found', host: link.host.id, slot: ORGS[link.tpl].host, tpl: link.tpl });
    }
    case 'build':
      return dispatch(s, { type: 'build.queue', kind: 'shell', b: act.b, side: act.side });
    case 'streetExtend':
      return dispatch(s, { type: 'street.extend', side: act.side });
    case 'install':
      return dispatch(s, { type: 'build.queue', kind: 'interior', b: act.b, item: act.item, idx: act.idx });
    case 'intake': {
      for (const item of INTAKE_ITEMS) {
        if (s.intake[item]) continue;
        const r = dispatch(s, { type: 'policy.intake', item, on: true });
        if (!r.ok) return r;
      }
      return ok;
    }
    case 'pullLead': {
      const org = s.orgs[act.org];
      if (!org?.slots[act.slot]) return fail('没有这个岗位');
      for (const pid of [...org.slots[act.slot].persons]) {
        const r = dispatch(s, { type: 'slot.pull', org: org.id, slot: act.slot, pid });
        if (!r.ok) return r;
      }
      return ok;
    }
    case 'armyMuster':
      return muster(s);
    case 'armyEquip':
      return equipArmy(s);
    case 'armyTrial':
      return runTrial(s, act.site);
    case 'worldAssault':
      return assaultCity(s, act.city);
    case 'orgUpgrade':
      return dispatch(s, { type: 'org.upgrade', org: act.org });
    case 'orgExpand':
      return dispatch(s, { type: 'org.expand', org: act.org });
    case 'orgRule':
      return dispatch(s, { type: 'org.rule', org: act.org, index: act.index, when: act.rule.when, act: act.rule.act });
    case 'marketTake':
      return takeOffer(s, act.id);
    case 'marketDeliver':
      return deliverOffer(s, act.id);
    case 'staffAny': {
      const cmd = anySeatCommand(s);
      return cmd ? dispatch(s, cmd) : ok;
    }
    case 'staff': {
      const staffer = new Staffer(RECOMMENDED_JOBS);
      for (let guard = 0; guard < 200; guard++) {
        const cmd = staffer.step(s, spare);
        // 被拒就停：指令是照着当前状态算的，硬发下去只会一条条错
        if (!cmd || !dispatch(s, cmd).ok) break;
      }
      return ok;
    }
  }
}
