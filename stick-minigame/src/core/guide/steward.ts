/* 长线管家——引导走完之后的"下一步"：没有最后一章，城市一直有下一件该做的事。
   先派人、再消化施工单、补床位仓容、扩军、盖没盖过的作坊、按人口扩产、把单厂扩成总坊，
   最后在委托板与远征之间找下一件要拍板的事；都齐了才说"城市在转"。 */

import { BUILDINGS, type BuildingId } from '../catalog/buildings';
import type { GameState } from '../state/types';
import { catRoom, canPay, housingCap, liveOrgs, orgsOfTpl } from '../org/base';
import { idlePeople } from '../org/people';
import { upgradePlan } from '../org/groups';
import { expandBlocked } from '../org/expand';
import { buildBlocked } from '../sim/plan';
import { armyRoom, armyView } from '../sim/army';
import { ownedCities, worldView } from '../sim/world';
import { regionOf } from '../sim/worldGen';
import { marketView } from '../sim/market';
import { courtView } from '../sim/court';
import { RECOMMENDED_JOBS } from './jobs';
import type { Stage } from './advisor';
import { currentPhase, orderEtaText, orderFocus, orderProgress, orderWaiting, pickSide } from './format';
import { anySeatCommand, Staffer } from './staffing';

/** 优先补的软装：先兵装（盾/甲），再床位与主产线设备，最后才是各种增益件 */
const GEAR_FIRST: readonly string[] = [
  'assembly_rack', 'tailor_table', 'bed',
  'saw_horse', 'planer', 'beam_bench', 'shingle_knife', 'door_bench', 'window_bench',
  'furnace', 'anvil', 'quench_tub', 'whetstone', 'nail_die', 'spear_mold',
  'spinning_wheel', 'loom', 'workbench', 'rope_rack', 'bow_bench', 'arrow_bench',
];

/** 下一件该装的软装：只装已有组织入驻的建筑（民居例外，床位直接加人）。
    先按 GEAR_FIRST 过一遍，再补其余；料不齐的跳过，免得施工队被一张永远等料的单堵住。 */
export function nextInstall(s: GameState): { b: BuildingId; idx: number; item: string; name: string } | null {
  const scan = (item: string): { b: BuildingId; idx: number; item: string; name: string } | null => {
    for (const [key, list] of Object.entries(s.buildings)) {
      const b = key as BuildingId;
      const def = BUILDINGS[b];
      const part = def?.interior.find(i => i.id === item);
      if (!def || !part) continue;
      for (let idx = 0; idx < list.length; idx++) {
        const inst = list[idx];
        if (inst.org === 0 && b !== 'house') continue;
        if (inst.interior[item]) continue;
        if (!canPay(s, part.cost)) continue;
        if (buildBlocked(s, 'interior', b, item, idx)) continue;
        return { b, idx, item, name: part.name };
      }
    }
    return null;
  };
  for (const item of GEAR_FIRST) {
    const hit = scan(item);
    if (hit) return hit;
  }
  // 其余软装（增益件、信息岗设备……）按目录序补
  for (const def of Object.values(BUILDINGS)) {
    for (const part of def.interior) {
      const hit = scan(part.id);
      if (hit) return hit;
    }
  }
  return null;
}

export const STEWARD_STAGE: Stage = {
  // 长线管家：没有"最后一章"，城市一直有下一件该做的事——扩床位、补仓、编军、盖没盖过的作坊
  id: 'steward',
  goal: '把城继续做大',
  done: () => false,
  view: (s, drift) => {
    const idle = idlePeople(s).length;
    // 地图开打之后，军队缺口优先于民用派工：攻城的伤亡补不上，版图就推不动。
    // 目标编制随版图加深（24 起，每片 +8，封顶 72）；还没开打时不动这条，免得抢开局劳力
    if (ownedCities(s).length > 0) {
      const av = armyView(s);
      const want = Math.min(72, 24 + regionOf(s) * 8);
      if (av.total < want) {
        if (idle > 0 && av.canMuster) {
          return { text: '补兵', progress: null, act: { kind: 'armyMuster' }, blocked: '', focus: { kind: 'building', b: 'barracks', idx: 0 } };
        }
        // 班位不够养到目标编制：先盖兵营（最多四座、九个班）
        if (s.buildings.barracks.length < 4 && !buildBlocked(s, 'shell', 'barracks')) {
          const side = pickSide(s);
          return { text: '盖兵营', progress: null, act: { kind: 'build', b: 'barracks', side }, blocked: '', focus: { kind: 'plot', side } };
        }
      }
    }
    const cmd = new Staffer(RECOMMENDED_JOBS).step(s, 0);
    if (cmd && idle > 0) return { text: `派工 ${idle}`, progress: null, act: { kind: 'staff' }, blocked: '', focus: null };
    if (!cmd && idle > 0 && anySeatCommand(s)) return { text: `补岗 ${idle}`, progress: null, act: { kind: 'staffAny' }, blocked: '', focus: null };
    const house = s.buildOrders.find(o => o.b === 'house' && o.kind === 'shell');
    if (house) return { text: '盖民居', progress: orderProgress(house), eta: orderEtaText(s, house, drift), act: null, blocked: '', focus: orderFocus(house) };
    // 一次只排一张单：长线管家不把施工队埋进几十张单里
    const first = s.buildOrders[0];
    if (first) return { text: `盖${BUILDINGS[first.b].name}·${currentPhase(first)}`, progress: orderProgress(first), eta: orderEtaText(s, first, drift), act: null, blocked: orderWaiting(first) ? '等料' : '', focus: orderFocus(first) };
    if (housingCap(s) - Object.keys(s.people).length < 4) {
      const side = pickSide(s);
      return { text: '盖民居', progress: null, act: { kind: 'build', b: 'house', side }, blocked: '', focus: { kind: 'plot', side } };
    }
    // 仓容紧：先加仓库
    if ((['basic', 'mat', 'prod'] as const).some(c => catRoom(s, c) < 40)) {
      const side = pickSide(s);
      if (!buildBlocked(s, 'shell', 'warehouse')) return { text: '盖仓库', progress: null, act: { kind: 'build', b: 'warehouse', side }, blocked: '', focus: { kind: 'plot', side } };
    }
    // 常备军：班位没满就编，没武器就配；班位满了还有兵源就再盖一座兵营（每多一座多两个班）
    if (orgsOfTpl(s, 'army').length) {
      const v = armyView(s);
      if (v.canMuster && idle > 0) return { text: '补兵', progress: null, act: { kind: 'armyMuster' }, blocked: '', focus: { kind: 'building', b: 'barracks', idx: 0 } };
      // 还有人空手就配装；伤兵由配装自己跳过，不耽误健康的人领兵器
      if (v.total > v.armed && v.canEquip) return { text: '配装', progress: null, act: { kind: 'armyEquip' }, blocked: '', focus: { kind: 'building', b: 'barracks', idx: 0 } };
      // 四座兵营九个班够打到复起的高轮；再多就是人浮于事，兵源留给产线
      if (armyRoom(s) <= 0 && idle >= 8 && s.buildings.barracks.length < 4 && !buildBlocked(s, 'shell', 'barracks')) {
        const side = pickSide(s);
        return { text: '盖兵营', progress: null, act: { kind: 'build', b: 'barracks', side }, blocked: '', focus: { kind: 'plot', side } };
      }
      // 兵歇够了、伤养好了，手里兵器也够对面的人数，就摆一场远征——打不打仍是玩家点"照做"。
      // 带伤时不劝出征：那不是建议，是送死
      if (v.injured === 0) {
        // 先看地图：弱城不等人——守军会随世界日长、强邻会先下手，能打就先把城拿到手；
        // 兵不够打城时再回匪患复起那边刷缴获（匪患没有时限，城会易手）
        const wv = worldView(s);
        const target = wv.cities
          .filter(c => !c.player && c.canGo)
          .sort((a, b) => a.garrison - b.garrison)[0];
        if (target) {
          const need = Math.ceil(target.garrison * (target.level >= 2 ? 1.5 : 1.2));
          const hard = target.level >= 2;
          if (v.armed >= need && (!hard || v.shielded >= Math.ceil(need * 0.4))) {
            return { text: `攻${target.name}`, progress: null, act: { kind: 'worldAssault', city: target.id }, blocked: '', focus: { kind: 'tab', id: 'map' } };
          }
        }
        const site = v.sites.find(x => {
          if (!x.open || x.cleared) return false;
          const hard = x.form === 'fortress' || x.form === 'town';
          const need = Math.ceil(x.enemies * (hard ? 1.25 : 1));
          // 打寨堡/城镇得有盾：只有刀没有盾的队伍，人数够了也别送去撞墙
          return v.armed >= need && (!hard || v.shielded >= Math.ceil(need * 0.5));
        });
        if (site && v.canTrial) {
          return { text: `出征·${site.name}`, progress: null, act: { kind: 'armyTrial', site: site.id }, blocked: '', focus: { kind: 'building', b: 'barracks', idx: 0 } };
        }
      }
    }
    // 没盖过的作坊/设施按序补；都齐了就继续扩民居
    const nextB: BuildingId[] = ['pharmacy', 'woodshop', 'weavery', 'training_ground', 'office', 'lumber_camp', 'sawmill', 'forge', 'smelter', 'charcoal_kiln'];
    for (const b of nextB) {
      if (s.buildings[b].length) continue;
      const why = buildBlocked(s, 'shell', b);
      if (why) continue;
      const side = pickSide(s);
      return { text: `盖${BUILDINGS[b].name}`, progress: null, act: { kind: 'build', b, side }, blocked: '', focus: { kind: 'plot', side } };
    }
    // 设备没装完，坊就是空转：先把在驻组织的软装补齐（兵装线优先），再谈扩产
    const ins = nextInstall(s);
    if (ins) {
      return {
        text: `装${BUILDINGS[ins.b].name}·${ins.name}`,
        progress: null,
        act: { kind: 'install', b: ins.b, idx: ins.idx, item: ins.item },
        blocked: '',
        focus: { kind: 'building', b: ins.b, idx: ins.idx },
      };
    }
    // 城市饱和后按人口扩产：每 50 人加一座坊，产能跟着人口长
    const want = 1 + Math.floor(Object.keys(s.people).length / 50);
    for (const b of ['sawmill', 'forge', 'smelter', 'lumber_camp', 'warehouse'] as BuildingId[]) {
      if (s.buildings[b].length >= want) continue;
      const why = buildBlocked(s, 'shell', b);
      if (why) continue;
      const side = pickSide(s);
      return { text: `盖${BUILDINGS[b].name}`, progress: null, act: { kind: 'build', b, side }, blocked: '', focus: { kind: 'plot', side } };
    }
    // 闲人多了先看能不能扩编：单厂升总坊，岗位与产能一起翻——比再盖一座没有组织的作坊有用
    if (idle >= 1) {
      for (const org of liveOrgs(s)) {
        const up = upgradePlan(s, org);
        if (!up || up.why) continue;
        return { text: `扩编${up.name}`, progress: null, act: { kind: 'orgUpgrade', org: org.id }, blocked: '', focus: { kind: 'org', id: org.id } };
      }
    }
    // 扩岗是人口泵：加一层就多出几个岗位，移民才有地方来。留两三个闲人当兵源与筹备，别把城抽干
    if (idle >= 3) {
      for (const org of liveOrgs(s)) {
        if (expandBlocked(s, org)) continue;
        return { text: `扩岗·${org.name}`, progress: null, act: { kind: 'orgExpand', org: org.id }, blocked: '', focus: { kind: 'org', id: org.id } };
      }
    }
    if (housingCap(s) - Object.keys(s.people).length < 4) {
      const side = pickSide(s);
      return { text: '盖民居', progress: null, act: { kind: 'build', b: 'house', side }, blocked: '', focus: { kind: 'plot', side } };
    }
    // 委托：手里有货先交，板上没接的单挑一张接——这是长线里最稳的一条实物循环
    const mv = marketView(s);
    const ready = mv.rows.find(r => r.taken && r.canDeliver);
    if (ready) {
      return { text: `交货·${ready.wantName}×${ready.need}`, progress: null, act: { kind: 'marketDeliver', id: ready.id }, blocked: '', focus: { kind: 'hall' } };
    }
    const open = mv.rows.find(r => !r.taken && r.canTake);
    if (open) {
      return { text: `接单·${open.wantName}×${open.need}`, progress: null, act: { kind: 'marketTake', id: open.id }, blocked: '', focus: { kind: 'hall' } };
    }
    // 案上有待决的事：城市的活照转，但"下一步"把玩家叫到总览页拍板
    const cv = courtView(s);
    if (cv.cards.length) {
      const p = cv.cards[0];
      return { text: `待决·${p.title}`, progress: null, act: null, blocked: '', focus: { kind: 'tab', id: 'overview' } };
    }
    // 接了的单还没凑齐：把备货进度摆出来，别让玩家以为城里没事干
    const prep = mv.rows.find(r => r.taken && !r.canDeliver);
    if (prep) {
      return {
        text: `备货·${prep.wantName} ${Math.floor(prep.have)}/${prep.need}`,
        progress: Math.min(1, prep.have / Math.max(1, prep.need)),
        act: null,
        blocked: '',
        focus: { kind: 'tab', id: 'overview' },
      };
    }
    return { text: '城市在转', progress: null, act: null, blocked: '', focus: { kind: 'building', b: 'hall', idx: 0 } };
  },
};
