/* 军备与出征——常备军的编班、配装、复员，以及按据点逐处推进的远征回账。
   战斗本身在 core/battle（冻结）；这里只做两头的活：把城里的人与装备编成 SideSpec 送进去，
   把 BattleResult 的伤亡、装备损耗与战利品落回城里。
   据点是一张"从营地打到寨堡、再打到废镇与矿山"的长线表：每处只要求先清剿过若干处不同的据点，
   难度靠敌人数、装备与属性逐级抬——所以队伍要扩编、要换装、要练属性，远征才不会变成重复刷同一仗。 */

import { ITEMS, type ItemId } from '../catalog/items';
import { WEAPONS, ARMORS, type FighterSpec, type SquadSpec, type BattleSpec } from '../battle';
import { runBattle } from '../battle';
import { type ArmyLast, type GameState, type Org, type Person } from '../state/types';
import { fail, ok, type Result } from '../util/result';
import { orgsOfTpl } from '../org/base';
import { idlePeople, removePerson } from '../org/people';
import { createOrgAt, putPerson, removeMember, report } from '../org/ops';
import { SITES, defenders, siteOf } from './sites';

export { SITES, siteOf } from './sites';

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

/** 常备军下辖的班（入驻在 squad1..3 里的小组织） */
export function squadsOf(s: GameState): Org[] {
  const army = armyOf(s);
  if (!army) return [];
  return Object.entries(army.slots)
    .filter(([id, sl]) => id.startsWith('squad') && sl.inst !== 0)
    .map(([, sl]) => s.orgs[sl.inst])
    .filter((o): o is Org => !!o);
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
  const soldierRoom = squads.reduce((n, q) => n + (q.slots.soldier?.persons.length ?? 0), 0) < (squads.length ? squads.length * 7 : 1) || squads.length < 3;
  const trainOrg = army ? Object.values(army.slots).map(sl => (sl.inst ? s.orgs[sl.inst] : undefined)).find(o => o?.tpl === 'training_camp') : undefined;
  const rest = Math.max(0, Math.ceil((s.army.readyAt ?? 0) - s.hours));
  const able = all.some(p => p.injured <= 0);
  const cleared = s.army.cleared ?? [];
  const sites: SiteView[] = SITES.map(def => {
    const open = cleared.length >= def.unlock;
    const why = !open ? `先平 ${def.unlock} 处` : rest > 0 ? `休整 ${rest} 时` : !able ? '没人能上阵' : '';
    return {
      id: def.id,
      name: def.name,
      desc: def.desc,
      enemies: def.enemies,
      form: def.form,
      loot: lootText(def.loot),
      first: def.first ? lootText(def.first) : '',
      cleared: cleared.includes(def.id),
      open,
      need: Math.max(0, def.unlock - cleared.length),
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
    train: trainOrg ? { lv: trainOrg.trainLv, prog: trainOrg.trainProg } : null,
    last: s.army.last ?? null,
    rest,
    sites,
    canMuster: !!army && idlePeople(s).length > 0 && soldierRoom,
    canEquip: (['sword', 'spear', 'bow'] as ItemId[]).some(id => (s.res[id] ?? 0) >= 1),
    canTrial: able && rest <= 0,
  };
}

/** 编班：没有班就先立一班（拉一个待业者当班长），再拿待业者把各班的兵位补满；
    一个班补满了还有人，就接着立下一个班（最多三个班位）。 */
export function muster(s: GameState): Result {
  const army = armyOf(s);
  if (!army) return fail('还没有常备军');
  let added = 0;
  const idle = () => idlePeople(s);
  const openSlot = (): string | undefined => ['squad1', 'squad2', 'squad3'].find(id => army.slots[id] && army.slots[id].inst === 0);
  const full = (q: Org): boolean => (q.slots.soldier?.persons.length ?? 0) >= (q.slots.soldier ? 7 : 0);
  for (;;) {
    let squads = squadsOf(s);
    for (const squad of squads) {
      const room = 7 - (squad.slots.soldier?.persons.length ?? 0);
      for (let i = 0; i < room; i++) {
        const pid = idle()[0];
        if (pid === undefined) break;
        if (putPerson(s, squad, 'soldier', pid, true).ok) added++;
      }
    }
    if (squads.length >= 3 || squads.some(q => !full(q))) break;
    const slot = openSlot();
    if (!slot) break;
    const pid = idle()[0];
    if (pid === undefined) break;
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

/** 把城里的人编成一方的编队；缺班长时第一个兵顶上 */
function sideOf(s: GameState): { side: BattleSpec['attacker']; names: Map<number, Person> } | null {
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

export type TrialOutcome = Result & { report?: ArmyLast };

/** 出征一处据点：无头打完，把伤亡、装备损耗与缴获落回城里，返回战报。
    siteId 缺省打表头那处（山贼营地）；门槛按"已清剿过的不同据点数"算，不是按某处刷了多少遍。 */
export function runTrial(s: GameState, siteId?: string): TrialOutcome {
  const site = siteOf(siteId);
  const cleared = s.army.cleared ?? [];
  if (cleared.length < site.unlock) return fail(`先清剿前 ${site.unlock} 处据点`);
  const rest = (s.army.readyAt ?? 0) - s.hours;
  if (rest > 0.5) return fail(`队伍在休整——还要约 ${Math.ceil(rest)} 时`);
  const ours = sideOf(s);
  if (!ours) return fail('没有能上阵的兵——先编班');
  const seed = (Math.floor(s.hours * 131) + s.seed * 17 + site.id.length * 733) | 0;
  const spec: BattleSpec = { seed, form: site.form, attacker: ours.side, defender: defenders(site), timeLimit: 120, auto: [true, true] };
  const result = runBattle(spec);
  const won = result.winner === 0;
  const firstClear = won && !cleared.includes(site.id);
  const loot: ArmyLast['loot'] = [];
  if (won) {
    const drops = [...site.loot, ...(firstClear ? site.first ?? [] : [])];
    for (const l of drops) {
      s.res[l.id] = (s.res[l.id] ?? 0) + l.amount;
      loot.push({ id: l.id, name: ITEMS[l.id].name, amount: l.amount });
    }
    s.army.wins = (s.army.wins ?? 0) + 1;
    if (firstClear) s.army.cleared = [...cleared, site.id];
  }
  // 回账：阵亡的从城里删掉；活下来的带伤，打没的盾/甲跟着掉
  for (const o of result.outcomes) {
    if (o.side !== 0 || o.pid <= 0) continue;
    const p = s.people[o.pid];
    if (!p) continue;
    if (o.outcome === 'dead') {
      removePerson(s, o.pid, 'died');
      continue;
    }
    if (!o.shield) p.gear.shield = false;
    if (!o.armor) p.gear.armor = null;
    if (p.gear.weapon === 'bow') p.gear.ammo = o.ammo;
    if (o.outcome === 'departed' || o.hp < o.hpMax * 0.55) p.injured = Math.max(p.injured, 18 + Math.round((1 - o.hp / Math.max(1, o.hpMax)) * 36));
  }
  const mine = result.outcomes.filter(o => o.side === 0).map(o => ({ name: o.name, outcome: o.outcome, kills: o.kills }));
  const theirs = result.outcomes.filter(o => o.side === 1).map(o => ({ name: o.name, outcome: o.outcome, kills: o.kills }));
  const notes = result.log.filter(e => e.kind !== 'start' && e.kind !== 'order').slice(-6).map(e => e.text);
  const last: ArmyLast = { won, title: site.name, at: s.hours, duration: result.duration, commander: ours.side.commander?.name, ours: mine, theirs, loot, firstClear, notes };
  s.army.last = last;
  s.army.readyAt = s.hours + site.rest;
  report(s, won ? `胜·${site.name}` : `败·${site.name}`, won ? 'good' : 'bad');
  return { ok: true, report: last };
}
