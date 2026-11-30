/* 军备——常备军的编班、配装、复员与军备页视图；出征的编排与回账在 sim/expedition.ts。
   战斗本身在 core/battle（冻结）；这里把城里的人与装备编成 SideSpec 交出去。
   据点是一张"从营地打到寨堡、再打到废镇与矿山"的长线表：每处只要求先清剿过若干处不同的据点，
   难度靠敌人数、装备与属性逐级抬——所以队伍要扩编、要换装、要练属性，远征才不会变成重复刷同一仗。 */

import { ITEMS, type ItemId } from '../catalog/items';
import { isSquadSlot } from '../catalog/orgs';
import { WEAPONS, ARMORS, type FighterSpec, type SquadSpec, type BattleSpec } from '../battle';
import { type ArmyLast, type GameState, type Org, type Person } from '../state/types';
import { fail, ok, type Result } from '../util/result';
import { orgsOfTpl } from '../org/base';
import { idlePeople } from '../org/people';
import { createOrgAt, putPerson, removeMember, report } from '../org/ops';
import { SITES, waveSite } from './sites';

export { SITES, siteOf, waveSite } from './sites';

/** 一处据点在军备页上的样子 */
export interface SiteView {
  id: string;
  name: string;
  desc: string;
  enemies: number;
  /** 战形（营地/要塞/城镇/野战）：界面与管家按它估难度 */
  form: string;
  loot: string;
  first: string;
  /** 已经第一次打下来过 */
  cleared: boolean;
  /** 门槛够不够 */
  open: boolean;
  /** 还差几处才开 */
  need: number;
  canGo: boolean;
  /** 不能出征时的一句话 */
  why: string;
}

/** 一位兵在界面上要看的四样 */
export interface SoldierView {
  pid: number;
  name: string;
  weapon: string;
  shield: boolean;
  armor: string;
  helm: boolean;
  injured: number;
}

export interface SquadView {
  id: number;
  name: string;
  leader: string;
  soldiers: SoldierView[];
}

export interface ArmyView {
  has: boolean;
  /** 兵营里有没有常备军；没有时说清怎么来 */
  why: string;
  squads: SquadView[];
  total: number;
  armed: number;
  /** 有盾的人：打寨堡/城镇前看这个，光有刀不够 */
  shielded: number;
  injured: number;
  /** 累计打赢的场数 */
  wins: number;
  /** 当前复起轮次：0＝初次清剿；1 起每轮六处重开、守军更强 */
  round: number;
  /** 本轮已平几处 */
  waveCleared: number;
  /** 本轮共几处（当前就是六处） */
  waveTotal: number;
  /** 训练营进度（挂在常备军训练槽里的那支） */
  train: { lv: number; prog: number } | null;
  last: ArmyLast | null;
  /** 还要休整多少游戏时；0＝随时能出征 */
  rest: number;
  /** 远征据点表：门槛够不够、打过没有、现在能不能发兵 */
  sites: SiteView[];
  canMuster: boolean;
  canEquip: boolean;
  /** 有能上阵的人、队伍也歇好了 */
  canTrial: boolean;
}

export const armyOf = (s: GameState): Org | undefined => orgsOfTpl(s, 'army')[0];

/** 常备军下辖的班（入驻在 squadN 里的小组织） */
export function squadsOf(s: GameState): Org[] {
  const army = armyOf(s);
  if (!army) return [];
  return Object.entries(army.slots)
    .filter(([id, sl]) => isSquadSlot(id) && sl.inst !== 0)
    .map(([, sl]) => s.orgs[sl.inst])
    .filter((o): o is Org => !!o);
}

/** 兵营撑出来的全部班位（含还空着的）：每多一座兵营多两个班位 */
export function squadSlotIds(army: Org): string[] {
  return Object.keys(army.slots)
    .filter(isSquadSlot)
    .sort((a, b) => Number(a.slice(5)) - Number(b.slice(5)));
}

/** 还能编进来多少人：各班兵位空额＋空班位按一班八人（班长＋七兵）算 */
export function armyRoom(s: GameState): number {
  const army = armyOf(s);
  if (!army) return 0;
  const squads = squadsOf(s);
  let room = Math.max(0, squadSlotIds(army).length - squads.length) * 8;
  for (const q of squads) room += Math.max(0, 7 - (q.slots.soldier?.persons.length ?? 0));
  return room;
}

/** 直接按组织树取人：班里的班长与兵 */
const peopleOf = (s: GameState, squad: Org): Person[] => {
  const out: Person[] = [];
  for (const sl of Object.values(squad.slots)) {
    for (const pid of sl.persons) {
      const p = s.people[pid];
      if (p) out.push(p);
    }
  }
  return out;
};

const gearName = (p: Person): string => {
  const w = p.gear.weapon;
  if (w === 'sword' || w === 'spear' || w === 'bow') return WEAPONS[w].name;
  return '徒手';
};

/** 缴获一行字："铁剑×1 · 铁矿×10" */
const lootText = (list: readonly { id: ItemId; amount: number }[]): string =>
  list.map(l => `${ITEMS[l.id].name}×${l.amount}`).join(' · ');

export function armyView(s: GameState): ArmyView {
  const army = armyOf(s);
  const squads = squadsOf(s);
  const views: SquadView[] = squads.map(org => {
    const leader = s.people[org.slots.leader?.persons[0] ?? -1]?.name ?? '（缺班长）';
    const soldiers = peopleOf(s, org)
      .filter(p => p.id !== org.slots.leader?.persons[0])
      .map(p => ({
        pid: p.id,
        name: p.name,
        weapon: gearName(p),
        shield: p.gear.shield,
        armor: p.gear.armor ? (ARMORS[p.gear.armor as 'padded_armor' | 'lamellar']?.name ?? '') : '',
        helm: p.gear.helm,
        injured: p.injured,
      }));
    return { id: org.id, name: org.name, leader, soldiers };
  });
  const all = squads.flatMap(sq => peopleOf(s, sq));
  const trainOrg = army ? Object.values(army.slots).map(sl => (sl.inst ? s.orgs[sl.inst] : undefined)).find(o => o?.tpl === 'training_camp') : undefined;
  const rest = Math.max(0, Math.ceil((s.army.readyAt ?? 0) - s.hours));
  const able = all.some(p => p.injured <= 0);
  const round = s.army.round ?? 0;
  const waveCleared = s.army.waveCleared ?? [];
  const sites: SiteView[] = SITES.map(def => {
    // 每轮从零往上打：门槛按本轮已平处数算，不是按刷过多少遍
    const open = waveCleared.length >= def.unlock;
    const scaled = waveSite(def, round);
    const why = !open ? `先平 ${def.unlock} 处` : rest > 0 ? `休整 ${rest} 时` : !able ? '没人能上阵' : '';
    return {
      id: def.id,
      name: def.name,
      desc: scaled.desc,
      enemies: scaled.enemies,
      form: def.form,
      loot: lootText(scaled.loot),
      first: scaled.first ? lootText(scaled.first) : '',
      cleared: waveCleared.includes(def.id),
      open,
      need: Math.max(0, def.unlock - waveCleared.length),
      canGo: open && rest <= 0 && able,
      why,
    };
  });
  return {
    has: !!army,
    why: army ? '' : '先在兵营成立常备军',
    squads: views,
    total: all.length,
    armed: all.filter(p => !!p.gear.weapon).length,
    shielded: all.filter(p => p.gear.shield).length,
    injured: all.filter(p => p.injured > 0).length,
    wins: s.army.wins ?? 0,
    round,
    waveCleared: waveCleared.length,
    waveTotal: SITES.length,
    train: trainOrg ? { lv: trainOrg.trainLv, prog: trainOrg.trainProg } : null,
    last: s.army.last ?? null,
    rest,
    sites,
    canMuster: !!army && idlePeople(s).length > 0 && armyRoom(s) > 0,
    canEquip: (['sword', 'spear', 'bow'] as ItemId[]).some(id => (s.res[id] ?? 0) >= 1),
    canTrial: able && rest <= 0,
  };
}

/** 编班：先拿待业者把各班的兵位补满；还有空班位（兵营多盖出来的）就接着立新班。
    一个班补满了还有人，就立下一个班——班位数随兵营座数长，不再写死三个。 */
export function muster(s: GameState): Result {
  const army = armyOf(s);
  if (!army) return fail('还没有常备军');
  let added = 0;
  const idle = (): number[] => idlePeople(s);
  for (;;) {
    // 现有班有空兵位就补满
    for (const squad of squadsOf(s)) {
      const room = 7 - (squad.slots.soldier?.persons.length ?? 0);
      for (let i = 0; i < room; i++) {
        const pid = idle()[0];
        if (pid === undefined) break;
        if (putPerson(s, squad, 'soldier', pid, true).ok) added++;
      }
    }
    // 空班位还有人 → 立新班；没人或没有空班位就收工
    const slot = squadSlotIds(army).find(id => army.slots[id].inst === 0);
    const pid = idle()[0];
    if (!slot || pid === undefined) break;
    const squad = createOrgAt(s, army, slot, 'squad', pid);
    report(s, `立班 ${squad.name}`, 'good');
    added++;
  }
  if (!added) return fail('缺人');
  report(s, `编入 ${added}`, 'good');
  return ok;
}

/** 配装：按剑→矛→弓的顺序从仓库现取，副手盾、甲、盔也一并发；箭给一壶。 */
export function equipArmy(s: GameState): Result {
  const squads = squadsOf(s);
  if (!squads.length) return fail('先立班');
  let armed = 0;
  let gear = 0;
  const take = (id: ItemId, n = 1): boolean => {
    if ((s.res[id] ?? 0) < n) return false;
    s.res[id] = (s.res[id] ?? 0) - n;
    return true;
  };
  for (const squad of squads) {
    for (const p of peopleOf(s, squad)) {
      if (p.injured > 0) continue;
      if (!p.gear.weapon) {
        if (take('sword')) p.gear.weapon = 'sword';
        else if (take('spear')) p.gear.weapon = 'spear';
        else if (take('bow') && take('arrow', 10)) {
          p.gear.weapon = 'bow';
          p.gear.ammo = 10;
        }
        if (p.gear.weapon) armed++;
      }
      if (!p.gear.shield && take('shield')) {
        p.gear.shield = true;
        gear++;
      }
      if (!p.gear.armor) {
        if (take('lamellar')) {
          p.gear.armor = 'lamellar';
          gear++;
        } else if (take('padded_armor')) {
          p.gear.armor = 'padded_armor';
          gear++;
        }
      }
      if (!p.gear.helm && take('helm')) {
        p.gear.helm = true;
        gear++;
      }
    }
  }
  if (!armed && !gear) return fail('没兵器');
  report(s, `配装 ${armed}`, 'good');
  return ok;
}

/** 复员：班里的兵回待业，编制与班号留着 */
export function releaseArmy(s: GameState): Result {
  const squads = squadsOf(s);
  if (!squads.length) return fail('先立班');
  let n = 0;
  for (const squad of squads) {
    for (const [slot, seat] of Object.entries(squad.slots)) {
      for (const pid of [...seat.persons]) {
        removeMember(s, squad, slot, pid);
        n++;
      }
    }
  }
  if (!n) return fail('班里没人');
  report(s, `复员 ${n}`, 'good');
  return ok;
}

const fighter = (p: Person): FighterSpec => ({
  pid: p.id,
  name: p.name || '村民',
  attr: { ...p.attr },
  gear: { ...p.gear },
  hpRatio: p.injured > 0 ? 0.7 : 1,
});

/** 把城里的人编成一方的编队；缺班长时第一个兵顶上。城邦攻取等世界层战事也走这里 */
export function armySide(s: GameState): { side: BattleSpec['attacker']; names: Map<number, Person> } | null {
  const army = armyOf(s);
  const names = new Map<number, Person>();
  const squads: SquadSpec[] = [];
  for (const squad of squadsOf(s)) {
    const ps = peopleOf(s, squad).filter(p => p.injured <= 0);
    if (!ps.length) continue;
    const leaderPid = squad.slots.leader?.persons[0] ?? -1;
    const members = ps.map(fighter);
    const leader = Math.max(0, ps.findIndex(p => p.id === leaderPid));
    for (const p of ps) names.set(p.id, p);
    squads.push({ name: squad.name, members, leader });
  }
  if (!squads.length) return null;
  const command = army ? army.slots.command?.persons[0] : undefined;
  const cp = command ? s.people[command] : undefined;
  return { side: { squads, commander: cp ? fighter(cp) : undefined }, names };
}
