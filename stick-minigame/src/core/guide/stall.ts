/* 停摆提示的落点——把"为什么停工"翻成界面该把玩家带到哪：
   加人去组织页（这支组织排最前）、补设备去建筑详情（缺的软装标红）、缺料去产房或建造菜单
   （该盖的那座排第一张）。原因口径在 org/queries 的 stallInfo / stallFix，这里只管落点。 */

import { liveOrgs } from '../org/base';
import { producerOf, rawOrgOf, stallFix } from '../org/queries';
import type { GameState, Org } from '../state/types';
import type { Focus } from './advisor';

export function stallFocus(s: GameState, org: Org): Focus {
  const fix = stallFix(s, org);
  const orgFirst: Focus = { kind: 'org', id: org.id, first: true };
  if (!fix) return org.bldg ? { kind: 'building', ...org.bldg } : orgFirst;
  if (fix.kind === 'staff') return orgFirst;
  if (fix.kind === 'equip') return org.bldg ? { kind: 'building', ...org.bldg } : orgFirst;
  // 门口货堆满：去运输队看搬运，没有运输队就回组织页找人
  if (fix.kind === 'haul') {
    const team = liveOrgs(s).find(o => o.tpl === 'transport');
    return team ? { kind: 'org', id: team.id, first: true } : orgFirst;
  }
  // 缺料：有产房就去看哪条线停了；没有就开建造菜单，把该盖的那座排最前
  const b = fix.item ? producerOf(fix.item) : undefined;
  if (b) {
    const inst = s.buildings[b];
    if (!inst.length) return { kind: 'build', b };
    const withOrg = inst.findIndex(x => x.org);
    return { kind: 'building', b, idx: withOrg >= 0 ? withOrg : 0 };
  }
  // 采集类原料没有厂房：去看产出它的队伍，让它排最前
  const tpl = fix.item ? rawOrgOf(fix.item) : undefined;
  const maker = tpl ? liveOrgs(s).find(o => o.tpl === tpl) : undefined;
  return maker ? { kind: 'org', id: maker.id, first: true } : orgFirst;
}
