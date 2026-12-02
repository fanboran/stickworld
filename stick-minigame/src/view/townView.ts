/* 城镇视图——把核心状态、布局与生活合成渲染层只读的那一份（TownView）：街上每格是什么、什么状态，
   产地堆着多少货，谁在哪干什么，以及飘着的字。 */

import { BUILDINGS } from '../core/catalog/buildings';
import type { ItemId } from '../core/catalog/items';
import { ORGS } from '../core/catalog/orgs';
import { TERRAIN, TERRAIN_IDS, pileKey, type TerrainId } from '../core/catalog/terrain';
import type { BuildOrder, GameState } from '../core/state/types';
import { membersOf, mineCap } from '../core/org/base';
import { outTotal } from '../core/org/outbox';
import { QUIET, stallInfo } from '../core/org/queries';
import type { TownBuilding, TownSite, TownView } from './contracts';
import type { Layout, Spot } from './layout';
import { orderPhase, orderProgress, orderWaiting } from './spots';
import type { TownLife } from './townLife';

export function buildTownView(s: GameState, layout: Layout, life: TownLife): TownView {
  return {
    t: s.hours,
    buildings: layout.spots.map(sp => spotView(s, sp, life)),
    sites: TERRAIN_IDS.map(t => siteView(s, t, layout, life)),
    agents: [...life.life].flatMap(([id, a]) => {
      const p = s.people[id];
      // 空名字是还没起名的村民，头顶只画身份
      if (!p) return [];
      return [{
        id, name: p.name, x: a.x, y: a.y, facing: a.facing, pose: a.pose, poseT: a.poseT, stride: a.stride, carrying: a.carrying,
        idle: p.org === 0, injured: p.injured > 0, orgName: p.org && s.orgs[p.org] ? s.orgs[p.org].name : '', hue: a.hue,
      }];
    }),
    fx: life.fx,
    bounds: layout.bounds,
  };
}

function spotView(s: GameState, sp: Spot, life: TownLife): TownBuilding {
  const fresh = life.fxs.isFresh(sp.key, life.clock);
  const order = s.buildOrders.find(o => (sp.b === 'plot' ? o.idx < 0 && o.side === sp.side : o.b === sp.b && o.idx === sp.idx));
  const build = order ? { progress: orderProgress(order), phase: orderPhase(order), waiting: orderWaiting(order) } : null;
  const base = { key: sp.key, x: sp.x, w: sp.w, build, fresh };
  if (sp.b === 'plot') {
    const name = order ? BUILDINGS[order.b].name : '';
    return {
      ...base,
      kind: 'plot',
      name: '扩建位',
      form: 'hut',
      storeys: 0,
      maxStoreys: 0,
      interiorCount: 0,
      interiorTotal: 0,
      orgName: name,
      staffed: 0,
      staffNeed: 0,
      status: build ? 'building' : 'empty',
      note: name ? `正在盖${name}` : '',
      lit: false,
    };
  }
  const def = BUILDINGS[sp.b];
  const inst = s.buildings[sp.b][sp.idx];
  const org = inst?.org ? s.orgs[inst.org] : undefined;
  const stalls = org ? stallInfo(s, org) : [];
  // 规则停线/库存达标这类"歇着"不是故障：街上不亮红点，只在便签里写一句
  const hard = stalls.some(x => !QUIET.includes(x));
  const staffed = org ? membersOf(org).length : 0;
  const staffNeed = org ? (ORGS[org.tpl]?.slots ?? []).filter(x => x.pos === 'must').reduce((a, x) => a + (x.n ?? 1), 0) : 0;
  const status: TownBuilding['status'] = !inst ? 'empty' : hard ? 'stalled' : staffed === 0 ? 'empty' : 'ok';
  const note = build ? `正在${build.phase}` : (stalls[0] ?? (staffed === 0 ? '空着——点这里安排' : ''));
  return {
    ...base,
    kind: sp.b,
    name: def.name,
    form: def.form,
    storeys: inst?.storeys ?? 0,
    maxStoreys: def.floors,
    interiorCount: inst ? def.interior.filter(d => inst.interior[d.id]).length : 0,
    interiorTotal: def.interior.length,
    orgName: org?.name ?? '',
    staffed,
    staffNeed,
    status,
    note,
    lit: !!org && staffed > 0 && life.isWorking(s, org),
    out: inst ? outTotal(inst) : 0,
  };
}

function siteView(s: GameState, t: TerrainId, layout: Layout, life: TownLife): TownSite {
  const st = layout.sites[t];
  const items: ItemId[] = [...TERRAIN[t].products, ...(t === 'field' ? ['thatch' as ItemId] : [])];
  const pile = items.reduce((a, item) => a + (s.piles[pileKey(t, item)] ?? 0), 0);
  let workers = 0;
  let active = false;
  for (const org of Object.values(s.orgs)) {
    for (const sl of ORGS[org.tpl]?.slots ?? []) {
      if (sl.terrain !== t) continue;
      const n = org.slots[sl.id]?.persons.length ?? 0;
      workers += n;
      if (n > 0 && life.isWorking(s, org)) active = true;
    }
  }
  return { kind: t, name: TERRAIN[t].name, x: st.x, w: st.w, pile, pileCap: TERRAIN[t].capped ? mineCap(s) : null, workers, active };
}

/** 施工单在哪一格上：新建在街尾的扩建位，加层与软装在建筑自己身上 */
export const orderSpotKey = (o: BuildOrder): string => (o.idx >= 0 ? `${o.b}#${o.idx}` : `plot:${o.side}`);
